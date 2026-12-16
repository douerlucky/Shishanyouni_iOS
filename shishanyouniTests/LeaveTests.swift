import Foundation

#if !LEAVE_OFFLINE_TESTS
import Testing
@testable import shishanyouni

@Suite(.serialized)
struct LeaveTests
{
    @Test("动态表单与请假提交参数")
    func formAndSubmission() async throws { try await LeaveScenarios.formAndSubmission() }

    @Test("提交失败时不会自动重复发送")
    func submissionFailure() async throws { try await LeaveScenarios.submissionFailure() }

    @Test("记录分页、筛选、倒序和详情回退")
    func recordsAndDetail() async throws { try await LeaveScenarios.recordsAndDetail() }

    @Test("账号、Cookie 和未确认结果相互隔离")
    func isolation() async throws { try await LeaveScenarios.isolation() }

    @Test("登录页面响应会触发重新连接")
    func expiredSession() async throws { try await LeaveScenarios.expiredSession() }
}
#endif

enum LeaveScenarios
{
    static func formAndSubmission() async throws
    {
        LeaveMockProtocol.configure(.success)
        let api = try makeAPI(cookie: "JSESSIONID=account-one; route=node")
        try await api.verifyAccount("student-one")
        let schema = try await api.fetchForm()
        try require(schema.leaveTypes.map(\.value) == ["1", "2"])
        try require(schema.regions.first?.children.first?.value == "city")
        try require(schema.defaults["xh"] == "student-one")
        let draft = try makeDraft()
        let hasUnclosedLeave = try await api.hasUnclosedLeave()
        try require(!hasUnclosedLeave)
        let validDays = try await api.validDays(schema: schema, draft: draft)
        try require(validDays == "0.3")
        try await api.submit(schema: schema, draft: draft, validDays: validDays)

        let requests = LeaveMockProtocol.requests
        let submit = try requireValue(requests.first { $0.path.hasSuffix("/bizFlow/apply/qjsq.zf") })
        let validRequest = try requireValue(requests.first { $0.path.hasSuffix("/rcsw/qjgl/qjyxts.zf") })
        try require(submit.method == "POST" && validRequest.method == "POST")
        try require(requests.allSatisfy { $0.cookie.contains("JSESSIONID=account-one") })
        let fields = formValues(submit.body)
        try require(fields["qjkssj"] == "2026-10-10 08:00:00")
        try require(fields["qjjssj"] == "2026-10-11 08:00:00")
        try require(fields["qjts"] == "1.0" && fields["ylzd1"] == "0.3")
        try require(fields["mdd"] == "city" && fields["qjsy"] == "家庭事务 A&B")
        try require(fields["xh"] == "student-one" && fields["qjkssj|qjjssj"] == nil)
        try require(submit.body.contains("%26"))
        let validFields = formValues(validRequest.body)
        try require(validFields["qjsj"] == "2026-10-10 08:00:00,2026-10-11 08:00:00")

        var outside = draft
        outside = LeaveDraft(type: draft.type, start: try date("2026-08-30 08:00:00"), end: draft.end,
                             destination: draft.destination, address: draft.address, reason: draft.reason)
        do
        {
            _ = try LeaveAPI.submissionFields(schema: schema, draft: outside, validDays: "0.3")
            throw LeaveTestFailure.failed
        }
        catch LeaveAPIError.outsideDateRange {}

        let incomplete = LeaveFormSchema(defaults: schema.defaults, requiredFields: ["new_required_field"],
                                         leaveTypes: schema.leaveTypes, regions: schema.regions,
                                         minimumDate: schema.minimumDate, maximumDate: schema.maximumDate)
        do
        {
            _ = try LeaveAPI.submissionFields(schema: incomplete, draft: draft, validDays: "0.3")
            throw LeaveTestFailure.failed
        }
        catch LeaveAPIError.unsupportedForm {}
    }

    static func submissionFailure() async throws
    {
        LeaveMockProtocol.configure(.submitTimeout)
        let api = try makeAPI(cookie: "JSESSIONID=account-one")
        let schema = try await api.fetchForm()
        do
        {
            try await api.submit(schema: schema, draft: makeDraft(), validDays: "0.3")
            throw LeaveTestFailure.failed
        }
        catch let error as URLError { try require(error.code == .timedOut) }
        let submissions = LeaveMockProtocol.requests.filter { $0.path.hasSuffix("/bizFlow/apply/qjsq.zf") }
        try require(submissions.count == 1)
    }

    static func recordsAndDetail() async throws
    {
        LeaveMockProtocol.configure(.success)
        let api = try makeAPI(cookie: "JSESSIONID=account-one")
        let records = try await api.fetchRecords()
        try require(records.map(\.id) == ["record-3", "record-2", "record-50", "record-1", "record-51"])
        try require(records.map(\.name) == ["请假申请", "销假申请", "销假申请", "请假申请", "请假申请"])
        let listRequests = LeaveMockProtocol.requests.filter { $0.path.hasSuffix("/bizFlow/applylist.zf") }
        try require(listRequests.count == 2)
        try require(listRequests.allSatisfy { !$0.query.contains("bizCode") })
        let detail = try await api.fetchDetail(try requireValue(records.first))
        try require(detail.type == "事假" && detail.destination == "湖北 武汉")
        try require(detail.time == "2026-10-10 08:00:00 至 2026-10-11 08:00:00")
        let detailRequests = LeaveMockProtocol.requests.filter { $0.path.contains("/dynamic/form/group/qjsq/xssq") }
        try require(detailRequests.count == 2)
    }

    static func isolation() async throws
    {
        LeaveMockProtocol.configure(.success)
        let first = try makeAPI(cookie: "JSESSIONID=account-one")
        let second = try makeAPI(cookie: "JSESSIONID=account-two")
        try await first.verifyAccount("student-one")
        do
        {
            try await second.verifyAccount("student-two")
            throw LeaveTestFailure.failed
        }
        catch LeaveAPIError.accountMismatch {}
        let requests = LeaveMockProtocol.requests
        try require(requests[0].cookie.contains("JSESSIONID=account-one"))
        try require(requests[1].cookie.contains("JSESSIONID=account-two"))

        let suite = "LeaveTests.\(UUID().uuidString)"
        let defaults = try requireValue(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        LeaveSubmissionStore.set(.awaitingResult, for: "student-one", defaults: defaults)
        try require(LeaveSubmissionStore.state(for: "student-one", defaults: defaults) == .awaitingResult)
        try require(LeaveSubmissionStore.state(for: "student-two", defaults: defaults) == nil)
        LeaveSubmissionStore.set(.submitted, for: "student-one", defaults: defaults)
        try require(LeaveSubmissionStore.state(for: "student-one", defaults: defaults) == .submitted)
        LeaveSubmissionStore.set(nil, for: "student-one", defaults: defaults)
        try require(LeaveSubmissionStore.state(for: "student-one", defaults: defaults) == nil)
    }

    static func expiredSession() async throws
    {
        LeaveMockProtocol.configure(.loginPage)
        let api = try makeAPI(cookie: "JSESSIONID=expired")
        do
        {
            _ = try await api.fetchForm()
            throw LeaveTestFailure.failed
        }
        catch LeaveAPIError.sessionUnavailable {}
    }

    private static func makeAPI(cookie: String) throws -> LeaveAPI
    {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [LeaveMockProtocol.self]
        return try LeaveAPI(cookieHeader: cookie, configuration: configuration)
    }

    private static func makeDraft() throws -> LeaveDraft
    {
        LeaveDraft(type: "2", start: try date("2026-10-10 08:00:00"), end: try date("2026-10-11 08:00:00"),
                   destination: "city", address: "测试地址", reason: "家庭事务 A&B")
    }

    private static func date(_ text: String) throws -> Date
    {
        try requireValue(LeaveDateFormat.ruleDate(text, endOfDay: false))
    }

    private static func formValues(_ body: String) -> [String: String]
    {
        var result: [String: String] = [:]
        for pair in body.split(separator: "&")
        {
            let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            if parts.count == 2, let key = String(parts[0]).removingPercentEncoding,
               let value = String(parts[1]).removingPercentEncoding { result[key] = value }
        }
        return result
    }

    private static func require(_ condition: @autoclosure () -> Bool) throws
    {
        if !condition() { throw LeaveTestFailure.failed }
    }

    private static func requireValue<T>(_ value: T?) throws -> T
    {
        guard let value else { throw LeaveTestFailure.failed }
        return value
    }
}

private enum LeaveTestFailure: Error { case failed }

private final class LeaveMockProtocol: URLProtocol, @unchecked Sendable
{
    enum Mode { case success, submitTimeout, loginPage }
    struct RequestRecord { let path: String; let method: String; let body: String; let cookie: String; let query: String }
    private static let lock = NSLock()
    private static var mode: Mode = .success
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
        Self.recorded.append(RequestRecord(path: url.path, method: request.httpMethod ?? "GET", body: body,
                                           cookie: request.value(forHTTPHeaderField: "Cookie") ?? "", query: url.query ?? ""))
        let mode = Self.mode
        let priorDetails = Self.recorded.filter { $0.path.contains("/dynamic/form/group/qjsq/xssq") }.count
        Self.lock.unlock()

        if mode == .submitTimeout && url.path.hasSuffix("/bizFlow/apply/qjsq.zf")
        {
            client?.urlProtocol(self, didFailWithError: URLError(.timedOut))
            return
        }
        if mode == .loginPage
        {
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data("<html><form action='/cas/login'></form></html>".utf8))
            client?.urlProtocolDidFinishLoading(self)
            return
        }

        let payload: [String: Any]
        switch url.path
        {
        case let path where path.hasSuffix("/teacher/xtgl/login/getCurrentUser.zf"):
            payload = ["code": 0, "data": ["yhm": "student-one"]]
        case let path where path.hasSuffix("/dynamic/form/group/qjsq/default.zf"):
            payload = ["code": 0, "data": Self.formData()]
        case let path where path.hasSuffix("/rcsw/qjgl/xssfxs.zf"):
            payload = ["code": 0, "data": false]
        case let path where path.hasSuffix("/rcsw/qjgl/qjyxts.zf"):
            payload = ["code": 0, "data": "0.3"]
        case let path where path.hasSuffix("/bizFlow/apply/qjsq.zf"):
            payload = ["code": 0, "msg": "操作成功"]
        case let path where path.hasSuffix("/bizFlow/applylist.zf"):
            let page = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "currentPage" }?.value
            let indices = page == "2" ? [50, 51] : Array(0 ..< 50)
            let rows = indices.map { index -> [String: String] in
                let name: String
                let createdAt: String
                switch index
                {
                case 1: name = "请假申请"; createdAt = "2024-05-01 10:00:00"
                case 2: name = "销假申请"; createdAt = "2026-11-02 10:00:00"
                case 3: name = "请假申请"; createdAt = "2026-11-10 10:00:00"
                case 50: name = "销假申请"; createdAt = "2026-11-01 10:00:00"
                case 51: name = "请假申请"; createdAt = ""
                default: name = "其他申请"; createdAt = "2026-11-27 10:00:00"
                }
                return ["ID": "record-\(index)", "INSTANCE_ID": "flow-\(index)", "FLOW_STATUS": "wait",
                        "FLOWSTATUS": "审批中", "BIZ_NAME": name, "CREATE_TIME": createdAt]
            }
            payload = ["code": 0, "data": ["rows": rows, "totalCount": 52]]
        case let path where path.contains("/dynamic/form/group/qjsq/xssq"):
            let detail: [String: Any]
            if priorDetails == 1 {
                detail = ["groupFields": []]
            } else {
                detail = Self.detailData()
            }
            payload = ["code": 0, "data": detail]
        default:
            payload = ["code": -1, "msg": "未知请求"]
        }
        let data = try! JSONSerialization.data(withJSONObject: payload)
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    private static func formData() -> [String: Any]
    {
        ["formCode": "qjsq", "saveUrl": "/zftal-xgxt-web/bizFlow/apply/qjsq.zf", "groupFields": [["fields": [
            ["fieldCode": "xh", "defaultValue": "student-one"],
            ["fieldCode": "xn", "defaultValue": "2026-2027"],
            ["fieldCode": "xq", "defaultValue": "01"],
            ["fieldCode": "qjlx", "options": [["label": "病假", "value": "1"], ["label": "事假", "value": "2"]]],
            ["fieldCode": "mdd", "options": [["label": "湖北", "value": "province", "children": [["label": "武汉", "value": "city"]]]]],
            ["fieldCode": "qjkssj|qjjssj", "rules": [["required": true, "min": "2026-08-31", "max": "2027-01-17"]]]
        ]]]]
    }

    private static func detailData() -> [String: Any]
    {
        ["groupFields": [["fields": [
            ["fieldCode": "qjlx", "defaultValue": "2", "options": [["label": "事假", "value": "2"]]],
            ["fieldCode": "qjkssj|qjjssj", "defaultValue": "2026-10-10 08:00:00~2026-10-11 08:00:00"],
            ["fieldCode": "mdd", "defaultValue": "city", "options": [["label": "湖北", "value": "province", "children": [["label": "武汉", "value": "city"]]]]],
            ["fieldCode": "qjsy", "defaultValue": "家庭事务"]
        ]]]]
    }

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

#if LEAVE_OFFLINE_TESTS
@main
struct LeaveOfflineRunner
{
    static func main() async throws
    {
        try await LeaveScenarios.formAndSubmission()
        try await LeaveScenarios.submissionFailure()
        try await LeaveScenarios.recordsAndDetail()
        try await LeaveScenarios.isolation()
        try await LeaveScenarios.expiredSession()
        print("Leave offline checks: 5 passed")
    }
}
#endif
