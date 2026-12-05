#!/usr/bin/env python3
"""Логика свайпа «Обзор» — проверка без симулятора.

Берёт enum HorizontalSwipeDecision прямо из
Sources/App/Navigation/HorizontalSwipeObserver.swift (не копию), оборачивает в
небольшую программу и прогоняет случаи: медленный свайп, быстрый флик,
вертикальный скролл ленты, короткий толчок, обратный свайп из «Обзора».
"""
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "Sources/App/Navigation/HorizontalSwipeObserver.swift"


def enum_source() -> str:
    text = SRC.read_text(encoding="utf-8")
    start = text.index("enum HorizontalSwipeDecision")
    end = text.index("final class HorizontalSwipeObserver")
    return text[start:end]


CHECKS = r'''
var fails = 0
func check(_ name: String, _ got: Any?, _ want: Any?) {
    if String(describing: got) != String(describing: want) {
        print("FAIL \(name): got \(String(describing: got)) want \(String(describing: want))")
        fails += 1
    }
}
func act(_ dx: CGFloat, _ dy: CGFloat, _ vx: CGFloat, _ vy: CGFloat, _ shown: Bool) -> String? {
    switch HorizontalSwipeDecision.action(
        translation: CGSize(width: dx, height: dy),
        velocity: CGPoint(x: vx, y: vy),
        overviewShown: shown
    ) {
    case .showOverview: return "show"
    case .hideOverview: return "hide"
    case nil: return nil
    }
}
check("медленный свайп вправо", act(120, 10, 40, 0, false), "show")
check("быстрый флик вправо", act(30, 8, 900, 40, false), "show")
check("вертикальный скролл ленты", act(20, 200, 0, 900, false), nil)
check("короткий толчок", act(30, 5, 100, 0, false), nil)
check("обратный свайп из обзора", act(-120, 10, -60, 0, true), "hide")
check("вправо в открытом обзоре — ничего", act(120, 10, 60, 0, true), nil)
check("влево в чате — ничего", act(-120, 10, -60, 0, false), nil)
// Начало слежения за пальцем: вертикаль сильнее — это лента, не свайп.
check("скролл вверх не перехватываем", HorizontalSwipeDecision.shouldTrack(velocity: CGPoint(x: 10, y: 600)), false)
check("скролл вниз не перехватываем", HorizontalSwipeDecision.shouldTrack(velocity: CGPoint(x: -20, y: -700)), false)
check("горизонтальный свайп перехватываем", HorizontalSwipeDecision.shouldTrack(velocity: CGPoint(x: 400, y: 60)), true)
check("медленный свайп почти по горизонтали перехватываем", HorizontalSwipeDecision.shouldTrack(velocity: CGPoint(x: 120, y: 60)), true)
print(fails == 0 ? "GREEN" : "RED \(fails)")
exit(fails == 0 ? 0 : 1)
'''


def main() -> int:
    program = "import Foundation\nimport CoreGraphics\n\n" + enum_source() + CHECKS
    with tempfile.NamedTemporaryFile("w", suffix=".swift", delete=False, encoding="utf-8") as handle:
        handle.write(program)
        path = handle.name
    result = subprocess.run(["swift", path], capture_output=True, text=True, timeout=120)
    sys.stdout.write(result.stdout)
    sys.stderr.write(result.stderr)
    return result.returncode


if __name__ == "__main__":
    sys.exit(main())
