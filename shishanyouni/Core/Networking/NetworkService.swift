//
//  NetworkService.swift
//  shishanyouni
//

import Foundation

/// 一次网络请求的重试预算。
///
/// 重试只对显式声明为可重试的请求生效：`perform(request:)` 未传策略时按 HTTP method 推导，
/// 只读的 GET / HEAD / OPTIONS 沿用原来的重试次数，POST / PUT / DELETE 等可能产生副作用的请求默认 0 重试。
/// 只读的 POST 查询接口必须显式传 `.readOnly` 才会重试。
struct RetryPolicy: Equatable, Sendable
{
    /// 重试次数（不含首次请求）。
    let maxRetries: Int
    /// 第 1 次重试前的退避；之后每次翻倍。
    let baseDelay: TimeInterval
    /// 每次退避额外叠加的随机抖动上限，避免并发请求同时重试。
    let maxJitter: TimeInterval
    /// 从开始请求到最终成功/失败的总预算（含每次请求、退避与抖动）。
    let totalDeadline: TimeInterval

    init(
        maxRetries: Int,
        baseDelay: TimeInterval = NetworkService.baseRetryDelay,
        maxJitter: TimeInterval = NetworkService.retryJitter,
        totalDeadline: TimeInterval = NetworkService.defaultTotalDeadline
    )
    {
        self.maxRetries = max(0, maxRetries)
        self.baseDelay = max(0, baseDelay)
        self.maxJitter = max(0, maxJitter)
        self.totalDeadline = max(0, totalDeadline)
    }

    /// 不重试：写入 / 非幂等请求的默认值。预算与退避都为 0。
    static let none = RetryPolicy(maxRetries: 0, baseDelay: 0, maxJitter: 0)

    /// 只读接口的显式 opt-in（沿用原来的 3 次重试）。
    static let readOnly = RetryPolicy(maxRetries: NetworkService.maxRetries)

    /// 未显式传策略时的保守默认：只有 GET / HEAD / OPTIONS 才允许重试。
    static func defaultPolicy(for request: URLRequest) -> RetryPolicy
    {
        switch request.httpMethod?.uppercased() ?? "GET"
        {
        case "GET", "HEAD", "OPTIONS":
            return .readOnly
        default:
            return .none
        }
    }

    /// 第 `attempt` 次重试（0 起）前的基准退避，未含随机抖动。
    func baseDelay(forAttempt attempt: Int) -> TimeInterval
    {
        baseDelay * pow(2.0, Double(max(0, attempt)))
    }
}

enum NetworkService
{
    static let defaultTimeout: TimeInterval = 30
    static let maxRetries = 3
    static let baseRetryDelay: TimeInterval = 1.0
    static let retryJitter: TimeInterval = 0.5
    /// 单次 `perform` 的总时长预算：无论重试多少次，都不会超过约 45 秒。
    static let defaultTotalDeadline: TimeInterval = 45

    /// 失败后可安全重试的错误。明确断网 / 无数据权限等需要用户处理的错误不重试。
    static func isRetryable(_ error: Error) -> Bool
    {
        let nsError = error as NSError
        guard nsError.domain == NSURLErrorDomain else
        {
            return false
        }

        switch nsError.code
        {
        case NSURLErrorTimedOut,
             NSURLErrorCannotFindHost,
             NSURLErrorCannotConnectToHost,
             NSURLErrorNetworkConnectionLost,
             NSURLErrorDNSLookupFailed,
             NSURLErrorSecureConnectionFailed,
             NSURLErrorCannotLoadFromNetwork:
            return true
        default:
            return false
        }
    }

    /// 执行请求。
    ///
    /// 兼容旧调用：`retries` 仍按旧语义生效（显式传 0 表示不重试）。
    /// 新调用建议传 `retryPolicy`：只读请求显式 `.readOnly`，写入请求用默认的 `.none`。
    /// 总时长由 `RetryPolicy.totalDeadline` 封顶（默认 45 秒）；任务取消会立即中止并清理重试状态。
    static func perform(
        with session: URLSession = .shared,
        request: URLRequest,
        retries: Int? = nil,
        timeout: TimeInterval = defaultTimeout,
        retryPolicy: RetryPolicy? = nil
    ) async throws -> (Data, URLResponse)
    {
        let policy: RetryPolicy
        if let retryPolicy
        {
            policy = retryPolicy
        }
        else if let retries
        {
            policy = RetryPolicy(maxRetries: retries)
        }
        else
        {
            policy = RetryPolicy.defaultPolicy(for: request)
        }

        let token = UUID()
        do
        {
            let result = try await performAttempts(
                with: session, request: request, policy: policy, timeout: timeout, token: token
            )
            await endRetry(token: token)
            return result
        }
        catch
        {
            await endRetry(token: token)
            throw error
        }
    }

    private static func performAttempts(
        with session: URLSession,
        request: URLRequest,
        policy: RetryPolicy,
        timeout: TimeInterval,
        token: UUID
    ) async throws -> (Data, URLResponse)
    {
        var mutableRequest = request
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(policy.totalDeadline))
        let perAttemptTimeout = timeout > 0 ? timeout : defaultTimeout
        var lastError: Error?

        for attempt in 0 ... policy.maxRetries
        {
            try Task.checkCancellation()

            let remaining = deadline - clock.now
            guard remaining > .zero else { break }

            mutableRequest.timeoutInterval = min(perAttemptTimeout, remaining.timeInterval)

            do
            {
                return try await data(for: mutableRequest, with: session, deadline: deadline, clock: clock)
            }
            catch
            {
                lastError = error

                if Task.isCancelled { throw error }
                guard attempt < policy.maxRetries, isRetryable(error) else { throw error }

                let delay = policy.baseDelay(forAttempt: attempt)
                    + Double.random(in: 0 ... policy.maxJitter)
                let remainingAfterFailure = (deadline - clock.now).timeInterval
                // 剩余预算连一次退避都不够时直接失败，避免无意义的等待。
                guard remainingAfterFailure > delay else { throw error }

                await beginRetry(
                    token: token, attempt: attempt + 1, maxRetries: policy.maxRetries, delay: delay
                )

                try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            }
        }

        throw lastError ?? URLError(.timedOut)
    }

    /// 给一次 `data(for:)` 加上硬性 deadline：到点后用 `URLError.timedOut` 结束并取消底层请求。
    private static func data(
        for request: URLRequest,
        with session: URLSession,
        deadline: ContinuousClock.Instant,
        clock: ContinuousClock
    ) async throws -> (Data, URLResponse)
    {
        try await withThrowingTaskGroup(of: NetworkResponseBox.self) { group in
            group.addTask
            {
                let (data, response) = try await session.data(for: request)
                return NetworkResponseBox(data: data, response: response)
            }
            group.addTask
            {
                let remaining = deadline - clock.now
                if remaining > .zero
                {
                    try await Task.sleep(for: remaining)
                }
                throw URLError(.timedOut)
            }
            defer { group.cancelAll() }

            guard let box = try await group.next() else
            {
                throw URLError(.timedOut)
            }
            return (box.data, box.response)
        }
    }

    private static func beginRetry(
        token: UUID, attempt: Int, maxRetries: Int, delay: TimeInterval
    ) async
    {
        await NetworkRetryCenter.shared.beginRetry(
            token: token, attempt: attempt, maxRetries: maxRetries, delay: delay
        )
    }

    private static func endRetry(token: UUID) async
    {
        await NetworkRetryCenter.shared.endRetry(token: token)
    }
}

private extension Duration
{
    var timeInterval: TimeInterval
    {
        let parts = components
        return TimeInterval(parts.seconds) + TimeInterval(parts.attoseconds) / 1_000_000_000_000_000_000
    }
}

private struct NetworkResponseBox: @unchecked Sendable
{
    let data: Data
    let response: URLResponse
}