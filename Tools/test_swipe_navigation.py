#!/usr/bin/env python3
"""Проверка правила свайпа TaskFlow на настоящем коде клиента.

Собирает Sources/App/Navigation/SwipeNavigation.swift в маленькую программу и
сверяет таблицу случаев (владелец 05.12.2026: «из роли свайпаю — попадаю в
обзор, а должен в раздел чатов»). Выход GREEN/RED и код возврата.
"""
import pathlib
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
SRC = ROOT / "Sources/App/Navigation/SwipeNavigation.swift"

CASES = [
    # translation, overview открыт, стек чата пуст, стек обзора пуст, ожидание
    (120, False, True, True, "showOverview"),          # корень чата → Обзор
    (120, False, False, True, "backToChatRoot"),       # из переписки → корень чата
    (120, True, False, False, "none"),                 # Обзор открыт — вправо некуда
    (-120, True, True, True, "hideOverview"),          # корень Обзора → чат
    (-120, True, True, False, "none"),                 # вложенный экран Обзора — системный свайп-назад
    (-120, False, True, True, "none"),                 # чат открыт — влево некуда
    (5, False, True, True, "none"),                    # микро-сдвиг не свайп
]

def main() -> int:
    with tempfile.TemporaryDirectory() as tmp:
        main_swift = pathlib.Path(tmp) / "main.swift"
        calls = []
        for t, ov, chat, over, _ in CASES:
            calls.append(
                f'print(SwipeNavigation.target(translation: {t}, isOverviewShown: {str(ov).lower()}, '
                f'chatPathIsEmpty: {str(chat).lower()}, overviewPathIsEmpty: {str(over).lower()}))'
            )
        main_swift.write_text("\n".join(calls) + "\n")
        binary = pathlib.Path(tmp) / "swipe"
        build = subprocess.run(
            ["xcrun", "swiftc", "-O", str(SRC), str(main_swift), "-o", str(binary)],
            capture_output=True, text=True,
        )
        if build.returncode != 0:
            print("RED — не собралось:\n" + build.stderr[-2000:])
            return 1
        out = subprocess.run([str(binary)], capture_output=True, text=True)
        got = [line.strip() for line in out.stdout.splitlines() if line.strip()]
        fails = 0
        for (case, line) in zip(CASES, got):
            expected = case[4]
            if line != expected:
                fails += 1
                print(f"FAIL {case[:4]}: ожидал {expected}, получил {line}")
        if len(got) != len(CASES):
            fails += 1
            print(f"FAIL: строк {len(got)}, случаев {len(CASES)}")
    print("GREEN" if fails == 0 else f"RED — {fails} ошибок")
    return 0 if fails == 0 else 1

if __name__ == "__main__":
    sys.exit(main())
