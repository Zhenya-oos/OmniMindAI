import SwiftUI
import WebKit

struct CodeRunButton: View {
    let entries:[OmniCode.Entry]
    let path:String
    var compact = false
    @State private var running = false
    var body: some View {
        if CodeSite.canRun(path) {
            Button { running = true } label: {
                if compact { Image(systemName:"play.fill") }
                else { Label("Запустить",systemImage:"play.fill") }
            }
            .accessibilityLabel("Запустить в веб-просмотре")
            .fullScreenCover(isPresented:$running) {
                CodeWebScreen(entries:entries,path:path)
            }
        }
    }

}

struct CodeWebScreen: View {
    let entries:[OmniCode.Entry]
    let path:String
    @Environment(\.dismiss) private var dismiss
    @State private var session = UUID()
    @State private var failure:String?
    var body: some View {
        NavigationStack {
            Group {
                if let failure {
                    ContentUnavailableView("Не удалось открыть",systemImage:"exclamationmark.triangle",description:Text(failure))
                } else {
                    CodeWebSurface(entries:entries,path:path,error:$failure).id(session)
                }
            }
            .navigationTitle((path as NSString).lastPathComponent)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("Закрыть") { dismiss() } }
                ToolbarItem(placement:.primaryAction) {
                    Button { failure = nil; session = UUID() } label: { Image(systemName:"arrow.clockwise") }
                    .accessibilityLabel("Перезапустить")
                }
                ToolbarItem(placement:.bottomBar) {
                    Label("Локальный просмотр · внешние ресурсы отключены",systemImage:"network.slash")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

// No file:// access, native script bridge, shared website data, or model-driven auto-launch.
// WebKit can request only the resources supplied for this particular preview.
private struct CodeWebSurface: UIViewRepresentable {
    let entries:[OmniCode.Entry]
    let path:String
    @Binding var error:String?
    func makeCoordinator() -> Loader { Loader(entries,path,$error) }
    func makeUIView(context:Context) -> WKWebView {
        let loader = context.coordinator
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.allowsInlineMediaPlayback = true
        config.setURLSchemeHandler(loader,forURLScheme:"omni-local")
        let browser = WKWebView(frame:.zero,configuration:config)
        browser.navigationDelegate = loader
        browser.uiDelegate = loader
        browser.allowsLinkPreview = false
        browser.scrollView.contentInsetAdjustmentBehavior = .never
        // WebKit content filters do not support alternation. Compile a separate prefix for each scheme.
        let rules = #"[{"trigger":{"url-filter":"^http:"},"action":{"type":"block"}},{"trigger":{"url-filter":"^https:"},"action":{"type":"block"}},{"trigger":{"url-filter":"^ws:"},"action":{"type":"block"}},{"trigger":{"url-filter":"^wss:"},"action":{"type":"block"}},{"trigger":{"url-filter":"^ftp:"},"action":{"type":"block"}},{"trigger":{"url-filter":"^file:"},"action":{"type":"block"}}]"#
        WKContentRuleListStore.default().compileContentRuleList(forIdentifier:"omni-code-local-1",encodedContentRuleList:rules) { [weak browser,weak loader] list,_ in
            guard let browser, let loader, loader.active else { return }
            guard let list, let address = loader.address else {
                loader.error.wrappedValue = "Загрузка локального просмотра недоступна."
                return
            }
            browser.configuration.userContentController.add(list)
            browser.load(URLRequest(url:address))
        }
        return browser
    }
    func updateUIView(_ uiView: WKWebView, context:Context) {}
    static func dismantleUIView(_ uiView:WKWebView, coordinator:Loader) {
        coordinator.active = false
        uiView.stopLoading()
        uiView.navigationDelegate = nil
        uiView.uiDelegate = nil
    }
    @MainActor final class Loader:NSObject,WKURLSchemeHandler,WKNavigationDelegate,WKUIDelegate {
        private let files:[String:Data]
        let address:URL?
        var active = true
        let error:Binding<String?>
        init(_ entries:[OmniCode.Entry], _ path:String, _ error:Binding<String?>) {
            self.error = error
            let site = CodeSite(entries,path)
            address = site.address
            files = site.files
            super.init()
        }
        func webView(_ webView:WKWebView,start urlSchemeTask:WKURLSchemeTask) {
            guard active, let url = urlSchemeTask.request.url, url.host == "project",
                  let data = files[String(url.path.dropFirst())],
                  let mime = CodeSite.types[url.pathExtension.lowercased()] else {
                urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist))
                return
            }
            let headers = ["Content-Type":mime.hasPrefix("text/") ? mime + "; charset=utf-8" : mime,"Content-Security-Policy":CodeSite.policy,"X-Content-Type-Options":"nosniff","Cache-Control":"no-store","Access-Control-Allow-Origin":"*"]
            guard let response = HTTPURLResponse(url:url,statusCode:200,httpVersion:"HTTP/1.1",headerFields:headers) else {
                urlSchemeTask.didFailWithError(URLError(.badServerResponse)); return
            }
            urlSchemeTask.didReceive(response)
            urlSchemeTask.didReceive(data)
            urlSchemeTask.didFinish()
        }
        func webView(_ webView:WKWebView,stop urlSchemeTask:WKURLSchemeTask) {}
        func webView(_ webView:WKWebView, decidePolicyFor action:WKNavigationAction,
                     decisionHandler:@escaping (WKNavigationActionPolicy)->Void) {
            guard active, action.targetFrame?.isMainFrame == true, let url = action.request.url,
                  url.scheme == "omni-local",url.host == "project",
                  ["htm","html"].contains(url.pathExtension.lowercased()), !action.shouldPerformDownload else {
                decisionHandler(.cancel); return
            }
            decisionHandler(.allow)
        }
        func webView(_ webView:WKWebView,requestMediaCapturePermissionFor origin:WKSecurityOrigin,
                     initiatedByFrame frame:WKFrameInfo,type:WKMediaCaptureType,
                     decisionHandler:@escaping (WKPermissionDecision)->Void) { decisionHandler(.deny) }
        func webView(_ webView:WKWebView,didFailProvisionalNavigation navigation:WKNavigation!,withError failure:Error) {
            if active && (failure as NSError).code != NSURLErrorCancelled { error.wrappedValue = failure.localizedDescription }
        }
        func webViewWebContentProcessDidTerminate(_ webView:WKWebView) {
            if active { error.wrappedValue = "Веб-процесс остановлен. Можно перезапустить просмотр." }
        }
    }
}
