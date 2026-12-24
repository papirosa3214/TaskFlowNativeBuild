#!/usr/bin/env python3
"""Native logic stand: first-response correlation and priority reconnect (no simulator)."""
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
CORE = ROOT / 'Packages/NewChatCore/Sources/NewChatCore'
FEATURE = ROOT / 'Sources/Features/ChatV1'
MAIN = r'''
import Foundation
import NewChatCore

@main struct Tests {
    @MainActor static func main() async {
        func check(_ actual: @autoclosure () -> Bool, _ label: String) {
            guard actual() else { print("FAIL " + label); exit(1) }
            print("ok " + label)
        }
        var now = 100.0
        var logs: [String] = []
        let timing = ChatV1FirstResponseTiming(now: { now }, emit: { logs.append($0) })
        let origin = MessageOriginV1(kind: .assistant, runID: "run-1", inputMessageID: "user-1")
        func message(_ id: String, _ status: MessageStatusV1 = .streaming, blocks: [MessageBlockV1] = []) -> ChatMessageV1 {
            .init(conversationID: "chat", messageID: id, revision: 1, eventSeq: 1, role: .assistant, status: status, origin: origin, blocks: blocks)
        }
        func event(_ id: String, _ type: MessageEventTypeV1, _ payload: MessageEventPayloadV1) -> MessageEventV1 {
            .init(eventID: UUID().uuidString, conversationID: "chat", messageID: id, seq: 1, messageRevision: 1, type: type, payload: payload)
        }
        timing.receive(event("answer", .messageStart, .messageStart(message("answer"))))
        timing.receive(event("answer", .messageStart, .messageStart(message("answer"))))
        check(logs.count == 1 && logs[0].contains("run=run-1") && logs[0].contains("input=user-1"), "only one start; IDs correlate turn and message")
        now += 1
        timing.receive(event("answer", .blockDelta, .blockDelta(.init(blockID: "think", revision: 1, appendText: "secret thinking", blockType: "thinking"))))
        check(logs.count == 2 && logs.last!.contains("kind=thinking"), "first reasoning reception distinct from answer text")
        timing.receive(event("answer", .blockDelta, .blockDelta(.init(blockID: "text", revision: 2, appendText: " \n", blockType: "text"))))
        check(logs.count == 2, "whitespace is not visible text")
        now += 2
        let answer = event("answer", .blockDelta, .blockDelta(.init(blockID: "text", revision: 3, appendText: "private answer", blockType: "text")))
        timing.receive(answer); timing.receive(answer)
        check(logs.count == 3 && logs.last!.contains("first_text_rx") && logs.last!.contains("start_ms=3000"), "first text receipt deduplicated and timed")
        check(timing.tracks(chatID: "chat", messageID: "answer"), "tracked live answer can be measured in viewport")
        now += 0.25
        timing.visible(chatID: "chat", messageID: "answer", basis: "viewport")
        now += 0.25
        timing.displayed(chatID: "chat", messageID: "answer", basis: "glyph_draw_visible")
        timing.displayed(chatID: "chat", messageID: "answer", basis: "glyph_draw_visible")
        check(logs.count == 5 && logs.last!.contains("text_rx_ms=500") && logs.last!.contains("glyph_draw_visible"), "viewport and first submitted draw separated, one display per message")
        check(!logs.joined().contains("secret thinking") && !logs.joined().contains("private answer"), "no answer text in diagnostic log")
        timing.visible(chatID: "chat", messageID: "history", basis: "viewport")
        timing.displayed(chatID: "other-chat", messageID: "answer", basis: "viewport")
        check(logs.count == 5, "untracked history and other chat do not log")
        now += 1
        let restored = message("resumed", blocks: [.init(blockID: "b", revision: 1, status: .streaming, text: "old text")])
        timing.snapshot(restored)
        timing.snapshot(restored)
        check(logs.count == 8 && logs.last!.contains("source=snapshot"), "snapshot explicitly labeled, not mistaken for original first token")
        timing.displayed(chatID: "chat", messageID: "resumed", basis: "native_visible")
        check(logs.last!.contains("source=snapshot"), "display after restore is traceable")
        timing.receive(event("lost", .messageStart, .messageStart(message("lost"))))
        now += 1
        timing.displayed(chatID: "chat", messageID: "lost", basis: "native_visible")
        check(logs.last!.contains("source=recovered_view") && !logs.last!.contains("text_rx_ms="), "finished history recovered after missed websocket does not fabricate receipt")

        now += 1
        timing.receive(event("wire", .messageStart, .messageStart(message("wire"))), wireAt: now - 0.1)
        now += 0.5
        timing.receive(event("wire", .blockDelta, .blockDelta(.init(blockID: "b", revision: 1, appendText: "x", blockType: "text"))), wireAt: now - 0.2)
        check(logs.last!.contains("wire_to_log_ms=200") && logs.last!.contains("start_ms=400"), "capture before decode/main-actor dispatch")
        now += 0.3
        timing.displayed(chatID: "chat", messageID: "wire", basis: "glyph_draw_visible", glyphDrawAt: now - 0.1)
        check(logs.last!.contains("text_rx_ms=500") && logs.last!.contains("text_rx_to_draw_ms=400") && logs.last!.contains("draw_to_view_ms=100"), "wire-to-draw and draw-to-viewport measured independently")

        let refresh = ChatV1RoomRefresh()
        var steps: [String] = []
        await refresh.run(snapshot: { steps.append("active") }, history: { steps.append("history") }, extras: { steps.append("extras") })
        check(steps == ["active", "history", "extras"], "active snapshot before history and unrelated requests")
        var entered = false
        let pending = Task { @MainActor in
            await refresh.run(snapshot: {
                steps.append("stale snapshot")
                entered = true
                do { try await Task.sleep(for: .seconds(30)) } catch {}
            }, history: { steps.append("stale history") }, extras: { steps.append("stale extras") })
        }
        while !entered { await Task.yield() }
        await refresh.run(snapshot: { steps.append("new snapshot") }, history: { steps.append("new history") }, extras: { steps.append("new extras") })
        await pending.value
        check(Array(steps.suffix(4)) == ["stale snapshot", "new snapshot", "new history", "new extras"], "new handshake cancels stale load before history/extras")
    }
}
'''
STUB = '''import Foundation
@MainActor final class ClientLog { static let shared = ClientLog(); func add(_ line: String) {} }
'''
with tempfile.TemporaryDirectory(prefix='v1-first-response-') as name:
    tmp = Path(name)
    module = tmp / 'NewChatCore.swiftmodule'
    library = tmp / 'libNewChatCore.dylib'
    subprocess.run(['swiftc','-j','4','-emit-library','-emit-module','-module-name','NewChatCore', '-swift-version','5','-emit-module-path',str(module),'-o',str(library), *map(str,sorted(CORE.glob('*.swift')))], check=True)
    (tmp / 'Tests.swift').write_text(MAIN)
    (tmp / 'ClientLogStub.swift').write_text(STUB)
    binary = tmp / 'tests'
    subprocess.run(['swiftc','-j','4','-parse-as-library','-swift-version','5','-I',str(tmp),'-L',str(tmp),'-lNewChatCore','-Xlinker','-rpath','-Xlinker',str(tmp),str(FEATURE / 'ChatV1FirstResponseTiming.swift'),str(FEATURE / 'ChatV1RoomRefresh.swift'),str(tmp / 'Tests.swift'),str(tmp / 'ClientLogStub.swift'),'-o',str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
