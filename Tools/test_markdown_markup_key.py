#!/usr/bin/env python3
"""Ключ кэша разметки ответа — XCTest на macOS без Xcode и симулятора.

Что проверяется (аудит 19.11.2026): кэш кусков текста
(`RoleReplyMarkdown.pieces(for:)`) жил на ключе `NoteBlock.id`, а парсер
создаёт новый `id` на каждый разбор — промах в 100% случаев. Ключ должен
строиться из СОДЕРЖИМОГО прогонов (`[RichRun].markupCacheKey`).

Собираются НАСТОЯЩИЕ файлы, без копии production-логики:
  • `Sources/Core/Models/NoteDocument.swift` — модель прогонов и ключ;
  • `Tests/MarkdownMarkupCacheKeyTests.swift` — тесты ключа.

Коды выхода: 0 — GREEN, 1 — тесты упали, 2 — стенд не собрался.

`--root <каталог>` прогоняет тот же стенд против копии кода: копия без
`markupCacheKey` обязана упасть — так проверка получает настоящий RED.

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

NOTE_DOCUMENT = 'Sources/Core/Models/NoteDocument.swift'
JSON_VALUE = 'Sources/Core/Common/JSONValue.swift'
TESTS = 'Tests/MarkdownMarkupCacheKeyTests.swift'
REPLY_MARKDOWN = 'Sources/Chat/Output/RoleReplyMarkdown.swift'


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
    """Кэш кусков не должен снова заводиться на `id` блока."""
    failures: list[str] = []

    def expect(condition: bool, message: str) -> None:
        print(('  ✓ ' if condition else '  ✗ ') + message)
        if not condition:
            failures.append(message)

    reply = (root / REPLY_MARKDOWN).read_text()
    pieces = reply.split('static func pieces(for block: NoteBlock)')[1].split('/// Прогоны с марками')[0]
    expect('markupCacheKey' in pieces, 'ключ кэша кусков — из содержимого прогонов')
    expect('block.id.uuidString' not in pieces, '`id` блока в ключе кэша не участвует')
    return failures


def main() -> int:
    required = [NOTE_DOCUMENT, JSON_VALUE, TESTS, REPLY_MARKDOWN]
    missing = [path for path in required if not (root / path).exists()]
    if missing:
        print('ОШИБКА: нет файлов для стенда: ' + ', '.join(missing))
        return 2

    print('Связка с кэшем кусков разметки:')
    failures = static_checks()
    if failures:
        print('== RED — ключ кэша разметки (связка)')
        return 1

    frameworks, libraries = dev_frameworks()
    with tempfile.TemporaryDirectory(prefix='markup-key-') as tmp_dir:
        tmp = Path(tmp_dir)
        for path in [NOTE_DOCUMENT, JSON_VALUE, TESTS]:
            (tmp / Path(path).name).write_text((root / path).read_text())

        (tmp / 'main.swift').write_text(
            'import Foundation\n'
            'import XCTest\n'
            'let suite = MarkdownMarkupCacheKeyTests.defaultTestSuite\n'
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
        print('== GREEN — ключ кэша разметки'
              if code == 0 else '== RED — ключ кэша разметки')
        return code


if __name__ == '__main__':
    sys.exit(main())
