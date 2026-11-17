# Чат v1: блок `html` end-to-end (17.11.2026)

Сервер уже отдавал блок `html` на старом проводе, но живой поток v1 его не
знал: закрытая ограда ```` ```html ```` / ```` ```artifact ```` внутри ответа
оставалась текстом, а телефон такое рисовал как код. Работа закрывает контур:
строка ленты v1 показывает страницу в той же песочнице `WKWebView`, что и
прежний путь, — второго рендерера нет.

## Документ (источник правды)

`ARCHITECTURE-v1.md`, §3:

- в таблицу обязательных ключей добавлена строка
  `| `html` | `html` (непустая строка, песочница) | — |`;
- новый абзац «**HTML на телефоне (17.11.2026).**» — `html` уходит строкой в
  существующий `ChatHTMLView`, своего вида у v1 нет, пустой `html` блоком не
  становится;
- §3.2: строка `html` (15 случаев в данных) — «**да**»; ограда
  ```` ```artifact ```` убрана из «Объявлено, но в данных нет» с пояснением, что
  её разбирает тот же `chatBlocks.ts`, что и ```` ```html ````;
- абзац «Виджет на телефоне» и семь строк виджетов в §3.2 поправлены в первой
  работе этого дня (`LOCK-CHATV1-REVIEW-NITS-2-20261117`).

Сначала документ, потом код — как требует `AGENT-CYCLE.md` §4.

## Сервер

Разбор прежний: `server/src/lib/chatBlocks.ts` (`HTML = new Set(["html",
"artifact"])`), второго парсера нет.

- `server/src/lib/chatV1/blockTypes.ts:67-75` — `HtmlBlockV1`
  (`block_id`, `type: "html"`, `revision`, `status`, `html`);
  `:87` — `BlockV1` включает новый вид; шапка файла перечисляет три
  разобранных вида.
- `server/src/lib/chatV1/markdownSegmentsV1.ts:32` — `LiveSegmentV1` +
  `{ kind: "html"; html: string }`; `:56` — `htmlOf`, `nil` на пробельной
  странице; `:86-91` — отрезок html из закрытой ограды, иначе прежний текст.
- `server/src/lib/chatV1/TextMessageStreamV1.ts:265` — `startHtml(blockId,
  html)` по образцу `startWidget`: `block.start` и сразу `block.complete`,
  дельт нет; пустой `html` — `TypeError`; `finalContent` на html-блоке
  отклоняется (содержимое зафиксировано на старте).
- `server/src/runtime/chatV1Live.ts:233-236` — `openSegment` открывает и
  сразу закрывает html-блок: страница приходит целиком.
- `server/src/lib/chatV1/validateMessage.ts:119` — `checkHtmlBlock`
  (непустая строка), `:167` — ветка проверки, `:203` — сборка `HtmlBlockV1`.

## Клиент

- `Packages/NewChatCore/Sources/NewChatCore/MessageBlockKindV1.swift` — новый
  `case html(MessageHtmlV1)`; разбор `"html"` требует непустую строку
  `html`, иначе блок не принимается (сообщение целиком).
- `Packages/NewChatCore/Sources/NewChatCore/MessageBlockV1.swift` — у `html`
  нет `content`.
- `Sources/Core/Models/ChatMessageV1RenderBridge.swift` — в `Payload`
  появился `case html(html: String)`, `payload(for:)` отдаёт его для
  `.html(page)`.
- `Sources/Features/ChatV1/ChatV1MessageRow.swift` — `case let .html(html):
  ChatHTMLView(html: html)`; своих `tint`, `background`, `overlay`, рамок и
  материалов у строки нет.

## RED → GREEN

| Проверка | RED | GREEN |
| --- | --- | --- |
| `npx vitest run test/chatV1.htmlBlock.test.ts test/chatV1.validateMessage.test.ts --maxWorkers=4` | **5 падений из 45**: html-ограда не давала блока (все четыре случая живого потока) и валидатор не принимал `html` | 45/45 |
| `npx vitest run test/chatV1.htmlBlock.test.ts` (добавлены проверки контроллера: `startHtml` целиком, пустая страница, `finalContent`) | одна проверка падала: я ждал `message.failed`, а контроллер по образцу виджета бросает `TypeError`; тест приведён к фактическому контракту | 7/7 |
| `npx vitest run` по шести файлам `chatV1.*` | — | 126/126 |
| `python3 Tools/test_chat_message_v1_render_bridge.py` (клиент) | временно `case "html"` заменён на неизвестное имя: **2 падения из 16** (`testHtmlBlockBecomesRowForExistingHTMLView` — XCTUnwrap nil, `testHtmlWithoutContentIsNotAccepted` — пробельный html принят как незнакомый блок) | 16/16 |
| `swift test --package-path Packages/NewChatCore` | — | 162/162 |
| `npx tsc --noEmit` (сервер) | — | чисто |

Тесты сервера: закрытая ограда → `["text","html","text"]`, ключи html-блока
ровно `block_id,html,revision,status,type`, страница сравнивается побайтно
(внутри нарочно есть `#` и `**` — видно, что markdown её не переписывает);
`artifact` даёт тот же блок; незакрытая ограда — один текст с ```` ```html ````;
пустая (только пробелы) — текст. Канонический снимок истории
(`projectLegacyMessage`) не затронут: исторический путь даёт один текстовый
блок, html-случая там нет.

## Проверки целиком

- сервер: `npx vitest run test/chatV1.htmlBlock.test.ts
  test/chatV1.validateMessage.test.ts test/chatV1.live.test.ts
  test/chatV1.textMessageStream.test.ts test/chatV1.widgetBlock.test.ts
  test/chatV1.projectLegacyMessage.test.ts --maxWorkers=4` — 126/126;
  `npx tsc --noEmit` — чисто;
- клиент: стенд моста 16/16, `swift test` пакета 162/162, сторож
  дизайн-системы — чисто, инкрементальная сборка `build_check` без `clean` —
  BUILD SUCCEEDED 90 с;
- симулятор, UI-тесты и установка на iPhone не запускались; сервер не
  перезапускался.

## Что осталось

- Ограда, закрывшаяся внутри уже открытого текстового блока, блока не даёт:
  так же ведёт себя виджет (`chatV1Live.reconcile` не дробит открытый блок).
  Это унаследованное ограничение потока, не задача этой правки.
- `ChatHTMLView` на живом пути берёт тот же лимит высоты (520 pt) и шторку
  полного экрана, что на прежнем; отдельных настроек для v1 нет.
