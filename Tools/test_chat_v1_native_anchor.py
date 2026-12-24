#!/usr/bin/env python3
"""Exercise real SwiftUI layout with synthetic rows, without building TaskFlow.

Requires macOS 26+ and its SwiftUI compiler. An off-screen native window
uses the actual scroll modifier chain and ChatV1TurnAnchor. No server,
network, simulator, user history, or application installation is involved.
"""
from pathlib import Path
import subprocess
import os
import tempfile

ROOT = Path(__file__).resolve().parents[1]
src = (ROOT / "Sources/Features/ChatV1/ChatV1ChatScreen.swift").read_text()
start = src.index("    private func scrollableFeed(")
end = src.index("    private var feedEndMarker", start)
section = src[start:end]
a = section.index("                ForEach(feedProjection.rows)")
b = section.index("                    .background {", a)
section = section[:a] + """                ForEach(rows) { row in
                    Text(row.messageID)
                        .frame(height: row.messageID.hasPrefix("history") ? CGFloat(30 + (Int(row.messageID.split(separator: "-").last ?? "0") ?? 0) % 4 * 19) : 44)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background {
                            if row.messageID == "saved" {
                                Color.clear.onGeometryChange(for: CGFloat.self) {
                                    $0.frame(in: .scrollView(axis: .vertical)).minY.rounded()
                                } action: { actualTop = $0 }
                            }
                        }
""" + section[b:]
a = section.index("                if feedReadFailed")
b = section.index("                VStack(spacing: 0)", a)
section = section[:a] + section[b:]
a = section.index("        .environment(")
b = section.index("        .defaultScrollAnchor", a)
section = section[:a] + section[b:]
# Exercise a real distant lazy row, then the production down action.
section = section.replace("        .task(id: scrollDownTick)", """        .task(id: testTopTick) {
            guard testTopTick > 0 else { return }
            turnAnchor.detachForUserScroll()
            scrollFollower.userScrollBegan()
            reader.scrollTo("history-0", anchor: .top)
        }
        .task(id: scrollDownTick)""")
# These display helpers have no network dependency other than pagination,
# which the stand stubs. Keep the actual follower and marker implementation.
# Include marker, isNearBottom, followSample, keepFeedTailOnPanelChange,
# and moveToFeedBookmark; stop at next declaration after the latter.
last = src.index("    private func moveToFeedBookmark(", end)
close = src.index("\n    }", last) + len("\n    }")
helpers = src[end:close]
harness = r"""
import SwiftUI
import AppKit
private enum TFSpacing { static let lg: CGFloat = 16; static let screenHorizontal: CGFloat = 12 }
struct Harness: View {
    struct Row: Identifiable { let messageID: String; var id: String { messageID } }
    @State private var rows = (0..<35).map { Row(messageID: "history-\($0)") }
    @State private var composerHeight: CGFloat = 110
    @State private var actualTop: CGFloat = -999
    @State private var turnAnchor = ChatV1TurnAnchor()
    @State private var scrollFollower = ChatV1ScrollFollower()
    @State private var scrollDownTick = 0
    @State private var testTopTick = 0
    @State private var followScrollTick = 0
    @State private var endMarkerVisible = false
    @State private var isNearBottomByGeometry = true
    @State private var composerAccessoriesHeight: CGFloat = 0
    @State private var lastAccessoriesHeight: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    private static let feedContentSpace = "chat-v1-feed-content"
    private static let feedEndID = "chat-v1-feed-end"
    func loadOlderPage() async {}
    var body: some View {
        ScrollViewReader(content: scrollableFeed)
            .safeAreaBar(edge: .bottom, spacing: 0) { Color.gray.frame(height: composerHeight) }
            .safeAreaBar(edge: .top, spacing: 0) { Color.gray.frame(height: 50) }
            .task {
                try? await Task.sleep(for: .milliseconds(500))
                scrollFollower.resume()
                turnAnchor.begin("draft")
                rows.append(.init(messageID: "draft"))
                turnAnchor.requestPositionIfPresent(true)
                try? await Task.sleep(for: .milliseconds(70))
                turnAnchor.accept(localID: "draft", savedID: "saved", queued: false)
                rows[rows.count - 1] = .init(messageID: "saved")
                turnAnchor.requestPositionIfPresent(true)
                composerHeight = 65
                try? await Task.sleep(for: .milliseconds(850))
                let first = abs(actualTop) <= 6 && turnAnchor.positionRequest == nil && turnAnchor.spacerHeight > 0
                print("After receipt and panel resize: top=\(actualTop), reserve=\(turnAnchor.spacerHeight)")
                rows.append(.init(messageID: "short-response"))
                try? await Task.sleep(for: .milliseconds(350))
                let second = abs(actualTop) <= 6 && turnAnchor.spacerHeight > 0
                print("After short reply: top=\(actualTop), reserve=\(turnAnchor.spacerHeight)")
                testTopTick += 1
                try? await Task.sleep(for: .milliseconds(350))
                let manualAway = !isNearBottom
                scrollDownTick += 1
                try? await Task.sleep(for: .milliseconds(800))
                let down = isNearBottom && endMarkerVisible && turnAnchor.rowID == nil
                print("After down: manualAway=\(manualAway), marker=\(endMarkerVisible), anchorCleared=\(turnAnchor.rowID == nil)")
                rows.append(contentsOf: (0..<5).map { Row(messageID: "action-\($0)") })
                try? await Task.sleep(for: .milliseconds(450))
                let growth = isNearBottom && endMarkerVisible
                print("After growth: marker=\(endMarkerVisible), buttonHidden=\(isNearBottom)")
                fflush(stdout)
                exit(first && second && manualAway && down && growth ? 0 : 1)
            }
    }
"""
app = r"""
}
@main struct Run {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let window = NSWindow(contentRect: NSRect(x: -2000, y: -2000, width: 390, height: 670),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.setFrameOrigin(NSPoint(x: -2000, y: -2000))
        window.alphaValue = 0.01
        window.contentView = NSHostingView(rootView: Harness())
        window.orderBack(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { print("FAIL stand timeout"); exit(2) }
        app.run()
        withExtendedLifetime(window) {}
    }
}
"""
with tempfile.TemporaryDirectory(prefix="v1-native-anchor-") as tmp:
    path = Path(tmp) / "Stand.swift"
    path.write_text(harness + section + helpers + app)
    binary = path.parent / "stand"
    env = dict(os.environ)
    env.pop("SDKROOT", None)  # /usr/bin/python3 may select the CLT SDK.
    subprocess.run(["xcrun", "--sdk", "macosx", "swiftc", "-parse-as-library",
                    str(ROOT / "Sources/Chat/Feed/ChatV1ScrollFollower.swift"),
                    str(path), "-o", str(binary)], check=True, env=env)
    subprocess.run([str(binary)], check=True, timeout=12)
