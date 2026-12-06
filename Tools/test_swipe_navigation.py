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
    (-120, False, True, True, "showOverview"),         # корень чата → Обзор (свайп влево)
    (-120, False, False, True, "backToChatRoot"),      # из переписки → корень чата
    (-120, True, False, False, "none"),                # Обзор открыт — влево некуда
    (120, True, True, True, "hideOverview"),           # корень Обзора → чат (свайп вправо)
    (120, True, True, False, "none"),                  # вложенный экран Обзора — системный свайп-назад
    (120, False, True, True, "none"),                  # чат открыт — вправо некуда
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

def main_progress() -> int:
    """Живая доля открытия: полоска 20 % и решение по отпусканию пальца."""
    src = SRC.read_text(encoding="utf-8")
    cases = [
        # translation, открыт, ширина, полоска, ожидаемая доля
        (0, False, 400, 80, 0.0),          # палец на месте — чат
        (-160, False, 400, 80, 0.5),       # прошли половину пути
        (-320, False, 400, 80, 1.0),       # полный путь — «Обзор»
        (-500, False, 400, 80, 1.0),       # дальше края — не больше 1
        (160, True, 400, 80, 0.5),         # назад из «Обзора»
        (400, True, 400, 80, 0.0),         # вернулись в чат
    ]
    with tempfile.TemporaryDirectory() as tmp:
        main_swift = pathlib.Path(tmp) / "main.swift"
        calls = [
            f'print(SwipeNavigation.progress(translation: {t}, isOverviewShown: {str(o).lower()}, width: {w}, strip: {s}))'
            for t, o, w, s, _ in cases
        ]
        calls += [
            'print(SwipeNavigation.settlesOpen(progress: 0.6, velocityX: 0))',   # дальше половины — открыть
            'print(SwipeNavigation.settlesOpen(progress: 0.4, velocityX: 0))',   # ближе к чату — вернуть
            'print(SwipeNavigation.settlesOpen(progress: 0.2, velocityX: -900))',# флик влево открывает
            'print(SwipeNavigation.settlesOpen(progress: 0.8, velocityX: 900))', # флик вправо закрывает
        ]
        main_swift.write_text("\n".join(calls) + "\n")
        binary = pathlib.Path(tmp) / "prog"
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
        want = [str(v) for *_, v in cases] + ["true", "false", "true", "false"]
        for line, expected in zip(got, want):
            # Swift печатает 0.0, 0.5, 1.0 — сверяем по значению.
            if abs(float(line) - float(expected)) > 0.001 if expected not in ("true", "false") else line != expected:
                fails += 1
                print(f"FAIL progress: ожидал {expected}, получил {line}")
    print("GREEN progress" if fails == 0 else f"RED progress — {fails} ошибок")
    return 0 if fails == 0 else 1


if __name__ == "__main__":
    sys.exit(main() or main_progress())
