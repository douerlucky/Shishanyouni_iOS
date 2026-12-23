// 学校教学平台登录与课表请求；从旧 Backup 文件迁出的正式实现。

import Foundation

class SchoolAcademicAPI
{
    private let cookieCacheNamespace: String
    private let loginClient: CASLoginClient

    init(
        serviceURL: String = SchoolDirectAPI.byjxytLoginServiceURL,
        followServiceRedirects: Bool = false,
        sessionConfiguration: URLSessionConfiguration = .ephemeral
    )
    {
        cookieCacheNamespace = Self.cacheNamespace(forServiceURL: serviceURL)
        loginClient = CASLoginClient(configuration: .init(
            loginURL: serviceURL,
            logTag: "Schedule",
            cookiePolicy: .domainAndPath,
            followServiceRedirects: followServiceRedirects,
            sessionConfiguration: sessionConfiguration,
            loginPageUserAgent: CASUserAgent.chrome,
            loginFormUserAgent: CASUserAgent.compact
        ))
    }

    // MARK: - 会话缓存

    /// 按 service URL 区分教务（byjxyt）、教务系统（jwgl）、学工与 ITC 的会话，避免 Cookie 混用。
    static func cacheNamespace(forServiceURL serviceURL: String) -> String
    {
        switch serviceURL
        {
        case SchoolDirectAPI.byjxytLoginServiceURL: return "academic.byjxyt"
        case SchoolDirectAPI.jwglLoginServiceURL: return "academic.jwgl"
        case SchoolDirectAPI.studentAffairsCASLoginURL: return "academic.studentAffairs"
        case SchoolDirectAPI.casITCLoginURL: return "academic.itc"
        default: return "academic.\(serviceURL)"
        }
    }

    /// 业务接口返回 401 / 登录页后清掉该账号在该服务下的缓存，再重新调用登录。
    static func clearCachedCookie(username: String, serviceURL: String = SchoolDirectAPI.byjxytLoginServiceURL)
    {
        CASCookieCache.clear(namespace: cacheNamespace(forServiceURL: serviceURL), username: username)
    }

    func invalidateCachedCookie(username: String)
    {
        CASCookieCache.clear(namespace: cookieCacheNamespace, username: username)
    }

    // MARK: - 登录获取Cookie

    /// 30 分钟 TTL 内复用该账号在该服务下的 Cookie；过期或 `forceRefresh` 时重新走 CAS 登录。
    /// 同一账号同一服务的并发调用会合并为一次登录。
    func loginAndGetCookie(
        username: String,
        rsaPassword: String,
        mfaCodeProvider: MFACodeProvider? = nil,
        forceRefresh: Bool = false
    ) async throws -> String
    {
        if forceRefresh
        {
            CASCookieCache.clear(namespace: cookieCacheNamespace, username: username)
        }
        else if let cached = loadCachedCookie(username: username)
        {
            return cached
        }

        let flightKey = "\(cookieCacheNamespace)|\(username)"
        return try await CASLoginFlight.shared.value(forKey: flightKey)
        {
            // 同一账号的并发调用可能已经完成登录并写入缓存。
            if !forceRefresh, let cached = self.loadCachedCookie(username: username)
            {
                return cached
            }
            return try await self.performLogin(
                username: username,
                rsaPassword: rsaPassword,
                mfaCodeProvider: mfaCodeProvider
            )
        }
    }

    private func loadCachedCookie(username: String) -> String?
    {
        guard let cookies = CASCookieCache.load(namespace: cookieCacheNamespace, username: username),
              !cookies.isEmpty
        else
        {
            return nil
        }
        return cookies.keys.sorted().map { "\($0)=\(cookies[$0] ?? "")" }.joined(separator: "; ")
    }

    private func performLogin(username: String, rsaPassword: String, mfaCodeProvider: MFACodeProvider?) async throws -> String
    {
        // 重新登录前清掉旧会话，避免上一次失效的 Cookie 混入本次请求。
        CASCookieCache.clear(namespace: cookieCacheNamespace, username: username)
        loginClient.clearCookies()

        let cookie: String
        switch try await loginClient.fetchLoginPage()
        {
        case .alreadyAuthenticated(let location):
            print("✨ 复用 CAS 登录态换取教务 Cookie")
            cookie = try await loginClient.finishLoginWithTicketLocation(location)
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
            case .redirect(_, let location):
                guard let location else
                {
                    throw NSError(domain: "NoLocationStep2", code: 401)
                }
                cookie = try await loginClient.finishLoginWithTicketLocation(location)
            case .unexpectedStatus:
                throw NSError(domain: "NoLocationStep2", code: 401)
            }
        }

        // 只缓存实际返回给业务系统的 Cookie（不含 CAS 域 Cookie），命中时按同样顺序拼回请求头。
        CASCookieCache.save(
            CASLoginClient.cookieSnapshot(fromHeader: cookie),
            namespace: cookieCacheNamespace,
            username: username
        )
        return cookie
    }
}
