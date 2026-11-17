#!/usr/bin/env python3
"""Живое хранилище чата v1: XCTest на macOS без Xcode и симулятора.

Собирает НАСТОЯЩИЕ файлы, без копий production-логики в стенде:
  • `Packages/NewChatCore` — реальный модуль `NewChatCore` (ChatMessageV1,
    MessageEventV1, MessageReducerV1, …) как в приложении;
  • `Sources/Features/ChatV1/ChatV1LiveStore.swift` — проверяемое хранилище;
  • `Tests/ChatV1LiveStoreTests.swift` — целевые тесты.

Коды выхода: 0 — GREEN (все тесты прошли), 1 — тесты упали,
2 — стенд не собрался (это не результат тестов).

Симулятор, Xcode, UI-тесты и установка не используются.
"""
from pathlib import Path
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parents[1]

PACKAGE = 'Packages/NewChatCore/Sources/NewChatCore'
STORE = 'Sources/Features/ChatV1/ChatV1LiveStore.swift'
TESTS = 'Tests/ChatV1LiveStoreTests.swift'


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
    missing = [path for path in [STORE, TESTS] if not (root / path).exists()]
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

        for path in [STORE, TESTS]:
            (tmp / Path(path).name).write_text((root / path).read_text())

        (tmp / 'main.swift').write_text(
            'import Foundation\n'
            'let suite = ChatV1LiveStoreTests.defaultTestSuite\n'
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
        result = subprocess.run([str(binary)])
        print('== GREEN' if result.returncode == 0 else '== RED')
        return result.returncode


if __name__ == '__main__':
    sys.exit(main())
