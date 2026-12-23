import Foundation

/// V3 传输层不自动重发 POST，尤其不能在超时后再次 bind 或发送短信。
struct ShishanyouniV3API: Sendable
{
    /// 仅这四个查询可携带业务凭据，登录和短信接口单独组包。
    struct Endpoint: Sendable, Equatable
    {
        static let score = Endpoint(ShishanyouniAPI.gradeURL, fields: ["xnm", "xqm"], username: "yhm")
        static let exam = Endpoint(ShishanyouniAPI.examURL, fields: ["xnm", "xqm"], username: "yhm")
        static let timetable = Endpoint(ShishanyouniAPI.timetableURL, fields: ["year", "term"], username: "username")
        static let southlake = Endpoint(ShishanyouniAPI.southlakeURL, fields: [], username: "username", usesAcademicSession: false)

        let url: String
        let queryFields: Set<String>
        let usernameField: String
        let usesAcademicSession: Bool

        private init(_ url: String, fields: Set<String>, username: String, usesAcademicSession: Bool = true)
        {
            self.url = url
            queryFields = fields
            usernameField = username
            self.usesAcademicSession = usesAcademicSession
        }
    }

    private let session: URLSession
    private let baseURL: URL?

    init(session: URLSession = .shared, baseURL: URL? = nil)
    {
        self.session = session
        self.baseURL = baseURL
    }

    func bind(username: String, encryptedPassword: String) async throws -> ShishanyouniV3Response
    {
        guard encryptedPassword.hasSuffix("_RSA") else { throw ShishanyouniV3Error.loginRequired }
        struct Body: Encodable { let username: String; let password: String; let type = 1 }
        return try await post(ShishanyouniAPI.bindURL, body: Body(username: username, password: encryptedPassword))
    }

    func sendCode(sessionId: String) async throws -> ShishanyouniV3Response
    {
        try await post(ShishanyouniAPI.sendCodeURL, body: ["sessionId": sessionId])
    }

    func submitCode(sessionId: String, code: String) async throws -> ShishanyouniV3Response
    {
        try await post(ShishanyouniAPI.submitCodeURL, body: ["sessionId": sessionId, "smsCode": code])
    }

    func revoke(username: String, portalToken: String) async throws
    {
        let response = try await post(ShishanyouniAPI.revokeURL, body: ["username": username, "portalToken": portalToken], timeout: 10)
        guard response.header.code == 2 else { throw ShishanyouniV3Error.business(response.header.msg) }
    }

    func business(
        _ endpoint: Endpoint,
        username: String,
        credentials: ShishanyouniV3Credentials,
        parameters: [String: String]
    ) async throws -> ShishanyouniV3Response
    {
        guard Set(parameters.keys).isSubset(of: endpoint.queryFields) else
        {
            throw ShishanyouniV3Error.invalidParameters
        }
        var body = parameters
        body[endpoint.usernameField] = username
        body["portalToken"] = credentials.portalToken
        if endpoint.usesAcademicSession { body["jwxtToken"] = credentials.jwxtToken ?? "" }
        // business 是只读查询（POST），显式启用只读重试。
        return try await post(endpoint.url, body: body, retryPolicy: .readOnly)
    }

    private func post<Body: Encodable>(
        _ urlString: String, body: Body, timeout: TimeInterval = 120, retryPolicy: RetryPolicy = .none
    ) async throws -> ShishanyouniV3Response
    {
        guard let url = URL(string: urlString) else { throw ShishanyouniV3Error.invalidParameters }
        // 离线测试可指定独立的模拟服务，正常请求直接使用配置中的完整地址。
        var request = URLRequest(url: baseURL?.appendingPathComponent(url.lastPathComponent) ?? url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONEncoder().encode(body)
        let (data, response) = try await NetworkService.perform(
            with: session, request: request, timeout: timeout, retryPolicy: retryPolicy
        )
        guard let http = response as? HTTPURLResponse else { throw ShishanyouniV3Error.invalidResponse }
        guard (200 ..< 300).contains(http.statusCode) else
        {
            if let header = try? JSONDecoder().decode(ShishanyouniV3Header.self, from: data)
            {
                throw ShishanyouniV3Error.business(header.msg)
            }
            throw ShishanyouniV3Error.httpStatus(http.statusCode)
        }
        return ShishanyouniV3Response(
            header: try JSONDecoder().decode(ShishanyouniV3Header.self, from: data), rawData: data
        )
    }
}