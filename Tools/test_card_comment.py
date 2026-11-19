#!/usr/bin/env python3
"""Сообщение исполнителю карточки — стенд без симулятора (swiftc + XCTest).

Владелец 19.11.2026: чатов задач больше нет, владелец пишет исполнителю этапа
комментарий ленты с адресатом. Проверяется ровно то, что не рисуется: выбор
адресата по этапам (текущий, выбранный, единственный) и тело запроса
`POST /api/tasks/:id/comments`.

Тот же приём, что в Tools/test_task_card_feed.py: swiftc + XCTest на маке.
"""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]

SOURCES = [
    'Sources/Core/Models/CardComment.swift',
    'Sources/Core/Common/JSONValue.swift',
]
TEST_FILES = [
    'Tests/CardCommentTests.swift',
]

for path in SOURCES + TEST_FILES:
    if not (root / path).exists():
        raise SystemExit(f'RED: {path} отсутствует — правка не реализована')

source = 'import Foundation\n'
for path in SOURCES:
    source += (root / path).read_text() + '\n'
for path in TEST_FILES:
    text = (root / path).read_text()
    source += text.replace('import XCTest\n@testable import TaskFlow\n', 'import XCTest\n') + '\n'
source += (
    '\nlet suite = CardCommentTests.defaultTestSuite\n'
    'suite.run()\n'
    'exit(suite.testRun!.hasSucceeded ? 0 : 1)\n'
)

with tempfile.TemporaryDirectory(prefix='card-comment-') as tmp:
    main = Path(tmp) / 'main.swift'
    binary = Path(tmp) / 'tests'
    main.write_text(source)
    developer = Path(subprocess.check_output(['xcode-select', '-p'], text=True).strip())
    frameworks = developer / 'Platforms/MacOSX.platform/Developer/Library/Frameworks'
    libraries = developer / 'Platforms/MacOSX.platform/Developer/usr/lib'
    result = subprocess.run(
        ['swiftc', '-F', str(frameworks), '-I', str(libraries), '-L', str(libraries),
         '-Xlinker', '-rpath', '-Xlinker', str(frameworks),
         '-Xlinker', '-rpath', '-Xlinker', str(libraries),
         str(main), '-o', str(binary)],
        capture_output=True, text=True,
    )
    if result.returncode != 0:
        print(result.stderr[-4000:])
        raise SystemExit(1)
    raise SystemExit(subprocess.run([str(binary)]).returncode)
