import Foundation

class GymCloudAPI
{
    private let loginClient: CASLoginClient
    private let cacheNamespace = "gym"

    init(sessionConfiguration: URLSessionConfiguration = .default)
    {
        loginClient = CASLoginClient(configuration: .init(
            loginURL: SchoolDirectAPI.casGymLoginURL,
            logTag: "Gym",
            cookiePolicy: .byName,
            sessionConfiguration: sessionConfiguration,
            loginPageUserAgent: CASUserAgent.compact,
            loginFormUserAgent: CASUserAgent.compact
        ))
    }

    /// 业务请求与登录共用同一个手动管理 Cookie 的 URLSession。
    private var session: URLSession { loginClient.session }

    // MARK: - 会话缓存

    /// 业务接口返回未登录 / 401 后清掉该账号的会话缓存，再重新调用登录。
    static func clearCachedRunCookie(username: String)
    {
        CASCookieCache.clear(namespace: "gym", username: username)
    }

    func invalidateCachedRunCookie(username: String)
    {
        CASCookieCache.clear(namespace: cacheNamespace, username: username)
    }

    private func cachedRunCookie(username: String) -> String?
    {
        guard let cookies = CASCookieCache.load(namespace: cacheNamespace, username: username),
              let phpSessId = cookies["PHPSESSID"], !phpSessId.isEmpty,
              let userKey = cookies["userKey"], !userKey.isEmpty
        else
        {
            return nil
        }
        return "PHPSESSID=\(phpSessId); userKey=\(userKey)"
    }

    private func finishGymLoginWithTicketLocation(_ location: String) async throws -> String
    {
        print("Step 3: GET Ticket 链接")
        var request3 = URLRequest(url: URL(string: location)!)
        request3.httpMethod = "GET"
        request3.setValue(loginClient.cookieHeader(), forHTTPHeaderField: "Cookie")

        let (_, response3) = try await session.data(for: request3)
        guard let httpResponse3 = response3 as? HTTPURLResponse,
              let finalLocation = httpResponse3.value(forHTTPHeaderField: "Location")
        else
        {
            throw NSError(domain: "Step3Failed", code: 500)
        }
        loginClient.extractCookies(from: httpResponse3)

        print("Step 4: GET 最终地址获取 PHPSESSID & userKey")
        var request4 = URLRequest(url: URL(string: finalLocation)!)
        request4.httpMethod = "GET"
        request4.setValue(loginClient.cookieHeader(), forHTTPHeaderField: "Cookie")

        let (_, response4) = try await session.data(for: request4)
        guard let httpResponse4 = response4 as? HTTPURLResponse else { throw NSError(domain: "Network", code: 0) }
        loginClient.extractCookies(from: httpResponse4)

        if let phpSessId = loginClient.cookieValue(named: "PHPSESSID"),
           let userKey = loginClient.cookieValue(named: "userKey"),
           !phpSessId.isEmpty, !userKey.isEmpty
        {
            return "PHPSESSID=\(phpSessId); userKey=\(userKey)"
        }

        throw NSError(domain: "CookieNotFound", code: 404)
    }

    /// 核心逻辑：登录并获取南湖跑系统的 PHPSESSID 和 userKey。
    /// 30 分钟 TTL 内复用同一账号的 CAS 会话缓存；并发调用合并为一次登录。
    func loginAndGetRunCookie(
        username: String,
        rsaPassword: String,
        mfaCodeProvider: MFACodeProvider? = nil,
        forceRefresh: Bool = false
    ) async throws -> String
    {
        if forceRefresh
        {
            CASCookieCache.clear(namespace: cacheNamespace, username: username)
        }
        else if let cookie = cachedRunCookie(username: username)
        {
            return cookie
        }

        let flightKey = "\(cacheNamespace)|\(username)"
        return try await CASLoginFlight.shared.value(forKey: flightKey)
        {
            if !forceRefresh, let cookie = self.cachedRunCookie(username: username)
            {
                return cookie
            }
            return try await self.performGymLogin(
                username: username,
                rsaPassword: rsaPassword,
                mfaCodeProvider: mfaCodeProvider
            )
        }
    }

    private func performGymLogin(username: String, rsaPassword: String, mfaCodeProvider: MFACodeProvider?) async throws -> String
    {
        CASCookieCache.clear(namespace: cacheNamespace, username: username)
        loginClient.clearCookies()

        let cookie: String
        switch try await loginClient.fetchLoginPage()
        {
        case .alreadyAuthenticated(let ticketLocation):
            print("✨ 复用 CAS 登录态换取体育系统 Cookie")
            cookie = try await finishGymLoginWithTicketLocation(ticketLocation)
        case .loginForm(let execution):
            let mfaState = try await loginClient.performMFAIfNeeded(
                username: username,
                password: rsaPassword,
                mfaCodeProvider: mfaCodeProvider
            )
            switch try await loginClient.submitLogin(
                username: username,
                password: rsaPassword,
                execution: execution,
                mfaState: mfaState
            )
            {
            case .rejected(let data):
                throw CASLoginFailure.error(from: data)
            case .redirect(let statusCode, let location):
                guard let location else
                {
                    throw NSError(domain: "LoginFailed", code: statusCode)
                }
                cookie = try await finishGymLoginWithTicketLocation(location)
            case .unexpectedStatus(let statusCode):
                throw NSError(domain: "LoginFailed", code: statusCode)
            }
        }

        CASCookieCache.save(loginClient.cookieSnapshot(), namespace: cacheNamespace, username: username)
        return cookie
    }

    /// 获取并解析环湖跑分数
    func fetchRunScores(cookie: String) async throws -> [RunScore]
    {
        print("\n[Fetch] 正在获取环湖跑成绩列表...")
        var request = URLRequest(url: URL(string: SchoolDirectAPI.gymRunScoreURL)!)
        request.httpMethod = "GET"
        request.setValue(cookie, forHTTPHeaderField: "Cookie")
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36", forHTTPHeaderField: "User-Agent")
        request.setValue(SchoolDirectAPI.gymReferer, forHTTPHeaderField: "Referer")

        let (data, _) = try await NetworkService.perform(with: session, request: request)
        guard let html = String(data: data, encoding: .utf8)
        else
        {
            throw NSError(domain: "EncodingError", code: 0)
        }

        return parseScoresFrom(html: html)
    }

    func fetchRunScoresFromShishanyouni(
        username: String, encryptedPassword: String, mfa: ShishanyouniV3MFAProvider? = nil
    ) async throws -> [RunScore]
    {
        let data = try await ShishanyouniV3Session.shared.request(
            .southlake, username: username, encryptedPassword: encryptedPassword, parameters: [:], mfa: mfa
        )
        let decoded = try JSONDecoder().decode(ShishanyouniSouthlakeResponse.self, from: data)
        return (decoded.data?.items ?? []).compactMap
        { item in
            let parts = item.term.split(separator: "-", maxSplits: 2).map(String.init)
            guard parts.count == 3 else { return nil }
            return RunScore(
                schoolYear: "\(parts[0])-\(parts[1])",
                semester: parts[2],
                count: item.num
            )
        }
    }

    private func parseScoresFrom(html: String) -> [RunScore]
    {
        var scores: [RunScore] = []
        let pattern = #"<tr bgcolor='#[A-F0-9]+'>\s*<td>([\d-]+)</td>\s*<td>(\d+)</td>\s*<td><span[^>]*>([\d.]+)"#

        do
        {
            let regex = try NSRegularExpression(pattern: pattern, options: [])
            let range = NSRange(html.startIndex ..< html.endIndex, in: html)
            let matches = regex.matches(in: html, options: [], range: range)

            for match in matches
            {
                if match.numberOfRanges >= 4
                {
                    let yearRange = Range(match.range(at: 1), in: html)!
                    let termRange = Range(match.range(at: 2), in: html)!
                    let countRange = Range(match.range(at: 3), in: html)!

                    let score = RunScore(
                        schoolYear: String(html[yearRange]),
                        semester: String(html[termRange]),
                        count: String(html[countRange])
                    )
                    scores.append(score)
                }
            }
        }
        catch
        {
            print("Regex Error: \(error)")
        }
        return scores
    }

    // 获取体测成绩
    // - Parameter semesterKey: 格式如 "2024-2025_1"
    func fetchPhysicalScores(cookie: String, semesterKey: String) async throws -> PhysicalScore?
    {
        let url = "\(SchoolDirectAPI.gymPhysicalScoreURL)&year=\(semesterKey)"
        var request = URLRequest(url: URL(string: url)!)
        request.setValue(cookie, forHTTPHeaderField: "Cookie")

        let (data, _) = try await NetworkService.perform(with: session, request: request)
        guard let html = String(data: data, encoding: .utf8) else { return nil }

        return parsePhysicalScores(html: html)
    }

    private func parsePhysicalScores(html: String) -> PhysicalScore?
    {
        let year = extractValue(from: html, pattern: #"测试年度</td>\s*<td[^>]*>([^<]+)</td>"#)
        let update = extractValue(from: html, pattern: #"最后更新</td>\s*<td[^>]*>([^<]+)</td>"#)
        let score = extractValue(from: html, pattern: #"成绩</td>\s*<td[^>]*><b[^>]*>([^<]+)</b>"#)
        let grade = extractValue(from: html, pattern: #"等级</td>\s*<td[^>]*><b[^>]*>([^<]+)</b>"#)
        let gradeLevel = extractValue(from: html, pattern: #"年级</td>\s*<td>([^<]+)</td>"#)
        let className = extractValue(from: html, pattern: #"班级</td>\s*<td>([^<]+)</td>"#)
        let h = extractValue(from: html, pattern: #"身高</td>\s*<td>([^<]+)</td>"#)
        let w = extractValue(from: html, pattern: #"体重</td>\s*<td>([^<]+)</td>"#)

        if year.isEmpty { return nil }

        var physical = PhysicalScore(testYear: year, updateTime: update, totalScore: score, totalGrade: grade, gradeLevel: gradeLevel, className: className, height: h, weight: w)

        // 关键更新：支持解析 HTML 中一行两列的项目
        // 逻辑：匹配 <td style='background:#bbb;'>项目名</td> <td>成绩</td> <td>得分</td> <td>等级</td>
        let detailPattern = #"<td[^>]*style='background:#bbb;'>\s*([^<]+)\s*</td>\s*<td>\s*([^<]*)\s*</td>\s*<td>\s*([^<]*)\s*</td>\s*<td>\s*([^<]*)\s*</td>"#

        let regex = try? NSRegularExpression(pattern: detailPattern)
        let matches = regex?.matches(in: html, range: NSRange(html.startIndex..., in: html)) ?? []

        for m in matches
        {
            if m.numberOfRanges >= 5
            {
                let projectName = String(html[Range(m.range(at: 1), in: html)!]).trimmingCharacters(in: .whitespacesAndNewlines)
                // 排除一些非成绩项的干扰
                if ["项目", "测试年度", "最后更新", "成绩", "等级", "年级", "班级", "身高", "体重", "加分原因"].contains(projectName)
                {
                    continue
                }

                let d = PhysicalDetail(
                    project: projectName,
                    result: String(html[Range(m.range(at: 2), in: html)!]).trimmingCharacters(in: .whitespacesAndNewlines),
                    score: String(html[Range(m.range(at: 3), in: html)!]).trimmingCharacters(in: .whitespacesAndNewlines),
                    grade: String(html[Range(m.range(at: 4), in: html)!]).trimmingCharacters(in: .whitespacesAndNewlines)
                )

                // 如果是“加分”项目且成绩得分都为空，可以跳过，除非有具体内容
                if d.project == "加分" && d.result.isEmpty && d.score.isEmpty { continue }

                physical.details.append(d)
            }
        }

        return physical
    }

    private func extractValue(from html: String, pattern: String) -> String
    {
        let regex = try? NSRegularExpression(pattern: pattern, options: [])
        if let match = regex?.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)), match.numberOfRanges >= 2
        {
            return String(html[Range(match.range(at: 1), in: html)!]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return ""
    }
}
