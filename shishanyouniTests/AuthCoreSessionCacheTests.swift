import Foundation
import Testing
@testable import shishanyouni

/// 认证共享层（CQ-5 / CQ-6 / AC-14）：CASCookieCache TTL 复用、失效清除、单飞与三类服务的缓存。
/// 全部请求由 URLProtocol 接管，不使用真实账号，也不访问学校服务器。
@Suite(.serialized)
struct AuthCoreSessionCacheTests
{
    private static let academicUser = "auth-core-academic-user"
    private static let gymUser = "auth-core-gym-user"
    private static let electricityUser = "auth-core-electricity-user"
    private static let singleFlightUser = "auth-core-singleflight-user"

    init()
    {
        let namespaces = ["academic.byjxyt", "academic.jwgl", "academic.studentAffairs", "academic.itc", "gym", "electricity"]
        for username in [Self.academicUser, Self.gymUser, Self.electricityUser, Self.singleFlightUser]
        {
            for namespace in namespaces
            {
                CASCookieCache.clear(namespace: namespace, username: username)
            }
        }
        AuthCoreURLProtocol.reset()
    }

    @Test("教务登录成功写入 30 分钟缓存，TTL 内再次登录零请求复用")
    func academicLoginReusesCachedCookie() async throws
    {
        let configuration = installAcademicMock()
        let api = SchoolAcademicAPI(sessionConfiguration: configuration)
        let first = try await api.loginAndGetCookie(username: Self.academicUser, rsaPassword: "__RSA__fixture")
        #expect(first == "JSESSIONID=academic-session")
        #expect(AuthCoreURLProtocol.requests.count == 4)

        let entry = try #require(CASCookieCache.loadEntry(namespace: "academic.byjxyt", username: Self.academicUser))
        #expect(entry.cookies == ["JSESSIONID": "academic-session"])
        #expect(entry.ttl == 30 * 60)

        // 新实例（对应另一个 View 新建 SchoolAcademicAPI）命中同一账号的进程级缓存。
        let second = try await SchoolAcademicAPI(sessionConfiguration: configuration)
            .loginAndGetCookie(username: Self.academicUser, rsaPassword: "__RSA__fixture")
        #expect(second == first)
        #expect(AuthCoreURLProtocol.requests.count == 4)

        // forceRefresh 会清缓存并完整重登。
        let refreshed = try await api.loginAndGetCookie(
            username: Self.academicUser, rsaPassword: "__RSA__fixture", forceRefresh: true
        )
        #expect(refreshed == first)
        #expect(AuthCoreURLProtocol.requests.count == 8)
    }

    @Test("缓存过期后被清除，下一次登录重新走 CAS 并重新写缓存")
    func academicExpiredCacheClearsAndRelogins() async throws
    {
        let configuration = installAcademicMock()
        let api = SchoolAcademicAPI(sessionConfiguration: configuration)
        _ = try await api.loginAndGetCookie(username: Self.academicUser, rsaPassword: "__RSA__fixture")
        #expect(AuthCoreURLProtocol.requests.count == 4)

        let expired = CASCookieCache.Entry(
            cookies: ["JSESSIONID": "stale-session"],
            savedAt: Date(timeIntervalSinceNow: -3600),
            ttl: CASCookieCache.defaultTTL
        )
        CASCookieCache.saveEntry(expired, namespace: "academic.byjxyt", username: Self.academicUser)

        // 读取过期条目会顺带删除，不会返回 stale cookie。
        #expect(CASCookieCache.load(namespace: "academic.byjxyt", username: Self.academicUser) == nil)
        #expect(UserDefaults.standard.data(forKey: "\(PreferenceKey.casCookieCachePrefix).academic.byjxyt.\(Self.academicUser)") == nil)

        let cookie = try await api.loginAndGetCookie(username: Self.academicUser, rsaPassword: "__RSA__fixture")
        #expect(cookie == "JSESSIONID=academic-session")
        #expect(AuthCoreURLProtocol.requests.count == 8)
    }

    @Test("手动失效与登录失败都会清掉旧缓存，不再返回已失效 Cookie")
    func academicInvalidationClearsCache() async throws
    {
        let configuration = installAcademicMock()
        let api = SchoolAcademicAPI(sessionConfiguration: configuration)
        _ = try await api.loginAndGetCookie(username: Self.academicUser, rsaPassword: "__RSA__fixture")
        #expect(CASCookieCache.load(namespace: "academic.byjxyt", username: Self.academicUser) != nil)

        SchoolAcademicAPI.clearCachedCookie(username: Self.academicUser)
        #expect(CASCookieCache.load(namespace: "academic.byjxyt", username: Self.academicUser) == nil)

        // 重新登录后缓存失效（例如学校端会话过期）：登录失败也不能留下旧缓存。
        _ = try await api.loginAndGetCookie(username: Self.academicUser, rsaPassword: "__RSA__fixture")
        #expect(CASCookieCache.load(namespace: "academic.byjxyt", username: Self.academicUser) != nil)

        AuthCoreURLProtocol.install(academicHandler(loginStatus: 200))
        do
        {
            _ = try await api.loginAndGetCookie(
                username: Self.academicUser, rsaPassword: "__RSA__fixture", forceRefresh: true
            )
            Issue.record("HTTP 200 登录页不应视为成功")
        }
        catch
        {
            let error = error as NSError
            #expect(error.domain == "LoginFailed")
            #expect(error.code == 401)
            #expect((error.userInfo[NSLocalizedDescriptionKey] as? String)?.contains("安全验证状态已失效") == true)
        }
        #expect(CASCookieCache.load(namespace: "academic.byjxyt", username: Self.academicUser) == nil)
    }

    @Test("体测 / 环湖跑登录缓存：TTL 内复用 PHPSESSID + userKey，零请求")
    func gymLoginReusesCachedRunCookie() async throws
    {
        let configuration = installGymMock()
        let expected = "PHPSESSID=gym-session; userKey=gym-user-key"
        let api = GymCloudAPI(sessionConfiguration: configuration)
        let first = try await api.loginAndGetRunCookie(username: Self.gymUser, rsaPassword: "__RSA__fixture")
        #expect(first == expected)
        #expect(AuthCoreURLProtocol.requests.count == 5)

        let second = try await GymCloudAPI(sessionConfiguration: configuration)
            .loginAndGetRunCookie(username: Self.gymUser, rsaPassword: "__RSA__fixture")
        #expect(second == expected)
        #expect(AuthCoreURLProtocol.requests.count == 5)

        GymCloudAPI.clearCachedRunCookie(username: Self.gymUser)
        #expect(CASCookieCache.load(namespace: "gym", username: Self.gymUser) == nil)
        let third = try await api.loginAndGetRunCookie(username: Self.gymUser, rsaPassword: "__RSA__fixture")
        #expect(third == expected)
        #expect(AuthCoreURLProtocol.requests.count == 10)
    }

    @Test("电费登录缓存：TTL 内复用 token，过期后重新 CAS 登录")
    func electricityLoginReusesCachedToken() async throws
    {
        let configuration = installElectricityMock()
        let api = ElectricityAPI(sessionConfiguration: configuration)
        let token = try await api.loginAndGetToken(username: Self.electricityUser, rsaPassword: "__RSA__fixture")
        #expect(token == "elec-token")
        #expect(AuthCoreURLProtocol.requests.count == 5)

        let entry = try #require(CASCookieCache.loadEntry(namespace: "electricity", username: Self.electricityUser))
        #expect(entry.token == "elec-token")
        #expect(entry.ttl == 30 * 60)

        let cached = try await ElectricityAPI(sessionConfiguration: configuration)
            .loginAndGetToken(username: Self.electricityUser, rsaPassword: "__RSA__fixture")
        #expect(cached == "elec-token")
        #expect(AuthCoreURLProtocol.requests.count == 5)

        ElectricityAPI.clearCachedToken(username: Self.electricityUser)
        #expect(CASCookieCache.loadEntry(namespace: "electricity", username: Self.electricityUser) == nil)

        let relogin = try await api.loginAndGetToken(
            username: Self.electricityUser, rsaPassword: "__RSA__fixture", forceRefresh: true
        )
        #expect(relogin == "elec-token")
        #expect(AuthCoreURLProtocol.requests.count == 10)
    }

    @Test("同一账号并发登录只发起一次 CAS 登录（single-flight）")
    func concurrentAcademicLoginsShareOneFlight() async throws
    {
        let configuration = installAcademicMock(delay: 0.05)
        let firstAPI = SchoolAcademicAPI(sessionConfiguration: configuration)
        let secondAPI = SchoolAcademicAPI(sessionConfiguration: configuration)

        async let first = firstAPI.loginAndGetCookie(username: Self.singleFlightUser, rsaPassword: "__RSA__fixture")
        async let second = secondAPI.loginAndGetCookie(username: Self.singleFlightUser, rsaPassword: "__RSA__fixture")
        let (cookie1, cookie2) = try await (first, second)

        #expect(cookie1 == "JSESSIONID=academic-session")
        #expect(cookie1 == cookie2)
        #expect(AuthCoreURLProtocol.requests.count == 4)
    }

    @Test("体测登录也走共享 MFA：需要短信时发送并校验验证码后换票")
    @MainActor
    func gymLoginUsesSharedMFAFlow() async throws
    {
        let configuration = installGymMock(needSMS: true)
        let cookie = try await GymCloudAPI(sessionConfiguration: configuration)
            .loginAndGetRunCookie(username: Self.gymUser, rsaPassword: "__RSA__fixture")
        { phone in
            #expect(phone == "133****0000")
            guard let sendCode = MFACodeContext.activeSendCodeAction else
            {
                Issue.record("短信弹窗应提供发送验证码动作")
                return nil
            }
            let sendError = await sendCode()
            #expect(sendError == nil)
            return "123456"
        }

        #expect(cookie == "PHPSESSID=gym-session; userKey=gym-user-key")
        #expect(AuthCoreURLProtocol.requests.map { $0.request.url?.path ?? "" } == [
            "/cas/login", "/cas/mfa/detect", "/cas/mfa/initByType/securephone",
            "/api/guard/securephone/send", "/api/guard/securephone/valid", "/cas/login",
            "/sso", "/main.php",
        ])
    }

    @Test("CASCookieCache 默认 TTL 为 30 分钟，过期读取即删除")
    func cookieCacheTTL()
    {
        let namespace = "auth-core-ttl"
        let username = "auth-core-ttl-user"
        defer { CASCookieCache.clear(namespace: namespace, username: username) }

        #expect(CASCookieCache.defaultTTL == 30 * 60)
        CASCookieCache.save(["A": "1"], namespace: namespace, username: username)
        #expect(CASCookieCache.load(namespace: namespace, username: username) == ["A": "1"])

        CASCookieCache.save(["A": "2"], namespace: namespace, username: username, ttl: -1)
        #expect(CASCookieCache.load(namespace: namespace, username: username) == nil)
        #expect(UserDefaults.standard.data(forKey: "\(PreferenceKey.casCookieCachePrefix).\(namespace).\(username)") == nil)
    }

    @Test("共享登录解析：execution 与 Cookie 快照解析保持既有格式")
    func sharedHelpersParseLegacyFormats()
    {
        let html = Data(#"<form><input name="execution" value="e1s2-exec"></form>"#.utf8)
        #expect(CASLoginClient.executionValue(from: html) == "e1s2-exec")
        #expect(CASLoginClient.executionValue(from: Data("<html></html>".utf8)) == nil)
        #expect(CASLoginClient.cookieSnapshot(fromHeader: "JSESSIONID=academic-session") == ["JSESSIONID": "academic-session"])
        #expect(CASLoginClient.cookieSnapshot(fromHeader: "A=1; B=x=y") == ["A": "1", "B": "x=y"])
    }

    // MARK: - Mocks

    private func installAcademicMock(delay: TimeInterval = 0, loginStatus: Int = 302) -> URLSessionConfiguration
    {
        AuthCoreURLProtocol.install(delay: delay, academicHandler(loginStatus: loginStatus))
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [AuthCoreURLProtocol.self]
        return configuration
    }

    private func academicHandler(loginStatus: Int) -> (URLRequest) throws -> AuthCoreURLProtocol.Reply
    {
        { request in
            let method = request.httpMethod ?? "GET"
            switch (method, request.url?.path ?? "")
            {
            case ("GET", "/cas/login"):
                return .init(body: #"<input name="execution" value="test-execution">"#,
                             headers: ["Set-Cookie": "CASSESSION=before-detect; Path=/; Secure"])
            case ("POST", "/cas/mfa/detect"):
                return .init(body: #"{"code":0,"data":{"need":false,"mfaTypeSecurePhone":true,"state":"state-after-detect"}}"#,
                             headers: ["Set-Cookie": "CASSESSION=after-detect; Path=/; Secure"])
            case ("POST", "/cas/login"):
                return .init(status: loginStatus,
                             body: #"<script>var hasErrors = true; var errors = ["安全验证状态已失效，请重新登录"];</script>"#,
                             headers: loginStatus == 302
                                ? ["Location": "http://byjxyt.hzau.edu.cn/swlogin?ticket=ST-fixture"] : [:])
            case ("GET", "/swlogin"):
                return .init(body: "Academic dashboard",
                             headers: ["Set-Cookie": "JSESSIONID=academic-session; Path=/; HttpOnly"])
            default:
                throw NSError(domain: "UnexpectedMockRequest", code: 404)
            }
        }
    }

    private func installGymMock(needSMS: Bool = false) -> URLSessionConfiguration
    {
        AuthCoreURLProtocol.install
        { request in
            let method = request.httpMethod ?? "GET"
            switch (method, request.url?.host ?? "", request.url?.path ?? "")
            {
            case ("GET", "cas-paas.hzau.edu.cn", "/cas/login"):
                return .init(body: #"<input name="execution" value="test-execution">"#,
                             headers: ["Set-Cookie": "CASSESSION=before-detect; Path=/; Secure"])
            case ("POST", "cas-paas.hzau.edu.cn", "/cas/mfa/detect"):
                return .init(body: "{\"code\":0,\"data\":{\"need\":\(needSMS),\"mfaTypeSecurePhone\":true,\"state\":\"state-after-detect\"}}",
                             headers: ["Set-Cookie": "CASSESSION=after-detect; Path=/; Secure"])
            case ("GET", "cas-paas.hzau.edu.cn", "/cas/mfa/initByType/securephone"):
                return .init(body: #"{"code":0,"data":{"gid":"test-gid","securePhone":"133****0000","attestServerUrl":"https://mfa.example.test"}}"#)
            case ("POST", "mfa.example.test", "/api/guard/securephone/send"):
                return .init(body: #"{"code":0}"#)
            case ("POST", "mfa.example.test", "/api/guard/securephone/valid"):
                return .init(body: #"{"code":0,"data":{"status":2}}"#)
            case ("POST", "cas-paas.hzau.edu.cn", "/cas/login"):
                return .init(status: 302, body: "",
                             headers: ["Location": "https://tygl.hzau.edu.cn/sso?ticket=ST-gym"])
            case ("GET", "tygl.hzau.edu.cn", "/sso"):
                return .init(status: 302, body: "",
                             headers: ["Location": "https://tygl.hzau.edu.cn/main.php",
                                       "Set-Cookie": "userKey=gym-user-key; Path=/"])
            case ("GET", "tygl.hzau.edu.cn", "/main.php"):
                return .init(body: "gym dashboard",
                             headers: ["Set-Cookie": "PHPSESSID=gym-session; Path=/"])
            default:
                throw NSError(domain: "UnexpectedMockRequest", code: 404)
            }
        }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [AuthCoreURLProtocol.self]
        return configuration
    }

    private func installElectricityMock() -> URLSessionConfiguration
    {
        AuthCoreURLProtocol.install
        { request in
            let method = request.httpMethod ?? "GET"
            switch (method, request.url?.path ?? "")
            {
            case ("GET", "/cas/login"):
                return .init(body: #"<input name="execution" value="test-execution">"#,
                             headers: ["Set-Cookie": "CASSESSION=before-detect; Path=/; Secure"])
            case ("POST", "/cas/mfa/detect"):
                return .init(body: #"{"code":0,"data":{"need":false,"mfaTypeSecurePhone":true,"state":"state-after-detect"}}"#,
                             headers: ["Set-Cookie": "CASSESSION=after-detect; Path=/; Secure"])
            case ("POST", "/cas/login"):
                return .init(status: 302, body: "",
                             headers: ["Location": "https://sdgl.hzau.edu.cn/api/sso/mobile/callback?ticket=ST-elec"])
            case ("GET", "/api/sso/mobile/callback"):
                let query = request.url?.query ?? ""
                if query.contains("token=")
                {
                    return .init(body: "electricity mobile page")
                }
                return .init(status: 302, body: "",
                             headers: ["Location": "https://sdgl.hzau.edu.cn/api/sso/mobile/callback?token=elec-token"])
            default:
                throw NSError(domain: "UnexpectedMockRequest", code: 404)
            }
        }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [AuthCoreURLProtocol.self]
        return configuration
    }
}

private final class AuthCoreURLProtocol: URLProtocol, @unchecked Sendable
{
    struct Reply
    {
        var status = 200
        var body: String
        var headers: [String: String] = [:]
    }

    struct CapturedRequest
    {
        let request: URLRequest
        let body: Data
    }

    private final class Storage: @unchecked Sendable
    {
        let lock = NSLock()
        var handler: ((URLRequest) throws -> Reply)?
        var requests: [CapturedRequest] = []
        var delay: TimeInterval = 0
    }

    private static let storage = Storage()

    static var requests: [CapturedRequest]
    {
        storage.lock.lock()
        defer { storage.lock.unlock() }
        return storage.requests
    }

    static func reset()
    {
        storage.lock.lock()
        defer { storage.lock.unlock() }
        storage.handler = nil
        storage.requests = []
        storage.delay = 0
    }

    static func install(delay: TimeInterval = 0, _ handler: @escaping (URLRequest) throws -> Reply)
    {
        storage.lock.lock()
        defer { storage.lock.unlock() }
        storage.requests = []
        storage.handler = handler
        storage.delay = delay
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading()
    {
        do
        {
            let captured = CapturedRequest(request: request, body: try requestBody())
            Self.storage.lock.lock()
            Self.storage.requests.append(captured)
            let handler = Self.storage.handler
            let delay = Self.storage.delay
            Self.storage.lock.unlock()
            guard let handler else { throw URLError(.resourceUnavailable) }
            let reply = try handler(request)
            let respond: () -> Void =
            {
                guard let url = self.request.url,
                      let response = HTTPURLResponse(url: url, statusCode: reply.status,
                                                     httpVersion: "HTTP/1.1", headerFields: reply.headers)
                else
                {
                    self.client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
                    return
                }
                self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                self.client?.urlProtocol(self, didLoad: Data(reply.body.utf8))
                self.client?.urlProtocolDidFinishLoading(self)
            }
            if delay > 0
            {
                DispatchQueue.global().asyncAfter(deadline: .now() + delay, execute: respond)
            }
            else
            {
                respond()
            }
        }
        catch
        {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}

    private func requestBody() throws -> Data
    {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var body = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable
        {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count < 0 { throw stream.streamError ?? URLError(.cannotDecodeRawData) }
            if count == 0 { break }
            body.append(contentsOf: buffer.prefix(count))
        }
        return body
    }
}