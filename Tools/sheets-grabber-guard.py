#!/usr/bin/env python3
"""Страж ручек шторок: у каждой шторки с точками высоты ручка явно скрыта.

Правило (владелец 08.12.2026): «ручку сверху рисует система, если параметр не
задан» — поэтому отсутствие `.presentationDragIndicator(.hidden)` означает, что
на телефоне появится системная ручка, хотя в коде её никто не включал.
Молча пропущенный параметр — это непроверенное утверждение «ручек нет».

Проверка машинная: для каждой строки с `.presentationDetents(` в следующих
5 строках должен быть `.presentationDragIndicator(`.
"""
from __future__ import annotations

import sys
from pathlib import Path

WINDOW = 5
ROOT = Path(__file__).resolve().parent.parent
SOURCES = ROOT / "Sources"


def scan_source(text: str) -> list[int]:
    """Номера строк с точками высоты, у которых ручка не задана явно."""
    lines = text.splitlines()
    problems: list[int] = []
    for index, line in enumerate(lines):
        if ".presentationDetents(" not in line:
            continue
        window = "\n".join(lines[index + 1:index + 1 + WINDOW])
        same = line.split(".presentationDetents(", 1)[1]
        if ".presentationDragIndicator(" in window or ".presentationDragIndicator(" in same:
            continue
        problems.append(index + 1)
    return problems


def main() -> int:
    if not SOURCES.is_dir():
        print("нет каталога Sources — страж не может проверить шторки")
        return 1
    failures: list[str] = []
    for path in sorted(SOURCES.rglob("*.swift")):
        try:
            text = path.read_text(encoding="utf-8")
        except OSError:
            continue
        for line in scan_source(text):
            failures.append(f"  {path.relative_to(ROOT)}:{line}: точки высоты без "
                            f"`.presentationDragIndicator(.hidden)`")
    if failures:
        print("Страж ручек шторок: системная ручка включится сама — добавь `.hidden`:")
        print("\n".join(failures))
        return 1
    print("Страж ручек шторок: чисто.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
