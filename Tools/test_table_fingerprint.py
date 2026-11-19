#!/usr/bin/env python3
"""Отпечаток содержимого таблицы — XCTest на macOS без Xcode и симулятора.

Что проверяется (аудит 19.11.2026): таблица в ответе роли и в документе
пересобиралась и размечалась на каждый проход `body`. Кэши держатся на
отпечатке содержимого, поэтому отпечаток обязан зависеть ТОЛЬКО от содержимого
(текст, разметка, выравнивания, признак шапки) и совпадать после повторного
разбора, который выдаёт новые `id` строк и ячеек.

Собираются НАСТОЯЩИЕ файлы, без копии production-логики:
  • `Sources/Core/Models/NoteDocument.swift` — `[NoteTableRow].tableContentFingerprint`;
  • `Sources/Chat/Feed/ChatRichContent.swift` — `ChatTable.contentFingerprint`;
  • `Sources/Core/Common/ParsedValueCache.swift`, `Sources/Core/Common/JSONValue.swift`
    — зависимости этих файлов;
  • `Tests/TableContentFingerprintTests.swift` — тесты отпечатка.

Коды выхода: 0 — GREEN, 1 — тесты упали, 2 — стенд не собрался.

`--root <каталог>` прогоняет тот же стенд против копии кода: копия без
`contentFingerprint` обязана упасть — так проверка получает настоящий RED.

Симулятор, Xcode-сборка, UI-тесты и установка не используются.
"""
from __future__ import annotations

import argparse
import subprocess
import sys
import tempfile
from pathlib import Path

parser = argparse.ArgumentParser()
parser.add_argument('--root', default=None, help='каталог копии репозитория')
args = parser.parse_args()

root = Path(args.root).resolve() if args.root else Path(__file__).resolve().parents[1]

SOURCES = [
    'Sources/Core/Models/NoteDocument.swift',
    'Sources/Core/Models/ChatServerBlock.swift',
    'Sources/Core/Models/AgentComponent.swift',
    'Sources/Core/Common/JSONValue.swift',
    'Sources/Core/Common/ParsedValueCache.swift',
    'Sources/Chat/Feed/ChatRichContent.swift',
]
TESTS = 'Tests/TableContentFingerprintTests.swift'
REPLY_MARKDOWN = 'Sources/Chat/Output/RoleReplyMarkdown.swift'
RENDERER = 'Sources/Features/Markdown/MarkdownDocumentRenderer.swift'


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


def static_checks() -> list[str]:
    """Кэши таблицы не должны снова считаться по содержимому на каждый проход."""
    failures: list[str] = []

    def expect(condition: bool, message: str) -> None:
        print(('  ✓ ' if condition else '  ✗ ') + message)
        if not condition:
            failures.append(message)

    reply = (root / REPLY_MARKDOWN).read_text()
    prepared = reply.split('private var preparedTable: PreparedTable')[1].split('static func fingerprint')[0]
    expect('Self.fingerprint(table)' in prepared, 'отпечаток таблицы чата считается один раз за проход')
    expect('cached.table == table' in prepared, 'совпадение отпечатка сверяется самой таблицей')

    renderer = (root / RENDERER).read_text()
    markdown_table = renderer.split('private var table: ChatTable')[1].split('private static func makeTable')[0]
    expect('tableContentFingerprint' in markdown_table or 'fingerprint' in markdown_table,
           'отпечаток таблицы документа берётся по содержимому')
    return failures


def main() -> int:
    required = [*SOURCES, TESTS, REPLY_MARKDOWN, RENDERER]
    missing = [path for path in required if not (root / path).exists()]
    if missing:
        print('ОШИБКА: нет файлов для стенда: ' + ', '.join(missing))
        return 2

    print('Связка с кэшами таблицы:')
    failures = static_checks()
    if failures:
        print('== RED — отпечаток содержимого таблицы (связка)')
        return 1

    frameworks, libraries = dev_frameworks()
    with tempfile.TemporaryDirectory(prefix='table-fingerprint-') as tmp_dir:
        tmp = Path(tmp_dir)
        for path in [*SOURCES, TESTS]:
            (tmp / Path(path).name).write_text((root / path).read_text())

        (tmp / 'main.swift').write_text(
            'import Foundation\n'
            'import XCTest\n'
            'let suite = TableContentFingerprintTests.defaultTestSuite\n'
            'suite.run()\n'
            'exit(suite.testRun?.hasSucceeded == true ? 0 : 1)\n'
        )

        binary = tmp / 'tests'
        command = ['swiftc',
                   '-F', str(frameworks), '-I', str(libraries), '-L', str(libraries),
                   '-Xlinker', '-rpath', '-Xlinker', str(frameworks),
                   '-Xlinker', '-rpath', '-Xlinker', str(libraries)]
        command += sorted(str(path) for path in tmp.glob('*.swift'))
        command += ['-o', str(binary)]
        if run(command, 'стенд не собрался') != 0:
            return 2

        code = subprocess.run([str(binary)]).returncode
        print('== GREEN — отпечаток содержимого таблицы'
              if code == 0 else '== RED — отпечаток содержимого таблицы')
        return code


if __name__ == '__main__':
    sys.exit(main())
