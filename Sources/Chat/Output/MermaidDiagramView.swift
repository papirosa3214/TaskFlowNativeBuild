import SwiftUI
import WebKit

/// Local, static visualisation of fenced Mermaid source. The chat and note
/// renderers use this same component. Source always stays available to copy.
struct MermaidDiagramView: View {
    let source: String
    @Environment(\.colorScheme) private var colorScheme
    @State private var width: CGFloat = 0
    @State private var aspect: Double = 0
    @State private var failed = false
    @State private var showingSource = false
    @State private var visible = false

    private var allowed: Bool {
        MermaidRenderPolicy.disposition(language: "mermaid", source: source, streaming: false) == .render
    }

    var body: some View {
        VStack(alignment: .leading, spacing: TFSpacing.xs) {
            if allowed && !failed {
                Group {
                    if visible {
                        MermaidWebDiagram(source: source, dark: colorScheme == .dark) { result in
                            switch result {
                            case .success(let ratio): aspect = ratio; failed = false
                            case .failure: failed = true
                            }
                        }
                    } else {
                        Color.clear.accessibilityHidden(true)
                    }
                }
                .frame(height: MermaidRenderPolicy.height(width: width, aspect: aspect))
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                .allowsHitTesting(false)
                .accessibilityLabel("Диаграмма Mermaid")
            } else {
                Text("Не удалось отобразить диаграмму. Исходник сохранён.")
                    .tfText(.meta)
                    .foregroundStyle(Color.tfSub)
            }
            if allowed && !failed {
                Button(showingSource ? "Скрыть исходник Mermaid" : "Исходник Mermaid") {
                    showingSource.toggle()
                }
                .tfText(.meta)
                .foregroundStyle(Color.tfSub)
                .buttonStyle(.plain)
            }
            if showingSource || !allowed || failed {
                ScrollView(.horizontal, showsIndicators: false) {
                    Text(verbatim: source)
                        .font(.tfChat(.mono, design: .monospaced))
                        .foregroundStyle(Color.tfText)
                        .textSelection(.enabled)
                        .padding(TFSpacing.sm)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(TFSpacing.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.tfCard, in: RoundedRectangle(cornerRadius: TFRadius.md))
        .onAppear { visible = true }
        .onDisappear { visible = false }
        .onChange(of: source) { _, _ in aspect = 0; failed = false; showingSource = false }
        .onChange(of: colorScheme) { _, _ in aspect = 0; failed = false }
        .accessibilityIdentifier("markdown.mermaid")
    }
}

/// A dedicated, non-persistent WebKit renderer, not ChatHTMLView: no command
/// bridge, navigation or network. Only this fixed local script can execute.
private struct MermaidWebDiagram: UIViewRepresentable {
    let source: String
    let dark: Bool
    var completed: (Result<Double, Error>) -> Void

    // No script tags or user payload in the document. The trusted bundled code
    // is injected into an isolated content world, and source is a JS argument.
    static let shell = """
    <!doctype html><html><head><meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'none'; style-src 'unsafe-inline'; img-src 'none'; connect-src 'none'; font-src 'none'; frame-src 'none'; object-src 'none'; base-uri 'none'; form-action 'none'">
    <style>html,body,#diagram { margin:0;padding:0;width:100%;height:100%;overflow:hidden;background:transparent; } #diagram { display:flex;align-items:center;justify-content:center; }</style>
    </head><body><main id="diagram"></main></body></html>
    """
    private static let trustedScript: String? = {
        guard let libraryURL = Bundle.main.url(forResource: "mermaid.min", withExtension: "js", subdirectory: "Mermaid"),
              let rendererURL = Bundle.main.url(forResource: "renderer", withExtension: "js", subdirectory: "Mermaid"),
              let library = try? String(contentsOf: libraryURL, encoding: .utf8),
              let renderer = try? String(contentsOf: rendererURL, encoding: .utf8) else { return nil }
        return library + "\n" + renderer
    }()

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        if let script = Self.trustedScript {
            configuration.userContentController.addUserScript(WKUserScript(
                source: script, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient))
        }
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.backgroundColor = .clear
        view.scrollView.isScrollEnabled = false
        view.navigationDelegate = context.coordinator
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        let coordinator = context.coordinator
        coordinator.completed = completed
        coordinator.update(view, source: source, dark: dark, hasScript: Self.trustedScript != nil)
    }

    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        coordinator.invalidate()
        view.stopLoading()
        view.navigationDelegate = nil
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        private var source: String?
        private var dark = false
        private var generation = 0
        private var navigation: WKNavigation?
        private var canStartShell = false
        private var renderTask: Task<Void, Never>?
        private var deadline: Task<Void, Never>?
        var completed: ((Result<Double, Error>) -> Void)?

        private enum RenderError: Error { case unavailable, invalid, timedOut }

        func update(_ view: WKWebView, source: String, dark: Bool, hasScript: Bool) {
            guard self.source != source || self.dark != dark else { return }
            invalidate()
            self.source = source
            self.dark = dark
            let expected = generation
            // Avoid binding mutation during UIViewRepresentable.updateUIView.
            guard hasScript else {
                Task { @MainActor [weak self] in
                    self?.finish(.failure(RenderError.unavailable), generation: expected)
                }
                return
            }
            canStartShell = true
            navigation = view.loadHTMLString(MermaidWebDiagram.shell, baseURL: nil)
            deadline = Task { @MainActor [weak self, weak view] in
                try? await Task.sleep(for: .seconds(8))
                guard !Task.isCancelled, let self else { return }
                view?.stopLoading()
                self.finish(.failure(RenderError.timedOut), generation: expected)
            }
        }

        func invalidate() {
            generation += 1
            navigation = nil
            canStartShell = false
            renderTask?.cancel(); renderTask = nil
            deadline?.cancel(); deadline = nil
        }

        private func finish(_ result: Result<Double, Error>, generation expected: Int) {
            guard expected == generation else { return }
            invalidate()
            completed?(result)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard navigation === self.navigation, let source else { return }
            let expected = generation
            renderTask = Task { @MainActor [weak self, weak webView] in
                guard let self, let webView else { return }
                do {
                    let value = try await webView.callAsyncJavaScript(
                        "return await taskflowRenderMermaid(source, dark)",
                        arguments: ["source": source, "dark": self.dark], in: nil, contentWorld: .defaultClient)
                    guard let ratio = value as? NSNumber, ratio.doubleValue.isFinite, ratio.doubleValue > 0 else {
                        throw RenderError.invalid
                    }
                    self.finish(.success(ratio.doubleValue), generation: expected)
                } catch {
                    self.finish(.failure(error), generation: expected)
                }
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
            if navigation === self.navigation { finish(.failure(error), generation: generation) }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
            if navigation === self.navigation { finish(.failure(error), generation: generation) }
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            finish(.failure(RenderError.unavailable), generation: generation)
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard canStartShell, action.targetFrame?.isMainFrame == true,
                  action.navigationType == .other, action.request.url?.absoluteString == "about:blank" else { return .cancel }
            canStartShell = false
            return .allow
        }
    }
}
