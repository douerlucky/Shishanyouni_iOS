import SwiftUI
import WebKit

struct TeachingEvaluationBrowser: View
{
    let cookies: [HTTPCookie]
    let initialURL: String
    let manualLogin: Bool
    let onFinish: ([HTTPCookie]) -> Void
    @StateObject private var browser = EvaluationBrowserState()

    var body: some View
    {
        NavigationStack
        {
            VStack(spacing: 0)
            {
                if let error = browser.errorMessage
                {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                }
                EvaluationWebView(cookies: cookies, initialURL: initialURL, manualLogin: manualLogin, state: browser)
                    .overlay(alignment: .top)
                    {
                        if browser.isLoading { ProgressView().padding(8) }
                    }
            }
            .navigationTitle("教务评教")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar
            {
                ToolbarItem(placement: .cancellationAction)
                {
                    Button("返回网页", systemImage: "chevron.left") { browser.webView?.goBack() }
                        .labelStyle(.iconOnly)
                        .disabled(!browser.canGoBack || browser.isClosing)
                }
                ToolbarItem(placement: .confirmationAction)
                {
                    Button("完成") { browser.finish(onFinish) }
                        .disabled(browser.isClosing)
                }
            }
            .onDisappear { browser.webView?.stopLoading() }
        }
    }
}

@MainActor
private final class EvaluationBrowserState: ObservableObject
{
    let dataStore = WKWebsiteDataStore.nonPersistent()
    weak var webView: WKWebView?
    @Published var canGoBack = false
    @Published var isLoading = false
    @Published var isClosing = false
    @Published var errorMessage: String?

    func finish(_ onFinish: @escaping ([HTTPCookie]) -> Void)
    {
        guard !isClosing else { return }
        isClosing = true
        webView?.stopLoading()
        dataStore.httpCookieStore.getAllCookies { cookies in
            DispatchQueue.main.async { onFinish(cookies) }
        }
    }
}

private struct EvaluationWebView: UIViewRepresentable
{
    let cookies: [HTTPCookie]
    let initialURL: String
    let manualLogin: Bool
    @ObservedObject var state: EvaluationBrowserState

    func makeCoordinator() -> Coordinator { Coordinator(state: state, manualLogin: manualLogin) }

    func makeUIView(context: Context) -> WKWebView
    {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = state.dataStore
        let viewport = WKUserScript(
            source: """
            (function() {
                var viewport = document.querySelector('meta[name=viewport]');
                if (!viewport) {
                    viewport = document.createElement('meta');
                    viewport.name = 'viewport';
                    document.head.appendChild(viewport);
                }
                viewport.content = 'width=device-width, initial-scale=1.0, maximum-scale=5.0, user-scalable=yes';
            })();
            """,
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: true
        )
        configuration.userContentController.addUserScript(viewport)
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        state.webView = webView

        let group = DispatchGroup()
        for cookie in cookies
        {
            group.enter()
            state.dataStore.httpCookieStore.setCookie(cookie) { group.leave() }
        }
        group.notify(queue: .main) { [weak webView, weak state, initialURL] in
            guard let webView, let state, !state.isClosing,
                  let url = URL(string: initialURL) else { return }
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate
    {
        private let state: EvaluationBrowserState
        private let manualLogin: Bool
        private var openedEvaluationAfterLogin = false

        init(state: EvaluationBrowserState, manualLogin: Bool)
        {
            self.state = state
            self.manualLogin = manualLogin
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!)
        {
            state.isLoading = true
            state.errorMessage = nil
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!)
        {
            state.isLoading = false
            state.canGoBack = webView.canGoBack
            if manualLogin, !openedEvaluationAfterLogin,
               webView.url?.host == SchoolDirectAPI.teachingSystemHost,
               webView.url?.path.contains("index_initMenu") == true,
               let url = URL(string: SchoolDirectAPI.teachingEvaluationPageURL)
            {
                openedEvaluationAfterLogin = true
                webView.load(URLRequest(url: url))
            }
            else if !manualLogin && (webView.url?.path.contains(SchoolDirectAPI.teachingLoginPathPrefix) == true ||
                webView.url?.host == SchoolDirectAPI.casHost)
            {
                state.errorMessage = "教务会话可能已失效，请返回列表刷新后重试。"
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error)
        {
            show(error, webView: webView)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error)
        {
            show(error, webView: webView)
        }

        private func show(_ error: Error, webView: WKWebView)
        {
            state.isLoading = false
            state.canGoBack = webView.canGoBack
            if (error as NSError).code != NSURLErrorCancelled
            {
                state.errorMessage = "网页加载失败，\(error.localizedDescription)"
            }
        }

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView?
        {
            if navigationAction.targetFrame == nil { webView.load(navigationAction.request) }
            return nil
        }

        func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                     initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void)
        {
            guard let controller = presenter(for: webView) else { completionHandler(); return }
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in completionHandler() })
            controller.present(alert, animated: true)
        }

        func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                     initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void)
        {
            guard let controller = presenter(for: webView) else { completionHandler(false); return }
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(false) })
            alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in completionHandler(true) })
            controller.present(alert, animated: true)
        }

        func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String,
                     defaultText: String?, initiatedByFrame frame: WKFrameInfo,
                     completionHandler: @escaping (String?) -> Void)
        {
            guard let controller = presenter(for: webView) else { completionHandler(nil); return }
            let alert = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
            alert.addTextField { $0.text = defaultText }
            alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(nil) })
            alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in
                completionHandler(alert.textFields?.first?.text)
            })
            controller.present(alert, animated: true)
        }

        private func presenter(for webView: WKWebView) -> UIViewController?
        {
            var responder: UIResponder? = webView
            while let current = responder
            {
                if var controller = current as? UIViewController
                {
                    while let presented = controller.presentedViewController { controller = presented }
                    return controller
                }
                responder = current.next
            }
            return nil
        }
    }
}
