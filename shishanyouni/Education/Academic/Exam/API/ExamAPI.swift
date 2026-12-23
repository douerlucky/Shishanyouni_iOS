import Foundation

struct ExamAPI
{
    private let backendSession: ShishanyouniV3Session

    init(backendSession: ShishanyouniV3Session = .shared) { self.backendSession = backendSession }

    func fetchExams(cookie: String, xnm: String, term: String) async throws -> [Exam]
    {
        guard let url = URL(string: SchoolDirectAPI.examURL) else { throw ExamQueryError.invalidURL }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded;charset=UTF-8", forHTTPHeaderField: "Content-Type")
        request.setValue("*/*", forHTTPHeaderField: "Accept")
        request.setValue("zh-CN,zh;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")
        request.setValue(SchoolDirectAPI.academicTimetableReferer, forHTTPHeaderField: "Referer")
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36", forHTTPHeaderField: "User-Agent")
        request.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        request.setValue(cookie, forHTTPHeaderField: "Cookie")

        request.httpBody = HTTPForm.data([
            ("xnm", xnm),
            ("xqm", try SchoolDirectAPI.academicTermCode(from: term)),
            ("queryModel.showCount", "100"),
            ("queryModel.currentPage", "1"),
        ])

        let (data, responseInfo) = try await NetworkService.perform(request: request, retryPolicy: .readOnly)
        guard let http = responseInfo as? HTTPURLResponse else { throw ExamQueryError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else { throw ExamQueryError.httpStatus(http.statusCode) }
        let response = try JSONDecoder().decode(DirectExamResponse.self, from: data)
        return response.items
    }

    func fetchExamsFromShishanyouni(
        username: String, encryptedPassword: String, xnm: String, xqm: String,
        mfa: ShishanyouniV3MFAProvider? = nil
    ) async throws -> [Exam] {
        guard !xnm.isEmpty, ["1", "2"].contains(xqm) else { throw ShishanyouniV3Error.invalidParameters }
        let data = try await backendSession.request(
            .exam, username: username, encryptedPassword: encryptedPassword,
            parameters: ["xnm": xnm, "xqm": xqm], mfa: mfa
        )
        let decoded = try JSONDecoder().decode(ShishanyouniExamResponse.self, from: data)
        guard decoded.isSuccess, let items = decoded.data else {
            throw ExamQueryError.apiError(decoded.msg)
        }
        return items.map(Exam.init(from:))
    }
}