#!/usr/bin/env python3
"""Точечная проверка кадров терминала и подсказки, без симулятора."""
from pathlib import Path
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parents[1]
source = root / "Sources/Features/ChatV1/ChatV1ActionIndicatorStyle.swift"
fixture = r'''
import Foundation
import CoreGraphics

typealias Frame = ChatV1TerminalFrame
assert(ChatV1ActionIndicatorStyle.defaultStyle == .geometry)
assert(ChatV1ActionIndicatorStyle.allCases == [.geometry, .terminal])
assert(ChatV1ActionIndicatorStyle(rawValue: "terminal") == .terminal)
assert(Frame.interval == 0.3)
let expected: [Frame] = [.prompt, .promptWithoutCursor, .prompt, .indentedOutput, .shiftedOutput]
for (index, frame) in expected.enumerated() {
    let start = Double(index) * Frame.interval
    assert(Frame.at(elapsed: start + 0.001) == frame)
    assert(Frame.at(elapsed: start + 0.299) == frame)
    assert(Frame.at(elapsed: start + 1.5 + 0.001) == frame)
}
assert(Frame.at(elapsed: 0) == .prompt)
assert(Frame.at(elapsed: 1.5) == .prompt)
assert(Frame.at(elapsed: -0.5) == .prompt)
assert(Frame.at(elapsed: .infinity) == .prompt)
assert(Frame.prompt.strokes.count == 2)
assert(Frame.promptWithoutCursor.strokes == Array(Frame.prompt.strokes.prefix(1)))
assert(Frame.prompt.strokes[0] == [CGPoint(x: 14, y: 19), CGPoint(x: 20, y: 24), CGPoint(x: 14, y: 29)])
assert(Frame.prompt.strokes[1] == [CGPoint(x: 25, y: 29), CGPoint(x: 34, y: 29)])
assert(Frame.indentedOutput.strokes == [
    [CGPoint(x: 23, y: 15), CGPoint(x: 34, y: 15)],
    [CGPoint(x: 14, y: 24), CGPoint(x: 34, y: 24)],
    [CGPoint(x: 14, y: 33), CGPoint(x: 34, y: 33)]
])
assert(Frame.shiftedOutput.strokes == [
    [CGPoint(x: 14, y: 19.5), CGPoint(x: 34, y: 19.5)],
    [CGPoint(x: 14, y: 28.5), CGPoint(x: 34, y: 28.5)]
])
print("PASS: пять кадров по 300 мс, геометрия, цикл и прежний стиль по умолчанию")
'''
with tempfile.TemporaryDirectory(prefix="chat-action-indicator-") as tmp:
    work = Path(tmp)
    (work / "main.swift").write_text(fixture)
    binary = work / "run"
    subprocess.run(
        ["swiftc", "-swift-version", "5", str(source), str(work / "main.swift"), "-o", str(binary)],
        check=True,
    )
    subprocess.run([str(binary)], check=True)

# Сценарий регистрируется и завершается тем же движком, что в приложении.
subprocess.run(
    [sys.executable, str(root / "Tools/test_hints.py"), "--only", "testChatActionIndicatorHintCompletes"],
    check=True,
)
