import Foundation
import Testing
@testable import shishanyouni

@Suite("教育其他 · ITC 作业（AC-7/9/10）", .serialized)
struct EducationOtherITCTests
{
    private let loginPageHTML = "<html><body><form action=\"/cas/login\" method=\"post\"><input type=\"hidden\" name=\"execution\" value=\"e1-s1\" /><span>统一身份认证</span></form></body></html>"

    // MARK: - AC-7 会话失效

    @Test("AC-7：作业列表收到 200 登录页时抛 sessionExpired，而不是返回空列表")
    func assignmentListLoginPageThrows() async
    {
        let html = loginPageHTML
        let api = makeAPI
        { request in
            if request.url?.path.hasSuffix("courselist.jsp") == true
            {
                return ITCMockResponse(status: 200, body: "<html><body>课程列表</body></html>")
            }
            return ITCMockResponse(status: 200, body: html)
        }
        do
        {
            _ = try await api.fetchAssignments(courseID: "123")
            Issue.record("登录页不应被解析为暂无作业")
        }
        catch let error as ITCError
        {
            guard case .sessionExpired = error else
            {
                Issue.record("错误类型不符：\(error)")
                return
            }
            #expect(error.localizedDescription.contains("登录已失效"))
        }
        catch
        {
            Issue.record("错误类型不符：\(error)")
        }
    }

    @Test("AC-7：切课响应是登录页、作业详情是登录页、课程列表是登录页都抛 sessionExpired")
    func otherSessionExpiredResponses() async
    {
        let html = loginPageHTML

        let switchAPI = makeAPI { _ in ITCMockResponse(status: 200, body: html) }
        await expectSessionExpired { _ = try await switchAPI.fetchAssignments(courseID: "123") }

        let detailAPI = makeAPI { _ in ITCMockResponse(status: 200, body: html) }
        await expectSessionExpired { _ = try await detailAPI.fetchAssignmentDetail(courseID: "123", assignID: "1") }

        let listAPI = makeAPI { _ in ITCMockResponse(status: 200, body: html) }
        await expectSessionExpired { _ = try await listAPI.fetchCourseList() }
    }

    @Test("AC-7：登录页判据不误伤正常作业页面")
    func loginPageDetectorDoesNotMatchNormalPages()
    {
        #expect(ITCAPI.isLoginPage(loginPageHTML))
        #expect(ITCAPI.isLoginPage("<html><a href=\"/login_slogin\">登录</a></html>"))
        #expect(!ITCAPI.isLoginPage(assignmentPage(courseID: "123")))
        #expect(!ITCAPI.isLoginPage("<html><body>fas fa-clock fas fa-history</body></html>"))
    }

    @Test("ITC Cookie 请求头可以还原为内存会话字典")
    func parseCookieHeader()
    {
        let cookies = ITCAPI.parseCookieHeader("educg_session=abc==; JSESSIONID=xyz; empty=")
        #expect(cookies["educg_session"] == "abc==")
        #expect(cookies["JSESSIONID"] == "xyz")
        #expect(ITCAPI.parseCookieHeader("").isEmpty)
    }

    // MARK: - AC-10 切课错误与 courseID 校验

    @Test("AC-10：切课请求非 2xx 时抛错，不继续请求作业列表")
    func switchFailureStopsBeforeAssignmentList() async
    {
        let counter = ITCRequestCounter()
        let api = makeAPI
        { request in
            counter.record(request.url?.path ?? "")
            if request.url?.path.hasSuffix("courselist.jsp") == true
            {
                return ITCMockResponse(status: 500, body: "")
            }
            return ITCMockResponse(status: 200, body: "<html></html>")
        }
        do
        {
            _ = try await api.fetchAssignments(courseID: "123")
            Issue.record("切课失败不应继续返回作业")
        }
        catch let error as ITCError
        {
            guard case let .networkError(message) = error else
            {
                Issue.record("错误类型不符：\(error)")
                return
            }
            #expect(message.contains("切换课程失败"))
        }
        catch
        {
            Issue.record("错误类型不符：\(error)")
        }
        #expect(counter.paths.allSatisfy { !$0.hasSuffix("assignment/index.jsp") })
        #expect(counter.paths.count == 1)
    }

    @Test("AC-10：作业链接的 courseID 与请求课程不一致时抛 courseMismatch")
    func assignmentCourseMismatchThrows() async
    {
        let page = assignmentPage(courseID: "999")
        let api = makeAPI { request in
            if request.url?.path.hasSuffix("courselist.jsp") == true
            {
                return ITCMockResponse(status: 200, body: "<html></html>")
            }
            return ITCMockResponse(status: 200, body: page)
        }
        do
        {
            _ = try await api.fetchAssignments(courseID: "123")
            Issue.record("课号不一致不应当成当前课程的作业")
        }
        catch let error as ITCError
        {
            guard case .courseMismatch = error else
            {
                Issue.record("错误类型不符：\(error)")
                return
            }
        }
        catch
        {
            Issue.record("错误类型不符：\(error)")
        }
    }

    @Test("AC-10：切课成功且作业链接属于当前课程时正常解析")
    func assignmentListParsesMatchingCourse() async throws
    {
        let page = assignmentPage(courseID: "123")
        let api = makeAPI { request in
            if request.url?.path.hasSuffix("courselist.jsp") == true
            {
                return ITCMockResponse(status: 200, body: "<html></html>")
            }
            return ITCMockResponse(status: 200, body: page)
        }
        let result = try await api.fetchAssignments(courseID: "123")
        #expect(result.current.map(\.assignID) == ["101", "102"])
        #expect(result.history.map(\.assignID) == ["201"])
        #expect(result.current.allSatisfy { $0.courseID == "123" })
        #expect(result.current.first?.assignName == "第一次作业")
    }

    @Test("AC-13：resetSession 会清空内存会话 Cookie")
    func resetSessionClearsCookies()
    {
        let api = ITCAPI(sessionConfiguration: .ephemeral)
        api.cookieJar["educg_session"] = "test"
        #expect(api.isLoggedIn)
        api.resetSession()
        #expect(!api.isLoggedIn)
        #expect(api.cookieJar.isEmpty)
    }

    // MARK: - AC-9 限并发详情加载

    @Test("AC-9：作业详情批量加载限制并发，并为失败项保留错误")
    func detailLoaderLimitsConcurrency() async
    {
        let probe = ITCConcurrencyProbe()
        let assignments = (1 ... 12).map { makeAssignment(id: String($0)) }
        let outcome = await AssignmentDetailLoader.load(assignments: assignments, maxConcurrent: 4)
        { assignment in
            probe.enter()
            defer { probe.leave() }
            try await Task.sleep(for: .milliseconds(10))
            if assignment.assignID == "7" { throw ITCError.parseFailed }
            return ITC_Assignment(
                courseID: "123", assignID: assignment.assignID, assignName: "",
                isCurrent: false, ddlTime: "2026-01-01 00:00:00", fullGrade: nil,
                allQuestionsCount: nil, questionList: []
            )
        }
        #expect(outcome.details.count == 11)
        #expect(outcome.errors["7"] != nil)
        #expect(outcome.details["7"] == nil)
        #expect(probe.total == 12)
        #expect(probe.peak <= 4)
        #expect(probe.peak >= 2)
    }

    @Test("AC-9：空作业列表不发请求")
    func detailLoaderEmptyReturnsImmediately() async
    {
        let outcome = await AssignmentDetailLoader.load(assignments: []) { _ in
            Issue.record("空列表不应请求详情")
            return self.makeAssignment(id: "0")
        }
        #expect(outcome.details.isEmpty)
        #expect(outcome.errors.isEmpty)
    }

    // MARK: - 辅助

    private func expectSessionExpired(_ operation: () async throws -> Void) async
    {
        do
        {
            try await operation()
            Issue.record("应抛 sessionExpired")
        }
        catch let error as ITCError
        {
            guard case .sessionExpired = error else
            {
                Issue.record("错误类型不符：\(error)")
                return
            }
        }
        catch
        {
            Issue.record("错误类型不符：\(error)")
        }
    }

    private func makeAPI(_ handler: @escaping (URLRequest) -> ITCMockResponse) -> ITCAPI
    {
        ITCMockURLProtocol.setHandler(handler)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ITCMockURLProtocol.self]
        let api = ITCAPI(sessionConfiguration: configuration)
        api.cookieJar["educg_session"] = "test-session"
        return api
    }

    private func makeAssignment(id: String) -> ITC_Assignment
    {
        ITC_Assignment(
            courseID: "123", assignID: id, assignName: "作业\(id)",
            isCurrent: true, ddlTime: nil, fullGrade: nil,
            allQuestionsCount: nil, questionList: nil
        )
    }

    private func assignmentPage(courseID: String) -> String
    {
        """
        <html><body>
        <div class="fas fa-clock"></div>
        <a href="index.jsp?courseID=\(courseID)&assignID=101">第一次作业</a>
        <a href="index.jsp?courseID=\(courseID)&assignID=102">第二次作业</a>
        <div class="fas fa-history"></div>
        <a href="index.jsp?courseID=\(courseID)&assignID=201">历史作业</a>
        </body></html>
        """
    }
}

private struct ITCMockResponse
{
    let status: Int
    let body: String
}

/// 完全离线的 URLProtocol：按请求返回指定状态码与 HTML（只给 ITCAPI 的注入 session 用）。
private final class ITCMockURLProtocol: URLProtocol, @unchecked Sendable
{
    private static let lock = NSLock()
    private static var handler: ((URLRequest) -> ITCMockResponse)?

    static func setHandler(_ handler: @escaping (URLRequest) -> ITCMockResponse)
    {
        lock.lock()
        self.handler = handler
        lock.unlock()
    }

    private static func currentHandler() -> ((URLRequest) -> ITCMockResponse)?
    {
        lock.lock()
        defer { lock.unlock() }
        return handler
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading()
    {
        guard let handler = Self.currentHandler(), let url = request.url else
        {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let mock = handler(request)
        let response = HTTPURLResponse(
            url: url,
            statusCode: mock.status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "text/html; charset=utf-8"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(mock.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private final class ITCRequestCounter: @unchecked Sendable
{
    private let lock = NSLock()
    private var recorded: [String] = []

    func record(_ path: String)
    {
        lock.lock()
        recorded.append(path)
        lock.unlock()
    }

    var paths: [String]
    {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }
}

private final class ITCConcurrencyProbe: @unchecked Sendable
{
    private let lock = NSLock()
    private var active = 0
    private var peakValue = 0
    private var started = 0

    func enter()
    {
        lock.lock()
        active += 1
        peakValue = max(peakValue, active)
        started += 1
        lock.unlock()
    }

    func leave()
    {
        lock.lock()
        active -= 1
        lock.unlock()
    }

    var peak: Int
    {
        lock.lock()
        defer { lock.unlock() }
        return peakValue
    }

    var total: Int
    {
        lock.lock()
        defer { lock.unlock() }
        return started
    }
}
