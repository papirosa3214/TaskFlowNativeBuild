# Правки по двум техническим ревью нового чата v1

Основание: ревью `ed19e744` и `5f26b26b`, строка реестра
`LOCK-CHATV1-REVIEW-FIXES-20261117`. Маршрут
`Sources/Features/Roles/RoleChatRoomLoader.swift:32` в этой работе не тронут:
решения владельца по нему ещё нет.

Что применено из документов:

- `AGENT-CYCLE.md` — строка реестра заведена до правки, правка только по
  разрешённым файлам, точечные проверки (без полных прогонов), симулятор и
  UI-тесты не трогались, коммит только своих файлов, отчёт в `docs/`.
- `ARCHITECTURE-v1.md` — сначала правился документ (§3 ключи блоков, §4
  восстановление снимком и порядок истории/потока), потом код; разбор
  сообщения остался в ядре и на серверной стороне, на телефоне второго
  разбора нет.

## A. Живой ответ не замирает молча

`Sources/Features/ChatV1/ChatV1LiveStore.swift`:

- эффекты редуктора больше не выбрасываются: `apply(_ event:)` передаёт их в
  `register(_:for:)`, `.requestSnapshot` и `.requestReplay(after:)` становятся
  запросом экрана (`snapshotMessageIDs`, `replayAfterByMessageID`);
- новое `recoveryMessageIDs` — то, что экран должен перечитать из истории:
  требование снимка и открытая дыра. Журнала событий у телефона нет, поэтому
  оба эффекта закрываются одним честным путём — сохранённым сообщением, а не
  догадкой;
- `failSnapshot(for:code:)` передаёт факт «снимка нет» в ядро;
- `resolveSnapshot(with:)` снимает и ожидание, и ошибку.

`Packages/NewChatCore/Sources/NewChatCore/MessageReducerV1.swift`:

- `snapshotFailed(_:code:)` — решение ядра, а не экрана: ожидание снято,
  `lastErrorCode = "snapshot_unavailable"`, `retryable = true`, сообщение
  переходит в `.error`, блоки закрываются (`status: .complete`), показанный
  текст остаётся. Недописанный пузырь больше не выглядит растущим.

`Sources/Features/ChatV1/ChatV1ChatScreen.swift`:

- `recoverSnapshots()` / `recoverSnapshot(_:)` перечитывают историю через
  существующий `ChatV1HistoryLoading` (`snapshot(messageID:…)` — та же страница
  истории, поиск по ID), найденный снимок отдают в `resolveSnapshot`, отсутствие
  или сбой — в `failSnapshot`;
- под лентой появляется «Ответ не восстановился: часть текста могла не дойти» и
  кнопка «Повторить» — явная ошибка с повтором вместо молчания.

Тесты (GREEN):

- `Tests/ChatV1LiveStoreTests.swift`: `testFailedSnapshotTurnsMessageIntoExplicitError`,
  `testResolvedSnapshotClearsFailureAndShowsFullText`;
- `Packages/NewChatCore/Tests/NewChatCoreTests/MessageReducerV1Tests.swift`:
  `testSnapshotFailureTurnsPartialMessageIntoExplicitError`,
  `testSnapshotFailureWithoutMessageClearsWaiting`.

Чего нет: воспроизведения самих событий. У телефона нет журнала событий, повтор
и снимок берутся из истории; это записано в комментарии хранилища. Из этого
следует прямое поведение: дыра в нумерации сразу тянет чтение истории, и если
сообщение ещё не сохранено, пользователь видит явную ошибку с повтором, а не
вечный курсор набора. Это и требовалось — молчание исключено.

## B. Порядок истории и потока не зависит от того, что пришло первым

`ChatV1LiveStore` различает прошлое и настоящее: `apply(saved:)` вставляет
сообщение в конец блока истории (перед первым сообщением потока), поток
дописывается в конец. Живой ответ не может встать выше вопроса, даже если
история разрешилась позже; ранее принятый живой поток поздняя история
по-прежнему не откатывает.

Тесты:

- `testFreshAnswerArrivingBeforeHistoryStaysBelowIt` — ответ пришёл потоком
  раньше истории, после применения истории порядок
  `["msg-question", "msg-previous", "msg-answer"]`;
- `testLiveDeltaAfterLateHistoryUpdatesTheAnswerInPlace`.

RED до правки: старый `ChatV1LiveStore.swift` (из `HEAD`) с этими тестами —
2 падения (`["msg-answer", "msg-question", "msg-previous"]`).

Оговорка: на проводе v1 у сообщения нет `created_at`
(`server/src/lib/chatV1/messageTypes.ts`, проверено), поэтому точного времени
сообщения клиенту не приходит; порядок «история — прошлое, поток — настоящее»
записан в `ARCHITECTURE-v1.md` §4.

## C. Разбор сохранённой строки

`Sources/Features/ChatV1/ChatV1HistoryLoading.swift`:

- `eventSeq` берётся из `event_seq` строки, если он есть, иначе 0. Нумерация
  чата (`sequence` = rowid) больше не используется: к позиции события она
  отношения не имеет. В комментарии прямо сказано, что это адаптер прежней
  истории: журнала событий у неё нет, сервер проецирует её с `event_seq: 0`;
- статус — из `stop_reason`: `owner_interrupt` → `.cancelled`, `limit`/`error` →
  `.error`, причины нет → `.complete`. Раньше любая строка была `.complete`;
- текст побеждает прежние `blocks` (второй раскладки на телефоне нет);
- пустой текст блоков не даёт — пустая строка не видимый пузырь.

Тесты: новый `Tests/ChatV1HistoryLoadingTests.swift` (9) и новый стенд
`Tools/test_chat_v1_history_loading.py` (XCTest на macOS без Xcode):
`testTextWinsOverLegacyBlocks`, `testEmptyTextProducesNoBlocks`,
`testChatSequenceIsNotEventPosition`, `testEventSeqComesFromRowWhenPresent`,
`testMissingStopReasonIsComplete`, `testOwnerInterruptIsCancelled`,
`testLimitAndErrorAreErrors`, `testRoleMemberBecomesAssistantAndOtherBecomesOwner`,
`testSnapshotFindsMessageOrReportsMissing`.

RED до правки: старого файла с новым ядром не собрать (инициализатор блока
изменён пунктом D), поэтому прежнее поведение в проверочную копию внесено
инъекцией (позиция из нумерации чата, статус всегда `.complete`) — 6 падений.

## D. Блоки ядра совпадают с документом

- новый `Packages/NewChatCore/Sources/NewChatCore/MessageBlockKindV1.swift`:
  типизированные поля для известных типов — `text(format:content:)`,
  `table`, `widget`, `interactive`, `attachment`, `step`, `thinking`; `data`
  остаётся только у незнакомого типа (`unknown(JSONValue)`);
- `MessageBlockV1` носит `kind`; `content` текстового блока неопционален
  (`MessageBlockV1(blockID:revision:status:text:)`), запасной путь «если пусто —
  возьмём что-то другое» вернуться не может;
- `MessageReducerV1` дописывает дельту в `.text`, не разбирая блок заново;
- `Sources/Core/Models/ChatMessageV1RenderBridge.swift` читает
  `block.content` без `?? ""`.

Документ поправлен раньше кода: в `ARCHITECTURE-v1.md` §3 добавлена таблица
обязательных и необязательных ключей по каждому `type` и правило «`data` у
известного типа не читается».

Тесты: `Packages/NewChatCore/Tests/NewChatCoreTests/MessageBlockV1Tests.swift`
(каждый вид, пустой текст, отказы, «`data` известного типа игнорируется»,
non-finite в `props`), `ChatMessageV1DecodingTests.swift` (известные типы
разбираются в свои поля, незнакомый — в `data`).

## E. Ветки редуктора без тестов

`MessageReducerV1Tests.swift`:

- `testRepeatedBlockStartWithHigherRevisionRequestsSnapshotAndKeepsText` —
  повторный `block.start` с большей ревизией уходит за снимком, показанный
  текст не портится;
- `testDeltaAfterBlockCompleteRequestsSnapshotAndKeepsText` — дельта после
  `block.complete` нарушение, текст не двоится;
- `testBlockCompleteWithEqualRevisionChangesNothing` — равная ревизия ничего не
  меняет, позиция при этом двигается.

Код совпадал с документом (§4, коммит `60a26f72`) — тесты это зафиксировали.

## F. Мелочи из ревью

1. `.connected` на первом подключении больше не грузит историю второй раз:
   флаг `loadedHistory`, `.task` уже загрузил её.
2. Сбой `reloadHistory` после удачной отправки больше не даёт «Сообщение не
   ушло»: ошибка отправки и ошибка перечитывания разделены (`sendError` только
   для отправки, `historyFailed` для истории).
3. `snapshotMessageIDs`/`resolveSnapshot` теперь читает экран (пункт A).
4. `ChatMessageV1DecodingTests.swift` — формулировка исправлена: тело JSON
   разбирается целиком, но `1e400` даёт NaN/infinity и отбрасывается без
   проверки внутри снятого payload.

## Проверки

| Проверка | Результат |
| --- | --- |
| `swift test --package-path Packages/NewChatCore` | 146 тестов, 0 падений (было 141) |
| `python3 Tools/test_chat_v1_live_store.py` | 13 тестов, 0 падений (было 9), RED на старом коде — 2 падения |
| `python3 Tools/test_chat_v1_history_loading.py` | 9 тестов, 0 падений; RED с прежним поведением — 6 падений |
| `python3 Tools/test_chat_message_v1_render_bridge.py` | 10 тестов, 0 падений |
| `python3 Tools/design-system-guard.py --diff HEAD` | чисто |
| `~/bin/xcodebuild … -derivedDataPath build_check CODE_SIGNING_ALLOWED=NO build -jobs 2` | BUILD SUCCEEDED, 1 мин 30 с, после сборки процессов нет |

Симулятор, UI-тесты и установка на iPhone не запускались.

## Что осталось

- Решение по маршруту `Sources/Features/Roles/RoleChatRoomLoader.swift:32` — за
  владельцем; файл не тронут.
- Воспроизведение событий вместо снимка не реализовано: журнала событий у
  телефона нет.
- Внешний вид новых элементов (подпись «Ответ не восстановился» и кнопка
  «Повторить») оценивает владелец.
