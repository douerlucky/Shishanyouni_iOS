import Foundation

// 电费接口模型位于 Electricity/Models/ElectricityAPIModels.swift。

// MARK: - 电费系统登录查询类

class ElectricityAPI
{
    private let loginClient: CASLoginClient
    private let cacheNamespace = "electricity"

    init(sessionConfiguration: URLSessionConfiguration = .default)
    {
        loginClient = CASLoginClient(configuration: .init(
            loginURL: SchoolDirectAPI.casElectricityLoginURL,
            logTag: "Electricity",
            cookiePolicy: .byName,
            sessionConfiguration: sessionConfiguration,
            loginPageUserAgent: CASUserAgent.compact,
            loginFormUserAgent: CASUserAgent.chrome,
            loginFormExtraHeaders: [
                "Accept": "*/*",
                "Accept-Language": "zh-CN,zh;q=0.9,en;q=0.8",
            ]
        ))
    }

    /// 业务请求与登录共用同一个手动管理 Cookie 的 URLSession。
    private var session: URLSession { loginClient.session }

    // MARK: - Cookie 兼容入口

    private func extractCookies(from response: HTTPURLResponse)
    {
        loginClient.extractCookies(from: response)
    }

    private func getCookieHeader() -> String
    {
        loginClient.cookieHeader()
    }

    // MARK: - 会话缓存

    /// 业务接口返回 token 失效 / 401 / 403 后清掉该账号的会话缓存，再重新调用登录。
    static func clearCachedToken(username: String)
    {
        CASCookieCache.clear(namespace: "electricity", username: username)
    }

    func invalidateCachedToken(username: String)
    {
        CASCookieCache.clear(namespace: cacheNamespace, username: username)
    }

    private func cachedToken(username: String) -> String?
    {
        guard let entry = CASCookieCache.loadEntry(namespace: cacheNamespace, username: username) else
        {
            return nil
        }
        return entry.token ?? ""
    }

    private func extractToken(from urlString: String?) -> String?
    {
        guard let urlString,
              let components = URLComponents(string: urlString)
        else
        {
            return nil
        }
        return components.queryItems?.first(where: { $0.name == "token" })?.value
    }

    private func extractJWT(from text: String?) -> String?
    {
        guard let text, !text.isEmpty else
        {
            return nil
        }

        let pattern = #"eyJ[a-zA-Z0-9_-]+\.[a-zA-Z0-9._-]+\.[a-zA-Z0-9._-]+"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else
        {
            return nil
        }

        let range = NSRange(text.startIndex ..< text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range),
              let matchRange = Range(match.range, in: text)
        else
        {
            return nil
        }

        return String(text[matchRange])
    }

    private func extractToken(from response: HTTPURLResponse) -> String?
    {
        let candidateHeaderKeys = [
            "Authorization",
            "authorization",
            "X-Access-Token",
            "x-access-token",
            "token",
            "Token",
            "Admin-Token",
        ]

        for key in candidateHeaderKeys
        {
            if let value = response.value(forHTTPHeaderField: key), !value.isEmpty
            {
                if key.lowercased() == "authorization"
                {
                    return value.replacingOccurrences(of: "Bearer ", with: "")
                }
                return value
            }
        }

        return extractJWT(from: response.value(forHTTPHeaderField: "Set-Cookie"))
    }

    private func findSessionTokenInCookies() -> String?
    {
        let cookies = loginClient.cookieSnapshot()
        let tokenCookieNames = [
            "token",
            "Token",
            "TOKEN",
            "authorization",
            "Authorization",
            "x-access-token",
            "X-Access-Token",
            "satoken",
            "sa-token",
            "Admin-Token",
        ]

        for name in tokenCookieNames
        {
            if let value = cookies[name], !value.isEmpty
            {
                return value
            }
        }

        for value in cookies.values
        {
            if let token = extractJWT(from: value)
            {
                return token
            }
        }
        return nil
    }

    private func finalizePrepositionIfNeeded(prepositionURL: String, token: String) async throws -> String
    {
        guard let url = URL(string: prepositionURL) else
        {
            return token
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(getCookieHeader(), forHTTPHeaderField: "Cookie")
        request.setValue(SchoolDirectAPI.electricityOrigin, forHTTPHeaderField: "Referer")
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/147.0.0.0 Safari/537.36 Edg/147.0.0.0", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        if let httpResponse = response as? HTTPURLResponse
        {
            extractCookies(from: httpResponse)
            print("[Electricity][CAS] GET preposition -> \(httpResponse.statusCode)，已收到跳转响应。")

            if let redirectedLocation = httpResponse.allHeaderFields["Location"] as? String,
               let redirectedToken = extractToken(from: redirectedLocation),
               !redirectedToken.isEmpty
            {
                print("[Electricity][CAS] preposition 二次跳转后更新会话凭据。")
                return redirectedToken
            }
        }

        if let bodyToken = extractJWT(from: String(data: data, encoding: .utf8)), !bodyToken.isEmpty
        {
            print("[Electricity][CAS] preposition 页面响应体中发现会话凭据。")
            return bodyToken
        }

        return token
    }

    private func standardHeaders(
        token: String,
        referer: String = SchoolDirectAPI.electricitySearchMeterReferer,
        includeCookies: Bool = false
    ) -> [String: String]
    {
        var headers: [String: String] = [
            "Accept": "*/*",
            "Accept-Language": "zh-CN,zh;q=0.9,en;q=0.8",
            "Referer": referer,
            "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36",
        ]

        if !token.isEmpty
        {
            headers["Authorization"] = "Bearer \(token)"
        }

        if includeCookies
        {
            let cookieHeader = getCookieHeader()
            if !cookieHeader.isEmpty
            {
                headers["Cookie"] = cookieHeader
            }
        }

        return headers
    }

    // MARK: - 核心登录逻辑：获取Token

    /// 30 分钟 TTL 内复用该账号的电费会话（token + Cookie）；过期或 forceRefresh 时重新 CAS 登录。
    /// 同一账号的并发调用会合并为一次登录。
    func loginAndGetToken(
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
        else if let token = cachedToken(username: username)
        {
            return token
        }

        let flightKey = "\(cacheNamespace)|\(username)"
        return try await CASLoginFlight.shared.value(forKey: flightKey)
        {
            if !forceRefresh, let token = self.cachedToken(username: username)
            {
                return token
            }
            return try await self.performElectricityLogin(
                username: username,
                rsaPassword: rsaPassword,
                mfaCodeProvider: mfaCodeProvider
            )
        }
    }

    private func performElectricityLogin(
        username: String,
        rsaPassword: String,
        mfaCodeProvider: MFACodeProvider?
    ) async throws -> String
    {
        // 每次重新登录前清理旧会话，避免混入过期 Cookie
        CASCookieCache.clear(namespace: cacheNamespace, username: username)
        loginClient.clearCookies()

        // --- Step 1: GET 获取 execution ---
        let execution: String
        switch try await loginClient.fetchLoginPage()
        {
        case .loginForm(let value):
            execution = value
        case .alreadyAuthenticated:
            // 电费旧链路未处理「已登录直接 302」的情况，保持按找不到 execution 处理。
            throw NSError(domain: "ExecutionNotFound", code: 404)
        }

        let mfaState = try await loginClient.performMFAIfNeeded(
            username: username,
            password: rsaPassword,
            mfaCodeProvider: mfaCodeProvider
        )

        // --- Step 2: POST 提交登录表单 ---
        let location3: String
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
                throw NSError(domain: "LoginFailed_NoTicketLocation", code: 401)
            }
            print("[Electricity][CAS] POST /cas/login -> \(statusCode)，已收到服务端跳转。")
            location3 = location
        case .unexpectedStatus:
            throw NSError(domain: "LoginFailed_NoTicketLocation", code: 401)
        }

        let token = try await finishElectricityLogin(location3: location3)
        // 成功后才写缓存：token 是电费 Bearer 凭据，Cookie 供后续链路复用。
        CASCookieCache.save(
            cookies: loginClient.cookieSnapshot(),
            token: token,
            namespace: cacheNamespace,
            username: username
        )
        return token
    }

    /// 用 CAS 票据（location3）继续电费 SSO 跳转并提取 token；沿用原有 token 探测顺序。
    private func finishElectricityLogin(location3: String) async throws -> String
    {
        // --- Step 3: GET Ticket 链接 ---
        var request3 = URLRequest(url: URL(string: location3)!)
        request3.httpMethod = "GET"
        request3.setValue(getCookieHeader(), forHTTPHeaderField: "Cookie")

        let (_, response3) = try await session.data(for: request3)
        guard let httpResponse3 = response3 as? HTTPURLResponse,
              let location4 = httpResponse3.value(forHTTPHeaderField: "Location")
        else
        {
            throw NSError(domain: "Step3Failed_NoFinalLocation", code: 500)
        }
        extractCookies(from: httpResponse3)
        print("[Electricity][CAS] GET callback -> \(httpResponse3.statusCode)，已收到服务端跳转。")

        // 老链路里 token 可能直接出现在这一跳的 Location 上
        if let token = extractToken(from: location4), !token.isEmpty
        {
            print("[Electricity][CAS] 从 callback 跳转中拿到会话凭据。")
            return try await finalizePrepositionIfNeeded(prepositionURL: location4, token: token)
        }

        // --- Step 4: 跟到最终回调，收齐业务侧会话 Cookie ---
        var request4 = URLRequest(url: URL(string: location4)!)
        request4.httpMethod = "GET"
        request4.setValue(getCookieHeader(), forHTTPHeaderField: "Cookie")
        request4.setValue(SchoolDirectAPI.electricityOrigin, forHTTPHeaderField: "Referer")

        var reachedMobilePage = false

        let (data4, response4) = try await session.data(for: request4)
        if let httpResponse4 = response4 as? HTTPURLResponse
        {
            extractCookies(from: httpResponse4)
            print("[Electricity][CAS] GET preposition/mobile -> \(httpResponse4.statusCode)，已收到跳转响应。")

            if let token = extractToken(from: httpResponse4), !token.isEmpty
            {
                print("[Electricity][CAS] 从响应头拿到会话凭据。")
                return token
            }

            if let token = extractJWT(from: String(data: data4, encoding: .utf8)), !token.isEmpty
            {
                print("[Electricity][CAS] 从响应体拿到会话凭据。")
                return token
            }

            if let redirectAfterCallback = httpResponse4.value(forHTTPHeaderField: "Location")
            {
                if let token = extractToken(from: redirectAfterCallback), !token.isEmpty
                {
                    return token
                }

                if redirectAfterCallback.contains("/mobile"),
                   let mobileURL = URL(string: redirectAfterCallback)
                {
                    reachedMobilePage = true
                    var request5 = URLRequest(url: mobileURL)
                    request5.httpMethod = "GET"
                    request5.setValue(getCookieHeader(), forHTTPHeaderField: "Cookie")
                    request5.setValue(SchoolDirectAPI.electricityOrigin, forHTTPHeaderField: "Referer")

                    let (data5, response5) = try await session.data(for: request5)
                    if let httpResponse5 = response5 as? HTTPURLResponse
                    {
                        extractCookies(from: httpResponse5)
                        print("[Electricity][CAS] GET /mobile -> \(httpResponse5.statusCode)，已收到跳转响应。")

                        if let token = extractToken(from: httpResponse5), !token.isEmpty
                        {
                            print("[Electricity][CAS] 从 /mobile 响应头拿到会话凭据。")
                            return token
                        }

                        if let token = extractJWT(from: String(data: data5, encoding: .utf8)), !token.isEmpty
                        {
                            print("[Electricity][CAS] 从 /mobile 响应体拿到会话凭据。")
                            return token
                        }
                    }
                }
            }
        }

        // --- Step 5: 尝试从 Cookie 中恢复 Token；拿不到就退化为纯 Cookie 会话 ---
        if let cookieToken = findSessionTokenInCookies(), !cookieToken.isEmpty
        {
            print("[Electricity][CAS] 从 Cookie 恢复会话凭据。")
            return cookieToken
        }

        if reachedMobilePage || location4.contains("/mobile")
        {
            print("[Electricity] 回调已跳转到 /mobile，但未在 URL 中携带 token，当前改走 Cookie 会话。")
            return ""
        }
        throw NSError(domain: "TokenNotFound", code: 404)
    }

    // MARK: - 第一步：获取楼栋列表 (getBuildList)

    func fetchBuildingList(token: String) async throws -> [PickerItem]
    {
        let url = SchoolDirectAPI.electricityBuildingListURL
        var request = URLRequest(url: URL(string: url)!)
        request.allHTTPHeaderFields = standardHeaders(
            token: token,
            referer: SchoolDirectAPI.electricityBindingSearchReferer
        )
        print("[Electricity][API] getBuildList，Cookie 已附加=\(request.value(forHTTPHeaderField: "Cookie") != nil)")

        let (data, _) = try await NetworkService.perform(with: session, request: request)
        let response = try JSONDecoder().decode(BuildingLevelRoomResponse.self, from: data)

        guard response.code == 200 else
        {
            throw NSError(domain: "QueryFailed", code: response.code, userInfo: ["msg": response.msg])
        }

        if case let .object(page) = response.data
        {
            return page.records
        }
        return []
    }

    // MARK: - 第二步：获取楼层列表 (getAllFoolNumByBuildId)

    func fetchFloorList(token: String, buildingId: String) async throws -> [PickerItem]
    {
        let url = "\(SchoolDirectAPI.electricityFloorListURL)?buildingId=\(buildingId)"
        var request = URLRequest(url: URL(string: url)!)
        request.allHTTPHeaderFields = standardHeaders(
            token: token,
            referer: SchoolDirectAPI.electricityBindingSearchReferer
        )
        print("[Electricity][API] getFloorList，Cookie 已附加=\(request.value(forHTTPHeaderField: "Cookie") != nil)")

        let (data, _) = try await NetworkService.perform(with: session, request: request)
        let response = try JSONDecoder().decode(BuildingLevelRoomResponse.self, from: data)

        guard response.code == 200 else
        {
            throw NSError(domain: "QueryFailed", code: response.code, userInfo: ["msg": response.msg])
        }

        if case let .array(items) = response.data
        {
            return items
        }
        return []
    }

    // MARK: - 第三步：获取房间列表 (getRoomListByBuildIdAndFloor)

    func fetchRoomList(token: String, buildingId: String, floorNum: String) async throws -> [PickerItem]
    {
        let url = "\(SchoolDirectAPI.electricityRoomListURL)?floorNum=\(floorNum)&buildingId=\(buildingId)"
        var request = URLRequest(url: URL(string: url)!)
        request.allHTTPHeaderFields = standardHeaders(
            token: token,
            referer: SchoolDirectAPI.electricityBindingSearchReferer
        )
        print("[Electricity][API] getRoomList，Cookie 已附加=\(request.value(forHTTPHeaderField: "Cookie") != nil)")

        let (data, _) = try await NetworkService.perform(with: session, request: request)
        let response = try JSONDecoder().decode(BuildingLevelRoomResponse.self, from: data)

        guard response.code == 200 else
        {
            throw NSError(domain: "QueryFailed", code: response.code, userInfo: ["msg": response.msg])
        }

        if case let .array(items) = response.data
        {
            return items
        }
        return []
    }

    // MARK: - 最终步：查询房间/电费信息 (queryRoomList)

    func fetchElectricityAccount(token: String, roomId: String) async throws -> [ElectricityRecord]
    {
        let queryURL = SchoolDirectAPI.electricityRoomQueryURL
        var components = URLComponents(string: queryURL)!
        components.queryItems = [
            URLQueryItem(name: "size", value: "10"),
            URLQueryItem(name: "current", value: "1"),
            URLQueryItem(name: "pageTotal", value: "100"),
            URLQueryItem(name: "roomId", value: roomId),
        ]

        var request = URLRequest(url: components.url!)
        request.allHTTPHeaderFields = standardHeaders(
            token: token,
            referer: SchoolDirectAPI.electricityBindingPageURL
        )
        print("[Electricity][API] queryRoomList，Cookie 已附加=\(request.value(forHTTPHeaderField: "Cookie") != nil)")

        let (data, _) = try await NetworkService.perform(with: session, request: request)
        let response = try JSONDecoder().decode(ElectricityResponse.self, from: data)
        print("[Electricity][API] queryRoomList response code: \(response.code), msg: \(response.msg)")

        if response.code == 200, let records = response.data?.records
        {
            return records
        }
        else
        {
            throw NSError(domain: "QueryFailed", code: response.code, userInfo: ["msg": response.msg])
        }
    }
}
