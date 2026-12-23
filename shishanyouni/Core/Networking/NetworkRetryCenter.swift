//
//  NetworkRetryCenter.swift
//  shishanyouni
//

import Foundation
import Observation

/// 网络重试状态的 UI 观察点。
/// `NetworkService` 在退避等待前写入，成功 / 失败 / 取消后清除；
/// App 根视图用 `networkRetryBanner()` 挂一次 `NetworkRetryBanner` 即可看到提示。
@MainActor
@Observable
final class NetworkRetryCenter
{
    static let shared = NetworkRetryCenter()

    struct Retry: Equatable, Identifiable, Sendable
    {
        let id: UUID
        /// 第几次重试（1 起）。
        let attempt: Int
        let maxRetries: Int
        let delay: TimeInterval
        let startedAt: Date
    }

    private(set) var activeRetries: [Retry] = []

    /// 当前展示的那一条重试状态：优先重试次数更大的，其次取最近开始的。
    var currentRetry: Retry?
    {
        activeRetries.max { lhs, rhs in
            if lhs.attempt != rhs.attempt { return lhs.attempt < rhs.attempt }
            return lhs.startedAt < rhs.startedAt
        }
    }

    var isRetrying: Bool { !activeRetries.isEmpty }

    var message: String?
    {
        guard let retry = currentRetry else { return nil }
        return "网络较差，正在第 \(retry.attempt) 次重试…"
    }

    func beginRetry(token: UUID, attempt: Int, maxRetries: Int, delay: TimeInterval)
    {
        let retry = Retry(
            id: token, attempt: attempt, maxRetries: maxRetries,
            delay: delay, startedAt: Date()
        )
        if let index = activeRetries.firstIndex(where: { $0.id == token })
        {
            activeRetries[index] = retry
        }
        else
        {
            activeRetries.append(retry)
        }
    }

    func endRetry(token: UUID)
    {
        activeRetries.removeAll { $0.id == token }
    }

    /// 测试或根视图切换时清空残留状态。
    func reset()
    {
        activeRetries.removeAll()
    }
}
