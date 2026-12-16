import Foundation
import PDFKit
import Testing
import UIKit
@testable import shishanyouni

@Suite(.serialized)
struct GradeTranscriptAPITests
{
    @Test("只接受学校成绩单目录下的成功 PDF 地址")
    func validatesPDFLocation()
    {
        #expect(GradeTranscriptAPI.pdfURL(from: "/templete/scorePrint/test.pdf#成功")?.host == "jwgl.hzau.edu.cn")
        for response in [
            "/templete/scorePrint/test.pdf#失败",
            "http://evil.example/templete/scorePrint/test.pdf#成功",
            "//evil.example/templete/scorePrint/test.pdf#成功",
            "/templete/scorePrint/../other/test.pdf#成功",
            "/templete/scorePrint/%2e%2e/test.pdf#成功",
            "/templete/scorePrint/..%2Ftest.pdf#成功",
            "/templete/scorePrint/test.pdf?token=value#成功",
            "/templete/scorePrint/test.html#成功",
            "失败",
        ]
        {
            #expect(GradeTranscriptAPI.pdfURL(from: response) == nil)
        }
    }

    @Test("按页面请求顺序获取 PDF，不自动重复生成")
    func fetchesTranscript() async throws
    {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 20, height: 20)).image { _ in }
        let document = PDFDocument()
        document.insert(try #require(PDFPage(image: image)), at: 0)
        let pdf = try #require(document.dataRepresentation())
        TranscriptProtocol.configure(pdf: pdf)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [TranscriptProtocol.self]
        let api = GradeTranscriptAPI(configuration: configuration)

        let result = try await api.fetchPDF(cookie: "session=mock")
        #expect(result == pdf)
        #expect(TranscriptProtocol.paths == [
            "/bysxxcx/xscjzbdy_cxXscjzbdyIndex.html",
            "/bysxxcx/xscjzbdy_cxXsCount.html",
            "/bysxxcx/xscjzbdy_cxGswjlx.html",
            "/bysxxcx/xscjzbdy_dyList.html",
            "/templete/scorePrint/mock.pdf",
        ])
    }
}

/// 网络请求全部由本地假协议接管，不接触学校账号或成绩。
private final class TranscriptProtocol: URLProtocol, @unchecked Sendable
{
    private static let lock = NSLock()
    private static var requestedPaths: [String] = []
    private static var pdf = Data()

    static var paths: [String]
    {
        lock.lock(); defer { lock.unlock() }
        return requestedPaths
    }

    static func configure(pdf: Data)
    {
        lock.lock(); defer { lock.unlock() }
        requestedPaths = []
        self.pdf = pdf
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading()
    {
        guard let url = request.url else { return }
        Self.lock.lock()
        Self.requestedPaths.append(url.path)
        let pdf = Self.pdf
        Self.lock.unlock()
        let body: Data
        switch url.path
        {
        case "/bysxxcx/xscjzbdy_cxXsCount.html": body = Data("\"可打印\"".utf8)
        case "/bysxxcx/xscjzbdy_cxGswjlx.html": body = Data("\"pdf\"".utf8)
        case "/bysxxcx/xscjzbdy_dyList.html": body = Data("\"/templete/scorePrint/mock.pdf#成功\"".utf8)
        case "/templete/scorePrint/mock.pdf": body = pdf
        default: body = Data("<html></html>".utf8)
        }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
