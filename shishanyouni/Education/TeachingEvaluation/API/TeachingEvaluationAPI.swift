import Foundation

/// 一次教务登录对应独立的 Cookie 存储，列表和网页共用这份会话。
final class TeachingEvaluationAPI
{
    private static let pageSize = 100
    private let cookieStorage: HTTPCookieStorage
    private let session: URLSession

    init(cookieHeader: String, configuration: URLSessionConfiguration = .ephemeral) throws
    {
        guard let pageURL = URL(string: SchoolDirectAPI.teachingEvaluationPageURL),
              let host = pageURL.host,
              let storage = configuration.httpCookieStorage else
        {
            throw TeachingEvaluationError.invalidResponse
        }

        let cookies = cookieHeader.split(separator: ";").compactMap
        { part -> HTTPCookie? in
            let pair = part.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard pair.count == 2 else { return nil }
            let name = pair[0].trimmingCharacters(in: .whitespacesAndNewlines)
            let value = pair[1].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return nil }
            return HTTPCookie(properties: [.domain: host, .path: "/", .name: name, .value: value])
        }
        guard !cookies.isEmpty else { throw TeachingEvaluationError.sessionUnavailable }

        configuration.httpShouldSetCookies = true
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 30
        cookieStorage = storage
        cookies.forEach { storage.setCookie($0) }
        session = URLSession(configuration: configuration, delegate: EvaluationRedirectDelegate(), delegateQueue: nil)
    }

    deinit { session.invalidateAndCancel() }

    func load() async throws -> TeachingEvaluationSnapshot
    {
        let summaryData = try await post(SchoolDirectAPI.teachingEvaluationSummaryURL, body: "")
        let summary = try Self.parseSummary(summaryData)
        var evaluations: [TeachingEvaluation] = []
        var previousPage: [TeachingEvaluation]?

        for page in 1 ... 50
        {
            let body = "queryModel.showCount=\(Self.pageSize)" +
                "&queryModel.currentPage=\(page)" +
                "&queryModel.sortName=kcmc%2Cjzgmc&queryModel.sortOrder=asc"
            let data = try await post(SchoolDirectAPI.teachingEvaluationListURL, body: body)
            let result = try Self.parsePage(data)
            if !result.items.isEmpty, result.items == previousPage
            {
                throw TeachingEvaluationError.incompleteList
            }
            evaluations.append(contentsOf: result.items)

            let hasMore: Bool
            if let total = result.total, total > 0
            {
                hasMore = evaluations.count < total
            }
            else
            {
                hasMore = result.items.count >= Self.pageSize
            }
            if !hasMore { return TeachingEvaluationSnapshot(summary: summary, evaluations: evaluations) }
            guard !result.items.isEmpty else { throw TeachingEvaluationError.incompleteList }
            previousPage = result.items
        }

        throw TeachingEvaluationError.incompleteList
    }

    func cookiesForWeb() -> [HTTPCookie]
    {
        guard let url = URL(string: SchoolDirectAPI.teachingEvaluationPageURL) else { return [] }
        return cookieStorage.cookies(for: url) ?? []
    }

    func replaceCookiesFromWeb(_ cookies: [HTTPCookie])
    {
        guard let url = URL(string: SchoolDirectAPI.teachingEvaluationPageURL), let host = url.host else { return }
        let matchingCookies = cookies.filter { Self.cookie($0, appliesTo: host) }
        guard !matchingCookies.isEmpty else { return }
        (cookieStorage.cookies ?? []).filter { Self.cookie($0, appliesTo: host) }
            .forEach { cookieStorage.deleteCookie($0) }
        matchingCookies.forEach { cookieStorage.setCookie($0) }
    }

    private static func cookie(_ cookie: HTTPCookie, appliesTo host: String) -> Bool
    {
        let domain = cookie.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return host.lowercased() == domain || host.lowercased().hasSuffix(".\(domain)")
    }

    private func post(_ urlString: String, body: String) async throws -> Data
    {
        guard let url = URL(string: urlString) else { throw TeachingEvaluationError.invalidResponse }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = Data(body.utf8)
        request.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json, text/javascript, */*; q=0.01", forHTTPHeaderField: "Accept")
        request.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        request.setValue(SchoolDirectAPI.teachingEvaluationPageURL, forHTTPHeaderField: "Referer")
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36", forHTTPHeaderField: "User-Agent")
        guard let cookies = cookieStorage.cookies(for: url), !cookies.isEmpty,
              let cookieHeader = HTTPCookie.requestHeaderFields(with: cookies)["Cookie"] else
        {
            throw TeachingEvaluationError.sessionUnavailable
        }
        request.setValue(cookieHeader, forHTTPHeaderField: "Cookie")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw TeachingEvaluationError.invalidResponse }
        let headers = http.allHeaderFields.reduce(into: [String: String]())
        { result, field in
            if let name = field.key as? String, let value = field.value as? String { result[name] = value }
        }
        HTTPCookie.cookies(withResponseHeaderFields: headers, for: url).forEach { cookieStorage.setCookie($0) }
        if (300 ..< 400).contains(http.statusCode) || http.statusCode == 401
        {
            throw TeachingEvaluationError.sessionUnavailable
        }
        guard http.statusCode == 200 else { throw TeachingEvaluationError.httpStatus(http.statusCode) }
        if let text = String(data: data.prefix(4096), encoding: .utf8)?.lowercased(),
           text.contains("name=\"execution\"") || text.contains("login_slogin") || text.contains("统一身份认证")
        {
            throw TeachingEvaluationError.sessionUnavailable
        }
        return data
    }

    static func parseSummary(_ data: Data) throws -> TeachingEvaluationSummary
    {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else
        {
            throw TeachingEvaluationError.invalidResponse
        }
        if string(object["code"]) == "-3" { throw TeachingEvaluationError.sessionUnavailable }
        let payload = (object["data"] as? [String: Any]) ?? object
        let pending = integer(payload["wpgs"])
        let saved = integer(payload["bcgs"])
        let submitted = integer(payload["tjgs"])
        guard pending != nil || saved != nil || submitted != nil else
        {
            throw TeachingEvaluationError.invalidResponse
        }
        return TeachingEvaluationSummary(
            pendingCount: pending,
            savedCount: saved,
            submittedCount: submitted,
            notice: string(payload["pjtsxx"])
        )
    }

    static func parsePage(_ data: Data) throws -> (items: [TeachingEvaluation], total: Int?)
    {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = (object["items"] as? [[String: Any]]) ?? (object["rows"] as? [[String: Any]]) else
        {
            throw TeachingEvaluationError.invalidResponse
        }
        let items = rows.map
        { row in
            TeachingEvaluation(
                teachingClassID: string(row["jxb_id"]),
                teacherID: string(row["jgh_id"]),
                courseName: string(row["kcmc"]),
                teacherName: string(row["jzgmc"]),
                className: string(row["jxbmc"]),
                status: string(row["tjzt"]),
                statusName: string(row["tjztmc"])
            )
        }
        let queryModel = object["queryModel"] as? [String: Any]
        let total = integer(object["totalResult"]) ?? integer(queryModel?["totalResult"])
        return (items, total)
    }

    private static func string(_ value: Any?) -> String
    {
        if let value = value as? String { return value.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let value = value as? NSNumber { return value.stringValue }
        return ""
    }

    private static func integer(_ value: Any?) -> Int?
    {
        let text = string(value)
        guard let result = Int(text), result >= 0 else { return nil }
        return result
    }
}

private final class EvaluationRedirectDelegate: NSObject, URLSessionTaskDelegate
{
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void)
    {
        completionHandler(nil)
    }
}

enum TeachingEvaluationError: LocalizedError
{
    case sessionUnavailable
    case invalidResponse
    case incompleteList
    case httpStatus(Int)

    var errorDescription: String?
    {
        switch self
        {
        case .sessionUnavailable: return "教务登录已失效，请重新加载评教信息。"
        case .invalidResponse: return "教务系统返回了无法识别的评教数据。"
        case .incompleteList: return "评教列表未能完整加载，请稍后重试。"
        case let .httpStatus(code): return "教务系统请求失败（状态码 \(code)）。"
        }
    }
}
