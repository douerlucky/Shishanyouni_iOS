import Foundation

/// 每次登录使用独立的学工 Cookie 容器，不持久化表单和请假记录。
final class LeaveAPI
{
    private let storage: HTTPCookieStorage
    private let session: URLSession

    init(cookieHeader: String, configuration: URLSessionConfiguration = .ephemeral) throws
    {
        guard let url = URL(string: SchoolDirectAPI.studentAffairsAPIOrigin),
              let host = url.host, let storage = configuration.httpCookieStorage else
        {
            throw LeaveAPIError.invalidResponse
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
        guard !cookies.isEmpty else { throw LeaveAPIError.sessionUnavailable }
        configuration.httpShouldSetCookies = true
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 30
        self.storage = storage
        cookies.forEach { storage.setCookie($0) }
        session = URLSession(configuration: configuration, delegate: LeaveRedirectDelegate(), delegateQueue: nil)
    }

    deinit { session.invalidateAndCancel() }

    func verifyAccount(_ username: String) async throws
    {
        let object = try await request(path: SchoolDirectAPI.studentAffairsAccountPath)
        guard let data = object["data"] as? [String: Any] else { throw LeaveAPIError.invalidResponse }
        guard Self.string(data["yhm"]) == username else { throw LeaveAPIError.accountMismatch }
    }

    func fetchForm() async throws -> LeaveFormSchema
    {
        let object = try await request(path: SchoolDirectAPI.leaveFormPath, query: [URLQueryItem(name: "dataId", value: "xsxx")])
        guard let data = object["data"] as? [String: Any] else { throw LeaveAPIError.invalidResponse }
        return try Self.parseForm(data)
    }

    func hasUnclosedLeave() async throws -> Bool
    {
        let object = try await request(path: SchoolDirectAPI.leaveStatusPath)
        guard let value = object["data"] as? Bool else { throw LeaveAPIError.invalidResponse }
        return value
    }

    func validDays(schema: LeaveFormSchema, draft: LeaveDraft) async throws -> String
    {
        let year = schema.defaults["xn"] ?? ""
        let term = schema.defaults["xq"] ?? ""
        guard !year.isEmpty, !term.isEmpty else { throw LeaveAPIError.unsupportedForm }
        let object = try await request(path: SchoolDirectAPI.leaveValidDaysPath, fields: [
            "xn": year,
            "xq": term,
            "qjts": LeaveDateFormat.days(from: draft.start, to: draft.end),
            "qjsj": "\(LeaveDateFormat.string(from: draft.start)),\(LeaveDateFormat.string(from: draft.end))"
        ])
        let value = Self.string(object["data"])
        guard let number = Double(value), number.isFinite, number >= 0 else { throw LeaveAPIError.invalidValidDays }
        return value
    }

    func submit(schema: LeaveFormSchema, draft: LeaveDraft, validDays: String) async throws
    {
        let fields = try Self.submissionFields(schema: schema, draft: draft, validDays: validDays)
        _ = try await request(path: SchoolDirectAPI.leaveSubmitPath, fields: fields)
    }

    func fetchRecords() async throws -> [LeaveRecord]
    {
        var records: [LeaveRecord] = []
        var previousIDs: [String]?
        for page in 1 ... 100
        {
            let object = try await request(path: SchoolDirectAPI.leaveRecordsPath, query: [
                URLQueryItem(name: "showCount", value: "50"),
                URLQueryItem(name: "currentPage", value: String(page))
            ])
            guard let data = object["data"] as? [String: Any],
                  let rows = data["rows"] as? [[String: Any]] else { throw LeaveAPIError.invalidResponse }
            let items = rows.map
            { row in
                LeaveRecord(
                    id: Self.string(row["ID"]),
                    instanceID: Self.string(row["INSTANCE_ID"]),
                    flowStatus: Self.string(row["FLOW_STATUS"]),
                    statusText: Self.string(row["FLOWSTATUS"]),
                    createdAt: Self.string(row["CREATE_TIME"]),
                    endedAt: Self.string(row["endtime"]),
                    name: Self.string(row["BIZ_NAME"])
                )
            }
            let ids = items.map(\.id)
            if !ids.isEmpty, ids == previousIDs { throw LeaveAPIError.incompleteRecords }
            records.append(contentsOf: items)
            let total = Int(Self.string(data["totalCount"]))
            let hasMore = total.map { $0 > 0 ? records.count < $0 : items.count == 50 } ?? (items.count == 50)
            if !hasMore { return try Self.filteredRecords(records) }
            guard !items.isEmpty else { throw LeaveAPIError.incompleteRecords }
            previousIDs = ids
        }
        throw LeaveAPIError.incompleteRecords
    }

    private static func filteredRecords(_ records: [LeaveRecord]) throws -> [LeaveRecord]
    {
        let relevant = records.filter { $0.name == "请假申请" || $0.name == "销假申请" }
        guard relevant.allSatisfy({ !$0.id.isEmpty }),
              Set(relevant.map(\.id)).count == relevant.count else { throw LeaveAPIError.incompleteRecords }

        return relevant.enumerated().map
        { index, record in
            (index: index, record: record, date: LeaveDateFormat.ruleDate(record.createdAt, endOfDay: false))
        }
        .sorted
        { first, second in
            switch (first.date, second.date)
            {
            case let (firstDate?, secondDate?) where firstDate != secondDate: return firstDate > secondDate
            case (_?, nil): return true
            case (nil, _?): return false
            default: return first.index < second.index
            }
        }
        .map(\.record)
    }

    func fetchDetail(_ record: LeaveRecord) async throws -> LeaveDetail
    {
        let scenes = record.flowStatus == "wait" ? ["xssqxg", "xssqck"] : ["xssqck", "xssqxg"]
        var dataIDs: [String] = []
        if !record.instanceID.isEmpty { dataIDs.append("flow|qjsq|\(record.instanceID)") }
        if !record.id.isEmpty { dataIDs.append("data|qjsq|\(record.id)") }
        for scene in scenes
        {
            for dataID in dataIDs
            {
                do
                {
                    let object = try await request(
                        path: SchoolDirectAPI.leaveFormPathPrefix + "\(scene).zf",
                        query: [URLQueryItem(name: "dataId", value: dataID)]
                    )
                    if let data = object["data"] as? [String: Any], let detail = Self.parseDetail(data)
                    {
                        return detail
                    }
                }
                catch LeaveAPIError.schoolMessage { continue }
            }
        }
        throw LeaveAPIError.detailUnavailable
    }

    private func request(path: String, query: [URLQueryItem] = [], fields: [String: String]? = nil) async throws -> [String: Any]
    {
        guard var components = URLComponents(string: SchoolDirectAPI.studentAffairsAPIOrigin + path) else
        {
            throw LeaveAPIError.invalidResponse
        }
        if !query.isEmpty { components.queryItems = query }
        guard let url = components.url, url.scheme == "https", url.host == SchoolDirectAPI.studentAffairsHost else
        {
            throw LeaveAPIError.invalidResponse
        }
        guard let cookies = storage.cookies(for: url), !cookies.isEmpty,
              let cookieHeader = HTTPCookie.requestHeaderFields(with: cookies)["Cookie"] else
        {
            throw LeaveAPIError.sessionUnavailable
        }
        var request = URLRequest(url: url)
        request.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
        request.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        request.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        if let fields
        {
            request.httpMethod = "POST"
            request.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
            request.httpBody = Self.formBody(fields)
        }

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw LeaveAPIError.invalidResponse }
        let headers = http.allHeaderFields.reduce(into: [String: String]())
        { result, field in
            if let name = field.key as? String, let value = field.value as? String { result[name] = value }
        }
        HTTPCookie.cookies(withResponseHeaderFields: headers, for: url).forEach { storage.setCookie($0) }
        if (300 ..< 400).contains(http.statusCode) || http.statusCode == 401
        {
            throw LeaveAPIError.sessionUnavailable
        }
        guard http.statusCode == 200 else { throw LeaveAPIError.httpStatus(http.statusCode) }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else
        {
            let responseText = String(data: data.prefix(4096), encoding: .utf8)?.lowercased() ?? ""
            if responseText.contains("name=\"execution\"") || responseText.contains("name='execution'") ||
                responseText.contains(SchoolDirectAPI.casLoginPath) || responseText.contains("统一身份认证")
            {
                throw LeaveAPIError.sessionUnavailable
            }
            throw LeaveAPIError.invalidResponse
        }
        let code = Self.string(object["code"])
        if code == "-3" { throw LeaveAPIError.sessionUnavailable }
        if code == "0" || (code.isEmpty && Self.string(object["status"]) == "success") { return object }
        let message = Self.string(object["msg"])
        if !message.isEmpty { throw LeaveAPIError.schoolMessage(message) }
        throw LeaveAPIError.invalidResponse
    }

    static func parseForm(_ data: [String: Any]) throws -> LeaveFormSchema
    {
        guard Self.string(data["formCode"]) == "qjsq",
              let groups = data["groupFields"] as? [[String: Any]] else { throw LeaveAPIError.unsupportedForm }
        let saveURL = Self.string(data["saveUrl"])
        if !saveURL.isEmpty && saveURL != SchoolDirectAPI.studentAffairsBasePath + SchoolDirectAPI.leaveSubmitPath
        {
            throw LeaveAPIError.unsupportedForm
        }
        let fields = groups.flatMap { $0["fields"] as? [[String: Any]] ?? [] }
        var defaults: [String: String] = [:]
        var required: Set<String> = []
        var types: [LeaveOption] = []
        var regions: [LeaveRegion] = []
        var minimum: Date?
        var maximum: Date?
        for field in fields
        {
            let code = string(field["fieldCode"])
            guard !code.isEmpty else { continue }
            let value = string(field["defaultValue"])
            if !value.isEmpty { defaults[code] = value }
            let rules = field["rules"] as? [[String: Any]] ?? []
            if rules.contains(where: { string($0["required"]).lowercased() == "true" || string($0["required"]) == "1" })
            {
                required.insert(code)
            }
            if code == "qjlx" { types = parseOptions(field["options"]) }
            if code == "mdd" { regions = parseRegions(field["options"]) }
            if code == "qjkssj|qjjssj"
            {
                for rule in rules
                {
                    let min = string(rule["min"])
                    let max = string(rule["max"])
                    if !min.isEmpty
                    {
                        guard let date = LeaveDateFormat.ruleDate(min, endOfDay: false) else { throw LeaveAPIError.unsupportedForm }
                        minimum = date
                    }
                    if !max.isEmpty
                    {
                        guard let date = LeaveDateFormat.ruleDate(max, endOfDay: true) else { throw LeaveAPIError.unsupportedForm }
                        maximum = date
                    }
                }
            }
        }
        guard !types.isEmpty, !regions.isEmpty else { throw LeaveAPIError.unsupportedForm }
        return LeaveFormSchema(defaults: defaults, requiredFields: required, leaveTypes: types,
                               regions: regions, minimumDate: minimum, maximumDate: maximum)
    }

    static func submissionFields(schema: LeaveFormSchema, draft: LeaveDraft, validDays: String) throws -> [String: String]
    {
        guard schema.leaveTypes.contains(where: { $0.value == draft.type }),
              containsLeaf(schema.regions, value: draft.destination),
              draft.end > draft.start,
              !draft.address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !draft.reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let days = Double(LeaveDateFormat.days(from: draft.start, to: draft.end)), days > 0,
              let valid = Double(validDays), valid.isFinite, valid >= 0 else { throw LeaveAPIError.invalidDraft }
        if let minimum = schema.minimumDate, draft.start < minimum { throw LeaveAPIError.outsideDateRange }
        if let maximum = schema.maximumDate, draft.end > maximum { throw LeaveAPIError.outsideDateRange }

        var fields = schema.defaults
        fields.removeValue(forKey: "qjkssj|qjjssj")
        fields["qjlx"] = draft.type
        fields["qjkssj"] = LeaveDateFormat.string(from: draft.start)
        fields["qjjssj"] = LeaveDateFormat.string(from: draft.end)
        fields["qjts"] = LeaveDateFormat.days(from: draft.start, to: draft.end)
        fields["ylzd1"] = validDays
        fields["mdd"] = draft.destination
        fields["wcmdd"] = draft.address.trimmingCharacters(in: .whitespacesAndNewlines)
        fields["qjsy"] = draft.reason.trimmingCharacters(in: .whitespacesAndNewlines)
        fields["zt"] = "0"

        for code in schema.requiredFields where code != "qjkssj|qjjssj"
        {
            if fields[code]?.isEmpty != false { throw LeaveAPIError.unsupportedForm }
        }
        return fields
    }

    private static func containsLeaf(_ regions: [LeaveRegion], value: String) -> Bool
    {
        for region in regions
        {
            if region.value == value && region.children.isEmpty { return true }
            if containsLeaf(region.children, value: value) { return true }
        }
        return false
    }

    private static func parseDetail(_ data: [String: Any]) -> LeaveDetail?
    {
        guard let groups = data["groupFields"] as? [[String: Any]] else { return nil }
        let fields = groups.flatMap { $0["fields"] as? [[String: Any]] ?? [] }
        var values: [String: String] = [:]
        var types: [LeaveOption] = []
        var regions: [LeaveRegion] = []
        for field in fields
        {
            let code = string(field["fieldCode"])
            guard !code.isEmpty else { continue }
            values[code] = string(field["defaultValue"])
            if code == "qjlx" { types = parseOptions(field["options"]) }
            if code == "mdd" { regions = parseRegions(field["options"]) }
        }
        guard !string(values["qjlx"]).isEmpty || !string(values["qjsy"]).isEmpty ||
                !string(values["qjkssj|qjjssj"]).isEmpty else { return nil }
        let typeCode = values["qjlx"] ?? ""
        let destinationCode = values["mdd"] ?? ""
        let regionPath = regions.lazy.compactMap { $0.path(to: destinationCode) }.first
        return LeaveDetail(
            type: types.first(where: { $0.value == typeCode })?.label ?? typeCode,
            time: (values["qjkssj|qjjssj"] ?? "").replacingOccurrences(of: "~", with: " 至 "),
            days: values["qjts"] ?? "",
            validDays: values["ylzd1"] ?? "",
            destination: regionPath?.joined(separator: " ") ?? destinationCode,
            address: values["wcmdd"] ?? "",
            reason: values["qjsy"] ?? ""
        )
    }

    private static func parseOptions(_ value: Any?) -> [LeaveOption]
    {
        (value as? [[String: Any]] ?? []).compactMap
        { option in
            let label = string(option["label"])
            let value = string(option["value"])
            return label.isEmpty || value.isEmpty ? nil : LeaveOption(label: label, value: value)
        }
    }

    private static func parseRegions(_ value: Any?) -> [LeaveRegion]
    {
        (value as? [[String: Any]] ?? []).compactMap
        { item in
            let label = string(item["label"])
            let value = string(item["value"])
            guard !label.isEmpty, !value.isEmpty else { return nil }
            return LeaveRegion(label: label, value: value, children: parseRegions(item["children"]))
        }
    }

    private static func string(_ value: Any?) -> String
    {
        if let text = value as? String { return text.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let number = value as? NSNumber { return number.stringValue }
        return ""
    }

    private static func formBody(_ fields: [String: String]) -> Data
    {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        func encode(_ value: String) -> String { value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value }
        return Data(fields.keys.sorted().map { "\(encode($0))=\(encode(fields[$0] ?? ""))" }.joined(separator: "&").utf8)
    }
}

private final class LeaveRedirectDelegate: NSObject, URLSessionTaskDelegate
{
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void)
    {
        completionHandler(nil)
    }
}

enum LeaveAPIError: LocalizedError
{
    case sessionUnavailable, accountMismatch, invalidResponse, unsupportedForm, invalidDraft
    case outsideDateRange, invalidValidDays, incompleteRecords, detailUnavailable
    case httpStatus(Int), schoolMessage(String)

    var errorDescription: String?
    {
        switch self
        {
        case .sessionUnavailable: return "学工系统登录已失效，请重新加载。"
        case .accountMismatch: return "学工系统返回的账号与当前登录账号不一致。"
        case .invalidResponse: return "学工系统返回了无法识别的数据。"
        case .unsupportedForm: return "学校表单包含暂不支持的字段，请使用学工系统网页版。"
        case .invalidDraft: return "请核对请假类型、时间、前往地址和事由。"
        case .outsideDateRange: return "请假时间超出学校允许的范围。"
        case .invalidValidDays: return "未能获取学校计算的请假有效天数，请稍后重试。"
        case .incompleteRecords: return "请假记录未能完整加载，请稍后重试。"
        case .detailUnavailable: return "未获取到请假详情，请稍后重试。"
        case let .httpStatus(code): return "学工系统请求失败（状态码 \(code)）。"
        case let .schoolMessage(message): return message
        }
    }
}
