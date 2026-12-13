"""Focused host check: a saved goal and a goal-send acknowledgment are distinct."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory() as tmp:
    main = Path(tmp) / "main.swift"
    main.write_text(r'''
import Foundation

let decoder = JSONDecoder()
func read(_ json: String) throws -> ChatGoal? {
    try decoder.decode(ChatGoalEnvelope.self, from: Data(json.utf8)).goal
}
let active = try read(#"{"goal":{"id":"m-1","text":"  Черновик цели\nМой текст  ","status":"active","criterion":"Готово","detail":"Сервер","updated_at":"2026-12-10T00:00:00Z"}}"#)
precondition(active?.text == "  Черновик цели\nМой текст  ")
precondition(active?.criterion == "Готово" && active?.detail == "Сервер")
precondition(active?.confirmsSend(messageID: "m-1", queued: false) == true)
precondition(active?.confirmsSend(messageID: "m-2", queued: false) == false)
precondition(active?.confirmsSend(messageID: "m-1", queued: true) == false)
let empty = try read(#"{"goal":null}"#)
precondition(empty == nil)
let legacy = try read(#"{"message":{"id":"m-1"}}"#)
precondition(legacy == nil)
for status in ChatGoal.Status.allCases {
    let json = "{\"goal\":{\"id\":\"m-1\",\"text\":\"Текст\",\"status\":\"\(status.rawValue)\",\"updated_at\":\"2026-12-10T00:00:00Z\"}}"
    let goal = try read(json)
    precondition(goal?.status == status)
    precondition(goal?.status.canResume == (status == .paused || status == .blocked))
    precondition(goal?.status.canDismiss == ([.paused, .blocked, .completed].contains(status)))
    precondition(goal?.confirmsSend(messageID: "m-1", queued: false) == (status == .active))
}

let planning = try read(#"{"goal":{"id":"m-1","text":"Не меняй цель","status":"waiting","phase":"plan","updated_at":"2026-12-10T00:00:00Z"}}"#)
let research = try read(#"{"goal":{"id":"m-1","text":"Не меняй цель","status":"active","phase":"deep_research","updated_at":"2026-12-10T00:00:00Z"}}"#)
let acting = try read(#"{"goal":{"id":"m-1","text":"Не меняй цель","status":"active","phase":"work","updated_at":"2026-12-10T00:00:00Z"}}"#)
let paused = try read(#"{"goal":{"id":"m-1","text":"Не меняй цель","status":"paused","phase":"plan","updated_at":"2026-12-10T00:00:00Z"}}"#)
precondition(planning?.managedMode == .plan && planning?.statusTitle == "Планирование · ожидает")
precondition(research?.managedMode == .deepResearch)
precondition(acting?.managedMode == .work)
precondition(paused?.managedMode == nil && active?.managedMode == nil)

let oldDraft = try decoder.decode(ChatV1Outgoing.self, from: Data(#"{"id":"local-1","chatID":"c","text":"Цель","attachmentIDs":[],"mode":"goal","failed":false,"queued":false}"#.utf8))
precondition(oldDraft.replaceGoalID == nil)
var replacementDraft = oldDraft
replacementDraft.replaceGoalID = "m-old"
let storedReplacement = ChatV1Outgoing.decode(try replacementDraft.payload())
precondition(storedReplacement?.replaceGoalID == "m-old")
precondition(ChatV1ComposerPolicy.chromeSignal(eventType: "chat:goal", payloadChatID: "mine", chatID: "mine") == .reloadGoal)
precondition(ChatV1ComposerPolicy.chromeSignal(eventType: "chat:goal", payloadChatID: "other", chatID: "mine") == nil)
precondition(ChatV1ComposerPolicy.chromeSignal(eventType: "chat:goal", payloadChatID: nil, chatID: "mine") == nil)
print("Goal contract, verbatim text, statuses, receipt safety, replacement retry, and socket isolation validated")

''')
    binary = Path(tmp) / "test_goal"
    sources = [
        "Sources/Core/Models/ChatGoal.swift",
        "Sources/Core/Models/ChatComposerControls.swift",
        "Sources/Core/Models/ChatSessionOptions.swift",
        "Sources/Features/ChatV1/ChatV1ComposerPolicy.swift",
        "Sources/Features/ChatV1/ChatV1Outgoing.swift",
    ]
    subprocess.run(["swiftc", "-j", "1", *(str(root / name) for name in sources),
                    str(main), "-o", str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
