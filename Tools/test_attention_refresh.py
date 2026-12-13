#!/usr/bin/env python3
"""Check inbox refresh routing on macOS, with a stub API and no simulator."""
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
APP = ROOT / "Sources/App/Navigation/RootShellView.swift"
SCREEN = ROOT / "Sources/Features/Inbox/AttentionScreen.swift"
STORE = ROOT / "Sources/Features/Inbox/AttentionInboxStore.swift"


class AttentionRefreshTests(unittest.TestCase):
    def test_views_have_no_periodic_inbox_load(self):
        self.assertNotIn("sleep(for: .seconds(60))", APP.read_text())
        self.assertNotIn("Task.sleep", SCREEN.read_text())
        self.assertIn("await inbox.load()", SCREEN.read_text())
        self.assertIn("await inboxStore.apply(event)", APP.read_text())

    def test_only_supported_signals_request_and_replay_once_during_load(self):
        scaffold = """
import Foundation
enum RealtimeEvent { case connected, roleChatLiveInterrupt(Int), chatNew, ping }
struct ApiAttention { var tickets: [ApiAttentionTicket] { [] } }
struct ApiAttentionTicket { let id: String; let kind: String; let createdDate: Date? }
struct AttentionTicketSection { let ids: [String]; func filter(_ keep: (ApiAttentionTicket) -> Bool) -> [ApiAttentionTicket] { [] } }
enum AttentionInboxPolicy {
    static func isExpired(kind: String, createdAt: Date?, now: Date) -> Bool { false }
    static func unreadCount(_ tickets: [ApiAttentionTicket], seen: Set<String>) -> Int { 0 }
    static func seenAfterViewing(_ tickets: [ApiAttentionTicket], seen: Set<String>, limit: Int) -> Set<String> { seen }
}
enum APIEndpoint { enum attention { static let list = "/api/attention" } }
enum Method { case get }
@MainActor final class APIClient {
    var count = 0
    var blocked: CheckedContinuation<Void, Never>?
    var pauseNext = false
    init() {}
    func request(_ method: Method, _ path: String) async throws -> ApiAttention {
        precondition(path == "/api/attention")
        count += 1
        if pauseNext {
            pauseNext = false
            await withCheckedContinuation { blocked = $0 }
        }
        return ApiAttention()
    }
}
"""
        scenario = """
@main struct Scenario {
    @MainActor static func main() async {
        let api = APIClient()
        let store = AttentionInboxStore(api: api)
        await store.apply(.ping)
        await store.apply(.chatNew)
        precondition(api.count == 0)
        await store.apply(.connected)
        precondition(api.count == 1)
        api.pauseNext = true
        let first = Task { await store.load() }
        while api.blocked == nil { await Task.yield() }
        await store.apply(.roleChatLiveInterrupt(1))
        await store.apply(.roleChatLiveInterrupt(2))
        precondition(api.count == 2)
        api.blocked?.resume()
        await first.value
        precondition(api.count == 3)
    }
}
"""
        with tempfile.TemporaryDirectory(prefix="attention-refresh-") as work:
            path = Path(work)
            (path / "Fixture.swift").write_text(scaffold + "\n" + STORE.read_text() + "\n" + scenario)
            subprocess.run(
                ["swiftc", "-swift-version", "6", "-parse-as-library", str(path / "Fixture.swift"),
                 "-o", str(path / "fixture")], check=True,
            )
            subprocess.run([str(path / "fixture")], check=True, timeout=10)


if __name__ == "__main__":
    unittest.main()
