#!/usr/bin/env python3
"""Автор сохранённой строки чата v1: XCTest на macOS без Xcode и симулятора.

Что проверяется: `ChatV1MessageAuthor` — метаданные вида ленты («своё сообщение
владельца» или чужое), прочитанные из самой сохранённой строки сервера
(`from_user_id` / `from_user_name`). Это не сообщение и не вторая лента: ни
сети, ни базы, ни разбора текста здесь нет.

Собираются НАСТОЯЩИЕ файлы, без копии production-логики:
  • `Sources/Features/ChatV1/ChatV1MessageAuthor.swift` — проверяемый хелпер;
  • `Tests/ChatV1MessageAuthorTests.swift` — тесты поведения на JSON строки.

Коды выхода: 0 — GREEN (все тесты прошли), 1 — тесты упали,
2 — стенд не собрался (это не результат тестов).

`--root <каталог>` прогоняет тот же стенд против копии кода. Так проверка
получает настоящий RED: копия с прежним (неверным) правилом — «любой автор
свой» — обязана упасть на чужом участнике группы и на неизвестном текущем
пользователе.

Симулятор, Xcode, UI-тесты и установка не используются.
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

AUTHOR = 'Sources/Features/ChatV1/ChatV1MessageAuthor.swift'
TESTS = 'Tests/ChatV1MessageAuthorTests.swift'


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
    missing = [path for path in [AUTHOR, TESTS] if not (root / path).exists()]
    if missing:
        print('ОШИБКА: нет файлов для стенда: ' + ', '.join(missing))
        return 2

    frameworks, libraries = dev_frameworks()
    with tempfile.TemporaryDirectory(prefix='chatv1-author-') as tmp_dir:
        tmp = Path(tmp_dir)
        for path in [AUTHOR, TESTS]:
            (tmp / Path(path).name).write_text((root / path).read_text())

        (tmp / 'main.swift').write_text(
            'import Foundation\n'
            'import XCTest\n'
            'let suite = ChatV1MessageAuthorTests.defaultTestSuite\n'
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
        print('== GREEN — автор сохранённой строки'
              if code == 0 else '== RED — автор сохранённой строки')
        return code


if __name__ == '__main__':
    sys.exit(main())
