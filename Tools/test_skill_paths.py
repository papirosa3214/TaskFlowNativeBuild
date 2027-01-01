#!/usr/bin/env python3
"""Страж: в сгенерированных gortex-скиллах нет ссылок на несуществующие файлы.

Скиллы генерируются внешним инструментом (`gortex init --skills`). После того
как из дерева удаляются файлы, сгенерированные скиллы продолжают ссылаться на
них, и агент, читающий скилл, идёт по несуществующему пути. MAK-331: после
удаления `Archive/UIComponents` и старых композеров/таббаров (MAK-449) список
скиллов почистили вручную; этот страж не даёт ссылкам снова протухнуть.

Проверяются только пути внутри репозитория (в скиллах они относительные,
без префикса `TaskFlowNativeBuild/`). Пути вне репозитория (например
`../../docs/wire-format.md` от скилла) пропускаются — они относительны к
каталогу скилла и проверяются отдельно.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
SKILL_ROOTS = (".agents", ".claude", ".github", ".opencode")

# Строки-упоминания путей: `- `path``, `| `path` | ... |`, `` `path::Symbol` ``.
BACKTICK_PATH_RE = re.compile(r"`([^`\n]+)`")


def referenced_paths(text: str) -> list[str]:
    out: list[str] = []
    for raw in BACKTICK_PATH_RE.findall(text):
        value = raw.strip()
        if "::" in value:
            value = value.split("::", 1)[0]
        value = value.split("::", 1)[0] if "::" in value else value
        if not value or " " in value:
            continue
        if "<" in value or ">" in value:
            # плейсхолдер вроде `AGENT-WORK-SCOPES/<месяц>.md` — не путь к файлу
            continue
        if not value.endswith((".swift", ".py", ".sh", ".md", ".yml", ".yaml", ".json", ".txt")):
            continue
        out.append(value)
    return out


def main() -> int:
    problems: list[str] = []
    checked = 0
    for root in SKILL_ROOTS:
        root_path = REPO_ROOT / root
        if not root_path.exists():
            continue
        for skill_file in sorted(root_path.rglob("SKILL.md")):
            text = skill_file.read_text(encoding="utf-8")
            rel_skill = skill_file.relative_to(REPO_ROOT)
            for value in referenced_paths(text):
                if value.startswith(("..", "/", "~")):
                    continue
                candidate = REPO_ROOT / value
                checked += 1
                if not candidate.exists():
                    problems.append(f"{rel_skill}: ссылка на несуществующий файл `{value}`")
    if problems:
        print("FAIL: в скиллах остались ссылки на несуществующие файлы:")
        for line in problems:
            print(f"  - {line}")
        return 1
    print(f"OK: проверено {checked} ссылок в скиллах — все указывают на существующие файлы")
    return 0


if __name__ == "__main__":
    sys.exit(main())
