# Правки по ревью `73abca3e` — слой базы нового чата (17.11.2026)

Ревью коммита «лента чата v1 из локальной базы» вернуло «принять с правками».
Закрыты три пункта: окно ленты и догрузка вверх (п. 1 ревью), поведенческий
стенд слоя базы (п. 2), живой `mergeSaved` в пакете (п. 4). Пункты 3, 5, 6, 7
не закрывались — они названы в конце с порядком работ.

Три коммита в `main`, по строке реестра на каждый: `21a0121a` (окно),
`b353b539` (стенд), и третий — этот, с удалением `mergeSaved`.

## 1. Окно ленты — страница истории 200 и догрузка вверх (`21a0121a`)

Что было: история пишется в базу страницей 200
(`Sources/Features/ChatV1/ChatV1HistoryLoading.swift:16`), а экран читал окно 30
(`Sources/Core/Store/LocalStore.swift:262` — `defaultMessageWindow = 30`) без
limit и без догрузки вверх. В базе 200 строк, на экране 30 — «чат потерял
историю».

Что сделано:

- `Sources/Core/Store/LocalStore.swift:270` — `static let v1MessageWindow = 200`,
  окно `v1FeedNow`/`v1FeedUpdates` по умолчанию берёт его;
- `Sources/Features/ChatV1/ChatV1FeedWindow.swift:15` — правило окна:
  `pageSize` (= `LocalStore.v1MessageWindow`), `shouldRequestOlder(hasOlder:isLoading:)`,
  `grown(window:by:)`;
- `Sources/Features/ChatV1/ChatV1ChatScreen.swift:215` — `loadOlderPage()`:
  курсор — `sequence` самой старой показанной строки, страница читается
  `v1OlderMessages`, окно наблюдения растёт на прочитанное; прокрутка у верха
  ленты (`onScrollGeometryChange`) просит страницу старше; пустая страница
  значит «истории больше нет»;
- `Sources/Core/Store/LocalStore.swift:460` — `v1OlderMessages(chatID:beforeSequence:limit:)`
  и `:473` `v1OlderMessages(chatID:beforeMessageID:limit:)`;
- `Sources/Features/ChatV1/ChatV1HistoryLoading.swift:16` — `pageSize` берётся из
  одного источника (`LocalStore.v1MessageWindow`);
- `ARCHITECTURE-v1.md` §4.1 — правило окна и догрузки (каково окно, каким
  курсором растёт, что значит пустая страница, почему дублей на стыке нет).

Настоящий дефект, который нашёл стенд из пункта 2: `LocalStore.messages(chatID:beforeSequence:)`
декодирует `RoleChatMessage`, а строки v1 лежат в базе как `ChatMessageV1`.
Страница истории по этому читателю возвращала **пусто** при полной базе — то
есть догрузка вверх не работала бы вовсе. Поэтому у ленты свой читатель
(`v1OlderMessages`), а на старое поведение поставлен тест-замок
`testLegacyReaderIsEmptyOnV1Rows`.

**Поправка 17.11.2026 (ревью вернуло этот пункт, B2).** Диагноз выше неверен.
Строки в базе — то же тело, что шлёт сервер (прежний формат), а не
`ChatMessageV1`; пустым был не читатель, а стендовая фикстура: в ней не хватало
обязательного `is_session_marker` (`Sources/Core/Models/RoleChat.swift:225,
:322`), и `try?` в `LocalStore.decode` (`LocalStore.swift:373`) глушил ошибку
декода. Сервер шлёт `is_session_marker` всегда
(`server/src/lib/chatMessages.ts:226`). На настоящем теле оба читателя отдают
одни и те же строки, поэтому тест-замок
`testLegacyReaderIsEmptyOnV1Rows` заменён честной проверкой
`testBothReadersReturnSameRowsOnRealServerBody`, а фикстуры стенда и тестов
приведены к телу сервера. Отдельный читатель `v1OlderMessages` остаётся, но уже
не как «обход сломанного декодера», а как единый путь чтения страницы ленты.

## 2. Стенд слоя базы: поведение, а не текст (`b353b539`)

Что было: `Tools/test_chatv1_local_db.py` проверял исходники текстом
(`check('mergeSaved' not in sources, …)`), `Tools/test_chat_v1_live_store.py`
подставлял `FakeDraftStore` («GRDB в стенде не нужен»). Реальный SQL —
`ORDER BY sequence DESC LIMIT ?`, `DELETE FROM chat_v1_draft` в одной
транзакции, фильтр дубля, пейджинг по курсору — не исполнялся ни разу.

Что сделано — `Tools/test_chatv1_feed_window.py`:

- собирает настоящий GRDB из чекаута пакета (`swift build`, кеш в
  `~/Library/Caches/taskflow-stand`), модуль `NewChatCore`, затем `swiftc`
  компилирует **настоящие** `Sources/Core/Store/LocalDatabase.swift` и
  `LocalStore.swift` (плюс `ChatCacheRow`, `ChatV1DraftStore`,
  `TaskSyncCachePolicy`, общие `Sources/Core/Common/*`, каталог
  `Sources/Core/Models` и `ChatV1FeedWindow`) вместе с поведенческими
  XCTest-тестами `Tools/chatv1_feed_window_stand.swift`;
- `HOME` подменяется до первого обращения к `LocalStore.shared`
  (`--home <каталог>`), поэтому база и WAL лежат во временном каталоге стенда:
  настоящая база приложения не трогается ни на байт, симулятор не нужен;
- коды выхода: 0 — тесты прошли, 1 — тесты упали, 2 — стенд не собрался
  (падение сборки за результат тестов не выдаётся);
- `--root <каталог>` прогоняет тот же стенд против копии кода.

Восемь тестов: окно = 200 и черновик в конце; `commitSaved` в одной транзакции
(наблюдение не видит кадра «черновик и строка вместе»); страница истории
закрывает черновик; вернувшийся после сохранения черновик дубля не даёт;
пейджинг `beforeSequence`/`beforeMessageID` без пропусков и повторов и стык
страниц; `sequence = -1` (порядок и пустая страница за курсором);
уведомление наблюдения ровно одно на запись; правило `ChatV1FeedWindow`.

## 3. `mergeSaved` удалён, стенд видит `Packages/` (этот коммит)

Что было: `Packages/NewChatCore/Sources/NewChatCore/MessageReducerV1.swift:298`
— живой `public static func mergeSaved(`, с восемью тестами в
`Packages/NewChatCore/Tests/NewChatCoreTests/MessageReducerV1Tests.swift`.
Стенд сканировал только `Sources/`, поэтому «слияние убрано» было верно лишь
про приложение.

Что сделано:

- `mergeSaved` и его тесты удалены, вместе с ними ушёл `textLength` — он нужен
  был только слиянию;
- `Tools/test_chatv1_local_db.py` обходит `Sources` **и** `Packages` (543
  файла) — второй раз эта дыра не появится;
- `ARCHITECTURE-v1.md` §4 — прежнее правило слияния помечено удалённым
  механизмом; §4.1 — пометка «механизм удалён 17.11.2026»;
- `docs/2026-11-17-chatv1-review-fixes-2.md:23`, `-fixes-3.md:41` — тот же
  пометкой: описанное там слияние больше не действует, описание оставлено как
  история захода;
- `docs/2026-11-17-chatv1-local-db.md` — стенд исходника с 17.11.2026 обходит и
  `Packages`.

## Числа

| Проверка | RED | GREEN |
| --- | --- | --- |
| `python3 Tools/test_chatv1_feed_window.py` на испорченной копии (`--root`) | 8 тестов, **12 падений**: окно 30 → первая строка `msg-221` вместо `msg-51`; без `DELETE` черновика лента `[msg-live, msg-live]`; страница через старый декодер — `[]` | 8 тестов, **0 падений** |
| `python3 Tools/test_chatv1_local_db.py` после расширения на `Packages/` | 1 провал из 78 (543 файла): `mergeSaved` жив в пакете | 78/78, «Все проверки прошли» |
| `swift test --package-path Packages/NewChatCore` | — (удаление кода: до правки 167 тестов проходили) | **159 тестов, 0 падений** |
| `python3 Tools/test_chat_v1_live_store.py` | — | GREEN 16/16 |
| `python3 Tools/test_chat_v1_history_loading.py` (заглушке `LocalStore` добавлен `v1MessageWindow`) | — | GREEN 13/13 |
| `python3 Tools/design-system-guard.py --diff HEAD` | — | чисто |
| инкрементальная сборка `build_check` (`-jobs 2`, без `clean`) | — | BUILD SUCCEEDED |

`Tests/ChatV1LocalFeedTests.swift` дополнен (окно 200, пейджинг, стык страниц),
но не прогонялся: таргет `Tests/` на этом дереве не собирается посторонними
файлами (618 ошибок). Симулятор, UI-тесты и установка не запускались.

## Что осталось из ревью (не закрывалось)

1. **п. 3, запись черновика и перечитывание ленты на главном потоке** каждые
   150 мс. Правка поведения записи — следующий заход: батчи `DraftWriteBatch`
   увести с главного потока, перечитывание — на своей очереди.
2. **п. 5, черновик всплывает, если сохранённая строка выпала из окна.**
   `LocalStore.fetchFeedWindow` отсекает черновик по `id` только в пределах
   прочитанного окна (фильтр `savedIDs`). Это ровно то поведение, которое
   стенд сейчас и фиксирует: тест `testDraftReturningAfterSaveDoesNotDuplicateRow`
   держит дубль в окне, случай «строка за окном» пока не закрыт. Порядок:
   сначала п. 3 (там же батчи и очередь), затем п. 5 и п. 6 вместе — оба про
   жизненный цикл черновиков.
3. **п. 6, забытые черновики** («вечный набор»): нужен срок жизни и уборка при
   старте/закрытии чата.
4. **п. 7, наблюдение за лентой умирает молча**: ошибка наблюдения сейчас
   гасится молча (цикл `for try await` выходит, экран этого не показывает).
   Правка точечная и независимая — можно делать первой.

## Предложение по мёртвому коду истории

`Sources/Features/ChatV1/ChatV1HistoryLoading.swift:22` `load(chatID:roleMemberIDs:api:)`
не вызывается нигде — ни экраном, ни тестами (`loadAndSave` его заменил).
`:48` `snapshot(...)` вызывается только тестами
(`Tests/ChatV1HistoryLoadingTests.swift:168,177`): экран восстановления идёт
через `savedRow(...)` (сырая строка → `commitSaved`). Предлагаю отдельным
точечным коммитом убрать `load(...)` вместе с `messages(from:)`, если тот
больше нигде не нужен, а `snapshot(...)` — либо удалить вместе с тестами, либо
оставить до первого потребителя; сейчас их не трогаю, чтобы не расширять
границу ревью.
