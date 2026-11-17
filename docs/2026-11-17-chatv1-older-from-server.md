# Лента v1: догрузка вверх спрашивает сервер (17.11.2026)

Ревью вернуло работу «принять с правками». B1 (стенд писал в настоящую базу
приложения) закрыт до этой работы коммитом `69470d30`; здесь закрыты B3, B2 и S1.

Код: `ad8a4b2158fd2d8db345e1eeafdc3d7dd4d80bb4` (main), отчёт — этот документ.

## B3. «Догрузка вверх» была недостижима

Что было. Писатели таблицы `message` кладут только первую страницу: `after:
cursor` в синхронизации, одна страница 200 в `ChatV1HistoryLoading.loadAndSave`
и та же страница без `before:` в старом экране ролей. Курса «старше» не
существовало ни у одного писателя. `loadOlderPage` читает только базу, поэтому
на любом чате длиннее 200 строк первая же прокрутка отдавала пустую страницу и
экран ставил `hasOlderInStore = false`: владелец видел «истории больше нет».

Сервер при этом умеет и то, и другое: `?before=` (`server/src/routes/chats.ts:1096-1105`),
`has_more` как «есть строки старше окна» (`:1140-1148`), и клиент эти поля уже
получал (`Sources/Core/Networking/APIClient+LocalSync.swift:88`) — но
`loadAndSave` выбрасывал `has_more`.

Что сделано (правило §4.1 «сеть только наполняет базу»):

- `Sources/Features/ChatV1/ChatV1OlderPage.swift` (новый файл — §5 п.6, не в
  существующий большой файл): `save(page:hasMore:chatID:store:)` (`:41`) пишет
  страницу в базу тем же `LocalStore.upsertMessages` и возвращает факты:
  `rows`, `oldestSequence` (курсор следующей страницы — `sequence` сервера и
  есть его `rowid`), `hasMore`; `advanced(before:)` (`:30`) отвечает, уводит ли
  страница курсор назад. Пустое тело в базу не пишется вовсе.
- `Sources/Features/ChatV1/ChatV1FeedWindow.swift:40` —
  `shouldAskServer(serverHasOlder:)`: `true` — спрашивать, `false` — старше нет,
  `nil` — сервер отдал чат целиком.
- `Sources/Features/ChatV1/ChatV1HistoryLoading.swift:61` —
  `loadOlderAndSave(chatID:before:api:store:)` (запрос
  `roleChatMessagesPage(id:before:limit:)`); `:42` `loadAndSave` теперь
  возвращает `has_more`.
- `Sources/Features/ChatV1/ChatV1ChatScreen.swift:280` (`loadOlderPage`) —
  когда локальная страница пуста и сервер говорит, что старше есть, экран
  забирает страницу курсом `before:`, ждёт записи в базу и перечитывает **ту
  же** локальную страницу (`olderPage(before:)`, `:351`); только после этого
  решает про `hasOlderInStore` правилом
  `ChatV1FeedWindow.olderOutcome`. Ошибка сети и сбой чтения базы концом
  истории не считаются.

**Где хранится признак «на сервере есть ещё» — в состоянии экрана**
(`serverHasOlder`, `ChatV1ChatScreen.swift:34`, ставится из `loadAndSave` в
`:308`, а `serverAnswerKnown` — в `:410` после удачного `reloadHistory()`),
не в базе. Причина: база хранит строки, а не полноту сервера; признак
не переживает перезагрузку и не должен — первая страница приносит его заново,
и после перезагрузки курсор снова равен самому старому из показанного. База как
второй источник правды о состоянии сервера противоречила бы §4.1.

Конец истории объявляет только ответ сервера («старше нет») — с одной оговоркой,
найденной ревью `a53f37b0`: пока первая страница ещё не ответила, `nil` значит
«не спрашивали», и в этом состоянии экран историю не закрывает
(`serverAnswerKnown` в `ChatV1FeedWindow.olderOutcome`). Пустая локальная
страница, упавшая сеть и сбой чтения базы историю не заканчивают: они оставляют
догрузку включённой.

Правка 17.11.2026 по ревью: сбой чтения базы (`olderPage` → `nil`) — не «пустая
страница»; разбор и сеть различаются следом на экране (`olderPageError` против
молчания), а «сервер отдал страницу, а в базе её не видно» больше не висит
молча: курсор помечается, и в том же слоте появляется кнопка «Обновить».
Кнопка нужна потому, что своего обновления у этой беды нет: лента вниз не
тянется, а повтор тем же курсором погашен `stalledOlderCursor`.

## B2. Неверный диагноз и тест-замок на артефакт фикстуры

Стендовые строки и `savedRow` в `Tests/ChatV1LocalFeedTests.swift` не содержали
`is_session_marker`, а `RoleChatMessage` требует его
(`Sources/Core/Models/RoleChat.swift:225`, ключ `:322`); `try?` в
`LocalStore.decode` (`Sources/Core/Store/LocalStore.swift:373`) глушил ошибку.
Поэтому «старый читатель на v1-строках пуст» было свойством фикстуры, а не
продакшна: сервер шлёт `is_session_marker` всегда
(`server/src/lib/chatMessages.ts:226`).

Сделано:

- `Tools/chatv1_feed_window_stand.swift:32-52` — фикстура как тело сервера:
  `id`, `chat_id`, `from_user_id`, `from_user_name`, `kind`, `text`,
  `is_session_marker`, `sequence`, `created_at`.
- Тест-замок `testLegacyReaderIsEmptyOnV1Rows` заменён на
  `testBothReadersReturnSameRowsOnRealServerBody` (`:205`): оба читателя
  (`LocalStore.messages(beforeSequence:)` и `v1OlderMessages`) на настоящем теле
  отдают одни и те же строки.
- `Tests/ChatV1LocalFeedTests.swift` — та же настоящая фикстура.
- Поправка сохранена и усилена: `ARCHITECTURE-v1.md` §4.1 (абзац «Поправка
  17.11.2026» не откачен) и `docs/2026-11-17-chatv1-local-db-fixes.md` (добавлен
  абзац «Поправка 17.11.2026 (B2)» — прежняя формулировка помечена как неверная,
  а не удалена).

## S1. `Tests/ChatV1LocalFeedTests.swift` согласован с кодом

`testPagingUpJoinsPagesWithoutGapsOrDuplicates` читал страницу прежним
`LocalStore.messages(beforeSequence:)` (`:172,181,189` в прежней версии) —
переведён на `v1OlderMessages(chatID:beforeSequence:)` и
`v1OlderMessages(chatID:beforeMessageID:)`, тест стал `async throws`. Ожидания
`51...250` / `1...50` на текущем коде выполнимы: те же утверждения прогоняются
в стенде (`Tools/chatv1_feed_window_stand.swift`,
`testPagingUpJoinsPagesWithoutGapsOrDuplicates`). Сам таргет `Tests/` на этом
дереве не собирается посторонними файлами (618 ошибок), поэтому файл проверен
согласованием с кодом и стендом, а не прогоном.

## Числа RED → GREEN

| Проверка | RED (испорченная копия через `--root`) | GREEN |
| --- | --- | --- |
| `python3 Tools/test_chatv1_feed_window.py` | 12 тестов, **3 падения**: `ChatV1OlderPage.save` не пишет в базу — страница с сервера в окно не попадает (пустой список вместо `msg-51…msg-250`), повторная страница даёт 0 строк | 12 тестов, **0 падений** (было 9 тестов) |
| то же, второе повреждение | 12 тестов, **2 падения**: `shouldAskServer` всегда `false` — экран никогда не спрашивает сервер | — |
| `python3 Tools/test_chat_v1_history_loading.py` | новое поведение — возврат `has_more` и курсор `before:`; RED снят первым повреждением (страница не пишется): тест `testOlderPageIsRequestedWithCursorAndSaved` смотрит запись в базу | 17 тестов, **0 падений** (было 13) |
| `python3 Tools/test_chatv1_local_db.py` | — | все проверки прошли |
| `python3 Tools/test_chat_v1_live_store.py` | — | GREEN 12/12 |
| `python3 Tools/design-system-guard.py --diff HEAD` | — | чисто |
| сборка `build_check` (`-jobs 2`, без `clean`) | первая попытка: `ChatV1OlderPage` не в сгенерированном проекте (`cannot find type in scope`) | после `xcodegen generate` — BUILD SUCCEEDED |

Симулятор, UI-тесты, установка на iPhone и `clean` не запускались.

## Что осталось незакрытым

- **S2 (нагрев).** `loadOlderPage` при каждой прокрутке перезапускает
  наблюдение (`watchFeed()`), а окно растёт на прочитанное: на длинной истории
  это повторные подписки и повторный разбор окна. Отдельная работа — растить
  окно без перезапуска наблюдения.
- **S3 (`try?` при декоде).** `LocalStore.decode` (`LocalStore.swift:373`)
  по-прежнему глушит ошибку разбора строки: битая строка просто исчезает из
  ленты. Правильнее считать и показывать отказ, но это меняет поведение
  старого читателя — отдельное решение.
- **Мёртвый код истории.** `ChatV1HistoryLoading.load(chatID:roleMemberIDs:api:)`
  не вызывается нигде; `snapshot(...)` — только тестами. Удаление не входило в
  эту правку.
- **Нет проброса `serverHasOlder` в UI.** Экран не показывает «загружаю
  старше»: индикатор потребует нового состояния и вида, а это уже правка вида,
  которую оценивает владелец.
- **`Tests/` не собирается на этом дереве** (618 ошибок в посторонних файлах):
  `Tests/ChatV1LocalFeedTests.swift` и `Tests/ChatV1HistoryLoadingTests.swift`
  согласованы с кодом, но прогон невозможен; те же утверждения живут в стендах.

---

# Второй заход 17.11.2026: компиляция тестов и «страница не разобралась»

Повод — ревью коммита `ad8a4b21` («принять с правками», одно блокирующее
замечание). Закрыты два пункта, остальные замечания ревью не трогались (список
— в конце раздела).

## Блокирующее: тестовый таргет не компилировался из-за нашего файла

Причина: `Tests/ChatV1HistoryLoadingTests.swift` обращался к символам стенда
(`APIClient.resetStand()`, `APIClient.standPage`, `APIClient.standError`,
`APIClient.standCalls`, `APIClient.Page(data:hasMore:)`, `LocalStore()`,
`store.writes`) и не импортировал модуль приложения. В `Sources/` таких
символов нет: настоящая страница — `struct RoleChatMessagesPage { let data: Data;
let hasMore: Bool? }` (`Sources/Core/Networking/APIClient+LocalSync.swift:41-48`),
`LocalStore` открывается только через `LocalStore.shared`
(`Sources/Core/Store/LocalStore.swift:29` — `private init()`). Таргет
`TaskFlowTests` забирает каталог `Tests` целиком (`project.yml:379-383`) и
входит в тест-схему (`project.yml:453`), поэтому в чужой файл упирался любой,
кто собирал тесты.

Выбран вариант (б) — унести проверки страницы и курсора в стенд. Причина:
вариант (а) (внедряемый источник страницы + внедряемое хранилище) ради одного
теста потянул бы правки в `Sources/Core/Networking`; стенд уже компилирует
нужные исходники напрямую и исполняет эти проверки по-настоящему.

Что сделано:

- `Tools/chatv1_history_page_stand.swift` (новый) — `ChatV1HistoryPageStandTests`
  с четырьмя прежними проверками страницы (`testFirstPageReturnsServerHasMore`,
  `testOlderPageIsRequestedWithCursorAndSaved`, `testOlderPageKeepsServerNoMore`,
  `testNetworkFailureIsAnError`), перенесены без изменения смысла.
- `Tests/ChatV1HistoryLoadingTests.swift` — остались только 13 проверок разбора
  сохранённой истории (`ChatV1HistoryLoading.messages(from:)` и
  `snapshot(...)`), без сети и базы. Добавлен импорт
  `#if canImport(TaskFlow) / @testable import TaskFlow / #endif` — без него файл
  не собирался (`error: cannot find 'ChatV1HistoryLoading' in scope`); условие
  нужно потому, что стенд компилирует исходники без модуля `TaskFlow`.
- `Tools/test_chat_v1_history_loading.py` — стенд страницы подключён к сборке и
  к прогону (`ChatV1HistoryPageStandTests` исполняется тем же запуском), иначе
  перенесённые проверки перестали бы исполняться вовсе.

## Существенное: «страница пустая» ≠ «страницу не разобрал»

`ChatV1OlderPage.rows` глушил ошибку через `try?`, тело без `messages`
превращалось в пустую страницу, экран объявлял конец истории при живом
`has_more = true` (`ChatV1ChatScreen.swift`, прежняя строка 254).

- `Sources/Features/ChatV1/ChatV1OlderPage.swift` — `enum PageError: Error,
  Equatable { case unreadableBody }`; `rows(in:)` бросает ошибку на оборванном
  JSON, не-объекте в корне, отсутствующем/не-массиве `messages` и на элементе
  без объекта. `messages: []` остаётся честной пустой страницей.
- `Sources/Features/ChatV1/ChatV1FeedWindow.swift:50` —
  `static func olderEndsHistory(serverHasOlder: Bool?) -> Bool { serverHasOlder != true }`:
  конец истории — слово сервера (`false` — «старше нет», `nil` — страниц нет,
  чат отдан целиком), а не наше наблюдение над базой.
- `Sources/Features/ChatV1/ChatV1ChatScreen.swift:280-348` — `loadOlderPage()` ловит
  ошибку страницы (`do/catch` вместо `try?`) и в этом случае историю не
  закрывает; пустая страница при `has_more = true` закрывает не историю, а
  повторный запрос того же курсора (`@State stalledOlderCursor`, сбрасывается в
  `reloadHistory()`), поэтому прокрутка не крутит один и тот же запрос вечно;
  выход из этого состояния — кнопка «Обновить» в слоте догрузки.

## RED → GREEN

| Проверка | RED | GREEN |
| --- | --- | --- |
| `python3 Tools/test_chatv1_feed_window.py` (разбор страницы) | 14 тестов, 5 падений: `XCTAssertThrowsError failed: did not throw an error` на пяти видах битого тела | 14/14 |
| `python3 Tools/test_chatv1_feed_window.py` (правило конца истории) | не собирается: `error: type 'ChatV1FeedWindow' has no member 'olderEndsHistory'` (3 строки стенда) | 15/15 |
| `python3 Tools/test_chat_v1_history_loading.py` | — | 13 тестов разбора + 4 теста страницы, 0 падений |
| `python3 Tools/test_chatv1_local_db.py` | — | все проверки прошли |
| `python3 Tools/test_chat_v1_live_store.py` | — | 12/12 |
| `python3 Tools/design-system-guard.py --diff HEAD` | — | чисто |
| `xcrun swiftc -typecheck Tests/ChatV1HistoryLoadingTests.swift` (arm64 iphoneos, `@testable import TaskFlow`) | без `@testable import TaskFlow`: `error: cannot find 'ChatV1HistoryLoading' in scope` | 0 ошибок |

## Сборка

`xcodegen generate` — проект пересобран. Затем одна инкрементальная сборка без
`clean`:

```
~/bin/xcodebuild -project TaskFlow.xcodeproj -scheme TaskFlow \
  -destination 'generic/platform=iOS' -derivedDataPath build_check -jobs 2 \
  CODE_SIGNING_ALLOWED=NO build-for-testing
```

Результат: **EXIT=65 за 22.5 с**. Цель `TaskFlow` собралась — изменённые
`ChatV1ChatScreen.swift` и `ChatV1OlderPage.swift` скомпилированы
(`build_check/Build/Intermediates.noindex/TaskFlow.build/Debug-iphoneos/TaskFlow.build/Objects-normal/arm64/`,
`TaskFlow.swiftmodule` выдан), фаза «Сторож дизайн-системы» прошла. Падает
`emit-module` тестового бандла — и **ни одной ошибки из нашего файла**:
`Tests/ChatV1HistoryLoadingTests.swift` встречается в логе ровно один раз, в
списке компилируемых файлов. Ошибки идут из посторонних файлов каталога
`Tests`, сломанных до этой правки (в скобках — строк ошибок в логе):

`Tests/SessionLiveBlocksRenderTests.swift` (67), `Tests/SessionLiveTurnTests.swift`
(48), `Tests/RoleWorkFooterTests.swift` (20), `Tests/ChatLiveBlockScopeTests.swift`
(8), `Tests/ChatV1LiveStoreTests.swift` (3), по одной — `TaskPreparationReplyTests`,
`SessionTodosTests`, `SystemControlViewModelTests`, `OwnerCommandTests`,
`ClosedTasksFeedTests`, `ChatStoriesScrollTests`, `ChatMessageV1RenderBridgeTests`,
`ChatLinkPresentationTests`, `ChatInlineIconTests`, `AttentionInboxTests`.
Тексты: `cannot find type 'ApiAttentionTicket' in scope`, `cannot find type
'ChatInlineIcon' in scope`, `cannot find type 'ChatLiveBlockRegistry' in scope`,
`cannot find type 'SessionJSON' in scope`. Всего в логе 47 файлов из
`Tests/Sources/Packages`.

То есть `build-for-testing` на этом дереве невозможен не из-за нашей правки, а
из-за давнего долга чужих файлов в таргете `Tests`; чинить их — вне строки
`LOCK-CHATV1-OLDER-FROM-SERVER-20261117`. Наш файл доказан отдельно: проверка
типов против настоящего модуля приложения даёт 0 ошибок, а без импорта модуля
падает. Симулятор, UI-тесты и установка не запускались.

## Не закрыто (замечания ревью, отдельный заход)

- нагрев окна при каждой догрузке (`watchFeed()` перезапускается на каждую
  страницу);
- полный переразбор окна на каждый эмит;
- гонка при пересоздании подписки;
- повторный разбор тела страницы после разбора при сохранении;
- блокирующий `try queue.write` под видом фоновой записи;
- `Tests/` целиком по-прежнему не собирается (15 посторонних файлов выше,
  отдельная строка реестра `LOCK-TESTS-MISSING-MODULE-IMPORT-20261117`).

Правки по ревью 17.11.2026 (`d68b1b20`, `9fc3272b`, этот заход):
- `nil` со страницы старше больше не затирает известное `true`
  (`serverHasOlder = facts.hasMore ?? serverHasOlder`);
- сбой чтения базы — `nil`, а не пустая страница: решение вынесено в
  `ChatV1FeedWindow.olderOutcome(readFailed:locallyEmpty:serverHasOlder:)`
  и покрыто стендом (5 исходов), потому что сам экран стенд не собирает;
- неразобранное тело страницы оставляет след (`refreshError`), сеть — нет;
- «нет видимого признака ошибки догрузки» снят только для дефекта тела;
  сетевая ошибка по-прежнему молчит осознанно (повтор по следующей прокрутке);
- `reloadHistory` и правда сбрасывает `stalledOlderCursor` — прежний пункт был
  устаревшим;
- `Facts.advanced(before:)` остался только у стенда: в экране его больше нет.
