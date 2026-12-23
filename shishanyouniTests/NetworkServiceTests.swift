import Foundation
import Testing
@testable import shishanyouni

@Suite(.serialized)
struct NetworkServiceTests
{
    @Test("只重试指定的 URL 网络错误，不重试其他错误或取消")
    func retryOnlyURLErrors() async throws
    {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [NetworkErrorProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }

        for (path, domain, code, attempts) in [
            ("other", "FakeBusiness", NSURLErrorTimedOut, 1),
            ("cancelled", NSURLErrorDomain, NSURLErrorCancelled, 1),
            ("offline", NSURLErrorDomain, NSURLErrorNotConnectedToInternet, 1),
            ("timeout", NSURLErrorDomain, NSURLErrorTimedOut, 2),
        ]
        {
            NetworkErrorProtocol.reset()
            let url = try #require(URL(string: "https://test.invalid/\(path)"))
            let policy = RetryPolicy(maxRetries: 1, baseDelay: 0, maxJitter: 0, totalDeadline: 5)
            do
            {
                _ = try await NetworkService.perform(
                    with: session, request: URLRequest(url: url), retryPolicy: policy
                )
                Issue.record("模拟请求应失败")
            }
            catch
            {
                let error = error as NSError
                #expect(error.domain == domain)
                #expect(error.code == code)
            }
            #expect(NetworkErrorProtocol.requestCount == attempts)
        }
    }
}

/// 所有请求由本地协议接管，测试不会访问网络。
private final class NetworkErrorProtocol: URLProtocol, @unchecked Sendable
{
    private static let lock = NSLock()
    private static var count = 0

    static var requestCount: Int
    {
        lock.lock(); defer { lock.unlock() }
        return count
    }

    static func reset()
    {
        lock.lock(); defer { lock.unlock() }
        count = 0
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading()
    {
        Self.lock.lock(); Self.count += 1; Self.lock.unlock()
        let path = request.url?.path
        let domain = path == "/other" ? "FakeBusiness" : NSURLErrorDomain
        let code: Int
        switch path
        {
        case "/cancelled": code = NSURLErrorCancelled
        case "/offline": code = NSURLErrorNotConnectedToInternet
        default: code = NSURLErrorTimedOut
        }
        client?.urlProtocol(self, didFailWithError: NSError(domain: domain, code: code))
    }

    override func stopLoading() {}
}
