import Foundation

#if !EVALUATION_OFFLINE_TESTS
import Testing
@testable import shishanyouni

@Suite(.serialized)
struct TeachingEvaluationTests
{
    @Test("评教接口解析数字、字符串和空值")
    func parsing() throws { try EvaluationScenarios.parsing() }

    @Test("评教列表按页加载并保留学校状态")
    func pagination() async throws { try await EvaluationScenarios.pagination() }

    @Test("登录页面和重复分页不会被当作成功结果")
    func failures() async throws { try await EvaluationScenarios.failures() }

    @Test("不同账号的教务 Cookie 保持隔离")
    func cookieIsolation() throws { try EvaluationScenarios.cookieIsolation() }
}
#endif

enum EvaluationScenarios
{
    static func parsing() throws
    {
        let summary = try TeachingEvaluationAPI.parseSummary(Data(#"{"wpgs":"2","bcgs":1,"tjgs":null}"#.utf8))
        try require(summary.pendingCount == 2 && summary.savedCount == 1 && summary.submittedCount == nil)
        let wrapped = try TeachingEvaluationAPI.parseSummary(Data(#"{"code":0,"data":{"wpgs":"1","bcgs":"0","tjgs":"19"}}"#.utf8))
        try require(wrapped.pendingCount == 1 && wrapped.savedCount == 0 && wrapped.submittedCount == 19)
        let page = try TeachingEvaluationAPI.parsePage(Data(#"{"items":null,"rows":[{"kcmc":"课程","jzgmc":"老师","tjzt":1},{"kcmc":"另一门","tjzt":"0"},{"tjzt":"-1"}]}"#.utf8))
        try require(page.items.count == 3 && page.items[0].isSubmitted && page.items[1].isSaved)
        try require(page.items[0].displayStatus == "已提交")
        try require(page.items[2].displayStatus == "未评")
        do
        {
            _ = try TeachingEvaluationAPI.parsePage(Data(#"{"message":"error"}"#.utf8))
            throw EvaluationTestError.failed
        }
        catch TeachingEvaluationError.invalidResponse {}
    }

    static func pagination() async throws
    {
        EvaluationProtocol.configure(.pagination)
        let api = try makeAPI(cookie: "JSESSIONID=first; route=node")
        let result = try await api.load()
        try require(result.summary.pendingCount == 101 && result.evaluations.count == 101)
        try require(result.evaluations.last?.courseName == "课程100")
        let requests = EvaluationProtocol.requests
        try require(requests.count == 3)
        try require(requests[0].path.hasSuffix("xspj_cxXspjqk.html"))
        try require(requests[1].body.contains("queryModel.currentPage=1"))
        try require(requests[2].body.contains("queryModel.currentPage=2"))
        try require(requests.allSatisfy { $0.method == "POST" && $0.path.hasPrefix("/xspjgl/") })
        try require(requests.allSatisfy { $0.cookie.contains("JSESSIONID=first") })

        EvaluationProtocol.configure(.cookieUpdate)
        let updated = try makeAPI(cookie: "JSESSIONID=first")
        _ = try await updated.load()
        try require(EvaluationProtocol.requests.last?.cookie.contains("JSESSIONID=updated") == true)
    }

    static func failures() async throws
    {
        EvaluationProtocol.configure(.loginPage)
        do
        {
            _ = try await makeAPI(cookie: "JSESSIONID=first").load()
            throw EvaluationTestError.failed
        }
        catch TeachingEvaluationError.sessionUnavailable {}

        EvaluationProtocol.configure(.repeatedPage)
        do
        {
            _ = try await makeAPI(cookie: "JSESSIONID=first").load()
            throw EvaluationTestError.failed
        }
        catch TeachingEvaluationError.incompleteList {}
    }

    static func cookieIsolation() throws
    {
        let first = try makeAPI(cookie: "JSESSIONID=first; route=node")
        let second = try makeAPI(cookie: "JSESSIONID=second")
        try require(first.cookiesForWeb().contains { $0.name == "JSESSIONID" && $0.value == "first" })
        try require(second.cookiesForWeb().contains { $0.name == "JSESSIONID" && $0.value == "second" })
        let foreign = HTTPCookie(properties: [.domain: "example.org", .path: "/", .name: "JSESSIONID", .value: "other"])!
        first.replaceCookiesFromWeb([foreign])
        try require(first.cookiesForWeb().contains { $0.name == "JSESSIONID" && $0.value == "first" })
        let replacement = HTTPCookie(properties: [.domain: "jwgl.hzau.edu.cn", .path: "/", .name: "JSESSIONID", .value: "new"])!
        first.replaceCookiesFromWeb([replacement, foreign])
        try require(first.cookiesForWeb().contains { $0.name == "JSESSIONID" && $0.value == "new" })
        try require(second.cookiesForWeb().contains { $0.name == "JSESSIONID" && $0.value == "second" })
    }

    private static func makeAPI(cookie: String) throws -> TeachingEvaluationAPI
    {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [EvaluationProtocol.self]
        return try TeachingEvaluationAPI(cookieHeader: cookie, configuration: configuration)
    }

    private static func require(_ condition: @autoclosure () -> Bool) throws
    {
        if !condition() { throw EvaluationTestError.failed }
    }
}

private enum EvaluationTestError: Error { case failed }

private final class EvaluationProtocol: URLProtocol, @unchecked Sendable
{
    enum Mode { case pagination, loginPage, repeatedPage, cookieUpdate }
    struct RequestRecord { let path: String; let method: String; let body: String; let cookie: String }
    private static let lock = NSLock()
    private static var mode: Mode = .pagination
    private static var recorded: [RequestRecord] = []

    static var requests: [RequestRecord]
    {
        lock.lock(); defer { lock.unlock() }
        return recorded
    }

    static func configure(_ mode: Mode)
    {
        lock.lock(); defer { lock.unlock() }
        self.mode = mode
        recorded = []
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading()
    {
        guard let url = request.url else { return }
        let body = Self.bodyText(from: request)
        Self.lock.lock()
        Self.recorded.append(RequestRecord(
            path: url.path,
            method: request.httpMethod ?? "",
            body: body,
            cookie: request.value(forHTTPHeaderField: "Cookie") ?? ""
        ))
        let mode = Self.mode
        Self.lock.unlock()

        let data: Data
        if case .loginPage = mode
        {
            data = Data("<html><input name=\"execution\"></html>".utf8)
        }
        else if url.path.hasSuffix("xspj_cxXspjqk.html")
        {
            data = Data(#"{"wpgs":101,"bcgs":0,"tjgs":0}"#.utf8)
        }
        else
        {
            let firstPage = body.contains("queryModel.currentPage=1") || mode == .repeatedPage
            let indices = mode == .cookieUpdate ? [] : firstPage ? Array(0 ..< 100) : [100]
            let rows = indices.map { ["jxb_id": "\($0)", "kcmc": "课程\($0)", "tjzt": ""] }
            let total = mode == .cookieUpdate ? 0 : 101
            data = try! JSONSerialization.data(withJSONObject: ["items": rows, "totalResult": total])
        }
        let headers = mode == .cookieUpdate && url.path.hasSuffix("xspj_cxXspjqk.html")
            ? ["Set-Cookie": "JSESSIONID=updated; Path=/"] : nil
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    private static func bodyText(from request: URLRequest) -> String
    {
        if let data = request.httpBody { return String(data: data, encoding: .utf8) ?? "" }
        guard let stream = request.httpBodyStream else { return "" }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 1024)
        while stream.hasBytesAvailable
        {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { break }
            data.append(contentsOf: buffer.prefix(count))
        }
        return String(data: data, encoding: .utf8) ?? ""
    }
}

#if EVALUATION_OFFLINE_TESTS
@main
struct EvaluationOfflineRunner
{
    static func main() async throws
    {
        try EvaluationScenarios.parsing()
        try await EvaluationScenarios.pagination()
        try await EvaluationScenarios.failures()
        try EvaluationScenarios.cookieIsolation()
        print("Teaching evaluation offline checks: 4 passed")
    }
}
#endif
