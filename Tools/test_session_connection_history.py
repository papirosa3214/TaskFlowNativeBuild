#!/usr/bin/env python3
"""Соединение сессии и история ленты — XCTest на macOS, без симулятора.

Ревью 16.11.2026 (`e54db3c5`), пункты 1 и 2:

1. `OwnerSessionScreen.onDisappear` зовёт `model.disconnect()` (это же
   происходит при уходе в дочернюю сессию), а `open` возвращался на экран без
   живой связи: подключение было привязано к одноразовому `hasStarted`.
2. `displayRows` при `liveTurnPresent` резал снимок по последнему сообщению
   владельца **в снимке**, а новый вопрос приходил только событиями — вместе с
   обрезкой исчезал ответ на прошлый вопрос.

Стенд берёт настоящие `open(sessionID:)`, `disconnect()`, `connectRealtime()`
и `displayRows` из `Sources/Features/Sessions/Engine/SessionViewModel.swift`
(текстом, по сигнатуре и парным скобкам) и вставляет их в фикстуру
`SessionConnectionHarness`. Фикстура повторяет поведение живого клиента
(`SessionRealtimeClient`): второй сокет не открывается, `hasConnectedOnce` не
сбрасывается разрывом, повторное подключение после разрыва само зовёт
`onReconnect`.

Ограничение: подменены типы окружения (`SessionFeedRow` с теми же случаями,
`SessionSnapshot`, ответы API, клиент realtime). Сам разбор событий
(`SessionReducer`) и сокет не проверяются — проверяется решение модели.

`--against=SHA` — исходники модели из явного коммита, тесты при этом берутся
из рабочего дерева: RED должен доказывать, что тесты **текущего дерева** ловят
прежнюю ошибку.

Коды возврата: 0 — тесты прошли; 1 — тесты упали; 2 — стенд не собрался
(исходника нет, разошлась форма настоящих типов, ошибка компиляции).
"""
from pathlib import Path
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parents[1]
source_path = 'Sources/Features/Sessions/Engine/SessionViewModel.swift'
tests_path = 'Tests/SessionConnectionHistoryTests.swift'

against = next((a.split('=', 1)[1] for a in sys.argv if a.startswith('--against=')), None)


def source_text(path: str) -> str:
    """Исходник из указанного коммита или из рабочего дерева."""
    if against:
        shown = subprocess.run(['git', '-C', str(root), 'show', f'{against}:{path}'],
                               capture_output=True, text=True)
        if shown.returncode != 0:
            print(f'ОШИБКА: {path} нет в {against} — стенд не собрать (это не падение тестов)')
            sys.exit(2)
        return shown.stdout
    return (root / path).read_text()


def working_tree_text(path: str) -> str:
    """Тесты всегда из рабочего дерева, даже в режиме `--against`."""
    if not (root / path).exists():
        print(f'ОШИБКА: {path} отсутствует — стенд не собрать (это не падение тестов)')
        sys.exit(2)
    return (root / path).read_text()


def declaration(text: str, signature: str) -> str:
    """Настоящий метод или свойство целиком, от сигнатуры до парной скобки."""
    if signature not in text:
        print(f'ОШИБКА: в SessionViewModel.swift нет «{signature}» — стенд не собрать')
        sys.exit(2)
    start = text.index(signature)
    open_brace = text.index('{', start)
    depth = 1
    end = open_brace + 1
    while depth:
        if end >= len(text):
            print(f'ОШИБКА: не найдена закрывающая скобка «{signature}» — стенд не собрать')
            sys.exit(2)
        depth += (text[end] == '{') - (text[end] == '}')
        end += 1
    return text[start:end]


model = source_text(source_path)

# Форма настоящей ленты: фикстура ниже повторяет случаи, по которым
# `displayRows` отличает сообщение владельца. Разошлась — стенд не собрать.
for case in ('case user(id: String, text: String)',
             'case work(id: String, items: [RoleChatLiveItem])',
             'case reply(id: String, reply: SessionReply)'):
    if case not in working_tree_text('Sources/Features/Sessions/SessionLiveTurn.swift'):
        print(f'ОШИБКА: SessionFeedRow больше не имеет «{case}» — стенд не собрать')
        sys.exit(2)

open_fn = declaration(model, 'func open(sessionID: String?) async')
disconnect_fn = declaration(model, 'func disconnect()')
rows_fn = declaration(model, 'var displayRows: [SessionFeedRow]')
# В прежнем коде помощника не было: подключение стояло прямо в `open`.
connect_fn = ''
if 'private func connectRealtime()' in model:
    connect_fn = declaration(model, 'private func connectRealtime()')

fixture = '''import Foundation

// Подменная лента: случаи те же, что у настоящего `SessionFeedRow`, груз
// упрощён — `displayRows` его не читает.
enum SessionFeedRow: Equatable, Identifiable {
    case user(id: String, text: String)
    case work(id: String, items: [String])
    case reply(id: String, reply: String)

    var id: String {
        switch self {
        case .user(let id, _): return id
        case .work(let id, _): return id
        case .reply(let id, _): return id
        }
    }
}

struct FixtureEvent: Equatable {
    let name: String
}

struct SessionSnapshot {
    let id: String
}

struct SessionResponse {
    let session: SessionSnapshot
}

@MainActor
final class SessionConnectionHarness {
    final class API {
        private(set) var snapshotCalls = 0
        private(set) var createCalls = 0

        func snapshot(sessionID: String) async throws -> SessionResponse {
            snapshotCalls += 1
            return SessionResponse(session: SessionSnapshot(id: sessionID))
        }

        func createSession() async throws -> SessionResponse {
            createCalls += 1
            return SessionResponse(session: SessionSnapshot(id: "new-session"))
        }
    }

    /// Повторяет живой клиент `SessionRealtimeClient`: второй сокет не
    /// открывается, `hasConnectedOnce` разрывом не сбрасывается, повторное
    /// подключение после разрыва само зовёт `onReconnect`.
    @MainActor
    final class Realtime {
        private(set) var connectCalls = 0
        private(set) var socketOpens = 0
        private(set) var disconnectCalls = 0
        private(set) var wantsConnection = false
        private(set) var hasConnectedOnce = false
        private var socketOpen = false
        private var onEvent: ((FixtureEvent) -> Void)?
        private var onReconnect: (() async -> Void)?

        func connect(onEvent: @escaping (FixtureEvent) -> Void,
                     onReconnect: @escaping () async -> Void) {
            connectCalls += 1
            self.onEvent = onEvent
            self.onReconnect = onReconnect
            wantsConnection = true
            guard !socketOpen else { return }
            socketOpen = true
            socketOpens += 1
        }

        func disconnect() {
            disconnectCalls += 1
            wantsConnection = false
            socketOpen = false
        }

        func deliver(_ event: FixtureEvent) { onEvent?(event) }

        func simulateConnected() async {
            let reconnected = hasConnectedOnce
            hasConnectedOnce = true
            if reconnected { await onReconnect?() }
        }
    }

    let apiClient = API()
    let realtime = Realtime()

    private(set) var activeSessionID: String?
    private(set) var snapshotInstalls = 0
    private(set) var received: [FixtureEvent] = []
    private(set) var recoverCalls = 0
    var isLoading = false
    var errorMessage: String?
    var hasStarted = false

    var feedRows: [SessionFeedRow] = []
    var liveFeedRows: [SessionFeedRow] = []
    var liveTurnPresent = false
    var pendingOutgoing: String?

    func receive(_ event: FixtureEvent) { received.append(event) }

    func recoverAfterReconnect() async { recoverCalls += 1 }

    func installSnapshot(_ snapshot: SessionSnapshot, preservingCursor: Bool = false) {
        activeSessionID = snapshot.id
        snapshotInstalls += 1
    }

    //CONNECT_FN

    //OPEN_FN

    //DISCONNECT_FN

    //ROWS_FN

    /// Провести async-шаг фикстуры до конца: фикстуры не уходят в реальное
    /// ожидание, поэтому достаточно прокрутить главный run loop.
    func drain<T>(_ body: @escaping @MainActor () async -> T) -> T {
        var box: T?
        Task { @MainActor in box = await body() }
        while box == nil {
            RunLoop.current.run(until: Date().addingTimeInterval(0.005))
        }
        return box!
    }

    func openNow(sessionID: String?) { drain { await self.open(sessionID: sessionID) } }

    func simulateConnectedNow() { drain { await self.realtime.simulateConnected() } }
}
'''

fixture = (fixture
           .replace('    //CONNECT_FN', connect_fn.strip())
           .replace('    //OPEN_FN', open_fn.strip())
           .replace('    //DISCONNECT_FN', disconnect_fn.strip())
           .replace('    //ROWS_FN', rows_fn.strip()))

tests = working_tree_text(tests_path)

with tempfile.TemporaryDirectory(prefix='session-connection-history-') as tmp:
    tmp = Path(tmp)
    (tmp / 'fixture.swift').write_text(fixture)
    (tmp / 'main.swift').write_text(
        tests
        + '\nlet suite = SessionConnectionHistoryTests.defaultTestSuite\n'
        + 'suite.run()\n'
        + 'exit(suite.testRun!.hasSucceeded ? 0 : 1)\n'
    )
    developer = Path(subprocess.check_output(['xcode-select', '-p'], text=True).strip())
    frameworks = developer / 'Platforms/MacOSX.platform/Developer/Library/Frameworks'
    libraries = developer / 'Platforms/MacOSX.platform/Developer/usr/lib'
    binary = tmp / 'tests'
    build = subprocess.run([
        'swiftc',
        '-F', str(frameworks), '-I', str(libraries), '-L', str(libraries),
        '-Xlinker', '-rpath', '-Xlinker', str(frameworks),
        '-Xlinker', '-rpath', '-Xlinker', str(libraries),
        *sorted(str(path) for path in tmp.glob('*.swift')),
        '-o', str(binary),
    ], capture_output=True, text=True)
    if build.returncode != 0:
        print(build.stderr[-6000:])
        print('ОШИБКА: тесты не собрались — это поломка стенда, а не результат тестов')
        sys.exit(2)
    code = subprocess.run([str(binary)]).returncode

if against:
    print(f'{against[:12]}: тесты '
          + ('прошли — ошибку текущие тесты не ловят' if code == 0
             else 'упали — ошибка прежнего кода поймана'))
else:
    print('GREEN: все тесты прошли' if code == 0 else f'GREEN не достигнут: тесты упали (код {code})')
sys.exit(code)
