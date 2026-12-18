#!/usr/bin/env python3
"""Разбор сохранённой истории чата v1: XCTest на macOS без Xcode.

Собирает НАСТОЯЩИЕ файлы, без копий production-логики в стенде:
  • `Packages/NewChatCore` — реальный модуль `NewChatCore` как в приложении;
  • `Sources/Features/ChatV1/ChatV1HistoryLoading.swift` — проверяемый разбор;
  • `Sources/Core/Common/JSONValue.swift` — НАСТОЯЩИЙ тип приложения: он
    перекрывает одноимённый тип ядра, и стенд воспроизводит этот конфликт
    имён как приложение (без файла конфликт молча не проверялся);
  • `Tests/ChatV1HistoryLoadingTests.swift` — разбор строки без сети и базы;
  • `Tools/chatv1_history_page_stand.swift` — страница истории и курсор
    `before:`: им нужны подмена сетевого клиента и запись в базу;
  • заглушки сетевого клиента и записи в базу: проверяемый файл ссылается на `APIClient`
    приложения, а сеть в этом слое не проверяется. Заглушка объявляет только
    тот вызов, который файл делает, и всегда отвечает ошибкой — тесты её не
    вызывают (`pageData`-вариант снимка работает без сети).

Коды выхода: 0 — GREEN (все тесты прошли), 1 — тесты упали,
2 — стенд не собрался (это не результат тестов).

Симулятор, Xcode, UI-тесты и установка не используются.
"""
from pathlib import Path
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parents[1]
# `--root <каталог>` — прогон против копии кода (так проверка получает
# настоящий RED на старом файле, а не на переписанном).
if '--root' in sys.argv:
    root = Path(sys.argv[sys.argv.index('--root') + 1]).resolve()

PACKAGE = 'Packages/NewChatCore/Sources/NewChatCore'
LOADING = 'Sources/Features/ChatV1/ChatV1HistoryLoading.swift'
OLDER_PAGE = 'Sources/Features/ChatV1/ChatV1OlderPage.swift'
# Тип приложения с тем же именем, что у ядра (`JSONValue`). В приложении он
# перекрывает `NewChatCore.JSONValue` в файлах приложения — стенд обязан это
# повторять, иначе проверка молча шла бы по типу ядра.
APP_JSON_VALUE = 'Sources/Core/Common/JSONValue.swift'
TESTS = 'Tests/ChatV1HistoryLoadingTests.swift'
# Страница и курсор `before:` — стендовые тесты: им нужен шов сети и записи в
# базу. В `Tests/` они жить не могут: таргет `TaskFlowTests` собирает каталог
# целиком, а символов стенда (`APIClient.standPage`, `LocalStore()`) в
# приложении нет — сборка тестового бандла падала на чужом файле.
PAGE_TESTS = 'Tools/chatv1_history_page_stand.swift'

STUB = '''import Foundation

// Стенд: сетевой клиент приложения не входит в проверяемый слой. Заглушка
// повторяет только сигнатуры вызовов, которые делает разбор истории, и отдаёт
// то, что положил тест: страница первой истории и страница курсом `before:`.
struct APIClient {
    struct Page {
        let data: Data
        let hasMore: Bool?
    }

    struct Call: Equatable {
        let after: Int?
        let before: Int?
        let limit: Int?
    }

    /// Что «прислал сервер»: тест кладёт страницу и признак `has_more`.
    nonisolated(unsafe) static var standPage = Page(data: Data("{\\"messages\\":[]}".utf8), hasMore: nil)
    /// Ошибка «сети» вместо страницы.
    nonisolated(unsafe) static var standError: Error?
    /// Чем вызывали — тест проверяет курсор и размер страницы.
    nonisolated(unsafe) static var standCalls: [Call] = []

    static func resetStand() {
        standPage = Page(data: Data("{\\"messages\\":[]}".utf8), hasMore: nil)
        standError = nil
        standCalls = []
    }

    func roleChatMessagesPage(
        id: String,
        after: Int? = nil,
        before: Int? = nil,
        limit: Int? = nil
    ) async throws -> Page {
        APIClient.standCalls.append(Call(after: after, before: before, limit: limit))
        if let error = APIClient.standError { throw error }
        return APIClient.standPage
    }
}

/// Стенд: запись страницы истории в базу (`loadAndSave`) в проверяемый слой
/// науки не входит — правила upsert проверяют `Tests/ChatV1LocalFeedTests` и
/// `Tools/test_chatv1_local_db.py`. Заглушка только запоминает записанное и
/// отметки `sync_state`: без них нельзя проверить, что экран v1 включает
/// догон истории (`chats.paging`) — иначе новые строки не доезжают до базы.
final class LocalStore {
    static let shared = LocalStore()

    /// Окно ленты v1 — источник правды для страницы истории: тест проверяет,
    /// что страница не больше окна (иначе экран снова показывал бы обрезанную
    /// историю). Значение совпадает с настоящим `LocalStore.v1MessageWindow`.
    static let v1MessageWindow = 200

    struct Write: Equatable {
        let chatID: String
        let payload: Data
    }

    private(set) var writes: [Write] = []
    /// Отпечатки и курсоры — как в настоящем сторе (`sync_state`).
    private(set) var syncStates: [String: String] = [:]

    func reset() {
        writes = []
        syncStates = [:]
    }

    func upsertMessages(chatID: String, payload: Data) throws {
        writes.append(Write(chatID: chatID, payload: payload))
    }

    func syncState(_ key: String) -> String? {
        syncStates[key]
    }

    func setSyncState(_ key: String, _ value: String?) {
        if let value {
            syncStates[key] = value
        } else {
            syncStates.removeValue(forKey: key)
        }
    }
}

/// Стенд: ключи `sync_state` приложения (`Sources/Core/Store/LocalStore.swift:930`).
enum SyncStateKeys {
    static let chatsPaging = "chats.paging"
}

/// Стенд: отметка пункта чек-листа — модель приложения
/// (`Sources/Core/Models/RoleChat.swift:341`). Поля и ключи один в один:
/// проверяется разбор `checklist_state` сохранённой строки.
struct ChecklistItemState: Decodable, Equatable {
    let widgetKey: String
    let itemKey: String
    let done: Bool

    enum CodingKeys: String, CodingKey {
        case widgetKey = "widget_key"
        case itemKey = "item_key"
        case done
    }
}
'''


def dev_frameworks() -> tuple[Path, Path]:
    developer = Path(subprocess.check_output(['xcode-select', '-p'], text=True).strip())
    frameworks = developer / 'Platforms/MacOSX.platform/Developer/Library/Frameworks'
    libraries = developer / 'Platforms/MacOSX.platform/Developer/usr/lib'
    return frameworks, libraries


def run(command: list[str], what: str) -> int:
    result = subprocess.run(command, capture_output=True, text=True)
    if result.returncode != 0:
        print(f'ОШИБКА: {what}')
        print(result.stderr[-6000:])
    return result.returncode


def main() -> int:
    missing = [path for path in [LOADING, OLDER_PAGE, APP_JSON_VALUE, TESTS, PAGE_TESTS]
               if not (root / path).exists()]
    if missing:
        print('ОШИБКА: нет файлов для стенда: ' + ', '.join(missing))
        return 2

    frameworks, libraries = dev_frameworks()
    with tempfile.TemporaryDirectory(prefix='chat-v1-history-') as tmp_dir:
        tmp = Path(tmp_dir)

        package_sources = sorted(str(path) for path in (root / PACKAGE).glob('*.swift'))
        module = tmp / 'NewChatCore.swiftmodule'
        library = tmp / 'libNewChatCore.dylib'
        code = run(['swiftc', '-emit-library', '-emit-module', '-module-name', 'NewChatCore',
                    '-swift-version', '5', '-emit-module-path', str(module),
                    '-o', str(library), *package_sources],
                   'модуль NewChatCore не собрался')
        if code != 0:
            return 2

        for path in [LOADING, OLDER_PAGE, APP_JSON_VALUE, TESTS, PAGE_TESTS]:
            (tmp / Path(path).name).write_text((root / path).read_text())
        (tmp / 'StandAPIClient.swift').write_text(STUB)

        (tmp / 'main.swift').write_text(
            'import Foundation\n'
            'import XCTest\n'
            'let suites: [XCTestSuite] = [\n'
            '    ChatV1HistoryLoadingTests.defaultTestSuite,\n'
            '    ChatV1HistoryPageStandTests.defaultTestSuite,\n'
            ']\n'
            'var passed = true\n'
            'for suite in suites {\n'
            '    suite.run()\n'
            '    passed = passed && (suite.testRun?.hasSucceeded ?? false)\n'
            '}\n'
            'exit(passed ? 0 : 1)\n'
        )

        binary = tmp / 'tests'
        command = ['swiftc',
                   '-I', str(tmp), '-L', str(tmp), '-lNewChatCore',
                   '-F', str(frameworks), '-I', str(libraries), '-L', str(libraries),
                   '-Xlinker', '-rpath', '-Xlinker', str(tmp),
                   '-Xlinker', '-rpath', '-Xlinker', str(frameworks),
                   '-Xlinker', '-rpath', '-Xlinker', str(libraries)]
        command += sorted(str(path) for path in tmp.glob('*.swift'))
        command += ['-o', str(binary)]
        code = run(command, 'стенд не собрался')
        if code != 0:
            return 2

        code = subprocess.run([str(binary)]).returncode
        print(
            '== GREEN — разбор сохранённой истории чата'
            if code == 0 else '== RED — разбор сохранённой истории чата'
        )
        return code


if __name__ == '__main__':
    sys.exit(main())
