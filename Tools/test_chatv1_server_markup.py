#!/usr/bin/env python3
"""Готовая разметка сервера в блоке v1 → модель экрана (без симулятора).

Правило владельца 19.11.2026 («тонкий клиент без нагрева»): сервер присылает
готовые блоки текста (`text_blocks`), телефон их только рисует. Здесь на
настоящих исходниках проверяется единственный мост между ними —
`ChatV1ServerMarkup`: JSON сервера → `[ChatServerBlock]`, кэш по ревизии блока,
терпимость к битой и пустой разметке.

Собирается `swiftc` из файлов проекта (как `Tools/test_server_only_render.py`),
симулятор не нужен.

Запуск: python3 Tools/test_chatv1_server_markup.py
"""
from __future__ import annotations

import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

SOURCES = [
    ROOT / "Sources/Core/Common/JSONValue.swift",
    ROOT / "Sources/Core/Models/AgentComponent.swift",
    ROOT / "Sources/Core/Models/ChatServerBlock.swift",
]

MAIN = r'''
import Foundation

var failures = 0
func check(_ ok: Bool, _ message: String) {
    if ok { print("  ок   " + message) } else { failures += 1; print("  СТОП " + message) }
}

// Ровно тот документ, который сервер кладёт в `text_blocks`: разметка
// `lib/chatBlocks.ts` (doc, table, widget, html).
let markup = #"""
[
 {"type": "doc", "chars": 9, "doc": {"type": "doc", "content": [
   {"type": "paragraph", "content": [{"type": "text", "text": "Привет"}]}
 ]}},
 {"type": "table", "chars": 4, "header": [[{"type": "text", "text": "b", "marks": [{"type": "bold"}]}]], "align": ["leading"], "rows": [[[{"type": "text", "text": "1"}]]]},
 {"type": "widget", "json": "{\"type\":\"tf-checklist\"}", "component": {"name": "tf-checklist", "props": {"items": []}}},
 {"type": "html", "html": "<b>x</b>"},
 {"type": "pending", "kind": "table"}
]
"""#

let blocks = ChatV1ServerMarkup.blocks(Data(markup.utf8), key: "conv|msg|b-1|2")
check(blocks?.count == 5, "разметка сервера разбирается в пять блоков")
if case .doc? = blocks?[0] {} else { check(false, "первый блок — doc") }
if case let .table(header, align, rows, chars)? = blocks?[1] {
    check(chars == 4 && header.count == 1 && align == ["leading"] && rows.count == 1, "таблица с шапкой, выравниванием и строками")
} else { check(false, "второй блок — таблица") }
if case .widget? = blocks?[2] { check(true, "виджет с готовым json") } else { check(false, "третий блок — виджет") }
if case .html? = blocks?[3] { check(true, "html-блок") } else { check(false, "четвёртый блок — html") }
if case .pending? = blocks?[4] { check(true, "дописываемый блок — pending") } else { check(false, "пятый блок — pending") }

// Кэш по ревизии: тот же ключ отдаёт те же блоки, другой ключ — свой разбор.
check(ChatV1ServerMarkup.blocks(Data(markup.utf8), key: "conv|msg|b-1|2")?.count == 5, "повторный запрос отдаёт кэш")
check(ChatV1ServerMarkup.blocks(Data(markup.utf8), key: "conv|msg|b-1|3")?.count == 5, "новая ревизия — свой ключ")

// Нет разметки — нет блоков: телефон пойдёт путём старого сообщения.
check(ChatV1ServerMarkup.blocks(nil, key: "k") == nil, "нет разметки — нет блоков")
check(ChatV1ServerMarkup.blocks(Data(), key: "k") == nil, "пустые данные — нет блоков")
check(ChatV1ServerMarkup.blocks(Data("[]".utf8), key: "k") == nil, "пустой список — нет блоков")
check(ChatV1ServerMarkup.blocks(Data("не json".utf8), key: "k") == nil, "битая разметка не роняет разбор")

// Один непонятный блок не отменяет остальную разметку.
let partly = #"[{"type":"doc","chars":1,"doc":{"type":"doc"}},{"type":"завтра","что-то":1},{"type":"html","html":"<i>y</i>"}]"#
let kept = ChatV1ServerMarkup.blocks(Data(partly.utf8), key: "k2")
check(kept?.count == 3, "неизвестный вид блока не отменяет разметку")

// Попадание в кеш не должно требовать пересборки JSON блока: живой ход
// перестраивает строки ленты на каждый тик, а `encoded()` — полный обход
// дерева блока. Засчитываем только те вызовы, где данные действительно
// понадобились.
var materialized = 0
func payload() -> Data? {
    materialized += 1
    return Data(markup.utf8)
}
_ = ChatV1ServerMarkup.blocks(payload(), key: "conv|msg|b-1|10")
_ = ChatV1ServerMarkup.blocks(payload(), key: "conv|msg|b-1|10")
check(materialized == 1, "попадание в кеш не пересобирает JSON блока")

// Ключ включает ревизию блока, поэтому на живом ходе записей много.
// Переполнение вытесняет самую старую запись, а не весь кеш: иначе все
// видимые блоки разбираются заново через каждые 96 ревизий.
var churn = 0
func churnPayload() -> Data? {
    churn += 1
    return Data(markup.utf8)
}
for index in 0..<100 { _ = ChatV1ServerMarkup.blocks(churnPayload(), key: "churn-\(index)") }
let afterFill = churn
_ = ChatV1ServerMarkup.blocks(churnPayload(), key: "churn-99")
check(churn == afterFill, "свежая запись переживает переполнение кеша")
let beforeOld = churn
_ = ChatV1ServerMarkup.blocks(churnPayload(), key: "churn-90")
check(churn == beforeOld, "переполнение не сбрасывает весь кеш")

if failures > 0 {
    print("СТОП: разметка сервера в ChatV1 — \(failures) проверок не прошло")
    exit(1)
}
print("Разметка сервера в ChatV1: все проверки пройдены.")
'''

with tempfile.TemporaryDirectory(prefix="chatv1-server-markup-") as directory:
    main = Path(directory) / "main.swift"
    binary = Path(directory) / "test"
    main.write_text(MAIN)
    subprocess.run(["swiftc", *map(str, SOURCES), str(main), "-o", str(binary)], check=True)
    raise SystemExit(subprocess.run([str(binary)]).returncode)
