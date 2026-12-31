#!/usr/bin/env python3
"""MAK-498: real Foundation projection regression; no simulator or live provider."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
policy = root / "Sources/Features/ChatV1/T3DelegationPresentation.swift"
core = root / "Packages/NewChatCore/Sources/NewChatCore"
fixture = r'''
import Foundation
import NewChatCore

func link(_ id: String, _ status: String, run: String? = "external-run") -> T3StepLink {
    var payload = ["hostId": "h", "threadId": "t", "providerInstanceId": "pi", "model": "m", "delegationId": id, "status": status]
    payload["runId"] = run
    return try! JSONDecoder().decode(T3StepLink.self, from: JSONEncoder().encode(payload))
}
func message(_ id: String, _ run: String, _ status: MessageStatusV1, _ links: [T3StepLink]) -> ChatMessageV1 {
    ChatMessageV1(conversationID: "parent", messageID: id, revision: 1, eventSeq: 1,
        role: .assistant, status: status, origin: MessageOriginV1(kind: .assistant, runID: run, inputMessageID: nil),
        blocks: links.enumerated().map { index, link in
            MessageBlockV1(blockID: String(index), type: "step", revision: 1, status: .complete,
                kind: .step(MessageStepV1(title: "delegate", state: "done", t3Link: link)))
        })
}
let history = message("old", "old-run", .complete, [link("stale", "running")])
let live = message("live", "parent-run", .streaming, [link("first", "running"), link("first", "completed"),
    link("second", "starting", run: nil), link("third", "waiting"), link("unknown", "unknown")])
assert(T3DelegationPresentation.activeLinks(in: [history, live]).map(\.delegationId) == ["second", "third"])
assert(T3DelegationPresentation.activeLinks(in: [history]).isEmpty)
assert(T3DelegationPresentation.activeLinks(in: [message("x", "r", .streaming, [link("a", "running"), link("a", "waiting")])]).map(\.status) == ["waiting"])
assert(!T3DelegationPresentation.isVisibleAction(thread: "t", run: nil, type: "command_execution", link: link("a", "running")))
assert(!T3DelegationPresentation.isVisibleAction(thread: "older", run: "external-run", type: "command_execution", link: link("a", "running")))
assert(!T3DelegationPresentation.isVisibleAction(thread: "t", run: "new-run", type: "command_execution", link: link("a", "running")))
assert(!T3DelegationPresentation.isVisibleAction(thread: "t", run: "external-run", type: "assistant_message", link: link("a", "running")))
assert(!T3DelegationPresentation.isVisibleAction(thread: "t", run: "external-run", type: "reasoning", link: link("a", "running")))
assert(T3DelegationPresentation.isVisibleAction(thread: "t", run: "external-run", type: "file_change", link: link("a", "running")))
assert(!T3DelegationPresentation.isVisibleAction(thread: "t", run: "external-run", type: "file_change", link: link("a", "starting", run: nil)))
// Устаревший результат инструмента заменяется только статусом точного хода.
let stale = link("a", "blocked")
assert(T3DelegationPresentation.status(link: stale, host: "h", thread: "t", run: "external-run", status: "completed", observedLinkStatus: stale.status) == "completed")
assert(T3DelegationPresentation.status(link: stale, host: "h", thread: "t", run: "external-run", status: "running", observedLinkStatus: stale.status) == "running")
assert(T3DelegationPresentation.status(link: stale, host: "h", thread: "t", run: "external-run", status: "failed", observedLinkStatus: stale.status) == "failed")
assert(T3DelegationPresentation.status(link: stale, host: "h", thread: "t", run: "later-run", status: "running", observedLinkStatus: stale.status) == "blocked")
assert(T3DelegationPresentation.status(link: stale, host: "other", thread: "t", run: "external-run", status: "completed", observedLinkStatus: stale.status) == "blocked")
assert(T3DelegationPresentation.status(link: stale, host: "h", thread: "other", run: "external-run", status: "completed", observedLinkStatus: stale.status) == "blocked")
assert(T3DelegationPresentation.status(link: stale, host: "h", thread: "t", run: nil, status: nil, observedLinkStatus: stale.status) == "blocked")
assert(T3DelegationPresentation.status(link: stale, host: "h", thread: "t", run: "external-run", status: "", observedLinkStatus: stale.status) == "blocked")
assert(T3DelegationPresentation.status(link: link("legacy", "unknown", run: nil), host: "h", thread: "t", run: "external-run", status: "completed", observedLinkStatus: "unknown") == "unknown")
assert(T3DelegationPresentation.status(link: link("empty", "waiting", run: ""), host: "h", thread: "t", run: "", status: "completed", observedLinkStatus: "waiting") == "waiting")
// Кеш закрытой карточки не перебивает более новое состояние родителя.
assert(T3DelegationPresentation.status(link: link("a", "completed"), host: "h", thread: "t", run: "external-run", status: "running", observedLinkStatus: "running") == "completed")
assert(T3DelegationPresentation.status(link: stale, host: "h", thread: "t", run: "external-run", status: "completed", observedLinkStatus: nil) == "blocked")
print("22 T3 delegation assertions passed")
'''
with tempfile.TemporaryDirectory(prefix="tf-t3-delegation-") as work:
    p = Path(work)
    subprocess.run(["swiftc", "-emit-library", "-emit-module", "-module-name", "NewChatCore",
                    *map(str, sorted(core.glob("*.swift"))), "-o", str(p / "libNewChatCore.dylib")], check=True)
    (p / "main.swift").write_text(fixture)
    subprocess.run(["swiftc", "-I", str(p), "-L", str(p), "-lNewChatCore",
                    "-Xlinker", "-rpath", "-Xlinker", str(p), str(policy), str(p / "main.swift"),
                    "-o", str(p / "tests")], check=True)
    subprocess.run([str(p / "tests")], check=True)
