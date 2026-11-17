# Чат v1: третий заход правок ядра по ревью `88fe8663`

Дата: 17.11.2026. Работа: строка реестра `LOCK-CHATV1-REVIEW-FIXES-20261117`
(третий заход). Ветка `main`, база `88fe8663`.

## Цель

Закрыть три блокирующих и одно существенное замечание ревью: слияние
истории с живым потоком теряло более полный текст и оставляло вечный курсор,
серверный статус закрытого сообщения игнорировался, `limit` показывался как
ошибка, признак «сохранён частично» на новом экране пропал.

## Решение: сначала документ

`ARCHITECTURE-v1.md`:

- §3 — у сохранённой строки истории появилось поле `partial` (на провод v1 не
  попадает; живой поток к `message.complete` всегда полон);
- §4 — текст в слиянии побеждает по полноте: сохранённая строка длиннее живого
  обрывка → берётся её текст. Статус закрытой строки принимается, `streaming`
  в записи сервера не бывает, поэтому живого статуса после слияния с закрытой
  строкой быть не может. Живой статус остаётся только пока строка ещё идёт.
  Восстановление, принёсшее больше текста, считается удавшимся;
  не принёсшее — терминальная ошибка снимка;
- §4 — `stop_reason: "limit"` теперь `.cancelled`, как в прежнем разборе
  (`ChatMessageInterruption` даёт для `limit` «Ответ прерван», без слова
  «ошибкой»).

Отступление от брифа, названное явно: бриф предлагал признак «строка закрыта и
`row.eventSeq <= live.eventSeq`». Он не введён: прежняя история приходит с
`event_seq: 0` (`server/src/lib/chatV1/projectLegacyMessage.ts`), поэтому
условие по `eventSeq` либо ничего не отсекает, либо ломает именно тот сценарий,
ради которого делалась правка (потерянный хвост: `row.eventSeq = 0` всегда
меньше живого). Признак закрытого хода — сам статус строки, как и написано в
документе.

## Что изменено

1. **Слияние истории с живым потоком** —
   `Packages/NewChatCore/Sources/NewChatCore/MessageReducerV1.swift:291`
   (`mergeSaved`; **механизм удалён 17.11.2026** — ревью `73abca3e`, пункт 3:
   функция и её тесты убраны из пакета, пункт описан как история захода, см.
   `docs/2026-11-17-chatv1-local-db-fixes.md`): текст берётся у более полной
   стороны (`rowLength > liveLength`
   → текст строки), статус — от сервера, если строка закрыта; при закрытом
   статусе блоки закрываются (`closed`), поэтому курсор набора снимается.
   Ветка «восстановление принесло больше текста» теперь применяет строку и
   снимает ожидание; терминальная ошибка снимка (`snapshot_incomplete`) осталась
   только для закрытой строки, которая не принесла ни одного нового знака.
2. **Статус закрытого сообщения** — то же место: `status = closedOnServer ?
   row.status : live.status`. Экранные следствия
   (`Sources/Features/ChatV1/ChatV1LiveStore.swift`,
   `Sources/Features/ChatV1/ChatV1ChatScreen.swift`) получили корректный статус
   без правок собственной логики.
3. **`limit` — не ошибка** —
   `Sources/Features/ChatV1/ChatV1HistoryLoading.swift:147`:
   `case "owner_interrupt", "budget_exhausted", "limit": return .cancelled`.
4. **`isPartial`** — `Packages/NewChatCore/Sources/NewChatCore/ChatMessageV1.swift`
   (поле `partial`, по умолчанию `false`, на провод не попадает),
   `Sources/Features/ChatV1/ChatV1HistoryLoading.swift` (перенос `partial` из
   строки), `Sources/Features/ChatV1/ChatV1MessageRow.swift:27`
   (`isPartial: message.partial`). Вид — существующий `ChatInterruptionBadge`,
   без своих `tint`/`background`/`overlay`/`scaleEffect`.

Мелочи:

- `ChatV1ChatScreen.swift` — снят устаревший комментарий про
  `.connected`/`loadedHistory`; у перечитывания истории после отправки своя
  ошибка `refreshError` с кнопкой «Обновить» (`reloadHistory()` теперь
  возвращает `Bool`);
- `ChatV1LiveStore.swift` — комментарий про «более ранние страницы» заменён
  фактом (`ChatV1HistoryLoading.pageSize = 200`, пагинации нет); в условии
  плашки снимка расставлены скобки.

## Тесты

RED снят на коде до правки, GREEN — после.

| Проверка | До правки | После |
| --- | --- | --- |
| `swift test --filter MessageReducerV1Tests` | 34 теста, 9 падений в 4 тестах | 34 теста, 0 падений |
| `python3 Tools/test_chat_v1_history_loading.py` | 13 тестов, 2 падения (`limit` → `.error`, `partial` не переносится) | 13 тестов, 0 падений |
| `python3 Tools/test_chat_v1_live_store.py` | 16 тестов, 5 падений в 2 тестах | 16 тестов, 0 падений |
| `swift test` (весь пакет, один раз в конце) | — | 156 тестов, 0 падений |
| `python3 Tools/design-system-guard.py --diff HEAD` | — | чисто |
| инкрементальная сборка `build_check` | — | BUILD SUCCEEDED, 48 с |

Новые и переписанные тесты:

- `Packages/NewChatCore/Tests/NewChatCoreTests/MessageReducerV1Tests.swift`:
  новый `testMergeSavedFullerClosedRowWinsOverLiveFragment` (обязательный случай
  `rowLength > liveLength`: текст строки, статус строки, блок закрыт, курсор
  снят, поздние дельты не применяются), новый
  `testMergeSavedFullerRowResolvesWaitingInsteadOfFailing`, переписан
  `testMergeSavedClosedRowKeepsLongerLiveTextAndCloses` (текст побеждает по
  полноте, статус серверный), `testMergeSavedFillsEmptyLiveMessage` ждёт
  `.complete`;
- `Tests/ChatV1LiveStoreTests.swift`: `testLateHistoryDoesNotRollBackLiveStream`
  заменён на `testLateSavedRowRestoresLostTailAndClosesMessage` (потерянный
  хвост восстанавливается, курсор снят, плашки сбоя нет) и добавлен
  `testShorterClosedRowKeepsLiveTextAndRemovesCursor`;
- `Tests/ChatV1HistoryLoadingTests.swift`: `testLimitAndErrorAreErrors` разделён
  на `testLimitIsCancelled` и `testErrorStopReasonIsError`, добавлен
  `testPartialIsKeptOnMessage`.

## Что осталось

- Пагинации истории нет (`pageSize = 200`) — это не регрессия, но и не сделано.
- Причина остановки (`stop_reason`) в контракт сообщения v1 не входит, поэтому
  плашка прерывания показывает общий текст «Ответ прерван», без указания, кто
  остановил ход. Расширять контракт ради подписи в этой работе не стал.
- `ChatMessageV1.partial` не декодируется из JSON провода: поле приходит только
  от чтения истории. Если сервер начнёт отдавать его в событии, декодирование
  нужно добавить отдельной правкой.
