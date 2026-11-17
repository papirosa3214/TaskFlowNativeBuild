# Незнакомый блок в чате — ничего на экране (17.11.2026)

Строка реестра: `LOCK-CHATV1-UNKNOWN-BLOCK-SILENT-20261117`.

## Задача

Решение владельца 17.11.2026 (подтверждено `ARCHITECTURE-v1.md`, коммит
`8899b109`, принцип 5 «Неизвестное не выдумываем»): незнакомый тип блока в
чате владельца не показывает **ничего**. Раньше лента показывала нейтральную
строку-заглушку «Блок «…» этот клиент пока не показывает» — она тратила место
на экране и сообщала владельцу о внутренностях сервера. Заглушки, серые
строки, «блок не поддерживается» и пустой промежуток запрещены; диагностика
такого случая живёт в журнале отладочной сборки.

## Что сделано

| Файл | Что изменилось |
| --- | --- |
| `Sources/Core/Models/ChatMessageV1RenderBridge.swift` | `rows(for:)` возвращает строки только для блоков, которые экран умеет показать (сейчас — `text`): незнакомый блок отбрасывается через `compactMap`. Случай `Payload.unsupported` удалён целиком — мёртвого пути не осталось. В `#if DEBUG` — одна запись `Logger(subsystem: "TaskFlow", category: "chat-v1-render")` с `block_id` и типом; в обычной сборке функции журналирования нет. |
| `Sources/Features/ChatV1/ChatV1MessageRow.swift` | Ветка заглушки и `ChatV1UnknownBlockView` удалены. В `ChatV1BlockView` остался единственный вид содержимого — текст. Если строк нет, `ForEach` пуст: ни `Spacer`, ни `Divider`, ни пустого `Text`, высота реплики нулевая. |

Порядок и содержимое известных строк не изменились: текст блоков по-прежнему
не склеивается и не редактируется мостом, `Identity` и `revision` те же.

## Тесты

`Tests/ChatMessageV1RenderBridgeTests.swift`, стенд
`Tools/test_chat_message_v1_render_bridge.py` (реальные файлы, host XCTest на
macOS без Xcode и симулятора):

| Было | Стало |
| --- | --- |
| `testUnknownCanonicalBlockRetainsDataWithoutHTMLFallback` — строка `.unsupported` с данными | `testUnknownCanonicalBlockProducesNoRow` — строк нет вовсе |
| `testDeepUnknownPayloadRemainsDataWithoutCrashing` | `testDeepUnknownPayloadProducesNoRowWithoutCrashing` — глубокий payload не роняет и строки не даёт |
| `testRowsKeepBlockBoundaryAndOrder` ждал `["b-1","b-2","b-3"]` с `.unsupported` посередине | ждёт `["b-1","b-3"]`: незнакомый блок места в ленте не занимает |
| — | `testMessageOfUnknownBlocksOnlyHasNoRows` — сообщение только из незнакомых блоков даёт пустой список |

Тест «лишний `render_blocks` на результат не влияет» сохранён без изменений.

## Проверки

| Проверка | Результат |
| --- | --- |
| `python3 Tools/test_chat_message_v1_render_bridge.py` — RED до правки | `Executed 10 tests, with 6 failures` (три теста: `testUnknownCanonicalBlockProducesNoRow`, `testMessageOfUnknownBlocksOnlyHasNoRows`, `testRowsKeepBlockBoundaryAndOrder`) |
| то же — GREEN после правки | `Executed 10 tests, with 0 failures (0 unexpected) in 0.006 s`, код выхода 0 |
| `python3 Tools/design-system-guard.py --diff HEAD` | «Сторож дизайн-системы: чисто.» |
| `~/bin/xcodebuild -project TaskFlow.xcodeproj -scheme TaskFlow -destination 'generic/platform=iOS' -derivedDataPath build_check CODE_SIGNING_ALLOWED=NO build -jobs 2` | `BUILD SUCCEEDED`, 103 с, без `clean`; перед стартом `pgrep -fl 'xcodebuild\|xctest\|XCTRunner'` пуст, после сборки — тоже |

Симулятор и UI-тесты не запускались (нет отдельного поручения). Внешний вид
оценивает владелец: прохождение сборки визуальной приёмкой не является.

## Внутренности

- В `Sources/Features/ChatV1/` не осталось ни одного пути, который что-то
  рисует для незнакомого блока: единственный вид содержимого строки — текст.
- Старый путь (`Sources/Chat/Output/ChatStructuredOutputView.swift`, `doc`-блоки
  и его `unsupportedBlock`) не тронут: он относится к заменяемому старому коду
  (`ARCHITECTURE-v1.md` §6) и не является частью v1-ленты.

## Осталось

Ничего по этой правке. Следующие виды блоков (`table`, `widget`, `step`,
`thinking`, …) добавляются отдельными работами: каждому — своя функция
отрисовки, свой тест и своя строка реестра.
