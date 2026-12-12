#!/usr/bin/env python3
"""MAK-311: точечный Swift-тест выбора шага и загрузки тела без iOS."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
group = (root / "Sources/Features/ChatV1/ChatV1ActionsGroupView.swift").read_text()
group_body = group.split("private struct ChatV1ActionsGroupBody: View {", 1)[1]
loader = "@Environment(\\.chatV1ActionDetailLoader) private var actionDetailLoader"
assert loader in group_body.split("private func stepLoader", 1)[0], "loader must be in the view that opens the detail sheet"
model = (root / "Sources/Core/Models/RoleChat.swift").read_text()
model = model[model.index("public struct RoleChatLiveStep:"):model.index("/// Идущий сейчас ход роли")]
view = (root / "Sources/Features/Roles/RoleLiveTurnView.swift").read_text()
detail = view[view.index("enum RoleLiveDetail:"):view.index("/// Системная шторка на пол-экрана")]
summary = (root / "Sources/Features/ChatV1/ChatV1MessageSavedDetails.swift").read_text()
assert "enum ChatV1WorkSummary {" in summary, "missing common summary for clean and problematic turns"
summary = summary[summary.index("enum ChatV1WorkSummary {"):]

fixture = '''
import Foundation
enum RoleChatTime { static func seconds(from: String?, to: String?) -> Int? { nil } }
struct RoleChatThinking { let id: String }
enum RoleChatLiveItem {
    case step(RoleChatLiveStep)
    case thinking(RoleChatThinking)
}
''' + model + detail + summary + '''
var step = RoleChatLiveStep(id: "one", tool: "read", detail: "file", status: .done)
assert(!step.needsDetailLoad)
step.hasOutput = true
step.args = "file.txt"
assert(step.needsDetailLoad, "an available call cannot hide a missing result")
step.output = "read ok"
assert(!step.needsDetailLoad)
step.hasArgs = true
step.args = "  "
assert(step.needsDetailLoad, "an available result cannot hide a missing call")
step.args = "file.txt"
assert(!step.needsDetailLoad)

let running = RoleChatLiveStep(id: "one", tool: "read", detail: "file", status: .running)
assert(!running.requiresDetailLookup(tryCompletedOutputLookup: true), "wait for the actual completion before fallback")
let doneWithoutText = RoleChatLiveStep(id: "one", tool: "read", detail: "file", status: .done)
assert(doneWithoutText.requiresDetailLookup(tryCompletedOutputLookup: true), "the live result can be missing from the stream")
assert(!doneWithoutText.requiresDetailLookup(tryCompletedOutputLookup: false), "history does not issue blind lookups")
assert(!step.requiresDetailLookup(tryCompletedOutputLookup: true), "do not refetch real inline output")
assert(doneWithoutText.readableOutput(fetched: step) == "read ok", "live fallback retrieves a real result")
var unrelated = RoleChatLiveStep(id: "other", tool: "read", detail: nil, status: .done)
unrelated.output = "unrelated"
assert(doneWithoutText.readableOutput(fetched: unrelated) == nil)
var stale = step
stale.output = "stale"
assert(step.readableOutput(fetched: stale) == "read ok", "the completed stream wins over an older lookup")
let chosen = RoleLiveDetail.step(running)
let other = RoleChatLiveStep(id: "other", tool: "read", detail: nil, status: .done)
assert(chosen.updatedStep(in: [.step(other)]) == nil)
assert(chosen.updatedStep(in: [.step(running)]) == nil)
assert(chosen.updatedStep(in: [.step(other), .step(step)]) == step)
assert(RoleLiveDetail.thinking(.init(id: "one")).updatedStep(in: [.step(step)]) == nil)
assert(ChatV1WorkSummary.showsDisclosure(itemCount: 1, hasDifficulties: false))
assert(ChatV1WorkSummary.showsDisclosure(itemCount: 0, hasDifficulties: true))
assert(!ChatV1WorkSummary.showsDisclosure(itemCount: 0, hasDifficulties: false))
assert(ChatV1WorkSummary.title(reviewSummary: nil, actions: 20) == "Как шла работа · 20 действий")
assert(ChatV1WorkSummary.title(reviewSummary: nil, actions: 0) == "Как шла работа")
assert(ChatV1WorkSummary.title(reviewSummary: "Как шла работа · 1 ошибка", actions: 1) == "Как шла работа · 1 ошибка")
'''
with tempfile.TemporaryDirectory() as work:
    src = Path(work) / "main.swift"
    src.write_text(fixture)
    subprocess.run(["swift", str(src)], check=True)
print("21 Step and work-summary assertions passed")
