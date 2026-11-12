//
//  WebView.swift
//  shishanyouni
//
//  Created by douer_lucky on 2026/2/5.
//
import SwiftUI
import WebKit

struct WebView: UIViewRepresentable
{
    let url: URL
    @Binding var webViewRef: WKWebView?

    func makeUIView(context: Context) -> WKWebView
    {
        let web = WKWebView(frame: .zero)
        web.navigationDelegate = context.coordinator
        webViewRef = web
        web.load(URLRequest(url: url))
        return web
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, WKNavigationDelegate
    {
        // 只跳一次，避免循环跳转
        private var didOpenJWGL = false

        // 你要“种 Cookie”的 jwgl 页面（随便一个 jwgl 页面都行）
        private let gradePage = URL(string: SchoolDirectAPI.teachingSystemSSOURL)!

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!)
        {
            // 登录成功后只打开一次教务系统页面以建立会话。
            if !didOpenJWGL,
               let host = webView.url?.host,
               host.contains(SchoolDirectAPI.portalHost),
               webView.url?.absoluteString.contains("/main.html") == true
            {
                didOpenJWGL = true
                print("✅ Portal main loaded. Now open jwgl once to get JSESSIONID...")

                webView.load(URLRequest(url: gradePage))
            }
        }
    }
}
