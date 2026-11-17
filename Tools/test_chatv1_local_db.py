#!/usr/bin/env python3
"""Лента нового чата v1 читается из базы, черновик живёт отдельно
(LOCK-CHATV1-LOCAL-DB-20261117).

Проверки статические: они ловят то, чего не поймает сборка, — «второе
представление ленты в памяти», «черновик не удалён при сохранении», «окно
чтения не одно», «дельта пишется отдельной транзакцией», «сохранённая строка
пошла вторым upsert-путём». Само поведение GRDB проверяют юнит-тесты
`Tests/ChatV1LocalFeedTests.swift` и `Tests/ChatV1LiveStoreTests.swift`
(их гоняет владелец на маке: цель тестов — iOS-симулятор).

Запуск: python3 Tools/test_chatv1_local_db.py [--root <каталог>]
`--root` нужен, чтобы прогнать те же проверки на старом коде (`git archive`):
падение там и есть доказательство RED.
"""
from pathlib import Path
import argparse
import sys

parser = argparse.ArgumentParser()
parser.add_argument('--root', default=None)
args = parser.parse_args()

root = Path(args.root).resolve() if args.root else Path(__file__).resolve().parents[1]
failures: list[str] = []


def check(condition: bool, message: str) -> None:
    if condition:
        print(f'  ✓ {message}')
    else:
        failures.append(message)
        print(f'  ✗ {message}')


def read(rel: str) -> str:
    path = root / rel
    if not path.exists():
        failures.append(f'нет файла: {rel}')
        return ''
    return path.read_text()


def squash(source: str) -> str:
    """Текст без переводов строк: сигнатура может быть записана в столбик."""
    return ' '.join(source.split())


def body_of(source: str, signature: str) -> str:
    """Тело функции по её сигнатуре: от строки сигнатуры до закрывающей скобки
    на том же отступе. Грубо, но для проверок «что внутри» хватает."""
    index = source.find(signature)
    if index < 0:
        return ''
    start = source.rfind('\n', 0, index) + 1
    indent = len(source[start:index]) - len(source[start:index].lstrip())
    lines = source[start:].split('\n')
    collected = [lines[0]]
    for line in lines[1:]:
        if line.strip() and (len(line) - len(line.lstrip())) <= indent and line.strip().startswith('}'):
            collected.append(line)
            break
        collected.append(line)
    return '\n'.join(collected)


# ── 1. Миграция: отдельная таблица черновика ──────────────────────────────
print('Миграция черновика')
database = read('Sources/Core/Store/LocalDatabase.swift')
check('v2_chat_v1_draft' in database, 'есть миграция v2_chat_v1_draft')
check('chat_v1_draft' in database, 'миграция создаёт таблицу chat_v1_draft')
draft_migration = body_of(database, 'registerMigration("v2_chat_v1_draft"')
check('payload_json' in draft_migration, 'в черновике лежит тело (payload_json)')
check('chat_id' in draft_migration, 'у черновика есть chat_id')
check('updated_at' in draft_migration, 'у черновика есть updated_at')
check('primaryKey()' in draft_migration and '"id"' in draft_migration,
      'ключ черновика — id (message_id живого ответа)')
check('chat_v1_draft_on_chat_updated' in database, 'есть индекс по chat_id, updated_at')
check('registerMigration("v1")' in database, 'старая миграция v1 на месте')
check('t.column("sequence", .integer).notNull()' in database[:database.find('v2_chat_v1_draft')],
      'старая таблица message не переделана (sequence NOT NULL остался)')
check('MERGE' not in draft_migration.upper(), 'черновик не сливается со старой таблицей')

# ── 2. Хранилище: один upsert, атомарный переход ──────────────────────────
print('Хранилище')
store = read('Sources/Core/Store/LocalStore.swift')
check('func commitSaved(chatID: String, payload: Data)' in store,
      'есть commitSaved(chatID:payload:)')
commit_saved = body_of(store, 'func commitSaved(chatID: String, payload: Data)')
check('commitSavedRow' in commit_saved, 'commitSaved пишет сохранённые строки общим путём')
commit_row = body_of(store, 'private static func commitSavedRow(')
check('INSERT INTO message' in commit_row, 'общий путь вставляет строку message')
check('DELETE FROM chat_v1_draft' in commit_row,
      'общий путь удаляет черновик с тем же id — переход одной транзакцией')
check(commit_row.find('INSERT INTO message') < commit_row.find('DELETE FROM chat_v1_draft'),
      'порядок перехода: сначала строка, потом удаление черновика')
upsert_messages = body_of(store, 'func upsertMessages(chatID: String, payload: Data)')
check('INSERT INTO message' not in upsert_messages,
      'upsertMessages не копирует вставку (один upsert-путь)')
check(store.count('INSERT INTO message') == 1, 'вставка строки ровно в одном месте')

check('func upsertV1Draft(' in store, 'есть запись черновика')
check('func deleteV1Draft(' in store, 'есть удаление черновика')
check('func v1Drafts(chatID:' in store, 'есть чтение черновиков чата')
check('func v1FeedUpdates(' in store, 'есть одно наблюдение ленты')
feed_updates = body_of(store, 'func v1FeedUpdates(')
check('ValueObservation' in feed_updates, 'наблюдение ленты — на ValueObservation')
check('removeDuplicates' in feed_updates, 'наблюдение не будит экран на тот же кадр')
check('observationQueue' in feed_updates, 'наблюдение идёт по своей очереди чтения')

feed_window = body_of(store, 'private static func fetchFeedWindow(')
check('fetchRawWindow' in feed_window, 'сохранённые строки берутся прежним окном')
check('Int.max' in feed_window, 'черновики идут в конце ленты')
check('savedIDs' in feed_window, 'черновик, у которого уже есть строка, не дублируется')
check('event_seq' not in feed_window, 'порядок ленты не считается по event_seq')
drafts_fetch = body_of(store, 'private static func fetchDrafts(')
check('updated_at' in drafts_fetch, 'черновики читаются по времени записи')
check('event_seq' not in drafts_fetch, 'черновики не сортируются по event_seq')

clear_all = body_of(store, 'func clearAll()')
check('chat_v1_draft' in clear_all, 'clearAll чистит черновики')
delete_all = body_of(store, 'func deleteAllMessages(chatID: String)')
check('chat_v1_draft' in delete_all, 'удаление истории чата чистит черновики')
delete_ids = body_of(store, 'func deleteMessages(chatID: String, ids: [String])')
check('chat_v1_draft' in delete_ids, 'отзыв сообщения чистит его черновик')

# ── 3. Батчирование записи дельт ──────────────────────────────────────────
print('Батчирование дельт')
batch_file = read('Sources/Core/Store/DraftWriteBatch.swift')
check('struct DraftWriteBatch' in batch_file, 'есть окно записи черновика')
check('mutating func enqueue(' in batch_file, 'окно принимает тело по message_id')
check('mutating func discard(' in batch_file, 'окно умеет отменить запись')
check('mutating func drain(' in batch_file, 'окно отдаёт накопленное разом')
check('message_id' in batch_file or 'messageID' in batch_file, 'ключ окна — идентификатор сообщения')

# ── 4. Живое хранилище без ленты ──────────────────────────────────────────
print('Живое хранилище')
live = read('Sources/Features/ChatV1/ChatV1LiveStore.swift')
check('historyIDs' not in live, 'в хранилище нет historyIDs')
check('mergeSaved' not in live, 'в хранилище нет слияния с сохранёнными')
check('public private(set) var messages' not in live, 'у хранилища нет своей ленты')
check('upsertV1Draft' in live, 'событие пишет тело в базу')
check('commitSaved' in live, 'сохранённая строка приходит тем же переходом')
check('DraftWriteBatch' in live, 'дельты копятся в окне записи')
apply_body = body_of(live, 'public func apply(_ event: MessageEventV1)')
check('scheduleWrite' in apply_body, 'растущее тело пишется окном')
check('writeNow' in apply_body, 'закрытое тело пишется сразу')
check('flushDrafts' in live, 'окно можно закрыть немедленно')
check('ChatV1DraftStore' in live, 'хранилище пишет через узкий протокол записи')

# ── 5. Экран и история ────────────────────────────────────────────────────
print('Экран и история')
screen = read('Sources/Features/ChatV1/ChatV1ChatScreen.swift')
check('LocalStore.shared.v1FeedUpdates(' in screen, 'лента экрана — наблюдение базы')
check('ChatV1Feed.messages(' in screen, 'строки базы переводятся в сообщения')
check('localStore.v1FeedNow' not in screen, 'экран не читает базу в обход наблюдения')
check('store.messages' not in screen, 'экран не рисует сообщения из памяти хранилища')
check('apply(saved:' not in screen, 'экран не сливает историю с живым потоком')
check('loadAndSave' in screen, 'история пишется в базу, а не отдаётся ленте')
check('reloadHistory' in screen, 'перечитывание истории на месте')
check('flushDrafts' in screen, 'уход из чата пишет отложенное тело')

history = read('Sources/Features/ChatV1/ChatV1HistoryLoading.swift')
load_and_save = body_of(history, 'static func loadAndSave(')
check('store.upsertMessages' in load_and_save, 'история пишется общим upsert-путём')
check('INSERT INTO' not in history, 'второго upsert в истории нет')
check('func message( fromStoredPayload data: Data,' in squash(history),
      'сохранённая строка разбирается прежним адаптером')
check('func savedRow(' in history, 'снимок берётся сырой строкой')
check('func rawRow(' in history, 'строка находится в странице без второго разбора')

feed_file = read('Sources/Features/ChatV1/ChatV1Feed.swift')
check('enum ChatV1Feed' in feed_file, 'перевод строк базы в ленту — отдельный файл')
check('ChatV1HistoryLoading.message( fromStoredPayload: row.payload,' in squash(feed_file),
      'сохранённая строка переводится тем же адаптером')
check('ChatMessageV1.init(json:)' in squash(feed_file), 'черновик читается ядром')
check('sort' not in feed_file, 'порядок не пересчитывается на телефоне')

# ── 6. Второго представления и слияния не осталось ────────────────────────
print('Одно представление')
# Оба дерева: `Sources` приложения И `Packages` (ядро живёт отдельным
# пакетом — до 17.11.2026 обход был только по `Sources`, и `mergeSaved`
# спокойно жил в `Packages/NewChatCore`, хотя отчёт говорил «механизм убран»).
sources = ''
scanned = 0
for tree in ('Sources', 'Packages'):
    for path in (root / tree).rglob('*.swift'):
        try:
            sources += path.read_text()
        except (UnicodeDecodeError, OSError):
            continue
        scanned += 1
check('mergeSaved' not in sources,
      f'слияние сохранённых и живого убрано из Sources и Packages ({scanned} файлов)')

# ── 7. Тесты и документ ───────────────────────────────────────────────────
print('Тесты и документ')
feed_tests = read('Tests/ChatV1LocalFeedTests.swift')
check('testDraftAppearsInFeed' in feed_tests, 'тест: черновик виден в ленте')
check('testCommitSavedRemovesDraftAndLeavesOneRow' in feed_tests,
      'тест: после сохранения черновик исчез и дубля нет')
check('testWindowOverThirtyKeepsDraftAtTheEnd' in feed_tests,
      'тест: окно 30+ строк с черновиком')
check('testObservationDeliversDraftWrite' in feed_tests, 'тест: наблюдение будит экран')
check('testRestartMidTurnKeepsText' in feed_tests, 'тест: перезапуск посреди хода')
live_tests = read('Tests/ChatV1LiveStoreTests.swift')
check('testDeltasAreBatchedAndLastDeltaWins' in live_tests, 'тест: батчирование не теряет последнюю дельту')
check('apply(saved:' not in live_tests, 'тесты не проверяют снятое слияние')
sync_tests = read('Tests/LocalDbSyncTests.swift')
check('V1Body' in sync_tests or 'v1' in sync_tests, 'совместимость v1-тела со старой лентой проверена')
architecture = read('ARCHITECTURE-v1.md')
check('4.1' in architecture, 'в архитектуре есть раздел о ленте из базы')
check('chat_v1_draft' in architecture, 'архитектура называет отдельную таблицу черновика')
check('одной транзакци' in architecture or 'одна транзакция' in architecture,
      'архитектура фиксирует переход одной транзакцией')

# ── Итог ──────────────────────────────────────────────────────────────────
print()
if failures:
    print(f'ПРОВАЛЕНО проверок: {len(failures)}')
    for failure in failures:
        print(f'  - {failure}')
    sys.exit(1)
print('Все проверки прошли')
