# Ответ роли не уезжает под следующий вопрос: конец хода пишет строку на её номер (19.11.2026)

Карточка реестра: `LOCK-CHATV1-TURN-CLOSE-ORDER-20261119`.

## Что видел владелец

В комнате роли на экране v1 (`ChatV1ChatScreen`, открывается из
`Sources/Features/Roles/RoleChatRoomLoader.swift:32–34`): роль ответила, владелец
пишет новое сообщение — оно встаёт **выше** ответа роли. После перезахода
порядок верный. Слово владельца: «роль ответила, я написал новое сообщение — оно
встало выше ответа; после перезахода порядок верный».

## Причина (подтверждена по коду и стендом)

Живой ответ —черновик в `chat_v1_draft`, а черновик не имеет серверного номера:
`LocalStore.fetchFeedWindow` дописывает черновики в хвост с
`sequence: Int.max, isDraft: true` (`Sources/Core/Store/LocalStore.swift:567–581`).

Пока экран открыт, сохранённая строка ответа в `message` не появлялась:

- обработчик `chat:new` на экране v1 только обновлял план
  (`ChatV1ChatScreen.swift:767–771` в старой версии);
- `SyncEngine` выбрасывал тело события (`Sources/Core/Store/SyncEngine.swift:130`)
  и не включал догон без отметки `chats.paging`
  (`SyncEngine.swift:69`); отметку ставила только старая комната
  (`Sources/Features/Roles/RoleChatRoomScreen.swift:2827–2830`);
- новое сообщение владельца сразу ложилось в `message` с серверным `sequence`
  (`LocalStore.completeV1Outgoing`), поэтому вставало выше черновика ответа.

После перезахода строка ответа приходила страницей истории — и порядок
становился правильным. Это же воспроизвёл стенд: до правки лента
`[q1, q2, ответ@9223372036854775807]`, после — `[q1, ответ, q2]`.

## Что изменено

Только путь v1 комнаты роли. Потоки Roles/Sessions не объединялись, разметку
по-прежнему готовит сервер, `RoleReplyMarkdown` и реестр блоков не тронуты,
черновик «под предыдущий вопрос» не переносился.

1. `Sources/Features/ChatV1/ChatV1LiveStore.swift` — конец хода регистрируется
   в `closedMessageIDs`, эти `id` входят в существующий `recoveryMessageIDs`
   (новый API поверх старого механизма, а не второй путь). Добавлены
   `requiresSnapshot(_:)` (снимок ≠ ожидание строки) и `dropClosed(_:)`
   (строки ещё нет — ждём `chat:new`, а не повторный запрос истории).
2. `Sources/Features/ChatV1/ChatV1ChatScreen.swift` —
   - `recoverSnapshot` для закрывшегося хода берёт строку более узкой страницей
     `savedTailRow` и пишет её `commitSaved` (upsert `message` + удаление
     черновика одной транзакцией); для снимка поведение прежнее: нет строки —
     отказ `snapshot_unavailable`;
   - `chat:new` пишет пришедшую строку тем же `commitSaved`
     (`adoptArrivedRow`), но только если черновик с этим `id` есть и живое
     состояние уже не `.streaming` — иначе поздняя запись вернула бы ответ в
     хвост.
3. `Sources/Features/ChatV1/ChatV1HistoryLoading.swift` — `loadAndSave` ставит
   `chats.paging`, когда сервер прислал `has_more` (как старая комната), и
   появился `savedTailRow` (страница `savedTailSize = 20` вместо всего окна).

## Проверка (RED → GREEN, без симулятора)

Стенды на настоящем GRDB, macOS, без Xcode и UI:

```bash
python3 Tools/test_chatv1_feed_window.py        # сценарий бага
python3 Tools/test_chat_v1_history_loading.py   # догон истории
```

RED — те же стенды против `git archive HEAD` (`--root`):

- `testTurnClosePutsSavedAnswerUnderTheOwnerNextQuestion`: «конец хода не
  запросил сохранённую строку ответа»; `["msg-q1","msg-q2","msg-live-answer"]`
  вместо `["msg-q1","msg-live-answer","msg-q2"]`; `[18, 20,
  9223372036854775807]` вместо `[18, 19, 20]`; «черновик ответа остался в
  ленте после записи строки»;
- `testTurnCloseIsNotASnapshotRequest`: `XCTAssertTrue failed`;
- `testPageWithHasMoreTurnsOnSyncCatchUp`: `nil` вместо `"1"` для
  `has_more=true` и `has_more=false`.

GREEN — после правки: `ChatV1FeedWindowStandTests` 16 тестов, `ChatV1TurnClose
StandTests` 3 теста, `ChatV1HistoryLoadingTests` 21 тест,
`ChatV1HistoryPageStandTests` 6 тестов — 0 падений.

Компиляция приложения — одна инкрементальная сборка под устройство
(`-jobs 2`). Три изменённых файла собрались без ошибок; сборка целиком падает
на чужой незакоммиченной правке `Sources/Features/Overview/CompletionHeatmap.swift:503`
(`no exact matches in call to instance method 'draw'`) — к этой работе она
отношения не имеет.

Сторож дизайн-системы по изменённым файлам — чисто.

## Что осталось

- Владелец смотрит порядок в живой комнате сам: внешний вид и «на глаз»
  принимает он, симулятор и установка для этого не запускались.
- Проверка `chat:new` (`adoptArrivedRow`) — экранная логика: стенд покрывает
  её хранилищную часть (перед записью проверяется отсутствие `streaming`),
  сама подстановка строки проверена вычиткой и компиляцией.
