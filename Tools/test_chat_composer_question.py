#!/usr/bin/env python3
"""Check pending composer questions on the host without an app build."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
screen = (root / "Sources/Features/ChatV1/ChatV1ChatScreen.swift").read_text()
arrival = screen.split("case let .roleChatMessage(chatID, message):", 1)[1].split(
    "case let .roleChatLiveInterrupt(interrupt):", 1)[0]
assert "message.question" in arrival and "scheduleComposerQuestionReload()" in arrival, (
    "An incoming question row must wake its own composer even without a separate status event"
)
assert "afterLiveMessage(" in arrival and "composerQuestionSnapshot = next" in arrival
assert arrival.index("composerStatusRequestID = UUID()") < arrival.index("composerQuestionSnapshot = next")
interrupt = screen.split("case let .roleChatLiveInterrupt(interrupt):", 1)[1].split(
    "case .unknown", 1)[0]
assert "guard interrupt.chatID == chat.id" in interrupt and "scheduleComposerQuestionReload()" in interrupt

with tempfile.TemporaryDirectory(prefix="tf-composer-question-") as directory:
    main = Path(directory) / "main.swift"
    main.write_text("""
import Foundation
func item(_ row: String, _ id: String, _ status: String = "open", empty: Bool = false) -> ChatV1ComposerQuestion {
    .init(messageID: row, question: .init(id: id, status: status,
          questions: empty ? [] : [.init(question: "What next?", options: [])]))
}
let first = item("a", "1")
let second = item("b", "2")
let snapshot = [item("bad-id", ""), item("bad-payload", "z", empty: true),
                item("answered", "x", "answered"), first, item("duplicate", "1"), second]
let queue = ChatV1ComposerQuestion.open(in: snapshot)
precondition(queue == [first, second])
precondition(ChatV1ComposerQuestion.next(in: queue, excluding: [], canAnswer: true) == first)
precondition(ChatV1ComposerQuestion.next(in: queue, excluding: ["1"], canAnswer: true) == second)
precondition(ChatV1ComposerQuestion.next(in: queue, excluding: ["1", "2"], canAnswer: true) == nil)
precondition(ChatV1ComposerQuestion.next(in: queue, excluding: [], canAnswer: false) == nil)

let server = try JSONDecoder().decode(ChatV1ComposerQuestion.Snapshot.self,
    from: Data(#"{"pending":{"message_id":"old","question":{"id":"server","status":"open","questions":[{"question":"Where?"}]}}}"#.utf8))
let closed = try JSONDecoder().decode(ChatV1ComposerQuestion.Snapshot.self, from: Data(#"{"pending":null}"#.utf8))
precondition(ChatV1ComposerQuestion.pending(server: server, history: [], excluding: [], canAnswer: true)?.messageID == "old")
// Пустой серверный снимок не прячет открытый вопрос из истории ленты:
// иначе форма остаётся карточкой в ленте вместо пилюли (17.12.2026).
precondition(ChatV1ComposerQuestion.pending(server: closed, history: queue, excluding: [], canAnswer: true) == first)
precondition(ChatV1ComposerQuestion.pending(server: nil, history: queue, excluding: [], canAnswer: true) == first)
precondition(ChatV1ComposerQuestion.pending(server: server, history: queue, excluding: ["server"], canAnswer: true) == first)
precondition(ChatV1ComposerQuestion.pending(server: server, history: queue, excluding: [], canAnswer: false) == nil)
// A committed question event newer than a previously empty snapshot must
// immediately open the composer; subsequent empty HTTP state still closes it.
let liveOpen = closed.afterLiveMessage(first, excluding: [], canAnswer: true)
precondition(ChatV1ComposerQuestion.pending(server: liveOpen, history: [], excluding: [], canAnswer: true) == first)
precondition(closed.afterLiveMessage(first, excluding: ["1"], canAnswer: true) == closed)
precondition(closed.afterLiveMessage(first, excluding: [], canAnswer: false) == closed)
precondition(liveOpen.afterLiveMessage(item("a", "1", "answered"), excluding: [], canAnswer: true) == closed)
precondition(liveOpen.afterLiveMessage(item("b", "2", "answered"), excluding: [], canAnswer: true) == liveOpen)
print("15 composer question checks passed")
""")
    binary = main.with_name("test")
    subprocess.run(["swiftc", str(root / "Sources/Core/Models/ChatQuestion.swift"),
                    str(root / "Sources/Features/ChatV1/ChatV1MessageQuestionMetadata.swift"),
                    str(main), "-o", str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
