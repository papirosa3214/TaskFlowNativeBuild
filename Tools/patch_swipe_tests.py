#!/usr/bin/env python3
"""Тесты свайпа под новую геометрию (владелец 06.12.2026):
чат главный, «Обзор» справа — влево открывает, вправо закрывает, плюс
проверка живой доли открытия и решения «дооткрыть или вернуть».
Правит Tools/test_swipe_navigation.py и Tools/test_horizontal_swipe.py.
"""
import os
from pathlib import Path

ROOT = Path(os.environ.get("TF_ROOT", str(Path.home() / "Проекты" / "TaskFlowNativeBuild")))

NAV_CASES = '''CASES = [
    # translation, overview открыт, стек чата пуст, стек обзора пуст, ожидание
    (-120, False, True, True, "showOverview"),         # корень чата → Обзор (свайп влево)
    (-120, False, False, True, "backToChatRoot"),      # из переписки → корень чата
    (-120, True, False, False, "none"),                # Обзор открыт — влево некуда
    (120, True, True, True, "hideOverview"),           # корень Обзора → чат (свайп вправо)
    (120, True, True, False, "none"),                  # вложенный экран Обзора — системный свайп-назад
    (120, False, True, True, "none"),                  # чат открыт — вправо некуда
    (5, False, True, True, "none"),                    # микро-сдвиг не свайп
]
'''

NAV_EXTRA = '''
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
        main_swift.write_text("\\n".join(calls) + "\\n")
        binary = pathlib.Path(tmp) / "prog"
        build = subprocess.run(
            ["xcrun", "swiftc", "-O", str(SRC), str(main_swift), "-o", str(binary)],
            capture_output=True, text=True,
        )
        if build.returncode != 0:
            print("RED — не собралось:\\n" + build.stderr[-2000:])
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
'''


def main() -> None:
    nav = ROOT / "Tools/test_swipe_navigation.py"
    text = nav.read_text(encoding="utf-8")
    start = text.index("CASES = [")
    end = text.index("]\n", start) + 2
    text = text[:start] + NAV_CASES + text[end:]
    if "main_progress" not in text:
        text = text.replace("\nif __name__ == \"__main__\":\n    sys.exit(main())",
                            NAV_EXTRA + "\n\nif __name__ == \"__main__\":\n    sys.exit(main() or main_progress())")
    nav.write_text(text, encoding="utf-8")
    print("обновлён: Tools/test_swipe_navigation.py")

    swipe = ROOT / "Tools/test_horizontal_swipe.py"
    t = swipe.read_text(encoding="utf-8")
    start = t.index('check("медленный свайп вправо"')
    end = t.index('check("скролл вверх не перехватываем"')
    new = '''check("медленный свайп влево", act(-120, 10, -40, 0, false), "show")
check("быстрый флик влево", act(-30, 8, -900, 40, false), "show")
check("вертикальный скролл ленты", act(-20, 200, 0, 900, false), nil)
check("короткий толчок", act(-30, 5, -100, 0, false), nil)
check("свайп вправо из обзора", act(120, 10, 60, 0, true), "hide")
check("влево в открытом обзоре — ничего", act(-120, 10, -60, 0, true), nil)
'''
    t = t[:start] + new + t[end:]
    swipe.write_text(t, encoding="utf-8")
    print("обновлён: Tools/test_horizontal_swipe.py")


if __name__ == "__main__":
    main()
