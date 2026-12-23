import Foundation

/// 学校 CAS 页面统一使用的 User-Agent。
enum CASUserAgent
{
    static let chrome = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
    static let compact = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36"
    static let safari = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15"
}

/// 学校 CAS 登录的共享实现：登录页 execution 解析、登录表单、短信 MFA 与 Cookie 存取。
/// 各业务 API 只保留 service URL、登录后的票据兑换与 Cookie 策略差异。
final class CASLoginClient: NSObject, URLSessionTaskDelegate
{
    enum CookiePolicy
    {
        /// 按 Cookie 名称保存（身份校验 / 体测 / 电费沿用的旧策略）。
        case byName
        /// 按 domain + path + name 保存，并按请求 URL 过滤（教务原有策略）。
        case domainAndPath
    }

    struct Configuration
    {
        var loginURL: String
        var logTag: String
        var cookiePolicy: CookiePolicy = .byName
        var followServiceRedirects: Bool = false
        var sessionConfiguration: URLSessionConfiguration = .ephemeral
        var loginPageUserAgent: String = CASUserAgent.chrome
        var loginFormUserAgent: String = CASUserAgent.compact
        /// 电费登录表单历史上还带 Accept / Accept-Language，作为附加头保留。
        var loginFormExtraHeaders: [String: String] = [:]
    }

    enum LoginPage
    {
        case loginForm(execution: String)
        case alreadyAuthenticated(location: String)
    }

    enum LoginSubmission
    {
        case redirect(statusCode: Int, location: String?)
        case rejected(data: Data)
        case unexpectedStatus(Int)
    }

    let configuration: Configuration

    private var namedCookies: [String: String] = [:]
    private var domainCookies: [String: HTTPCookie] = [:]

    lazy var session: URLSession = {
        let config = configuration.sessionConfiguration
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        // CQ-3 Follow-up A：登录链路的直连请求也应有请求级超时（URLSession 默认 60s）。
        config.timeoutIntervalForRequest = 30
        return URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }()

    init(configuration: Configuration)
    {
        self.configuration = configuration
        super.init()
    }

    // MARK: - 禁用自动重定向

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    )
    {
        completionHandler(nil)
    }

    // MARK: - Cookie 管理

    func clearCookies()
    {
        namedCookies.removeAll()
        domainCookies.removeAll()
    }

    func extractCookies(from response: HTTPURLResponse)
    {
        let headerFields = response.allHeaderFields.reduce(into: [String: String]())
        {
            partialResult, item in
            if let key = item.key as? String, let value = item.value as? String
            {
                partialResult[key] = value
            }
        }
        let fallbackURL = URL(string: configuration.loginURL)!
        let cookies = HTTPCookie.cookies(
            withResponseHeaderFields: headerFields,
            for: response.url ?? fallbackURL
        )
        switch configuration.cookiePolicy
        {
        case .byName:
            for cookie in cookies
            {
                namedCookies[cookie.name] = cookie.value
            }
        case .domainAndPath:
            for cookie in cookies
            {
                domainCookies["\(cookie.domain)|\(cookie.path)|\(cookie.name)"] = cookie
            }
        }
    }

    /// 当前 Cookie 的 name → value 快照，用于 CASCookieCache 与 Cookie 请求头。
    func cookieSnapshot(for url: URL? = nil, includeAllPaths: Bool = false) -> [String: String]
    {
        switch configuration.cookiePolicy
        {
        case .byName:
            return namedCookies
        case .domainAndPath:
            let cookies = domainCookies.values.filter
            { cookie in
                guard let url else { return true }
                guard let host = url.host?.lowercased() else { return false }
                let domain = cookie.domain
                    .lowercased()
                    .trimmingCharacters(in: CharacterSet(charactersIn: "."))
                let domainMatches = host == domain || host.hasSuffix(".\(domain)")
                // 教务系统的 JSESSIONID 偶尔会被标成 /sso，但后续成绩接口位于 /cjcx。
                // 登录票据请求仍按标准 Path 过滤；返回给教务接口时会显式放宽 Path。
                let pathMatches = includeAllPaths || url.path.isEmpty || url.path.hasPrefix(cookie.path)
                let secureMatches = !cookie.isSecure || url.scheme?.lowercased() == "https"
                let hasNotExpired = cookie.expiresDate.map { $0 > Date() } ?? true
                return domainMatches && pathMatches && secureMatches && hasNotExpired
            }

            // 一个会话有时同时返回 `/` 和 `/sso` 两个同名 JSESSIONID。
            // Cookie 请求头不能重复发送同名值：放宽 Path 时优先根路径，
            // 标准 Path 过滤时优先更具体的路径。
            var uniqueCookies: [String: HTTPCookie] = [:]
            for cookie in cookies
            {
                guard let existing = uniqueCookies[cookie.name] else
                {
                    uniqueCookies[cookie.name] = cookie
                    continue
                }

                let shouldReplace = includeAllPaths
                    ? cookie.path.count < existing.path.count
                    : cookie.path.count > existing.path.count
                if shouldReplace
                {
                    uniqueCookies[cookie.name] = cookie
                }
            }
            return uniqueCookies.mapValues { $0.value }
        }
    }

    func cookieHeader(for url: URL? = nil, includeAllPaths: Bool = false) -> String
    {
        let snapshot = cookieSnapshot(for: url, includeAllPaths: includeAllPaths)
        return snapshot.keys.sorted().map { "\($0)=\(snapshot[$0] ?? "")" }.joined(separator: "; ")
    }

    func cookieValue(named name: String) -> String?
    {
        switch configuration.cookiePolicy
        {
        case .byName:
            return namedCookies[name]
        case .domainAndPath:
            return cookieSnapshot()[name]
        }
    }

    /// 把缓存快照恢复到按名称存储的 Cookie 罐（体测 / 电费使用）。
    func restoreNamedCookies(_ snapshot: [String: String])
    {
        guard configuration.cookiePolicy == .byName else { return }
        namedCookies = snapshot
    }

    /// 把 Cookie 请求头解析回 name → value（用于缓存教务登录返回的会话 Cookie）。
    static func cookieSnapshot(fromHeader header: String) -> [String: String]
    {
        var cookies: [String: String] = [:]
        for pair in header.components(separatedBy: "; ")
        {
            guard let separator = pair.firstIndex(of: "=") else { continue }
            let name = String(pair[..<separator]).trimmingCharacters(in: .whitespaces)
            let value = String(pair[pair.index(after: separator)...]).trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { continue }
            cookies[name] = value
        }
        return cookies
    }

    // MARK: - 登录页与登录表单

    /// 获取 service 登录页：已经存在 CAS 登录态时返回 302 Location，否则解析 execution。
    func fetchLoginPage() async throws -> LoginPage
    {
        var request = URLRequest(url: URL(string: configuration.loginURL)!)
        request.httpMethod = "GET"
        request.setValue(configuration.loginPageUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        request.setValue("zh-CN,zh;q=0.9", forHTTPHeaderField: "Accept-Language")

        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else
        {
            throw NSError(domain: "Step1Failed", code: 500)
        }

        extractCookies(from: httpResponse)

        if let location = httpResponse.value(forHTTPHeaderField: "Location"), !location.isEmpty
        {
            return .alreadyAuthenticated(location: location)
        }

        guard let execution = Self.executionValue(from: data) else
        {
            print("❌ CAS 页面未找到 execution，状态码: \(httpResponse.statusCode)")
            throw NSError(domain: "ExecutionNotFound", code: 404)
        }
        return .loginForm(execution: execution)
    }

    /// 从 CAS 登录页 HTML 中解析 execution 字段。
    static func executionValue(from data: Data) -> String?
    {
        let html = String(data: data, encoding: .utf8) ?? ""
        guard let range = html.range(of: #"name="execution"\s+value="([^"]+)""#, options: .regularExpression) else
        {
            return nil
        }

        let matchedText = String(html[range])
        guard let valueStart = matchedText.range(of: "value=\""),
              let valueEnd = matchedText.range(of: "\"", range: valueStart.upperBound ..< matchedText.endIndex)
        else
        {
            return nil
        }
        return String(matchedText[valueStart.upperBound ..< valueEnd.lowerBound])
    }

    /// 提交登录表单；返回服务端 302 Location、HTTP 200 登录页错误或其它状态码。
    func submitLogin(username: String, password: String, execution: String, mfaState: String) async throws -> LoginSubmission
    {
        var request = URLRequest(url: URL(string: configuration.loginURL)!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue(configuration.loginFormUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(configuration.loginURL, forHTTPHeaderField: "Referer")
        request.setValue(SchoolDirectAPI.casOrigin, forHTTPHeaderField: "Origin")
        for (field, value) in configuration.loginFormExtraHeaders
        {
            request.setValue(value, forHTTPHeaderField: field)
        }

        // MFA 检测 / 验证可能更新会话，最终提交使用最新 Cookie。
        let cookieValue = cookieHeader(for: request.url)
        if !cookieValue.isEmpty
        {
            request.setValue(cookieValue, forHTTPHeaderField: "Cookie")
        }

        let bodyString = [
            "username=\(HTTPForm.encode(username))",
            "password=\(HTTPForm.encode(password))",
            "captcha=",
            "currentMenu=1",
            "failN=0",
            "mfaState=\(HTTPForm.encode(mfaState))",
            "execution=\(HTTPForm.encode(execution))",
            "_eventId=submit",
            "geolocation=",
            "submit1=Login1",
            "fpVisitorId=\(HTTPForm.encode(CASClientEnvironment.fpVisitorId))",
        ].joined(separator: "&")
        request.httpBody = bodyString.data(using: .utf8)

        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else
        {
            throw NSError(domain: "Step2Failed", code: 500)
        }

        extractCookies(from: httpResponse)

        if httpResponse.statusCode == 200
        {
            return .rejected(data: data)
        }
        if let location = httpResponse.value(forHTTPHeaderField: "Location"), !location.isEmpty
        {
            return .redirect(statusCode: httpResponse.statusCode, location: location)
        }
        if (300 ..< 400).contains(httpResponse.statusCode)
        {
            return .redirect(statusCode: httpResponse.statusCode, location: nil)
        }
        return .unexpectedStatus(httpResponse.statusCode)
    }

    // MARK: - 短信 MFA

    /// 检测是否需要短信验证，并在需要时通过 `mfaCodeProvider` 完成验证码发送与校验。
    /// 返回随登录表单提交的 mfaState（免短信时也必须提交）。
    func performMFAIfNeeded(username: String, password: String, mfaCodeProvider: MFACodeProvider?) async throws -> String
    {
        // Debug 模式可强制触发验证码输入弹窗，便于本地联调 UI 流程
        if CASClientEnvironment.forcePromptEnabled
        {
            guard let provider = mfaCodeProvider else
            {
                throw CASMFAError.needCodeInput
            }
            let code = await MFACodeContext.requestCode(
                using: provider,
                maskedPhone: CASClientEnvironment.maskedPhone,
                sendCodeAction: { nil }
            )
            guard let code, !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else
            {
                throw CASMFAError.cancelled
            }
            return ""
        }

        var detectRequest = URLRequest(url: URL(string: SchoolDirectAPI.mfaDetectURL)!)
        detectRequest.httpMethod = "POST"
        detectRequest.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        detectRequest.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        detectRequest.setValue(cookieHeader(), forHTTPHeaderField: "Cookie")
        detectRequest.setValue(configuration.loginURL, forHTTPHeaderField: "Referer")
        detectRequest.setValue(SchoolDirectAPI.casOrigin, forHTTPHeaderField: "Origin")
        detectRequest.httpBody = [
            "username=\(HTTPForm.encode(username))",
            "password=\(HTTPForm.encode(password))",
            "fpVisitorId=\(HTTPForm.encode(CASClientEnvironment.fpVisitorId))",
        ].joined(separator: "&").data(using: .utf8)

        let (detectData, detectResponse) = try await session.data(for: detectRequest)
        guard let detectHTTP = detectResponse as? HTTPURLResponse else
        {
            throw NSError(domain: "MFADetectFailed", code: 500)
        }
        extractCookies(from: detectHTTP)

        let detect = try JSONDecoder().decode(CASMFADetectResponse.self, from: detectData)
        guard detect.code == 0, let detectInfo = detect.data else
        {
            throw CASMFAError.initFailed
        }
        print("[MFA][\(configuration.logTag)] detect need=\(detectInfo.need), securePhone=\(detectInfo.mfaTypeSecurePhone ?? false)")
        // state 是本次登录检测凭证；免短信验证也必须随表单提交。
        guard let state = detectInfo.state, !state.isEmpty else
        {
            throw CASMFAError.initFailed
        }
        guard detectInfo.need else
        {
            print("[MFA][\(configuration.logTag)] 无需短信验证，保留检测凭证继续登录。")
            return state
        }
        guard detectInfo.mfaTypeSecurePhone ?? false else
        {
            throw CASMFAError.unsupportedType
        }
        guard let provider = mfaCodeProvider else
        {
            throw CASMFAError.needCodeInput
        }

        var initComponents = URLComponents(string: SchoolDirectAPI.mfaInitSecurePhoneURL)!
        initComponents.queryItems = [URLQueryItem(name: "state", value: state)]
        var initRequest = URLRequest(url: initComponents.url!)
        initRequest.httpMethod = "GET"
        initRequest.setValue(cookieHeader(), forHTTPHeaderField: "Cookie")
        initRequest.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        let (initData, initResponse) = try await session.data(for: initRequest)
        guard let initHTTP = initResponse as? HTTPURLResponse else
        {
            throw NSError(domain: "MFAInitFailed", code: 500)
        }
        extractCookies(from: initHTTP)

        let initResult = try JSONDecoder().decode(CASMFAInitResponse.self, from: initData)
        guard initResult.code == 0, let initInfo = initResult.data else
        {
            throw CASMFAError.initFailed
        }

        let sendCodeAction: () async -> String? = {
            do
            {
                var sendRequest = URLRequest(url: URL(string: initInfo.attestServerUrl + SchoolDirectAPI.securePhoneSendPath)!)
                sendRequest.httpMethod = "POST"
                sendRequest.setValue("application/json; charset=UTF-8", forHTTPHeaderField: "Content-Type")
                sendRequest.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
                sendRequest.setValue(self.cookieHeader(), forHTTPHeaderField: "Cookie")
                sendRequest.httpBody = try JSONSerialization.data(withJSONObject: ["gid": initInfo.gid], options: [])

                let (sendData, sendResponse) = try await self.session.data(for: sendRequest)
                guard let sendHTTP = sendResponse as? HTTPURLResponse else
                {
                    return CASMFAError.sendFailed.localizedDescription
                }
                self.extractCookies(from: sendHTTP)
                let sendResult = try JSONDecoder().decode(CASMFACommonResponse.self, from: sendData)
                return sendResult.code == 0 ? nil : CASMFAError.sendFailed.localizedDescription
            }
            catch
            {
                return error.localizedDescription
            }
        }

        let code = await MFACodeContext.requestCode(
            using: provider,
            maskedPhone: initInfo.securePhone,
            sendCodeAction: sendCodeAction
        )
        guard let code, !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else
        {
            throw CASMFAError.cancelled
        }

        var validRequest = URLRequest(url: URL(string: initInfo.attestServerUrl + SchoolDirectAPI.securePhoneVerifyPath)!)
        validRequest.httpMethod = "POST"
        validRequest.setValue("application/json; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        validRequest.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        validRequest.setValue(cookieHeader(), forHTTPHeaderField: "Cookie")
        validRequest.httpBody = try JSONSerialization.data(withJSONObject: ["gid": initInfo.gid, "code": code], options: [])

        let (validData, validResponse) = try await session.data(for: validRequest)
        guard let validHTTP = validResponse as? HTTPURLResponse else
        {
            throw NSError(domain: "MFAValidFailed", code: 500)
        }
        extractCookies(from: validHTTP)
        let validResult = try JSONDecoder().decode(CASMFACommonResponse.self, from: validData)
        guard validResult.code == 0, validResult.data?.status == 2 else
        {
            throw CASMFAError.verifyFailed
        }

        return state
    }

    // MARK: - 票据兑换（教务 / ITC）

    /// 用 CAS 票据 GET 业务系统入口，收集业务 Cookie 并返回 Cookie 请求头。
    /// `followServiceRedirects` 为 true 时（教务系统 jwgl）会跟随业务系统内跳转。
    func finishLoginWithTicketLocation(_ location: String) async throws -> String
    {
        print("🔐 获取教务 Ticket")
        guard let url = URL(string: location) else { throw NSError(domain: "InvalidURL", code: 400) }
        print("🔐 已取得教务 Ticket 跳转。")

        var currentURL = url
        for redirectCount in 0 ... 10
        {
            var request = URLRequest(url: currentURL)
            request.httpMethod = "GET"
            let cookieValue = cookieHeader(for: currentURL)
            if !cookieValue.isEmpty
            {
                request.setValue(cookieValue, forHTTPHeaderField: "Cookie")
            }
            request.setValue(CASUserAgent.safari, forHTTPHeaderField: "User-Agent")

            let (data, response) = try await session.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else
            {
                throw NSError(domain: "TicketLoginFailed", code: 500)
            }

            extractCookies(from: httpResponse)

            if configuration.followServiceRedirects,
               (300 ..< 400).contains(httpResponse.statusCode),
               let redirectLocation = httpResponse.value(forHTTPHeaderField: "Location"),
               let redirectURL = URL(string: redirectLocation, relativeTo: currentURL)?.absoluteURL
            {
                guard redirectCount < 10 else
                {
                    throw NSError(domain: "TooManyServiceRedirects", code: 310)
                }
                currentURL = redirectURL
                print("🔐 跟随教务系统跳转。")
                continue
            }

            let responseURL = httpResponse.url ?? currentURL
            let serviceCookieHeader = cookieHeader(for: responseURL, includeAllPaths: true)
            let responseText = String(data: data, encoding: .utf8)?.lowercased() ?? ""
            let responsePath = responseURL.path.lowercased()
            let isAcademicLoginPage = responsePath.contains(SchoolDirectAPI.teachingLoginPathPrefix)
                || responseText.contains(SchoolDirectAPI.casLoginResponseMarker)
                || responseText.contains("name=\"execution\"")
                || responseText.contains("统一身份认证")

            if !serviceCookieHeader.isEmpty && !isAcademicLoginPage
            {
                print("✅ 登录成功，获得 \(responseURL.host ?? "教务系统") Cookie")
                return serviceCookieHeader
            }

            if isAcademicLoginPage
            {
                throw NSError(
                    domain: "AcademicLoginFailed",
                    code: 401,
                    userInfo: [NSLocalizedDescriptionKey: "教务系统未接受 CAS 登录票据，请重试查询。"]
                )
            }

            break
        }

        throw NSError(domain: "CookieNotFound", code: 404)
    }
}
