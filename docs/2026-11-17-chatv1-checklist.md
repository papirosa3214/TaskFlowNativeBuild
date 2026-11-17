# Чек-лист в ленте нового чата (v1)

Дата: 17.11.2026. Строка реестра: `LOCK-CHATV1-CHECKLIST-20261117` (правка по
ревью — `LOCK-CHATV1-CHECKLIST-KEY-20261117`).
Коммиты: `31ade515` — код и этот отчёт, `779e2f2f` — строка про сборку и SHA,
`f71bff7d` — своя беда догрузки вверх, `416b6f2e` — кнопка вместо совета
«потяните ленту вниз». Все четыре — в `origin/main` и `github/main`.

## Задача

В чате на контракте v1 (`Sources/Features/ChatV1/`) чек-лист не работал: отметка
пункта оставалась локальной и на сервер не уходила. Серверная часть у прежнего
экрана была готова — не хватало проводки на телефоне. Сервер не менялся.

## Что сделано

| Файл | Что делает |
| --- | --- |
| `Sources/Features/ChatV1/ChatV1Checklist.swift` (новый) | `ChatV1ChecklistKey` (`:25`) — номер виджета по серверному правилу из сырого текста (`:74` — по `block_id`, `:89` — сборка текста из блоков); `ChatV1ChecklistStore` (`:163`) — состояние из истории, оптимистичные отметки, запросы в пути, отправка |
| `Sources/Core/Models/ChecklistKeyRule.swift` (новый, 17.11.2026) | одно правило ключа на весь клиент: поля `id`/`key`/`widget_id`, обрезка до 80, пустой `id` не переходит к `key`, номер 0-based |
| `Sources/Features/ChatV1/ChatV1HistoryLoading.swift:148` | `checklistState(fromStoredPayload:)` — отметки сохранённой строки; `:193` — поле `checklist_state` в разборе строки |
| `Sources/Features/ChatV1/ChatV1ChatScreen.swift:62` | набор отметок экрана; `:243` — история кладёт `checklist_state` в набор; `:208` — контекст отметок строки на прежнем вызове `APIClient.setRoleChatChecklistItem`; `:125` — контекст уходит в строку |
| `Sources/Features/ChatV1/ChatV1MessageRow.swift:84` | `widgetKey` (номер забора) и `checklist:` в существующий `ChatWidgetView`; `:105` — контекст в текстовый блок |

Своих `tint`, `background`, `overlay`, `scaleEffect` не добавлено нигде: вид
рисует тот же `ChatWidgetView`, что и в прежнем чате. `ChatWidgetView`,
`RoleChatRoomScreen` и сервер не тронуты.

## Решение: откуда берётся ключ виджета

Ключ приходит из JSON виджета (`id` → `key` → `widget_id`), а когда их нет —
номер блока-забора ```widget в сообщении строкой. И то, и другое уже умеет
`ChecklistKey.widget(_:position:)` (`Sources/Chat/Output/ChatChecklistSync.swift`),
поэтому нового выбора ключа не заведено: v1 передаёт только **номер**, а `id`/
`key` из `props` по-прежнему выигрывают.

Оговорка о композите ниже была ОШИБОЧНОЙ и снята правкой после ревью
(`LOCK-CHATV1-CHECKLIST-KEY-20261117`, 17.11.2026). Настоящее правило — ниже.
**Поправка после ревью: номер — по тексту, а не по блокам (17.11.2026).**
Счёт по `message.blocks` был неверен: сервер идёт по оградам СЫРОГО текста
(`checklistWidgetsOf`, `server/src/lib/chatChecklist.ts:51`), и номер занимают
не только виджеты, но и ограды, которые виджетом не стали — битый JSON
(`position += 1; continue`), ограда без `type`, каждая часть композита старого
формата. Блок v1 — уже проекция этого текста (`markdownSegmentsV1.ts`): валидные
ограды вырезаны в widget-блоки, остальные остались текстом. Поэтому счёт по
блокам уезжал ровно на этих случаях и молча ставил галочку чужому пункту.

Как теперь:

* текст для счёта собирается из блоков обратно
  (`ChatV1ChecklistKey.messageText`): текстовые блоки как есть, widget-блок снова
  оградой с `props.jsonText`, html — оградой `html`;
* скан идёт по серверной регулярке `/```widget[^\n]*\n([\s\S]*?)(?:```|$)/g`
  (`chatChecklist.ts`; в `roleFormat.ts:53` расхождение — `\n` перед закрытием,
  это серверная небрежность, клиент взял вид из `chatChecklist.ts`);
* ограда — виджет, если JSON разобрался и `type` непустой (то же условие, по
  которому `markdownSegmentsV1.widgetOf` делает блок); такие ограды считаются
  ординалом блока, а номер ограды уходит ключом;
* ключ выбирает `ChecklistKeyRule.widget`: `short(id ?? key ?? widget_id)`
  (обрезка до 80, пустой `id` не пропускается к `key`) `|| String(position)` —
  номер 0-based. То же правило теперь и у прежнего пути: `ChecklistKey`
  делегирует в `ChecklistKeyRule`, копии правила нет;
* номер не зависит от дописывания в конец живого ответа: он считается от
  начала текста (`testKeyDoesNotMoveWhenAnswerGrows`).

Сверено с `server/src/lib/chatChecklist.ts`:

* сервер идёт по оградам ```widget регуляркой, `let position = 0` и
  `position += 1` и на ограде с битым JSON (`continue`), и на каждой части
  композита — то есть номер считает **все части всех оград**, а не только
  checklist-виджеты;
* `widgetKey = short(obj.id ?? obj.key ?? obj.widget_id) || String(position)`,
  затем `resolveItem` ищет виджет по `widget_key` или `widgets[Number(widget_key)]`;
  `short = String(v ?? "").trim().slice(0, 80)` — ключ обрезается до 80, а
  пустой `id` (после trim) не переходит к `key`;
* на телефоне то же самое: `ChatV1ChecklistKey.widgetKey(in:blockID:)` берёт
  текст сообщения и возвращает номер ограды. Счёт по нарисованным строкам был
  бы неверен: виджет вне белого списка (`AgentComponentRegistry.drawnWidgetKinds`)
  строки не даёт, но у сервера номер занимает.

Снятая оговорка (больше не действует). Раньше здесь было записано, что номер
композитного виджета совпадёт с серверным только при наличии `id`/`key`. Сейчас
композит старого формата тоже занимает у клиента столько номеров, сколько у
него частей (`positions(of:)`: `metrics` +1, `chart` +1, каждый объект
`checklists` +1) — как в `widgetNormalize.canonicalizeWidget`.

Остаточное ограничение: незнакомый непустой `type` вместе со старыми секциями
сервер развернул бы по секциям, клиент считает такую ограду одним номером.
Такого текста в базе нет — `roleFormat` нормализует ограды перед сохранением.

## Обязательные случаи

* **Двойное нажатие.** `ChatV1ChecklistStore.mark` (`:121`) ставит слот
  «в пути» до `await`; второй вызов по тому же пункту сервер не дёргает и
  отдаёт уже известное состояние. `ChecklistMessageSync` такой защиты не имеет,
  поэтому она живёт в наборе экрана.
* **Отметка во время живого ответа.** Строки на сервере ещё нет — приходит 404
  (`APIError.notFound`), он пробрасывается как есть, `ChecklistMessageSync`
  рисует отказ под виджетом («Сообщение или чат не найдены»), пункт
  возвращается в состояние истории. Это отказ пункта, а не «нет связи», и лента
  не ломается.
* **Перечитывание истории не затирает отметку.** Пока сервер не подтвердил,
  `overlay` важнее истории в `seed(for:)` (`:85`); подтверждение приходит
  ответом на отметку (`applyServerState`, `:151`) и снимается, когда история
  его повторяет (`applyHistory`, `:72`).
* **Права.** Отметку ставит любой участник чата — как и раньше, отдельного
  ограничения нет.

## RED → GREEN

Стенд `python3 Tools/test_chatv1_checklist.py` (XCTest на macOS, без Xcode и
симулятора; собирает настоящий `Packages/NewChatCore` и настоящий
`ChatV1Checklist.swift`, заглушки — только `ChecklistItemState` и
`ChecklistSyncContext`).

* GREEN: **18 тестов, 0 падений** (с правкой после ревью 17.11.2026; до неё было 8).
* RED доказан поведенчески — тот же стенд на испорченной копии файла
  (`--root`), по одной правке:
  * без защиты от двойного нажатия — **2 падения** (`counter.calls` 2 вместо 1);
  * история затирает отметку — **6 падений** в 4 тестах;
  * отказ не снимает отметку — **1 падение**.
* RED по ключу виджета (правка после ревью) — два отдельных прогона:
  * старое правило «номер = число widget-блоков» — **10 падений**:
    `testBrokenJsonFenceTakesNumber` (`"0"` вместо `"1"`),
    `testFenceWithoutTypeTakesNumber` (`"0"` вместо `"1"`),
    `testCompositeFenceTakesNumberOfParts` (`"0"` вместо `"2"`),
    `testMessageKeyCountsFencesInRestoredText`,
    `testEveryWidgetOfMessageGetsItsOwnNumber`, `testIdWinsOverNeighbouringNumber`,
    `testLongKeyIsCutToEighty`, `testTwoKeylessChecklistsGetZeroAndOne`;
  * старое правило ключа (`id` пустой строкой → к `key`, без обрезки) — **4 падения**:
    `testEmptyIdDoesNotFallBackToKey` (`"x"`/`""` вместо номера) и
    `testLongKeyIsCutToEighty` (120 символов вместо 80).

`checklist_state` в разборе истории: RED с `return []` — **1 падение**
(`testChecklistStateIsReadFromStoredRow`), GREEN — `python3
Tools/test_chat_v1_history_loading.py` **14 + 4 теста, 0 падений**.

Прочее: `python3 Tools/test_chatv1_feed_window.py` — 16 тестов, 0 падений;
`python3 Tools/test_chat_v1_live_store.py` — 12 тестов, 0 падений; сторож
дизайн-системы — «чисто»; инкрементальная сборка
`~/bin/xcodebuild -project TaskFlow.xcodeproj -scheme TaskFlow -destination 'generic/platform=iOS' -derivedDataPath build_check CODE_SIGNING_ALLOWED=NO -jobs 2 build` —
**BUILD SUCCEEDED**, без `clean`.

Сборка после правки ключа (17.11.2026, тот же `build_check`, инкрементальная):
**BUILD SUCCEEDED, 19 с**, без `clean`; после сборки `xcodebuild`/`xctest`/`XCTRunner`
не запущены. Перед сборкой `xcodegen generate` (новый файл в проекте появляется
только так: `TaskFlow.xcodeproj` не в git, `project.yml` берёт `Sources` глобом).

## Что осталось незакрытым

1. **В сохранённой истории виджет не рисуется вовсе.** `ChatV1HistoryLoading`
   отдаёт текст одним Markdown-блоком (`LOCK-CHATV1-TEXT-ONLY-IOS-20261117`), а
   `MarkdownParser` виджетов не разбирает — ограда ```widget показывается как
   блок кода. Значит чек-лист работает в живом ответе и в черновике (там блок
   `widget` приходит потоком), а после сохранения строки виджет пропадает.
   Это не чек-лист, а раскладка истории: серверная проекция
   `projectLegacyMessage` сознательно кладёт старую историю одним текстовым
   блоком. Нужен отдельный разбор (серверный блок виджета в сохранённой строке
   либо согласованное решение о разборе ограды на телефоне) — не в этой правке.
2. ~~Композитный виджет (`_composite`) без `id`/`key`~~ — закрыто правкой
   `LOCK-CHATV1-CHECKLIST-KEY-20261117`: композит занимает номера по частям.
   Осталось ограничение по незнакомому `type` со старыми секциями (см. выше) —
   такого текста в базе нет.
3. `Tests/` на этом дереве не собирается (`LOCK-TESTS-MISSING-MODULE-IMPORT-20261117`),
   поэтому новые тесты живут стендом; тест `checklist_state` добавлен в
   `Tests/ChatV1HistoryLoadingTests.swift` и прогоняется стендом истории.
