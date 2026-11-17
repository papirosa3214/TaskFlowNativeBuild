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
- `Sources/Features/ChatV1/ChatV1ChatScreen.swift:237` — когда локальная
  страница пуста и сервер говорит, что старше есть, экран забирает страницу
  курсом `before:`, ждёт записи в базу и перечитывает **ту же** локальную
  страницу (`olderPage(before:)`, `:270`); только после этого решает про
  `hasOlderInStore`. Ошибка сети концом истории не считается.

**Где хранится признак «на сервере есть ещё» — в состоянии экрана**
(`serverHasOlder`, `ChatV1ChatScreen.swift:34`, ставится из `loadAndSave` в
`:324`), не в базе. Причина: база хранит строки, а не полноту сервера; признак
не переживает перезагрузку и не должен — первая страница приносит его заново,
и после перезагрузки курсор снова равен самому старому из показанного. База как
второй источник правды о состоянии сервера противоречила бы §4.1.

Конец истории — только ответ сервера «старше нет». Пустая локальная страница,
упавшая сеть и «сервер вернул то, что уже есть» (`!advanced(before:)`) историю
не заканчивают: первые два случая оставляют догрузку включённой, третий
включает её снова при следующей перезагрузке.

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
