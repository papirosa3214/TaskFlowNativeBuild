# Чат v1: мелкие правки по ревью `ab24e45a` (17.11.2026)

Ревью `ab24e45a` (ревью коммита «виджет из потока доходит до экрана») дало пять
мелких замечаний. Правки точечные, поведение ленты намеренно не меняется:
документ приводит в соответствие с тем, что телефон уже рисует, а набор
подтипов виджета сводится к одному источнику, чтобы новый подтип нельзя было
молча потерять.

## Что изменено

1. **`ARCHITECTURE-v1.md:192-199`** — столбец «Рисуется на v1» у семи строк
   виджетов (`card`, `checklist`, `table`-виджет, `metrics`, `chart`,
   `progress`, `chain/status_board/bars_list/weather`) исправлен с «нет» на
   «**да**». Документ — источник правды, а он утверждал, что виджета нет, хотя
   он есть с `ab24e45a`.
2. **`ARCHITECTURE-v1.md`** (абзац §3 «Виджет на телефоне») — добавлен абзац
   «Долг v1»: `widgetKey` и `ChecklistSyncContext` в v1 не передаются, поэтому
   отметка чек-листа в v1-ленте локальная и на сервер не уходит. Это известный
   долг, а не паритет.
3. **Один источник набора подтипов.** Было два списка: ветви
   `ChatWidgetView.widget(for:)` и приватный `drawnWidgetKinds` в мосте. Новый
   подтип, добавленный в вид, молча исчезал из ленты. Теперь список один —
   `AgentComponentRegistry.drawnWidgetKinds` (`Sources/Core/Models/AgentComponent.swift`):
   по нему маршрутизирует `ChatWidgetView.drawnWidget(for:data:)`
   (`Sources/Chat/Output/ChatWidgetView.swift`), из него же берёт белый список
   `ChatMessageV1RenderBridge.payload(for:)`. Второго перечня нет.
4. **`jsonText` (`Packages/NewChatCore/Sources/NewChatCore/JSONValue.swift:360`)**
   — закрыт поведенческим RED (см. ниже). Реализация не менялась.
5. **`Sources/Features/ChatV1/ChatV1MessageRow.swift:61`** — `component` из
   нагрузки виджета убран: он не читался. `Payload.widget` теперь
   `case widget(propsJSON: String)`; имя компонента проверено белым списком в
   мосте и отдельно не хранится.

Отклонение от буквальной формулировки ревью: набор объявлен в
`AgentComponentRegistry`, а не в `ChatWidgetView`. Причина — слой: мост живёт в
`Sources/Core/Models` и не может зависеть от SwiftUI-вида, а host-стенд
`Tools/test_chat_message_v1_render_bridge.py` физически не компилирует
`ChatWidgetView.swift` (Charts/SwiftUI на macOS без Xcode). Один список остаётся
одним; `ChatWidgetView.widget(for:)` разложен на `guard` по набору и
исчерпывающий `switch` по `AgentComponentKind`, поэтому новый случай enum
компилятор не пропустит.

## RED → GREEN

| Пункт | RED | GREEN |
| --- | --- | --- |
| Единый набор подтипов (новый тест `testDrawnWidgetKindsAreTheOnlyWidgetRows`, идёт по `AgentComponentKind.allCases`) | при возвращённом дубле в мосте и `.html` в наборе реестра: 16 тестов, **2 падения** — «XCTAssertEqual failed: ("16") is not equal to ("15")» и «подтип set/лога html: XCTAssertEqual failed: ("0") is not equal to ("1")» | 16/16, 0 падений (в первом коммите — 14/14, html-тесты приходят вторым коммитом) |
| `jsonText` (`swift test --filter JSONValueParsingTests`) | временно `var jsonText: String? { nil }`: 7 тестов, **2 падения** (`testJsonTextRoundTripsParsedValue:41` — XCTUnwrap nil, `testJsonTextSortsObjectKeys:47` — XCTUnwrap nil). Третий тест `testJsonTextRejectsNonFiniteNumber:59` ждёт `nil` и на заглушке проходит | 7/7, 0 падений |
| Пункты 1, 2, 5 (документ, неиспользуемое поле) | поведенческого RED нет: правка текста документа и удаление нечитаемого поля; доказательство — diff и компиляция | — |

Честно про пункт 4: ревью просило три падения, поведенческих получилось два —
третий тест по своей природе проверяет отсутствие значения. Исключением это не
объявляю: RED поведенческий, а не компиляционный.

## Проверки

- `python3 Tools/test_chat_message_v1_render_bridge.py` — 16/16, 0 падений.
- `swift test --package-path Packages/NewChatCore` — 162 теста, 0 падений.
- `python3 Tools/design-system-guard.py --diff HEAD` — чисто.
- Инкрементальная сборка `~/bin/xcodebuild -project TaskFlow.xcodeproj -scheme TaskFlow -destination 'generic/platform=iOS' -derivedDataPath build_check CODE_SIGNING_ALLOWED=NO -jobs 2 build` — BUILD SUCCEEDED, 90 с, без `clean`; после сборки `xcodebuild`/`xctest`/`XCTRunner` не запущены.
- Симулятор, UI-тесты и установка на iPhone не запускались.

## Что осталось

- Отметка чек-листа в v1-ленте остаётся локальной, пока сервер не передаёт
  `widgetKey` и `ChecklistSyncContext` — это долг, зафиксированный в документе.
- Набор подтипов живёт в `AgentComponentRegistry`; если ревью настаивает на
  объявлении внутри `ChatWidgetView`, понадобится отдельный тип-посредник без
  SwiftUI — обсудить отдельно.
