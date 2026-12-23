import Foundation

struct GradeAPI
{
    private let backendSession: ShishanyouniV3Session

    init(backendSession: ShishanyouniV3Session = .shared)
    {
        self.backendSession = backendSession
    }

    /// 单学期原始响应。来源和本地学期在 Academic.importGrades 中统一写入。
    func fetchSemesterGrades(
        username: String, encryptedPassword: String, xnm: String, xqm: String,
        mfa: ShishanyouniV3MFAProvider? = nil
    ) async throws -> [Grade]
    {
        guard !xnm.isEmpty, ["1", "2"].contains(xqm) else { throw ShishanyouniV3Error.invalidParameters }
        let data = try await backendSession.request(
            .score, username: username, encryptedPassword: encryptedPassword,
            parameters: ["xnm": xnm, "xqm": xqm], mfa: mfa
        )
        let decoded = try JSONDecoder().decode(ShishanyouniGradeResponse.self, from: data)
        guard decoded.success != false, decoded.fail != true, let grades = decoded.data else
        {
            throw GradeQueryError.invalidResponse
        }
        return grades
    }

    /// 从教务系统查询成绩。这个接口保留成绩明细所需的查询上下文。
    func fetchGradesFromTeachingSystem(cookie: String, xnm: String, term: String) async throws -> [Grade]
    {
        guard let url = URL(string: SchoolDirectAPI.gradeListURL) else
        {
            throw GradeQueryError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        applyTeachingSystemHeaders(
            to: &request,
            cookie: cookie,
            accept: "application/json, text/javascript, */*; q=0.01"
        )
        request.httpBody = HTTPForm.data([
            ("xnm", xnm),
            ("xqm", try SchoolDirectAPI.academicTermCode(from: term)),
            ("_kb", String(Int64(Date().timeIntervalSince1970 * 1000))),
            ("queryModel.showCount", "300"),
            ("queryModel.currentPage", "1"),
            ("queryModel.sortName", ""),
            ("queryModel.sortOrder", "asc"),
        ])

        let (data, response) = try await NetworkService.perform(request: request, retryPolicy: .readOnly)
        try validateTeachingSystemResponse(data: data, response: response)

        do
        {
            return try JSONDecoder().decode(DirectGradeResponse.self, from: data).items
        }
        catch
        {
            if let html = String(data: data, encoding: .utf8), responseLooksLikeLoginPage(html)
            {
                throw GradeQueryError.httpStatus(901)
            }
            throw error
        }
    }

    /// 优先使用单条成绩的学期。旧缓存可能带学校码，全年列表的 0 不能当作具体学期。
    static func detailTermCode(recordTerm: String?, fallbackTerm: String = "") throws -> String
    {
        let raw = recordTerm.flatMap { $0.isEmpty ? nil : $0 } ?? fallbackTerm
        guard let term = SchoolDirectAPI.localTerm(from: raw) else { throw GradeQueryError.invalidDetailContext }
        return try SchoolDirectAPI.academicTermCode(from: term)
    }

    /// 按教学班和学期通过学校直连查询单科成绩组成。
    func fetchGradeComponents(for grade: Grade, cookie: String?, account: String) async throws -> [GradeComponent]
    {
        guard let cookie, !cookie.isEmpty else { throw GradeQueryError.sessionUnavailable }
        let studentID = grade.xh_id.flatMap { $0.isEmpty ? nil : $0 } ?? account
        guard grade.canQueryComponents, !studentID.isEmpty, let year = grade.xnm
        else { throw GradeQueryError.invalidDetailContext }

        var components = URLComponents(string: SchoolDirectAPI.gradeDetailURL)
        components?.queryItems = [
            URLQueryItem(name: "time", value: String(Int64(Date().timeIntervalSince1970 * 1000))),
            URLQueryItem(name: "gnmkdm", value: "N305005"),
        ]
        guard let url = components?.url else
        {
            throw GradeQueryError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        applyTeachingSystemHeaders(to: &request, cookie: cookie, accept: "text/html, */*; q=0.01")
        request.setValue(SchoolDirectAPI.teachingSystemOrigin, forHTTPHeaderField: "Origin")
        request.httpBody = HTTPForm.data([
            ("jxb_id", grade.jxb_id),
            ("xnm", year),
            ("xqm", try Self.detailTermCode(recordTerm: grade.xqm)),
            ("xh_id", studentID),
            ("kcmc", grade.kcmc),
        ])

        let (data, response) = try await NetworkService.perform(request: request, retryPolicy: .readOnly)
        try validateTeachingSystemResponse(data: data, response: response)
        guard let html = String(data: data, encoding: .utf8) else
        {
            throw GradeQueryError.invalidDetailHTML
        }
        if responseLooksLikeLoginPage(html)
        {
            throw GradeQueryError.httpStatus(901)
        }

        let result = parseGradeComponents(from: html)
        if result.isEmpty, html.contains("过于频繁") || html.localizedCaseInsensitiveContains("Too Many Requests") {
            throw GradeQueryError.httpStatus(429)
        }
        guard result.contains(where: { !$0.isOverallScore }) else
        {
            throw GradeQueryError.invalidDetailHTML
        }
        return result
    }

    private func applyTeachingSystemHeaders(to request: inout URLRequest, cookie: String, accept: String)
    {
        request.setValue("application/x-www-form-urlencoded;charset=UTF-8", forHTTPHeaderField: "Content-Type")
        request.setValue(accept, forHTTPHeaderField: "Accept")
        request.setValue("zh-CN,zh;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")
        request.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        request.setValue(SchoolDirectAPI.gradeReferer, forHTTPHeaderField: "Referer")
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148", forHTTPHeaderField: "User-Agent")
        request.setValue(cookie, forHTTPHeaderField: "Cookie")
    }

    private func validateTeachingSystemResponse(data: Data, response: URLResponse) throws
    {
        guard let http = response as? HTTPURLResponse else
        {
            throw GradeQueryError.invalidResponse
        }
        guard http.statusCode == 200 else
        {
            throw GradeQueryError.httpStatus(http.statusCode)
        }
        guard !data.isEmpty else
        {
            throw GradeQueryError.emptyResponse
        }
    }

    private func responseLooksLikeLoginPage(_ html: String) -> Bool
    {
        let text = html.lowercased()
        return text.contains(SchoolDirectAPI.casLoginResponseMarker)
            || text.contains("name=\"execution\"")
            || text.contains("统一身份认证")
    }

    /// 解析教务系统返回的表格行，兼容平时、期中、实验、期末等任意分项。
    private func parseGradeComponents(from html: String) -> [GradeComponent]
    {
        guard let rowRegex = try? NSRegularExpression(
            pattern: #"<tr\b[^>]*>(.*?)</tr>"#,
            options: [.caseInsensitive, .dotMatchesLineSeparators]
        ), let cellRegex = try? NSRegularExpression(
            pattern: #"<td\b[^>]*>(.*?)</td>"#,
            options: [.caseInsensitive, .dotMatchesLineSeparators]
        ) else { return [] }

        let fullRange = NSRange(html.startIndex..., in: html)
        return rowRegex.matches(in: html, range: fullRange).compactMap
        { rowMatch in
            guard let rowRange = Range(rowMatch.range(at: 1), in: html) else { return nil }
            let rowHTML = String(html[rowRange])
            let cells = cellRegex.matches(
                in: rowHTML,
                range: NSRange(rowHTML.startIndex..., in: rowHTML)
            ).compactMap
            { cellMatch -> String? in
                guard let range = Range(cellMatch.range(at: 1), in: rowHTML) else { return nil }
                return cleanHTMLText(String(rowHTML[range]))
            }

            guard cells.count >= 3 else { return nil }
            let name = cells[0]
                .replacingOccurrences(of: "【", with: "")
                .replacingOccurrences(of: "】", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, !name.contains("成绩分项") else { return nil }
            let percentage = cells[1].isEmpty ? nil : cells[1]
            guard !cells[2].isEmpty else { return nil }
            return GradeComponent(name: name, percentageText: percentage, scoreText: cells[2])
        }
    }

    private func cleanHTMLText(_ html: String) -> String
    {
        let withoutTags = html.replacingOccurrences(
            of: #"<[^>]+>"#,
            with: "",
            options: .regularExpression
        )
        return withoutTags
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&#160;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}