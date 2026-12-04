#!/usr/bin/env python3
"""Мост v1 → существующая серверная разметка: XCTest на macOS без Xcode.

Собирает НАСТОЯЩИЕ файлы, без копий production-логики в стенде:
  • `Packages/NewChatCore` — реальный модуль `NewChatCore` (ChatMessageV1,
    MessageBlockV1, JSONValue) как в приложении;
  • `Sources/Core/Models/ChatMessageV1RenderBridge.swift` — проверяемый мост;
  • `Sources/Core/Models/ChatServerBlock.swift` и `AgentComponent.swift` —
    существующие серверные блоки: их `init(from:)` переиспользует мост;
  • `Sources/Core/Common/JSONValue.swift` — модель приложения, нужная блокам;
  • `Tests/ChatMessageV1RenderBridgeTests.swift` — целевые тесты.

Фильтр `--filter PATTERN` (можно повторять) запускает только тесты, имя
которого содержит PATTERN; без него, как и раньше, идут все тесты файла.

Коды выхода: 0 — GREEN (все тесты прошли), 1 — тесты упали,
2 — стенд не собрался или фильтр не нашёл ни одного теста (это не результат
тестов).

Симулятор, Xcode, UI-тесты и установка не используются.
"""
from pathlib import Path
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parents[1]

PACKAGE = 'Packages/NewChatCore/Sources/NewChatCore'
BRIDGE = 'Sources/Core/Models/ChatMessageV1RenderBridge.swift'
SUPPORT = [
    'Sources/Core/Common/JSONValue.swift',
    'Sources/Core/Models/AgentComponent.swift',
    'Sources/Core/Models/ChatServerBlock.swift',
    'Sources/Core/Models/ChatToolGroup.swift',
]
TESTS = 'Tests/ChatMessageV1RenderBridgeTests.swift'


def filters() -> list[str]:
    """`--filter PATTERN` — только совпавшие тесты; без флагов — все."""
    args = sys.argv[1:]
    patterns: list[str] = []
    index = 0
    while index < len(args):
        if args[index] == '--filter' and index + 1 < len(args):
            patterns.append(args[index + 1])
            index += 2
        elif args[index].startswith('--filter='):
            patterns.append(args[index].split('=', 1)[1])
            index += 1
        else:
            print(f'ОШИБКА: неизвестный аргумент {args[index]!r}; есть только --filter PATTERN')
            raise SystemExit(2)
    if any(not pattern for pattern in patterns):
        print('ОШИБКА: пустой --filter')
        raise SystemExit(2)
    return patterns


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
    patterns = filters()
    missing = [path for path in [TESTS, *SUPPORT] if not (root / path).exists()]
    if missing:
        print('ОШИБКА: нет файлов для стенда: ' + ', '.join(missing))
        return 2
    # Мост может ещё не существовать — это честный RED: тесты не компилируются.
    sources = [BRIDGE, 'Sources/Features/ChatV1/ChatV1StepPresentation.swift', *SUPPORT, TESTS] if (root / BRIDGE).exists() else [*SUPPORT, TESTS]

    frameworks, libraries = dev_frameworks()
    with tempfile.TemporaryDirectory(prefix='message-v1-bridge-') as tmp_dir:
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

        for path in sources:
            target = tmp / Path(path).name
            target.write_text((root / path).read_text())

        (tmp / 'main.swift').write_text(
            'import Foundation\n'
            'import XCTest\n'
            'let patterns = Array(CommandLine.arguments.dropFirst())\n'
            'let all = ChatMessageV1RenderBridgeTests.defaultTestSuite\n'
            'let suite: XCTestSuite\n'
            'if patterns.isEmpty {\n'
            '    suite = all\n'
            '} else {\n'
            '    let filtered = XCTestSuite(name: "Filtered")\n'
            '    for case let test as XCTestCase in all.tests\n'
            '    where patterns.contains(where: { test.name.contains($0) }) {\n'
            '        filtered.addTest(test)\n'
            '    }\n'
            '    if filtered.tests.isEmpty {\n'
            '        print("ОШИБКА: фильтр не нашёл ни одного теста")\n'
            '        exit(2)\n'
            '    }\n'
            '    suite = filtered\n'
            '}\n'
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

        code = subprocess.run([str(binary), *patterns]).returncode
        print('== GREEN — мост v1' if code == 0 else '== RED — мост v1')
        return code


if __name__ == '__main__':
    sys.exit(main())
