#!/usr/bin/env python3
"""MAK-311: точечный Swift-тест выбора шага и загрузки тела без iOS."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
model = (root / "Sources/Core/Models/RoleChat.swift").read_text()
model = model[model.index("public struct RoleChatLiveStep:"):model.index("/// Идущий сейчас ход роли")]
view = (root / "Sources/Features/Roles/RoleLiveTurnView.swift").read_text()
detail = view[view.index("enum RoleLiveDetail:"):view.index("/// Системная шторка на пол-экрана")]
fixture = '''
import Foundation
enum RoleChatTime { static func seconds(from: String?, to: String?) -> Int? { nil } }
struct RoleChatThinking { let id: String }
enum RoleChatLiveItem {
    case step(RoleChatLiveStep)
    case thinking(RoleChatThinking)
}
''' + model + detail + '''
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
let chosen = RoleLiveDetail.step(running)
let other = RoleChatLiveStep(id: "other", tool: "read", detail: nil, status: .done)
assert(chosen.updatedStep(in: [.step(other)]) == nil)
assert(chosen.updatedStep(in: [.step(running)]) == nil)
assert(chosen.updatedStep(in: [.step(other), .step(step)]) == step)
assert(RoleLiveDetail.thinking(.init(id: "one")).updatedStep(in: [.step(step)]) == nil)
'''
with tempfile.TemporaryDirectory() as work:
    src = Path(work) / "main.swift"
    src.write_text(fixture)
    subprocess.run(["swift", str(src)], check=True)
print("8 Step presentation assertions passed")
