#!/usr/bin/env python3
"""Живое хранилище чата v1: XCTest на macOS без Xcode и симулятора.

Собирает НАСТОЯЩИЕ файлы, без копий production-логики в стенде:
  • `Packages/NewChatCore` — реальный модуль `NewChatCore` (ChatMessageV1,
    MessageEventV1, MessageReducerV1, …) как в приложении;
  • `Sources/Features/ChatV1/ChatV1LiveStore.swift` — проверяемое хранилище;
  • `Sources/Core/Store/ChatV1DraftStore.swift` — узкий протокол записи в базу:
    хранилище живого хода пишет черновик через него, поэтому GRDB в стенде не
    нужен. Двойник базы объявлен в самих тестах (`FakeDraftStore`) и правил
    хранения не моделирует: их проверяют `Tests/ChatV1LocalFeedTests` и
    `Tools/test_chatv1_local_db.py`;
  • `Tests/ChatV1LiveStoreTests.swift` — целевые тесты.

Коды выхода: 0 — GREEN (все тесты прошли), 1 — тесты упали,
2 — стенд не собрался (это не результат тестов).

Симулятор, Xcode, UI-тесты и установка не используются.
"""
from pathlib import Path
import subprocess
import sys
import tempfile

# --root позволяет прогнать стенд против копии кода (например, против HEAD или
# против намеренно испорченной копии) — так проверка получает настоящий RED.
if '--root' in sys.argv:
    root = Path(sys.argv[sys.argv.index('--root') + 1]).resolve()
else:
    root = Path(__file__).resolve().parents[1]

PACKAGE = 'Packages/NewChatCore/Sources/NewChatCore'
STORE = 'Sources/Features/ChatV1/ChatV1LiveStore.swift'
# Узкий протокол записи черновика: хранилище больше не держит GRDB внутри,
# поэтому проверяется на маке без базы и без симулятора.
DRAFT_STORE = 'Sources/Core/Store/ChatV1DraftStore.swift'
# Окно записи дельт — чистый Swift без GRDB, поэтому собирается в стенде как есть.
BATCH = 'Sources/Core/Store/DraftWriteBatch.swift'
TESTS = 'Tests/ChatV1LiveStoreTests.swift'


STUB = '''import Foundation

/// Стенд: у хранилища есть база приложения по умолчанию. Настоящей базы в
/// стенде нет — правила хранения проверяют `Tests/ChatV1LocalFeedTests` и
/// `Tools/test_chatv1_local_db.py`. Заглушка нужна только чтобы собрать
/// значение по умолчанию; тесты подставляют двойника явно.
enum LocalStore {
    static let shared: any ChatV1DraftStore = MissingDraftStore()
}

final class MissingDraftStore: ChatV1DraftStore {
    func upsertV1Draft(chatID: String, messageID: String, payload: Data) throws {
        throw CocoaError(.featureUnsupported)
    }

    func deleteV1Draft(messageID: String) throws {
        throw CocoaError(.featureUnsupported)
    }

    func commitSaved(chatID: String, payload: Data) throws {
        throw CocoaError(.featureUnsupported)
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
    missing = [path for path in [STORE, DRAFT_STORE, BATCH, TESTS] if not (root / path).exists()]
    if missing:
        print('ОШИБКА: нет файлов для стенда: ' + ', '.join(missing))
        return 2

    frameworks, libraries = dev_frameworks()
    with tempfile.TemporaryDirectory(prefix='chat-v1-live-store-') as tmp_dir:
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

        for path in [STORE, DRAFT_STORE, BATCH, TESTS]:
            (tmp / Path(path).name).write_text((root / path).read_text())

        (tmp / 'StandLocalStore.swift').write_text(STUB)
        (tmp / 'main.swift').write_text(
            'import Foundation\n'
            'import XCTest\n'
            'let all = ChatV1LiveStoreTests.defaultTestSuite\n'
            'let patterns = Array(CommandLine.arguments.dropFirst())\n'
            'let suite = XCTestSuite(name: \"Selected\")\n'
            'for case let test as XCTestCase in all.tests where patterns.isEmpty || patterns.contains(where: {test.name.contains($0)}) { suite.addTest(test) }\n'
            'guard !suite.tests.isEmpty else { exit(2) }\n'
            'suite.run()\n'
            'exit(suite.testRun!.hasSucceeded ? 0 : 1)\n'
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

        print('== стенд собран — живое хранилище чата v1')
        result = subprocess.run([str(binary), *sys.argv[1:]])
        print('== GREEN' if result.returncode == 0 else '== RED')
        return result.returncode


if __name__ == '__main__':
    sys.exit(main())
