#!/usr/bin/env python3
"""Сторож «тонкого клиента» в живом чате роли (владелец 19.11.2026).

Правило владельца (`CLAUDE.md` §«Тонкий клиент без нагрева», 13.11.2026,
уточнено 19.11.2026): **разметку готовит сервер, телефон только рисует**. Сервер
присылает готовые блоки текста (`text_blocks` блока v1) по абзацу и не чаще раза
в 300 мс, хвост — в конце хода. Телефон их рисует и ничего не разбирает.

Почему это сторож, а не комментарий: до 19.11.2026 живой текст в ChatV1 шёл
через `RoleReplyMarkdown.fallbackBody` → `MarkdownParser.parse(streaming: true)`.
У этого пути кэш обходится намеренно, поэтому весь ответ разбирался заново на
каждый тик — мак и телефон грелись на каждом ходе роли. Вернуть такой путь
можно одной строкой, и заметить это глазами в ревью трудно: код выглядит
безобидно. Поэтому гейт.

Что запрещено в путях живого хода чата (`Sources/Features/ChatV1/**`):

  • `MarkdownParser.*` — разбор Markdown на телефоне в живом ходе. Готовые блоки
    сервера приходят в `ChatMessageV1RenderRow.serverBlocks`.
  • `JSONSerialization.*` — разбор JSON вручную в звене, которое строится на
    каждый тик (`ChatV1LiveStore`, `ChatV1FeedProjection`, `ChatV1MessageRow`;
    разметка уже разобрана сервером, мост отдаёт готовую модель). Разбор
    провода в очереди отправки и на страницах истории — не живой путь, его
    сторож не трогает.
  • `streaming: true` — streaming-разбор Markdown без кэша.
  • `RoleReplyMarkdown(...)` с идущим `isStreaming` и без `serverBlocks:` —
    текстовый блок живого хода без готовой разметки сервера: такой вызов снова
    уводит текст в разбор на телефоне.

Разрешено и не является нарушением: готовый (не идущий) ответ без разметки —
это старое сообщение, его текст раскладывается один раз со своим кэшем
(`RoleReplyMarkdown(isStreaming: false)`).

Режимы:
  (без флагов)      проверка `Sources/Features/ChatV1/` от корня проекта
  --root PATH       другой корень проекта
  --paths F [F …]   только перечисленные файлы

Код возврата: 1, если есть нарушение; 0 при чистом результате.

Осознанный отказ от правила — строка `// chat-thin-client-guard: ignore`
в самой строке нарушения (например, проверка, которая обязана убедиться, что
запрещённый вызов больше нигде не встречается).
"""
from __future__ import annotations

import argparse
import os
import re
import sys

# Каталог живого хода чата роли: тут разметка приходит готовой.
LIVE_PATH_DIRS = ("Sources/Features/ChatV1",)

# Файл, где живёт текстовый блок живого хода: в нём проверяется вызов
# `RoleReplyMarkdown` без готовых блоков сервера.
TEXT_BLOCK_VIEW_FILE = "ChatV1MessageRow.swift"

IGNORE_MARKER = "chat-thin-client-guard: ignore"

# Звено, которое пересобирается на каждый тик живого хода: тут ручной разбор
# JSON — тоже нагрев. Файлы очереди отправки и страниц истории в него не
# входят: это провод, а не отрисовка живого текста.
LIVE_RENDER_FILES = ("ChatV1LiveStore.swift", "ChatV1FeedProjection.swift", TEXT_BLOCK_VIEW_FILE)

RULES = (
    (
        "live-markdown-parse",
        "live",
        re.compile(r"\bMarkdownParser\s*\."),
        "разбор Markdown на телефоне в живом ходе чата: рисуй готовые блоки сервера "
        "(ChatMessageV1RenderRow.serverBlocks), разметку готовит сервер "
        "(владелец 19.11.2026)",
    ),
    (
        "live-foundation-json",
        "render",
        re.compile(r"\bJSONSerialization\s*\."),
        "разбор JSON руками на живом пути чата: разметку разобрал сервер, а мост "
        "отдаёт готовую модель (владелец 19.11.2026)",
    ),
    (
        "live-streaming-parse",
        "live",
        re.compile(r"\bstreaming\s*:\s*true\b"),
        "streaming-разбор без кэша в живом ходе: весь ответ разбирается на каждый тик "
        "и греет устройство (владелец 19.11.2026)",
    ),
)

_ROLE_REPLY = "RoleReplyMarkdown("


def _read(path: str) -> str:
    with open(path, "r", encoding="utf-8", errors="replace") as handle:
        return handle.read()


def _call_arguments(text: str, open_index: int) -> str:
    """Аргументы вызова от открывающей скобки до парной закрывающей."""
    depth = 0
    for index in range(open_index, len(text)):
        char = text[index]
        if char == "(":
            depth += 1
        elif char == ")":
            depth -= 1
            if depth == 0:
                return text[open_index + 1:index]
    return text[open_index + 1:]


def scan_text(path: str, text: str) -> list[tuple[str, int, str, str]]:
    """Нарушения в одном файле: (путь, строка, правило, текст строки)."""
    findings: list[tuple[str, int, str, str]] = []
    lines = text.splitlines()

    for rule_id, scope, pattern, _why in RULES:
        if scope == "render" and os.path.basename(path) not in LIVE_RENDER_FILES:
            continue
        for index, line in enumerate(lines):
            if IGNORE_MARKER in line:
                continue
            if not pattern.search(line):
                continue
            findings.append((path, index + 1, rule_id, line.strip()))

    if os.path.basename(path) == TEXT_BLOCK_VIEW_FILE:
        for match in re.finditer(re.escape(_ROLE_REPLY), text):
            line_index = text.count("\n", 0, match.start()) + 1
            line = lines[line_index - 1] if line_index - 1 < len(lines) else ""
            if IGNORE_MARKER in line:
                continue
            arguments = _call_arguments(text, match.start() + len(_ROLE_REPLY) - 1)
            streaming = re.search(r"\bisStreaming\s*:\s*([A-Za-z_.]+|\w+)", arguments)
            if not streaming or streaming.group(1) == "false":
                continue
            if "serverBlocks:" in arguments:
                continue
            findings.append((
                path,
                line_index,
                "live-text-without-server-blocks",
                line.strip(),
            ))

    return findings


def walk_live_path(root: str) -> list[str]:
    paths: list[str] = []
    for relative in LIVE_PATH_DIRS:
        base = os.path.join(root, relative)
        for current, _dirs, files in os.walk(base):
            for name in sorted(files):
                if name.endswith(".swift"):
                    paths.append(os.path.join(current, name))
    return sorted(paths)


def scan(root: str, paths: list[str] | None = None) -> list[tuple[str, int, str, str]]:
    findings: list[tuple[str, int, str, str]] = []
    targets = paths if paths is not None else walk_live_path(root)
    for path in targets:
        full = path if os.path.isabs(path) else os.path.join(root, path)
        if not os.path.exists(full):
            continue
        findings.extend(scan_text(os.path.relpath(full, root), _read(full)))
    return findings


def reasons() -> dict[str, str]:
    return {rule_id: why for rule_id, _scope, _pattern, why in RULES} | {
        "live-text-without-server-blocks":
        "текстовый блок живого хода без готовой разметки сервера: `RoleReplyMarkdown` "
        "получит `isStreaming` и снова разберёт Markdown на телефоне "
        "(владелец 19.11.2026)",
    }


def report(findings: list[tuple[str, int, str, str]]) -> None:
    why = reasons()
    print("СТОП: «тонкий клиент» — телефон разбирает то, что готовит сервер:", file=sys.stderr)
    for path, line, rule_id, text in findings:
        print(f"  {path}:{line}: {rule_id} — {text[:120]}", file=sys.stderr)
        print(f"    {why.get(rule_id, '')}", file=sys.stderr)


def gate(root: str) -> int:
    """Проверка для подключения из других сторожей: 1 при нарушении."""
    findings = scan(root)
    if not findings:
        return 0
    report(findings)
    return 1


def main() -> int:
    parser = argparse.ArgumentParser(description="Сторож «тонкого клиента» в чате роли")
    parser.add_argument("--root", default=os.environ.get("SRCROOT") or os.getcwd())
    parser.add_argument("--paths", nargs="*")
    args = parser.parse_args()
    root = os.path.abspath(args.root)

    findings = scan(root, args.paths)
    if not findings:
        print("Тонкий клиент чата: разбора Markdown на живом пути нет.")
        return 0
    report(findings)
    return 1


if __name__ == "__main__":
    sys.exit(main())
