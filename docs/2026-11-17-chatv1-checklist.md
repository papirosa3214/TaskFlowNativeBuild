# Чек-лист в ленте нового чата (v1)

Дата: 17.11.2026. Строка реестра: `LOCK-CHATV1-CHECKLIST-20261117`.
Коммит: `31ade515` (этот отчёт и код — один коммит, обновление строки про сборку — `docs:` следом).

## Задача

В чате на контракте v1 (`Sources/Features/ChatV1/`) чек-лист не работал: отметка
пункта оставалась локальной и на сервер не уходила. Серверная часть у прежнего
экрана была готова — не хватало проводки на телефоне. Сервер не менялся.

## Что сделано

| Файл | Что делает |
| --- | --- |
| `Sources/Features/ChatV1/ChatV1Checklist.swift` (новый) | `ChatV1ChecklistKey` (`:16`) — номер виджета в сообщении; `ChatV1ChecklistStore` (`:57`) — состояние из истории, оптимистичные отметки, запросы в пути, отправка |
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

Сверено с `server/src/lib/chatChecklist.ts:69-94`:

* сервер идёт по оградам ```widget регуляркой, `let position = 0` и
  `position += 1` на каждой ограде и на каждой части композита — то есть
  номер считает **блоки-заборы**, а не только checklist-виджеты;
* `widgetKey = short(obj.id ?? obj.key ?? obj.widget_id) || String(position)`,
  затем `resolveItem` ищет виджет по `widget_key` или `widgets[Number(widget_key)]`;
* на телефоне то же самое: `ChatV1ChecklistKey.widgetKey(in:at:)` считает
  виджеты **в `message.blocks`**, а не в нарисованных строках. Это важно, потому
  что виджет вне белого списка (`AgentComponentRegistry.drawnWidgetKinds`) строки
  не даёт, но у сервера номер занимает: счёт по строкам увёл бы отметку
  соседнему пункту.

Оговорка: если сервер раскладывает `_composite` на несколько виджетов при
нормализации (`widgetNormalize.canonicalizeWidget`), компилятор v1
(`markdownSegmentsV1.ts`) кладёт в `blocks` один виджет на ограду. Значит для
композитного виджета телефонный номер совпадёт с серверным только если
`id`/`key` в JSON есть. Это ограничение записано, отдельной правкой не
закрывалось (сервер не трогаем).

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

* GREEN: **8 тестов, 0 падений**.
* RED доказан поведенчески — тот же стенд на испорченной копии файла
  (`--root`), по одной правке:
  * без защиты от двойного нажатия — **2 падения** (`counter.calls` 2 вместо 1);
  * история затирает отметку — **6 падений** в 4 тестах;
  * номер виджета по нарисованным строкам — **2 падения** (`"0"` вместо `"1"`);
  * отказ не снимает отметку — **1 падение**.

`checklist_state` в разборе истории: RED с `return []` — **1 падение**
(`testChecklistStateIsReadFromStoredRow`), GREEN — `python3
Tools/test_chat_v1_history_loading.py` **14 + 4 теста, 0 падений**.

Прочее: `python3 Tools/test_chatv1_feed_window.py` — 16 тестов, 0 падений;
`python3 Tools/test_chat_v1_live_store.py` — 12 тестов, 0 падений; сторож
дизайн-системы — «чисто»; инкрементальная сборка
`~/bin/xcodebuild -project TaskFlow.xcodeproj -scheme TaskFlow -destination 'generic/platform=iOS' -derivedDataPath build_check CODE_SIGNING_ALLOWED=NO -jobs 2 build` —
**BUILD SUCCEEDED, 57 с**, без `clean`; после сборки `xcodebuild`/`xctest`/`XCTRunner`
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
2. Композитный виджет (`_composite`) без `id`/`key` — см. оговорку выше.
3. `Tests/` на этом дереве не собирается (`LOCK-TESTS-MISSING-MODULE-IMPORT-20261117`),
   поэтому новые тесты живут стендом; тест `checklist_state` добавлен в
   `Tests/ChatV1HistoryLoadingTests.swift` и прогоняется стендом истории.
