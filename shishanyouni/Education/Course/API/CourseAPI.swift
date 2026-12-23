import SwiftUI

// MARK: - 查询逻辑

class CourseAPI
{
    static let shared = CourseAPI()


    /// 获取课程列表
    func fetchAllCourses(cookie: String, xnm: String, term: String, kch: String) async throws -> [CourseInfo]
    {
        let urlString = SchoolDirectAPI.courseSearchURL
        guard let url = URL(string: urlString) else { throw NSError(domain: "URLError", code: 400) }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        setupHeaders(&request, cookie: cookie)

        let timestamp = String(Int(Date().timeIntervalSince1970 * 1000))
        request.httpBody = HTTPForm.data(
            try Self.searchFormFields(xnm: xnm, term: term, kch: kch, timestamp: timestamp)
        )
        let (data, _) = try await NetworkService.perform(request: request, retryPolicy: .readOnly)
        if Self.isLoginPage(data) { throw AllCourseQueryError.sessionExpired }
        let response = try JSONDecoder().decode(DirectCourseSearchResponse.self, from: data)
        return response.items
    }

    func fetchCoursesFromShishanyouni(keyword: String) async throws -> [CourseInfo]
    {
        var components = URLComponents(string: ShishanyouniAPI.courseSearchURL)
        components?.queryItems = [URLQueryItem(name: "keyword", value: keyword)]
        guard let url = components?.url else
        {
            throw AllCourseQueryError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"

        let (data, response) = try await NetworkService.perform(request: request)
        guard let http = response as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode) else
        {
            throw AllCourseQueryError.invalidResponse
        }

        try ShishanyouniAPIError.throwIfMFAResponse(data)

        let decoded = try JSONDecoder().decode(ShishanyouniCourseSearchResponse.self, from: data)
        guard decoded.isSuccess else
        {
            throw AllCourseQueryError.apiError(decoded.msg ?? "狮山有你课程查询失败。")
        }

        return (decoded.data ?? []).map { CourseInfo(from: $0) }
    }

    /// 获取指定课程的教学班列表
    func fetchCourseClasses(cookie: String, xnm: String, xqm: String, kch_id: String) async throws -> [CourseClassInfo]
    {
        let urlString = SchoolDirectAPI.courseDetailURL
        guard let url = URL(string: urlString) else { throw NSError(domain: "URLError", code: 400) }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        setupHeaders(&request, cookie: cookie)

        request.httpBody = HTTPForm.data(
            Self.detailFormFields(xnm: xnm, xqm: xqm, kch_id: kch_id)
        )
        let (data, _) = try await NetworkService.perform(request: request, retryPolicy: .readOnly)
        if Self.isLoginPage(data) { throw AllCourseQueryError.sessionExpired }
        let response = try JSONDecoder().decode(DirectCourseDetailResponse.self, from: data)
        return response.kbList
    }

    func fetchCourseClassesFromShishanyouni(classCode: String) async throws -> [CourseClassInfo]
    {
        var components = URLComponents(string: ShishanyouniAPI.courseDetailURL)
        components?.queryItems = [URLQueryItem(name: "classCode", value: classCode)]
        guard let url = components?.url else
        {
            throw AllCourseQueryError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"

        let (data, response) = try await NetworkService.perform(request: request)
        guard let http = response as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode) else
        {
            throw AllCourseQueryError.invalidResponse
        }

        try ShishanyouniAPIError.throwIfMFAResponse(data)

        let decoded = try JSONDecoder().decode(ShishanyouniCourseDetailResponse.self, from: data)
        guard decoded.isSuccess, let payload = decoded.data else
        {
            throw AllCourseQueryError.apiError(decoded.msg ?? "狮山有你课程详情查询失败。")
        }

        let rubList = payload.rubList ?? []
        let tableRes = payload.tableRes ?? []
        let firstRub = rubList.first
        let groupName = firstRub?.className ?? firstRub?.cname ?? "课程安排"
        let groupId = firstRub?.classCode ?? classCode
        let teacher = firstRub?.tname
        let className = firstRub?.className

        if !tableRes.isEmpty
        {
            return tableRes.map
            { item in
                CourseClassInfo(
                    jxb_id: groupId,
                    jxbmc: groupName,
                    xm: item.teacher ?? teacher,
                    zcmc: nil,
                    cdmc: item.room,
                    zcd: item.week,
                    xqjmc: Weekday.title(for: item.day, prefix: "星期") ?? "未知",
                    jc: "\(item.period)-\(item.period + item.length - 1)节",
                    xkrs: nil,
                    jxbzc: className,
                    dayNumber: item.day,
                    startPeriod: item.period,
                    endPeriod: item.period + item.length - 1,
                    weekNumbers: item.weeks
                )
            }
        }

        return rubList.map
        { item in
            CourseClassInfo(
                jxb_id: item.classCode,
                jxbmc: item.className ?? item.cname,
                xm: item.tname,
                zcmc: nil,
                cdmc: item.siteName,
                zcd: item.week,
                xqjmc: item.weekday,
                jc: item.classTime,
                xkrs: nil,
                jxbzc: item.className
            )
        }
    }

    private func setupHeaders(_ request: inout URLRequest, cookie: String)
    {
        request.setValue("application/x-www-form-urlencoded;charset=UTF-8", forHTTPHeaderField: "Content-Type")
        request.setValue("*/*", forHTTPHeaderField: "Accept")
        request.setValue("zh-CN,zh;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")
        request.setValue(SchoolDirectAPI.academicTimetableReferer, forHTTPHeaderField: "Referer")
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36", forHTTPHeaderField: "User-Agent")
        request.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        request.setValue(cookie, forHTTPHeaderField: "Cookie")
    }

    // MARK: - 表单字段

    /// 表单统一交给 `HTTPForm` 编码（`+`、`&`、`=` 等符号不会被当成 form 分隔符）。
    /// 字段和顺序与原请求保持一致，便于用单测锁定请求契约。
    static func searchFormFields(xnm: String, term: String, kch: String, timestamp: String) throws -> [(String, String)]
    {
        [
            ("xnm", xnm),
            ("xqm", try SchoolDirectAPI.academicTermCode(from: term)),
            ("kch", kch),
            ("_search", "false"),
            ("nd", timestamp),
            ("queryModel.showCount", "50"),
            ("queryModel.currentPage", "1"),
            ("queryModel.sortOrder", "asc"),
            ("time", "4"),
        ]
    }

    static func detailFormFields(xnm: String, xqm: String, kch_id: String) -> [(String, String)]
    {
        [("xnm", xnm), ("xqm", xqm), ("kch_id", kch_id)]
    }

    /// 会话失效时教务可能返回 200 的统一身份认证登录页；判据与评教/ITC 的登录页识别一致。
    static func isLoginPage(_ data: Data) -> Bool
    {
        let text = String(data: data.prefix(4096), encoding: .utf8)?.lowercased() ?? ""
        return text.contains("name=\"execution\"")
            || text.contains("login_slogin")
            || text.contains("统一身份认证")
    }
}