#!/usr/bin/env python3
"""«Начать заново»: состав участников свежей комнаты. XCTest на macOS, без симулятора.

Владелец 15.11.2026: в комнате роли нужен пункт, который открывает свежую
комнату с той же ролью. Логика состава — чистая функция `RoleChat.restartMemberIDs`,
см. `Tests/RoleChatStartAnewTests.swift`.
"""
from pathlib import Path
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parents[1]
sources = [
    root / 'Sources/Core/Models/RoleChatStartAnew.swift',
]
tests = root / 'Tests/RoleChatStartAnewTests.swift'

missing = [str(p) for p in sources + [tests] if not p.exists()]
if missing:
    print('RED: нет файлов ' + ', '.join(missing))
    sys.exit(1)

with tempfile.TemporaryDirectory(prefix='role-chat-start-anew-') as tmp:
    main = Path(tmp) / 'main.swift'
    binary = Path(tmp) / 'tests'
    main.write_text(
        tests.read_text()
        + '\nlet suite = RoleChatStartAnewTests.defaultTestSuite\n'
        + 'suite.run()\n'
        + 'exit(suite.testRun!.hasSucceeded ? 0 : 1)\n'
    )
    developer = Path(subprocess.check_output(['xcode-select', '-p'], text=True).strip())
    frameworks = developer / 'Platforms/MacOSX.platform/Developer/Library/Frameworks'
    libraries = developer / 'Platforms/MacOSX.platform/Developer/usr/lib'
    subprocess.run([
        'swiftc',
        '-F', str(frameworks),
        '-I', str(libraries),
        '-L', str(libraries),
        '-Xlinker', '-rpath', '-Xlinker', str(frameworks),
        '-Xlinker', '-rpath', '-Xlinker', str(libraries),
        *[str(s) for s in sources], str(main), '-o', str(binary),
    ], check=True)
    sys.exit(subprocess.run([str(binary)]).returncode)
