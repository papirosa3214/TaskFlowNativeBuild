# Части ответа сессии на границе server → SessionLiveTurn (16.11.2026)

Дефект 3 ревью `docs/2026-11-16-session-chat-review.md` (e54db3c5):
при ограничении частоты разметки (~300 мс) ранние текстовые части ответа
оставались короткими — `message_end` приносил полный текст только последней
части. Строка реестра: `LOCK-SESSION-MESSAGE-PARTS-20261116`.
Изменены только `Sources/Features/Sessions/SessionLiveTurn.swift` и
`Tests/SessionLiveTurnTests.swift`. Сервер и другие файлы не тронуты.

## Контракт

Серверный Pi присылает в `message_end` расширение:

```json
"text_parts": [
  { "contentIndex": 0, "text": "…", "blocks": [ … ChatLiveBlock … ] },
  { "contentIndex": 2, "text": "…", "blocks": [ … ] }
]
```

- все непустые отображаемые текстовые части assistant-сообщения, в исходном
  порядке и со своими `contentIndex`;
- `text` — серверный `sessionDisplayText`, `blocks` — серверный
  `sourcedChatBlocks(text, false)`;
- старые `payload.text` / `payload.blocks` (последняя часть) сохраняются.

Клиент остаётся тонким: он только раскладывает готовые части по пунктам хода, не
разбирает `raw.message.content`, JSON или Markdown на телефоне.

## Что сделано в клиенте

- `SessionLiveTurn.serverTextParts(_:)` — разбор расширения. Пустые части
  пропускаются; нет поля или непустых частей нет → `nil`, и работает прежний
  путь `text`/`blocks` (старый сервер совместим).
- Привязка частей к пунктам: `textPartItems` (`contentIndex` → индекс пункта) и
  `itemContentIndex` (номер у каждого пункта хода, параллельно `items`).
- `message_end` с `text_parts`: каждая часть обновляет свой пункт на месте; часть,
  все куски которой были пропущены ограничением частоты, вставляется перед
  первым пунктом с большим `contentIndex` — порядок размышлений и шагов
  инструментов сохраняется.
- `messageEnded`: следующее сообщение в том же ходе начинает новый набор частей,
  поэтому одинаковые `contentIndex` разных сообщений не подменяют друг друга.
  Повторный `message_end` с тем же набором обновляет те же пункты — дублей нет.
- Старый контракт (`payload.text`/`payload.blocks` + `message.content`) и путь
  `installBridge` не изменены по поведению.

## Проверки

Стенд (macOS, без симулятора): `python3 Tools/test_session_live_turn.py`.

RED на прежнем коде (исходник из `HEAD`, тесты текущего дерева) — 5 падений:

```
error: testMessageEndRestoresEveryTextPart: ("["Первая", "Вторая часть полностью"]")
       is not equal to ("["Первая часть полностью", "Вторая часть полностью"]")
error: testMessageEndRestoresEveryTextPart: разметка ранней части не зарегистрирована
error: testMessageEndAddsEarlierPartWhoseDeltasWereAllThrottled: ("["Вторая часть"]")
       is not equal to ("["Первая часть", "Вторая часть"]")
error: testRepeatedMessageEndDoesNotDuplicateTextParts: ("["Вторая часть", "Вторая часть"]")
       is not equal to ("["Первая часть", "Вторая часть"]")
error: testTextPartsKeepOrderAroundThinkingAndTool: пунктов 3, ждали четыре
Executed 38 tests, with 5 failures
```

GREEN после правки:

```
Executed 38 tests, with 0 failures (0 unexpected)
GREEN: все тесты прошли
```

Новые тесты: полный хвост каждой части; ранняя часть, все куски которой
пропущены; порядок вокруг размышления и шага инструмента; пустой `text_parts`
и сервер без расширения; одинаковые `contentIndex` в двух сообщениях одного
хода; идемпотентность повторного `message_end`; регистрация серверной разметки
каждой части в области хода.

`python3 Tools/design-system-guard.py --diff HEAD` — чисто.

## Ограничения

- Порядок вставки пропущенной части опирается на `contentIndex` соседних
  пунктов. Если сервер не прислал номер ни размышлению, ни шагу, часть встаёт в
  конец хода — точное место без номера неизвестно.
- Повторный `message_end` идемпотентен для подряд идущего повтора; реплей
  старого окончания после начала следующего сообщения не поддерживается.
- Xcode build, симулятор, UI-тесты, установка и серверные правки не выполнялись.
  Внешний вид владельцем не оценивался — визуальная приёмка не заявляется.
- Коммит и публикацию делает родительский агент: дерево общее, чужие правки
  (в том числе `SessionViewModel.swift`, `Tests/SessionConnectionHistoryTests.swift`,
  `Tools/test_session_connection_history.py`) не затрагивались.

## Авторская проверка Codex

Обнаружен дополнительный случай: два сообщения в одном ходе, у второго все
дельты удержаны конвертом до `message_end`. Начало обычного assistant-сообщения
не сбрасывало `textPartItems`; второй `contentIndex=0` заменял первый ответ.
Добавлен `testMessageStartSeparatesFinalOnlyMessages`.

- RED на результате Pi: 39 тестов, 1 падение — второй ответ заменил первый.
- Исправление: `beginMessage()` вызывается на `message_start` ассистента,
  независимо от наличия отображаемых дельт. Путь адресной коррекции сохранён.
- GREEN после авторской правки: 39/39 XCTest, 0 failures. Сторож дизайн-системы чисто; diff --check без ошибок.
