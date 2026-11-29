#!/usr/bin/env python3
"""Проверить постраничную карточку вопроса на macOS, без симулятора.

Тот же приём, что в Tools/test_chat_question.py: swiftc + XCTest. Логика
страниц и черновика живёт в `Sources/Chat/Output/RoleQuestionDraft.swift`, она
не тянет SwiftUI, поэтому собирается отдельно от приложения.

Что проверяем (по поручению владельца 29.11.2026):
- вопросы идут страницами, «на первый ответил — карточка сменилась»;
- кнопка отправки активна ровно тогда, когда отвечены все страницы, а пока
  нет — карточка объясняет словами, чего не хватает;
- введённый текст и выбранное не стираются, когда строку ленты пересоздают.
"""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
sources = [
    root / 'Sources/Core/Models/ChatQuestion.swift',
    root / 'Sources/Chat/Output/RoleQuestionDraft.swift',
]
test_files = [
    root / 'Tests/RoleQuestionDraftTests.swift',
]
for path in sources + test_files:
    if not path.exists():
        raise SystemExit(f'RED: {path.relative_to(root)} отсутствует — правка не реализована')

with tempfile.TemporaryDirectory(prefix='role-question-draft-') as tmp:
    main = Path(tmp) / 'main.swift'
    binary = Path(tmp) / 'tests'
    body = ''
    for test_file in test_files:
        text = test_file.read_text().replace('import XCTest\n@testable import TaskFlow\n', 'import XCTest\n')
        body += '\n' + text
    body += ('\nlet suite = RoleQuestionDraftTests.defaultTestSuite\n'
             'suite.run()\n'
             'exit(suite.testRun!.hasSucceeded ? 0 : 1)\n')
    main.write_text(body)
    developer = Path(subprocess.check_output(['xcode-select', '-p'], text=True).strip())
    frameworks = developer / 'Platforms/MacOSX.platform/Developer/Library/Frameworks'
    libraries = developer / 'Platforms/MacOSX.platform/Developer/usr/lib'
    subprocess.run(['swiftc', '-F', str(frameworks), '-I', str(libraries), '-L', str(libraries),
                    '-Xlinker', '-rpath', '-Xlinker', str(frameworks), '-Xlinker', '-rpath',
                    '-Xlinker', str(libraries),
                    *[str(path) for path in sources], str(main), '-o', str(binary)], check=True)
    raise SystemExit(subprocess.run([str(binary)]).returncode)
