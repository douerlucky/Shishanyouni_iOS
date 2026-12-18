import Foundation
import PDFKit

/// 按教务系统学生成绩总表页面的请求顺序生成 PDF；文件只保存在内存中。
final class GradeTranscriptAPI
{
    private let session: URLSession

    init(configuration: URLSessionConfiguration = .ephemeral)
    {
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: configuration, delegate: TranscriptRedirectDelegate(), delegateQueue: nil)
    }

    deinit { session.invalidateAndCancel() }

    func fetchPDF(cookie: String) async throws -> Data
    {
        guard !cookie.isEmpty else { throw GradeTranscriptError.sessionUnavailable }

        // 先访问页面，保持和网页相同的会话初始化顺序。
        _ = try await send(url: SchoolDirectAPI.transcriptReferer, cookie: cookie)

        // 学生角色使用空 ids：教务系统以当前会话确定本人。
        var fields: [(String, String)] = [
            ("gsdygx", "10504-zw-qccjd"), ("ids", ""),
            ("bdykcxzDms", ""), ("cytjkcxzDms", ""), ("cytjkclbDms", ""),
            ("cytjkcgsDms", ""), ("bjgbdykcxzDms", ""), ("bjgbdyxxkcxzDms", ""),
            ("djksxmDms", ""), ("cjbzmcDms", ""), ("zdyfsxmDms", ""),
            ("bdymaxcjbzmcDms", ""), ("cjdySzxs", "xdyzdyfsxm"),
        ]

        let eligibility = try await postString(SchoolDirectAPI.transcriptEligibilityURL, cookie: cookie, fields: fields)
        guard eligibility == "可打印" else { throw GradeTranscriptError.notEligible }

        let type = try await postString(SchoolDirectAPI.transcriptFileTypeURL, cookie: cookie, fields: fields)
        guard type.lowercased() == "pdf" else { throw GradeTranscriptError.unsupportedFormat }
        fields.append(("wjlx", type))

        // 生成操作不自动重试：网络中断时不能确认服务器是否已创建文件。
        let result = try await postString(SchoolDirectAPI.transcriptGenerateURL, cookie: cookie, fields: fields)
        guard let url = Self.pdfURL(from: result) else { throw GradeTranscriptError.generationFailed }
        let data = try await send(url: url.absoluteString, cookie: cookie)
        guard data.starts(with: Data("%PDF-".utf8)), PDFDocument(data: data) != nil else
        {
            throw GradeTranscriptError.invalidPDF
        }
        return data
    }

    /// 不信任服务器返回的任意 URL，避免将会话 Cookie 发给其他域名或其他路径。
    static func pdfURL(from result: String) -> URL?
    {
        let parts = result.components(separatedBy: "#")
        guard parts.count >= 2, parts[1] == "成功",
              let base = URL(string: SchoolDirectAPI.teachingSystemOrigin),
              let url = URL(string: parts[0], relativeTo: base)?.absoluteURL,
              url.scheme == base.scheme, url.host == base.host, url.port == base.port,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              url.path.hasPrefix(SchoolDirectAPI.transcriptPDFPathPrefix),
              !url.path.dropFirst(SchoolDirectAPI.transcriptPDFPathPrefix.count).contains("/"),
              url.pathExtension.lowercased() == "pdf"
        else { return nil }
        return url
    }

    private func postString(_ url: String, cookie: String, fields: [(String, String)]) async throws -> String
    {
        let data = try await send(url: url, cookie: cookie, fields: fields)
        guard let value = try? JSONDecoder().decode(String.self, from: data) else
        {
            throw GradeTranscriptError.invalidResponse
        }
        return value
    }

    private func send(url: String, cookie: String, fields: [(String, String)]? = nil) async throws -> Data
    {
        guard let address = URL(string: url) else { throw GradeTranscriptError.invalidResponse }
        var request = URLRequest(url: address)
        request.setValue(cookie, forHTTPHeaderField: "Cookie")
        request.setValue(SchoolDirectAPI.transcriptReferer, forHTTPHeaderField: "Referer")
        request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        if let fields
        {
            request.httpMethod = "POST"
            request.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
            request.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
            request.httpBody = fields.map { "\(Self.formEncode($0.0))=\(Self.formEncode($0.1))" }
                .joined(separator: "&").data(using: .utf8)
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw GradeTranscriptError.invalidResponse }
        guard http.statusCode == 200 else { throw GradeTranscriptError.httpStatus(http.statusCode) }
        if let text = String(data: data.prefix(4096), encoding: .utf8)?.lowercased(),
           text.contains("name=\"execution\"") || text.contains(SchoolDirectAPI.casLoginResponseMarker)
        {
            throw GradeTranscriptError.sessionUnavailable
        }
        return data
    }

    private static func formEncode(_ value: String) -> String
    {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}

private final class TranscriptRedirectDelegate: NSObject, URLSessionTaskDelegate
{
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void)
    {
        completionHandler(nil)
    }
}

enum GradeTranscriptError: LocalizedError
{
    case sessionUnavailable, invalidResponse, notEligible, unsupportedFormat, generationFailed, invalidPDF
    case httpStatus(Int)

    var errorDescription: String?
    {
        switch self
        {
        case .sessionUnavailable: return "教务系统会话不可用，请重新登录后再试。"
        case .invalidResponse: return "教务系统返回了无法识别的成绩单响应。"
        case .notEligible: return "教务系统未允许生成成绩单，请确认是否满足学校的打印条件。"
        case .unsupportedFormat: return "教务系统未返回 PDF 格式，暂时无法解析成绩单。"
        case .generationFailed: return "成绩单生成失败，请稍后重试。"
        case .invalidPDF: return "教务系统返回的文件不是有效的 PDF。"
        case let .httpStatus(code): return "教务系统请求失败（状态码 \(code)）。"
        }
    }
}
