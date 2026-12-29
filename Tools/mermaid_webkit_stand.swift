// Host-only renderer smoke. Run via Tools/test_mermaid_render_policy.py --webkit.
// No simulator, camera, application install, or real user content.
import Foundation
import AppKit
import WebKit

@MainActor final class Harness: NSObject, WKNavigationDelegate {
    var done = false
    var failures = 0
    var view: WKWebView!
    let sourceDir = CommandLine.arguments[1]
    let shellPath = CommandLine.arguments[2]
    let cases: [(String,String)] = [
        ("flowchart TD\nA[Вопрос]-->B[Ответ]", "flowchart"),
        ("sequenceDiagram\nAlice->>Bob: Hello\nBob-->>Alice: Hello", "sequence"),
        ("gantt\ntitle Example\ndateFormat YYYY-MM-DD\nsection Phase\nTask :a1, 2026-01-01, 3d", "gantt"),
        ("pie title Share\n\"Cats\": 3\n\"Dogs\": 2", "pie"),
        ("timeline\ntitle History\n2026 : start : finish", "timeline")
    ]
    func start() throws {
        let c = WKWebViewConfiguration(); c.websiteDataStore = .nonPersistent()
        let js = try String(contentsOfFile: sourceDir + "/mermaid.min.js", encoding: .utf8) + "\n" + String(contentsOfFile: sourceDir + "/renderer.js", encoding: .utf8)
        c.userContentController.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient))
        view = WKWebView(frame: CGRect(x: 0,y: 0,width: 360,height: 360), configuration:c)
        view.navigationDelegate = self
        view.loadHTMLString(try String(contentsOfFile: shellPath, encoding: .utf8),baseURL:nil)
    }
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        print("navigation=\(action.request.url?.absoluteString ?? "nil") main=\(action.targetFrame?.isMainFrame ?? false) type=\(action.navigationType.rawValue)")
        return action.request.url?.absoluteString == "about:blank" && action.targetFrame?.isMainFrame == true ? .allow : .cancel
    }
    func webView(_ webView: WKWebView,didFinish navigation: WKNavigation!) {
        Task { @MainActor in
            for (source,name) in cases + [(cases[0].0, "dark flowchart")] {
                do {
                    let value = try await webView.callAsyncJavaScript("return await taskflowRenderMermaid(source, dark)",arguments:["source":source,"dark":name.hasPrefix("dark")], in:nil,contentWorld:.defaultClient)
                    let details = try await webView.callAsyncJavaScript("const svg=document.querySelector('#diagram svg');return {hasSVG:!!svg, text:svg?.textContent?.length || 0, texts:svg?.querySelectorAll('text')?.length || 0, foreignObjects:svg?.querySelectorAll('foreignObject')?.length || 0, width:svg?.getAttribute('viewBox') || ''};",arguments:[:], in:nil,contentWorld:.defaultClient)
                    print("PASS \(name) ratio \(String(describing:value)): \(String(describing:details))")
                    if (details as? [String:Any])?["hasSVG"] as? Bool != true ||
                        ((details as? [String:Any])?["texts"] as? Int ?? 0) < 1 { failures += 1 }
                } catch { failures += 1; print("FAIL \(name) \(error)") }
            }
            // malformed, attempt JS override, remote image source; no native bridge.
            for source in ["not a mermaid diagram", "%%{init:{securityLevel:'loose'}}%%\nflowchart TD\nA-->B"] {
                do { _ = try await webView.callAsyncJavaScript("return await taskflowRenderMermaid(source, false)",arguments:["source":source],in:nil,contentWorld:.defaultClient); failures += 1; print("FAIL rejected source was rendered") }
                catch { print("PASS rejected source") }
            }
            // The same CSP used on iOS disallows all network connections. This
            // is a reserved synthetic domain; successful fetch would fail the smoke.
            do {
                let blocked = try await webView.callAsyncJavaScript("try { await fetch('https://example.invalid/'); return false; } catch { return true; }", arguments: [:], in: nil, contentWorld: .defaultClient)
                if blocked as? Bool != true { failures += 1; print("FAIL network was allowed") }
                else { print("PASS network rejected") }
            } catch { failures += 1; print("FAIL network check: \(error)") }
            done = true
        }
    }
}
@main struct Main {
    @MainActor static func main() throws {
        let _ = NSApplication.shared
        let harness = Harness(); try harness.start()
        let deadline = Date().addingTimeInterval(30)
        while !harness.done && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        if !harness.done { print("FAIL timeout"); exit(2) }
        exit(harness.failures == 0 ? 0 : 1)
    }
}
