# Виджет из v1-потока на экране (17.11.2026)

Строка реестра: `LOCK-CHATV1-WIDGET-RENDER-20261117`.

## Задача

Сервер в живом потоке v1 (`chats:v1:event`) отдаёт блок
`{"type":"widget","component":…,"props":{…}}` (`1a9e61f5` на .110). Телефон его
не рисовал: мост `ChatMessageV1RenderBridge` знал только `text`, остальное
отбрасывал. Владелец видел текстовый ответ без виджета.

Решение принято по документу, а не по коду: `ARCHITECTURE-v1.md` §3 требует
рисовать виджет только компонентами белого списка, §1.5 запрещает заглушку в
ленте. Оба требования вместе дают: знакомый компонент — существующий
`ChatWidgetView`, незнакомый — строки нет.

## Что изменено

| Файл:строка | Что |
| --- | --- |
| `ARCHITECTURE-v1.md:94` | строка таблицы `widget`: «только компоненты из белого списка (§3.1); вне списка — строки нет» — было «иначе нейтральная строка», это противоречило §1.5 |
| `ARCHITECTURE-v1.md:115-137` | новый абзац §3 «Виджет на телефоне»: `props` → `ChatWidgetView(json:)` как есть, перечень белого списка, проверка по `component`, отсутствие второго рендерера и заглушки |
| `Packages/NewChatCore/Sources/NewChatCore/JSONValue.swift:360` | `JSONValue.jsonText` — компактная сборка узла обратно в текст (обратное к `parse`), ключи сортируются, явный стек без рекурсии, `nil` для не конечного числа |
| `Packages/NewChatCore/Tests/NewChatCoreTests/JSONValueParsingTests.swift:37,46,55` | три теста: круговой рейс с экранированием/юникодом/управляющим символом, устойчивый порядок ключей, `nil` на `1e400` |
| `Sources/Core/Models/ChatMessageV1RenderBridge.swift:35` | `Payload.widget(component:propsJSON:)` |
| `Sources/Core/Models/ChatMessageV1RenderBridge.swift:80` | `drawnWidgetKinds` — белый список 15 подтипов, которые реально рисует `ChatWidgetView` |
| `Sources/Core/Models/ChatMessageV1RenderBridge.swift:92-113` | разбор по `block.kind`: `text` как было, `widget` — проверка `AgentComponentRegistry.kind(for:)` + белый список, затем `props.jsonText`; всё остальное, как и раньше, строки не даёт и пишет одну запись в журнал отладочной сборки |
| `Sources/Features/ChatV1/ChatV1MessageRow.swift:60-64` | случай `.widget` рисует `ChatWidgetView(json: propsJSON)` — своего `tint`, фона, рамки, материала нет |
| `Tests/ChatMessageV1RenderBridgeTests.swift:77,104,114` | виджет даёт строку и доносит `props` без потерь; компонент вне списка строки не даёт; имя из общего реестра, которое виджетом не рисуется (`html`), строки не даёт |

Мост остался мостом: он не разбирает содержимое виджета, не выбирает подтип и
не хранит состояние. Выбор подтипа и разбор `props` — внутри существующего
`ChatWidgetView`, как и на прежнем пути.

## Решение по белому списку

Белый список проверяется по `component`, а не по `props.type`: сервер кладёт в
`component` ровно поле `type` JSON виджета
(`server/src/lib/chatV1/markdownSegmentsV1.ts:47`), то есть второе чтение того
же самого было бы дублем. В список входят 15 подтипов, у которых в
`ChatWidgetView.widget(for:)` есть своя ветка: `weather`, `metrics`, `progress`,
`checklist`, `card`, `chart`, `status_board`, `bars_list`, `chain`, `ladder`,
`timeline`, `calendar_grid`, `heatmap`, `compare`, `table`. Прочие имена
`AgentComponentKind` (`html`, `heading`, `report`, `list`, …) виджетом не
рисуются, поэтому строки не дают.

Заглушка `ChatWidgetView.default` («Виджет этого типа пока не рисуется»)
остаётся на прежнем пути и этим решением не меняется: там она — регрессия для
уже показанных сообщений, трогать её без поручения владельца нельзя.

## Проверки

| Команда | До правки (RED) | После (GREEN) |
| --- | --- | --- |
| `python3 Tools/test_chat_message_v1_render_bridge.py` | 13 тестов, 2 падения в 1 случае (`rows` для виджета — 0 вместо 1); **падение поведенческое, не компиляции** | 13/13, 0 падений, 0,007 с |
| то же, после добавления строки виджета без белого списка | 13 тестов, 2 падения в 2 случаях (`hologram` и `html` давали строку) — отдельный RED на белый список | — |
| `swift test --package-path Packages/NewChatCore --filter JSONValueParsingTests` | RED был по компиляции: `jsonText` ещё не существовал, то есть доказательством по правилу не является | 7/7, 0 падений, 0,024 с |
| `python3 Tools/design-system-guard.py --diff HEAD` | — | чисто |
| `~/bin/xcodebuild -project TaskFlow.xcodeproj -scheme TaskFlow -destination 'generic/platform=iOS' -derivedDataPath build_check CODE_SIGNING_ALLOWED=NO -jobs 2 build` | — | BUILD SUCCEEDED, 89 с, 0 ошибок; после сборки процессов `xcodebuild`/`xctest`/`XCTRunner` нет |

Сборка инкрементальная, без `clean`. Симулятор, UI-тесты и установка на iPhone
не запускались. Внешний вид виджета в ленте владелец не оценивал: проверка
логики и сборки визуальной приёмкой не является.

## Расхождения с брифом

1. `ChatWidgetView` лежит в `Sources/Chat/Output/ChatWidgetView.swift`, а не в
   `Sources/Features/Chat/` — бриф называл несуществующий путь.
2. `ChatWidgetView` принимает `json: String`, а не `data`-объект: «тот же
   `data`, что в `props`» пришлось передать строкой. В ядре не было сборки
   узла обратно в текст (`JSONValue` умел только `parse`), поэтому появился
   `JSONValue.jsonText` с тестом в пакете.
3. В `ARCHITECTURE-v1.md` §3 было внутреннее противоречие: таблица обещала
   «иначе нейтральная строка», §1.5 запрещает заглушку. Исправлено в пользу
   §1.5, как требует бриф.

## Что осталось незакрытым

- `widgetKey` (номер блока для ключей отметок) и `ChecklistSyncContext` в v1 не
  передаются: отметка чек-листа из виджета в v1 остаётся локальной и серверу не
  уходит. Это отдельная работа со своим контрактом.
- Остальные виды блоков v1 (`table`, `interactive`, `attachment`, `step`,
  `thinking`) по-прежнему строки не дают — их черёд в паритете (§7).
- Виджеты декларированных, но не встречавшихся в данных подтипов (`ladder`,
  `timeline`, `calendar_grid`, `heatmap`, `compare`) в белом списке есть, но на
  живых данных не проверялись: сервер их пока не присылает.
