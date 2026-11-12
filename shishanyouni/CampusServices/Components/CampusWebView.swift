import SwiftUI
import WebKit

/// 校园公共网页共用的浏览容器；视图刷新时不重载正在浏览的网页。
struct CampusWebView: UIViewRepresentable
{
    let urlString: String

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView
    {
        let webView = WKWebView()
        webView.allowsBackForwardNavigationGestures = true
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context)
    {
        guard let url = URL(string: urlString), context.coordinator.loadedURL != url else { return }
        context.coordinator.loadedURL = url
        webView.load(URLRequest(url: url))
    }

    final class Coordinator
    {
        var loadedURL: URL?
    }
}
