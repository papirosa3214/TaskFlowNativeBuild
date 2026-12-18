#!/usr/bin/env python3
"""Действия сессии комнаты v1: настоящий контроллер на хосте, без Xcode.

Зачем этот стенд. «Новая сессия» и «Сжать сессию» — два запроса, которые
уходят только по нажатию владельца, и ошибка здесь стоит дорого: повторное
нажатие не должно слать второй запрос, перечитывание не должно случаться до
успеха, а ошибка не должна выглядеть успехом. Проверять это запуском
приложения нельзя (сеть, сервер, симулятор — запрещены), поэтому тест гоняется
на настоящем `ChatV1RoomSessionActions` через XCTest: замыкания запроса и
перечитывания подставлены тестом, `RoleChat`/`APIClient`/SwiftUI не участвуют.

Что делает стенд:
  1. берёт `Sources/Features/ChatV1/ChatV1RoomSessionActions.swift` и
     `Tests/ChatV1RoomSessionActionsTests.swift` (или указанные через
     `--impl` / `--tests` — так получается настоящий RED на минимальной
     испорченной реализации);
  2. приписывает `main.swift` с `defaultTestSuite.run()`;
  3. собирает и запускает бинарь в временном каталоге.

Коды выхода: 0 — GREEN, 1 — тесты упали (RED), 2 — стенд не собрался
(это не результат тестов).

Симулятор, Xcode-проект, UI-тесты, сервер и база не используются.

Примеры:
  python3 Tools/test_chatv1_room_session_actions.py
  python3 Tools/test_chatv1_room_session_actions.py --root /tmp/broken-copy
  python3 Tools/test_chatv1_room_session_actions.py --impl /tmp/minimal-actions.swift
"""
from __future__ import annotations

import argparse
import subprocess
import sys
import tempfile
from pathlib import Path

CONTROLLER = 'Sources/Features/ChatV1/ChatV1RoomSessionActions.swift'
TESTS = 'Tests/ChatV1RoomSessionActionsTests.swift'
SUITE = 'ChatV1RoomSessionActionsTests'

MAIN_FOOTER = """
let suite = {suite}.defaultTestSuite
suite.run()
exit(suite.testRun!.hasSucceeded ? 0 : 1)
"""


def developer_dir() -> Path:
    out = subprocess.check_output(['xcode-select', '-p'], text=True).strip()
    developer = Path(out)
    if not developer.exists():
        raise SystemExit(f'стенд не собрался: нет {developer}')
    return developer


def build_and_run(controller: Path, tests: Path) -> int:
    developer = developer_dir()
    frameworks = developer / 'Platforms/MacOSX.platform/Developer/Library/Frameworks'
    libraries = developer / 'Platforms/MacOSX.platform/Developer/usr/lib'
    with tempfile.TemporaryDirectory(prefix='chatv1-room-session-') as tmp:
        tmpdir = Path(tmp)
        main = tmpdir / 'main.swift'
        binary = tmpdir / 'tests'
        main.write_text(
            tests.read_text()
            + MAIN_FOOTER.format(suite=SUITE)
        )
        command = [
            'swiftc', '-g', '-swift-version', '5',
            '-F', str(frameworks),
            '-I', str(libraries),
            '-L', str(libraries),
            '-Xlinker', '-rpath', '-Xlinker', str(frameworks),
            '-Xlinker', '-rpath', '-Xlinker', str(libraries),
            str(controller), str(main), '-o', str(binary),
        ]
        built = subprocess.run(command, capture_output=True, text=True)
        if built.returncode != 0:
            sys.stderr.write(built.stdout)
            sys.stderr.write(built.stderr)
            return 2
        return subprocess.run([str(binary)]).returncode


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', default=None, help='каталог репозитория или его копии')
    parser.add_argument('--impl', default=None, help='другой файл контроллера (для RED)')
    parser.add_argument('--tests', default=None, help='другой файл тестов')
    args = parser.parse_args()

    root = Path(args.root).resolve() if args.root else Path(__file__).resolve().parents[1]
    controller = Path(args.impl).resolve() if args.impl else root / CONTROLLER
    tests = Path(args.tests).resolve() if args.tests else root / TESTS
    for path in (controller, tests):
        if not path.exists():
            sys.stderr.write(f'стенд не собрался: нет {path}\n')
            return 2
    return build_and_run(controller, tests)


if __name__ == '__main__':
    raise SystemExit(main())
