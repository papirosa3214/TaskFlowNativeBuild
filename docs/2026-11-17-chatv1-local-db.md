# Лента v1 из локальной базы: черновик живого ответа (17.11.2026)

Задача `LOCK-CHATV1-LOCAL-DB-20261117`. Цель: экран нового чата (`ChatV1ChatScreen`)
держал ленту в памяти и сливал два представления правилами
(`MessageReducerV1.mergeSaved`, порядок через `historyIDs`). От этого владелец
получал баги порядка и потерю хвоста при перезапуске посреди хода.

Стало: **лента рисуется только из локальной базы**. Сеть наполняет базу, живой
ход пишет в неё черновик, переход черновика в сохранённую строку — одна
транзакция. Слияния в памяти и `historyIDs` больше нет: правила «кто с кем
сливается» заменил порядок строк в базе.

## Решения

1. **Отдельная таблица `chat_v1_draft`**, а не переделка `message`. В `message`
   живёт `sequence INTEGER NOT NULL` и тело прежнего формата: ту же базу читают
   старый экран и `SyncEngine`, а дропнуть `NOT NULL` в GRDB без пересборки
   таблицы нельзя. Тело черновика — `ChatMessageV1` (другая схема), поэтому ему
   отдельная таблица, старая не трогается.
2. **Ключ черновика = `message_id` живого ответа.** Сервер выдаёт его заранее
   (`server/src/routes/chats.ts` `replyId = live.v1MessageId() ?? plannedReplyId`),
   и он же становится `id` сохранённой строки. Поэтому переход черновика в
   строку — это upsert и удаление черновика **по одному и тому же `id`**.
3. **`event_seq` порядком не является** (нумеруется внутри сообщения с 1), как
   курсор ленты не используется. Порядок ленты: сохранённые строки по
   `sequence`, черновики в конце.
4. **Запись дельт окном.** События потока приходят десятками в секунду; писать
   транзакцию на каждую нельзя. Дельты копятся по `message_id` и уходят на диск
   окном 150 мс, а закрытое сообщение (`.complete`/`.cancelled`/`.error`)
   пишется сразу — иначе уход из приложения сразу после ответа оставил бы
   обрывок.

## Что изменено

| Файл | Что |
| --- | --- |
| `Sources/Core/Store/LocalDatabase.swift:136` | миграция `v2_chat_v1_draft`: таблица `chat_v1_draft` (`id`, `chat_id`, `payload_json`, `updated_at`) и индекс `chat_v1_draft_on_chat_updated` по `chat_id, updated_at` |
| `Sources/Core/Store/LocalStore.swift:179` | `upsertMessages` теперь идёт через `commitSavedRow`, поэтому страница истории закрывает черновик в той же транзакции (история — существующим путём, второго upsert нет) |
| `Sources/Core/Store/LocalStore.swift:195` | `commitSaved(chatID:payload:)` — сохранённая строка в базу и снятие черновика одной транзакцией |
| `Sources/Core/Store/LocalStore.swift:210` | `commitSavedRow` — прежний upsert `message` плюс `DELETE FROM chat_v1_draft WHERE id = ?`; логика upsert не копировалась, а перенесена сюда и переиспользуется обоими путями |
| `Sources/Core/Store/LocalStore.swift:394` | `DraftRow`, `FeedRow` |
| `Sources/Core/Store/LocalStore.swift:411` | `upsertV1Draft`, `deleteV1Draft` (`:425`), `v1Drafts` (`:433`), `v1FeedNow` (`:439`), `v1FeedUpdates` (`:451`) — наблюдение по образцу `latestMessageUpdates` |
| `Sources/Core/Store/LocalStore.swift:500` | `fetchFeedWindow` — окно сохранённых строк (по `sequence`) плюс черновики в конце; строка, у которой есть и сохранённая запись, и черновик, показывается один раз |
| `Sources/Core/Store/LocalStore.swift:867` | `extension LocalStore: ChatV1DraftStore` |
| `Sources/Core/Store/ChatV1DraftStore.swift` | узкий протокол записи черновика (`upsertV1Draft`, `deleteV1Draft`, `commitSaved`): хранилище живого хода больше не тянет GRDB, поэтому его поведение проверяется на маке без симулятора |
| `Sources/Core/Store/DraftWriteBatch.swift` | окно записи дельт: копит последнее тело по `message_id`, `drain()` отдаёт его один раз |
| `Packages/NewChatCore/Sources/NewChatCore/MessageV1JSONValue.swift` | `ChatMessageV1.jsonData` — тело черновика для базы; пишется вручную (свой `JSONValue` пакета без `Encodable`, с явным экранированием) |
| `Sources/Features/ChatV1/ChatV1LiveStore.swift` | ленты в памяти нет: убраны `messages`, `historyIDs`, `indexByMessageID`, `apply(saved:)`, `insert/update/reorder/reindex`. Осталось: редуктор (`states` — кэш для записи), эффекты (снимок/воспроизведение), окно записи (`scheduleWrite`/`writeNow`/`flushDrafts`), `commitSaved(_:messageID:)` |
| `Sources/Features/ChatV1/ChatV1ChatScreen.swift:167` | лента и история читаются одним наблюдением `LocalStore.shared.v1FeedUpdates` через `ChatV1Feed.messages`; сеть только наполняет базу (`ChatV1HistoryLoading.loadAndSave`), восстановление снимка пишется через `store.commitSaved`; `.onDisappear` — `flushDrafts()` |
| `Sources/Features/ChatV1/ChatV1Feed.swift` | строки базы → сообщения ленты, порядок не пересчитывается; сохранённую строку разбирает прежний `ChatV1HistoryLoading.message(fromStoredPayload:...)`, второго чтения формата не появилось |
| `Sources/Features/ChatV1/ChatV1HistoryLoading.swift` | `loadAndSave(chatID:api:store:)` пишет страницу через `store.upsertMessages`; `savedRow`/`rawRow` отдают тело строки для `commitSaved` |
| `Tests/ChatV1LocalFeedTests.swift` | новая проверка ленты из базы: черновик виден, переход в сохранённую строку без дубля, окно 30+ с черновиком, наблюдение будит экран, перезапуск посреди хода |
| `Tests/ChatV1LiveStoreTests.swift` | переписан под новую проводку: двойник `FakeDraftStore`, проверка редуктора по телам в базе, окно записи, переход, перезапуск |
| `Tests/LocalDbSyncTests.swift` | `testV1BodyThroughUpsertDoesNotBreakTheOldFeed`: v1-тело через `upsertMessages` не ломает прежнюю ленту |
| `ARCHITECTURE-v1.md` §4.1 | решение в документе: лента только из базы, черновик отдельной строкой, переход одной транзакцией, `event_seq` не порядок |
| `Tools/test_chatv1_local_db.py` | стенд исходника: миграция, порядок SQL, транзакция, окно, наблюдение, отсутствие `mergeSaved` — с 17.11.2026 обходит `Sources` **и** `Packages` (в пакете `mergeSaved` тогда ещё жил) |
| `Tools/test_chat_v1_live_store.py` | стенд поведения хранилища на macOS (12 тестов) + `--root` для прогона против копии кода |
| `Tools/test_chat_v1_history_loading.py` | заглушки сетевого клиента и записи в базу для нового `loadAndSave` |

## RED → GREEN

| Что | RED | GREEN |
| --- | --- | --- |
| Тело черновика `MessageV1JSONValue` (5 тестов) | наивное экранирование `"…"` → `Executed 5 tests, with 1 failure`, `Повреждённая строка в позиции 72` | `Executed 5 tests, with 0 failures` |
| Слой базы: миграция, транзакция, окно, наблюдение (`Tools/test_chatv1_local_db.py`, 77 проверок) | прогон против кода `HEAD` (`git archive` в `/tmp/chatv1-red2`): **10 ✓**, «ПРОВАЛЕНО проверок: 70» | **77 ✓ / 0 ✗** «Все проверки прошли» |
| Дельты пишутся окном (`Tools/test_chat_v1_live_store.py --root /tmp/live-red-a`, запись на каждую дельту) | `testDeltasAreBatchedAndLastDeltaWins`: `XCTAssertTrue failed` — в базу ушло тело до закрытия окна; `Executed 12 tests, with 1 failure` | `Executed 12 tests, with 0 failures` |
| Закрытое сообщение пишется сразу (`--root /tmp/live-red-b`, закрытие тоже ждёт окна) | `Executed 12 tests, with 2 failures`: `("nil") is not equal to ("Optional(…complete)")`, `("nil") is not equal to ("Optional("Ответ целиком")")` | `Executed 12 tests, with 0 failures` |
| Проводка хранилища (`Tools/test_chat_v1_live_store.py`, 12 тестов) | RED на старом коде не существует: прежнее API (`messages`, `apply(saved:)`) убрано, копия старого кода с новыми тестами просто не собирается — падение сборки доказательством не считаю | `Executed 12 tests, with 0 failures` |
| Разбор истории (`Tools/test_chat_v1_history_loading.py`, 13 тестов) | поведение не менялось; на `HEAD` тоже GREEN | `Executed 13 tests, with 0 failures` |

`Tests/ChatV1LocalFeedTests.swift` и дополнение в `Tests/LocalDbSyncTests.swift`
**не прогонялись**: они лежат в iOS-тандеме тестов, а симулятор по правилу
владельца не трогается. Тесты писались под правила, проверенные
`Tools/test_chatv1_local_db.py` и стендом хранилища; считать их прошедшими
нельзя.

## Проверки

- `python3 Tools/test_chatv1_local_db.py` — 77/77.
- `python3 Tools/test_chat_v1_live_store.py` — 12/12; `--root` против двух
  намеренно испорченных копий — по падению на каждой.
- `python3 Tools/test_chat_v1_history_loading.py` — 13/13.
- `swift test --package-path Packages/NewChatCore --filter MessageV1JSONValueTests`
  — 5/5 (полный набор пакета не гонял: запрещены полные прогоны).
- `python3 Tools/design-system-guard.py --diff HEAD` — «чисто».
- `pgrep -fl 'xcodebuild|xctest|XCTRunner'` перед сборкой — пусто;
  `xcodegen generate` (новые файлы) и инкрементальная
  `~/bin/xcodebuild … -destination 'generic/platform=iOS' -derivedDataPath build_check CODE_SIGNING_ALLOWED=NO -jobs 2 build`
  → **BUILD SUCCEEDED** за 36 с (первый прогон упал на `JSONValue.parse`:
  в приложении есть свой тип с тем же именем, имя уточнено до
  `NewChatCore.JSONValue`), затем 44 с.
- `build-for-testing` для того же дерева: 618 ошибок в `Tests/`, все в файлах,
  которых задача не касалась (`ChatInlineIcon`, `ChatLiveBlockRegistry`,
  `SessionJSON`…) — таргет тестов не собирается независимо от этой работы.

## Где сейчас не закрыто

1. **Забытые черновики.** Чистки нет: если приложение упало, не дописав
   закрытие, черновик останется и после перезапуска будет виден в ленте как
   живой (статус `streaming`). Нужен проход по `chat_v1_draft` при открытии
   чата: сверить с сервером и либо удалить, либо превратить в сохранённую
   строку. Отдельная работа.
2. **Частота дельт.** Окно 150 мс фиксировано и не адаптируется к длине
   ответа: на очень длинном ответе дельт немного, но тело целиком пишется
   каждые 150 мс — это запись ~нескольких килобайт, а не дельты. Пока
   приемлемо, но при длинных таблицах стоит писать только изменившийся блок.
3. **Старый экран.** Он читает `message` и не знает про `chat_v1_draft`:
   живой ответ нового чата в старом экране не появится, пока не сохранён.
   Ожидаемо (старый экран v1 не показывает), но зафиксировать надо.
4. **`Tests/` не собирается** на этом дереве (618 ошибок в посторонних файлах).
   Новые тесты ленты из базы поэтому не прогонялись — им нужен либо починка
   таргета тестов, либо симулятор по отдельному поручению.
