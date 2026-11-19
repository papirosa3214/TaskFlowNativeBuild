#!/usr/bin/env python3
"""Тест сторожа «тонкого клиента» (владелец 19.11.2026).

Сторож обязан падать на том, что вернуло бы разбор Markdown на телефон, и
обязан молчать на законных случаях: готовая разметка сервера и старое сообщение
без неё (один разбор с кэшем).

Запуск: python3 Tools/test_chat_thin_client_guard.py
"""
from __future__ import annotations

import importlib.util
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("chat_thin_client_guard", HERE / "chat-thin-client-guard.py")
guard = importlib.util.module_from_spec(spec)
spec.loader.exec_module(guard)

VIEW = guard.TEXT_BLOCK_VIEW_FILE
RULE_IDS = {rule_id for rule_id, _scope, _pattern, _why in guard.RULES} | {"live-text-without-server-blocks"}

checks: list[tuple[str, bool]] = []


def check(name: str, condition: bool) -> None:
    checks.append((name, condition))


def found(path: str, text: str) -> set[str]:
    return {row[2] for row in guard.scan_text(path, text)}


# 1. Разбор Markdown на телефоне в живом ходе — нарушение.
check(
    "MarkdownParser.parse в ChatV1 падает",
    "live-markdown-parse" in found(f"Sources/Features/ChatV1/{VIEW}", """
    private var body: some View {
        let blocks = MarkdownParser.parse(content, cached: false, streaming: true)
    }
"""),
)

# 2. streaming-разбор без кэша — нарушение.
check(
    "streaming: true падает",
    "live-streaming-parse" in found("Sources/Features/ChatV1/ChatV1Live.swift", """
    MarkdownDocumentRenderer.render(text, streaming: true)
"""),
)

# 3. Ручной разбор JSON в звене живого тика — нарушение.
check(
    "JSONSerialization в живой строке падает",
    "live-foundation-json" in found(f"Sources/Features/ChatV1/{VIEW}", """
    let object = try JSONSerialization.jsonObject(with: data)
"""),
)

# 3а. Разбор провода (очередь отправки, страницы истории) — не живой путь.
check(
    "JSONSerialization в очереди отправки не падает",
    not found("Sources/Features/ChatV1/ChatV1Outgoing.swift", """
    return try JSONSerialization.data(withJSONObject: json)
"""),
)

# 4. Текстовый блок без готовых блоков сервера — нарушение.
check(
    "RoleReplyMarkdown без serverBlocks падает",
    "live-text-without-server-blocks" in found(f"Sources/Features/ChatV1/{VIEW}", """
    var body: some View {
        RoleReplyMarkdown(text: content, isStreaming: isStreaming, checklist: checklist)
    }
"""),
)

# 5. Готовое сообщение без разметки (старое) — законно: один разбор с кэшем.
check(
    "готовый ответ без serverBlocks не падает",
    not found(f"Sources/Features/ChatV1/{VIEW}", """
    var body: some View {
        RoleReplyMarkdown(text: content, isStreaming: false, checklist: checklist)
    }
"""),
)

# 6. Штатный путь с разметкой сервера — законно.
check(
    "разметка сервера не падает",
    not found(f"Sources/Features/ChatV1/{VIEW}", """
    var body: some View {
        RoleReplyMarkdown(
            text: content,
            isStreaming: isStreaming,
            checklist: checklist,
            serverBlocks: serverBlocks
        )
    }
"""),
)

# 7. Осознанный отказ строкой-пометкой.
check(
    "пометка ignore пропускает строку",
    not found(f"Sources/Features/ChatV1/{VIEW}", """
    let blocks = MarkdownParser.parse(text) // chat-thin-client-guard: ignore
"""),
)

# 8. Вне путей живого хода сторож ничего не запрещает.
root = HERE.parent
outside = guard.scan(root, ["Sources/Features/Roles/RoleLiveTurnView.swift"])
check("файлы ролей вне живого пути не проверяются", outside == [])

# 9. Живой каталог проекта чист: правила соблюдены прямо сейчас.
live = guard.scan(str(root))
check("Sources/Features/ChatV1 чист", live == [])

failed = [name for name, ok in checks if not ok]
for name, ok in checks:
    print(("  ок   " if ok else "  СТОП ") + name)
if failed:
    print("СТОП: сторож «тонкого клиента» не ловит: " + "; ".join(failed), file=sys.stderr)
    sys.exit(1)
print("Сторож «тонкого клиента»: все проверки пройдены.")
