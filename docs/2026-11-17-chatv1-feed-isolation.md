# Изоляция строки ленты v1 — дельта не обновляет всё окно (17.11.2026)

`LOCK-CHATV1-FEED-ISOLATION-20261117`. Одна UI-функция: изменение одной строки
снимка базы обновляет только её Observable-состояние и не переприсваивает весь
массив сообщений, не декодирует неизменные строки, авторов и чек-листы.

## Что было

`watchFeed` в `ChatV1ChatScreen` на каждый GRDB snapshot вызывал
`ChatV1Feed.messages` на всё окно, делал `messages = [новый массив]` и обходил
все сохранённые payload для чек-листа и автора. Соседние строки и экран
пересобирались вместе с одной активной.

## Что изменено

| Файл | Что |
| --- | --- |
| `Sources/Features/ChatV1/ChatV1FeedProjection.swift` (новый) | устойчивые `@MainActor @Observable` объекты строк, идентичность `messageID`; список меняется только при добавлении/удалении/смене порядка ID; отпечаток `payload`+`isDraft` — краткоживущее UI-состояние, `@ObservationIgnored` |
| `Sources/Features/ChatV1/ChatV1ChatScreen.swift` | `ForEach` по стабильным объектам, без родительского массива `[ChatMessageV1]` и словаря авторов; `isWorking` из проекции |
| `Sources/Features/ChatV1/ChatV1MessageRow.swift` | `ChatV1ProjectedMessageRow` читает `row.message` и `row.author` внутри строки |
| `ARCHITECTURE-v1.md` | §4.5 — правило дельты; слой проекции в таблице слоёв; автор живёт на объекте строки |
| `Tests/ChatV1FeedProjectionTests.swift` (новый) | реальное Observation: 3 строки, payload одной, членство, сосед, draft→saved, `isWorking` |
| `Tools/test_chatv1_feed_projection.py` (новый) | стенд на production-хелпере; `--naive` — прежнее обновление всего массива |

SQL и `ValueObservation` не менялись: база по-прежнему единственный источник.
Это не второй feed и не хранилище истории. Оптимизация raw SQL — отдельная
граница.

Не обещается изоляция блока внутри одной активной строки. Здесь изолируется
одна строка от остальной ленты и экрана.

Разбор изменившихся байт — существующие `ChatV1Feed` / `ChatV1HistoryLoading` /
`ChatV1MessageAuthor`. Своего JSON/markdown-парсера нет. `applyHistory` — только
для изменившейся сохранённой строки; optimistic pending store не трогали.

## Проверки

RED на реализации с прежним обновлением всего массива
(`python3 Tools/test_chatv1_feed_projection.py --naive`): 4 теста, 19 падений
(decoder на все строки, новые objectID, родитель стреляет, соседние объекты
не `===`).

GREEN на стабильной: `python3 Tools/test_chatv1_feed_projection.py` — 4/4 и
статика экрана. Тест вызывает настоящий production-хелпер, не копию алгоритма
в стенде.

`swiftc -parse` изменённых Swift-файлов — чисто.
`python3 Tools/design-system-guard.py --diff HEAD` — чисто.
`xcodegen generate` — проект с новым файлом, без сборки.

Симулятор, Xcode, UI-тесты, установка, сервер и агенты не запускались.

## Ограничения

- Дельта внутри одной активной строки (блок, chunk текста как Observation
  блока) этой работой не закрывается.
- Raw SQL и механизм `ValueObservation` не оптимизировались.
- Коммит без push — по поручению этой задачи.

## Ревью и установка на iPhone

Независимое ревью bdff8da9: существенных дефектов нет. Проверена реальная
проводка projection → ForEach → обёртка строки; parent не читает payload
строк. --naive доказывает чувствительность теста к мутации apply, а не запуск
старого UI. SQL и изоляция блоков внутри активного сообщения остаются за границей.

По поручению владельца собрана и установлена версия
`3fc04a5abd811b9872dfdb5ba9c928ea98be7f2a`: прежнее окно композера,
различимый вид собственных сообщений, стабильные строки и приращение thinking.
Инкрементальная Release build_device, -jobs 2, без clean: BUILD SUCCEEDED,
127 секунд. Полная команда штатного установщика: `xcodebuild -project TaskFlow.xcodeproj -scheme TaskFlow -configuration Release -destination id=00008150-001545400144401C -derivedDataPath build_device -jobs 2 -allowProvisioningUpdates build`.
`devicectl device install app` подтвердил App installed для com.maksim.taskflow.native.
Лог сборки: build_logs/install-3fc04a5a-2026-11-17.log.
Серверный новый producer действий ещё не выложен; наличие вида не означает
живые действия. UI-тесты/симулятор/визуальная приёмка не выполнялись.
