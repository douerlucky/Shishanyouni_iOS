//
//  NetworkRetryBanner.swift
//  shishanyouni
//

import SwiftUI

/// 顶部轻提示：请求正在自动重试时显示「网络较差，正在第 N 次重试…」。
/// 在 App 根视图调用 `.networkRetryBanner()` 挂一次即可。
struct NetworkRetryBanner: View
{
    @State private var center = NetworkRetryCenter.shared

    var body: some View
    {
        Group
        {
            if let retry = center.currentRetry
            {
                HStack(spacing: 8)
                {
                    ProgressView()
                        .controlSize(.small)
                    Text("网络较差，正在第 \(retry.attempt) 次重试…")
                        .font(.footnote.weight(.medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(.regularMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(.primary.opacity(0.08), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
                .padding(.top, 8)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("网络较差，正在第 \(retry.attempt) 次重试")
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: center.currentRetry)
    }
}

extension View
{
    /// 在页面顶部展示网络重试状态；在 App 根视图调用一次即可。
    func networkRetryBanner() -> some View
    {
        overlay(alignment: .top)
        {
            NetworkRetryBanner()
                .allowsHitTesting(false)
        }
    }
}
