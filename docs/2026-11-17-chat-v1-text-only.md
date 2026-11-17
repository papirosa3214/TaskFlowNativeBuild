# Текст на клиенте в одном виде: только Markdown (17.11.2026)

## Задача

Владелец: текст на проводе существует ровно в одном представлении — Markdown
(`content`), а раскладывает его по строкам единственный рендерер телефона.
Сервер уже снял второе представление: в v1 нет ключа `render_blocks`
(серверный коммит `03f4a6c8`; `TextBlockV1` = `block_id, type:"text",
revision, status, format:"markdown", content`, а `block.delta` =
`block_id, revision, append_text`, и сторожевой тест сервера не даёт ключу
вернуться). Клиент ещё носил двойственность — её и убрали.

## Что сделано

| Файл | Что изменилось |
| --- | --- |
| `Packages/NewChatCore/Sources/NewChatCore/MessageBlockDeltaV1.swift` | У `block.delta` только `block_id`, `revision`, `append_text`. Поля `renderBlocks`, его параметра и разбора нет. |
| `Packages/NewChatCore/Sources/NewChatCore/MessageBlockV1.swift` | Текстовый блок — `content` (Markdown) + `format` + статус/revision. `render_blocks` не читается и не проверяется: лишний ключ не делает блок недопустимым. |
| `Packages/NewChatCore/Sources/NewChatCore/ChatMessageV1.swift` | Заголовок описывает границу: текст приходит Markdown-полем, остальное — своими типами блоков с JSON-payload; готовой раскладки телефон не получает, путь отрисовки один. |
| `Packages/NewChatCore/Sources/NewChatCore/MessageReducerV1.swift` | Дельта добавляет только текст: переносить разметку из события больше не из чего. |
| `Sources/Core/Models/ChatMessageV1RenderBridge.swift` | Строка текста — `.text(content:isStreaming:)`. Мост не декодирует `ChatServerBlock` и не строит второй путь отрисовки; незнакомый тип остаётся данными. |
| `Sources/Features/ChatV1/ChatV1MessageRow.swift` | Текст рисует существующий `RoleReplyMarkdown` без `serverBlocks`; упоминаний снятого ключа и запасного рендерера нет. |
| `Sources/Features/ChatV1/ChatV1HistoryLoading.swift` | Из сохранённой строки берётся её `text` как Markdown; прежние скомпилированные `blocks` не превращаются в клиентскую раскладку (это серверные данные других потребителей). Роль файла прежняя: единственное место, где старая строка становится `ChatMessageV1`. |
| `Packages/NewChatCore/Tests/…`, `Tests/ChatMessageV1RenderBridgeTests.swift` | Тесты переписаны на новый контракт; добавлены проверки, что ни текстовый блок, ни дельта не несут данных раскладки, а `render_blocks` (в том числе мусорный) принимается и отбрасывается. |

## Форма, которую клиент теперь разбирает

```json
{"block_id": "b-1", "type": "text", "revision": 3, "status": "streaming",
 "format": "markdown", "content": "## Заголовок\n\n**жирный**"}
```

```json
{"block_id": "b-1", "revision": 4, "append_text": " хвост"}
```

В модели: `MessageBlockV1(blockID:type:revision:status:format:content:data:)`
и `MessageBlockDeltaV1(blockID:revision:appendText:)`. Ключ `render_blocks`,
если он придёт от старого источника, остаётся незамеченным: ни поля, ни
ошибки разбора.

## Проверки

- `swift test --package-path Packages/NewChatCore` — RED на старом коде:
  `Executed 119 tests, with 16 failures`; GREEN после правки:
  `Executed 119 tests, with 0 failures`.
- `python3 Tools/test_chat_message_v1_render_bridge.py` — RED: стенд не
  собирался (`value of type 'MessageBlockV1' has no member 'renderBlocks'`);
  GREEN: `Executed 9 tests, with 0 failures`.
- `python3 Tools/test_chat_v1_live_store.py` — `Executed 9 tests, with 0
  failures` (история и живой поток на новом ядре).
- `python3 Tools/design-system-guard.py --diff HEAD` — чисто.
- Одна инкрементальная сборка: `~/bin/xcodebuild -project TaskFlow.xcodeproj
  -scheme TaskFlow -destination 'generic/platform=iOS' -derivedDataPath
  build_check CODE_SIGNING_ALLOWED=NO build -jobs 2` → `BUILD SUCCEEDED` за
  49 с. Без `clean`, симулятор и UI-тесты не запускались.

## Что осталось

- Визуальную приёмку текста делает владелец: логика и сборка проверены, вид
  на телефоне — нет.
- Установка на iPhone — только по отдельному поручению.
