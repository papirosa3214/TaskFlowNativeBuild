import Foundation
import SwiftUI
import WebKit

enum KnowledgeHTMLPresentation {
    static func isHTML(filename: String?) -> Bool {
        guard let filename else { return false }
        let ext = (filename as NSString).pathExtension.lowercased()
        return ext == "html" || ext == "htm"
    }

    /// The only remote data provided to WebKit is the file body. It has no
    /// bridge, scripts, external resources, forms or external navigation.
    static func page(_ source: String) -> String {
        let withoutDocType = source.replacingOccurrences(
            of: #"(?i)^\s*<!doctype\s+html[^>]*>"#, with: "", options: .regularExpression
        )
        return """
        <!doctype html>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; img-src data:; font-src data:; form-action 'none'; base-uri 'none'">
        """ + "\n" + withoutDocType
    }

    static let blockedResources = #"[{"trigger":{"url-filter":"^(https?|ftp|file|wss?):"},"action":{"type":"block"}}]"#
}

struct KnowledgeHTMLPreview: View {
    let source: String
    @State private var unavailable = false

    var body: some View {
        if unavailable || source.utf8.count > 1_000_000 {
            TFEmptyState(icon: "doc.richtext", text: "Предпросмотр недоступен",
                         description: "Исходник можно скопировать через меню документа.")
        } else {
            StaticHTMLWebView(source: source, onFailure: { unavailable = true })
                .id(source)
        }
    }
}

private struct StaticHTMLWebView: UIViewRepresentable {
    let source: String
    let onFailure: @MainActor () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFailure: onFailure) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.backgroundColor = .clear
        let page = KnowledgeHTMLPresentation.page(source)
        WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "TaskFlow.Knowledge.OfflinePreview.v1",
            encodedContentRuleList: KnowledgeHTMLPresentation.blockedResources
        ) { [weak view] rules, _ in
            guard let view else { return }
            guard let rules else { onFailure(); return }
            view.configuration.userContentController.add(rules)
            view.loadHTMLString(page, baseURL: nil)
        }
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        private var loaded = false
        let onFailure: @MainActor () -> Void

        init(onFailure: @escaping @MainActor () -> Void) { self.onFailure = onFailure }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
            guard (error as NSError).code != NSURLErrorCancelled else { return }
            onFailure()
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard !loaded, navigationAction.navigationType == .other,
                  navigationAction.targetFrame?.isMainFrame != false,
                  navigationAction.request.url?.absoluteString == "about:blank" else {
                decisionHandler(.cancel)
                return
            }
            loaded = true
            decisionHandler(.allow)
        }
    }
}
