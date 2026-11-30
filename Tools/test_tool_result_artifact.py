#!/usr/bin/env python3
"""Полный вывод инструмента (MAK-160): XCTest на macOS без Xcode и симулятора.

Собирает НАСТОЯЩИЕ файлы, без копий production-логики в стенде:
  • `Sources/Core/Models/ToolResultArtifact.swift` — разбор идентификатора
    артефакта из сводки шага, ответ сервера и склейка кусков;
  • `Tests/ToolResultArtifactTests.swift` — сами проверки.

Сети, базы и UI здесь нет: полу проверяется только разбор и склейка, а
шторка и запрос кусков проверяются сборкой приложения.

Коды выхода: 0 — GREEN (все тесты прошли), 1 — тесты упали,
2 — стенд не собрался (это не результат тестов).

`--root <каталог>` — прогон против копии кода: так проверка получает
настоящий RED на старом файле, а не на переписанном.
"""
from pathlib import Path
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parents[1]
if '--root' in sys.argv:
    root = Path(sys.argv[sys.argv.index('--root') + 1]).resolve()

MODEL = 'Sources/Core/Models/ToolResultArtifact.swift'
TESTS = 'Tests/ToolResultArtifactTests.swift'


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
    missing = [path for path in [MODEL, TESTS] if not (root / path).exists()]
    if missing:
        print('ОШИБКА: нет файлов для стенда: ' + ', '.join(missing))
        return 2

    frameworks, libraries = dev_frameworks()
    with tempfile.TemporaryDirectory(prefix='tool-result-artifact-') as tmp_dir:
        tmp = Path(tmp_dir)
        for path in [MODEL, TESTS]:
            (tmp / Path(path).name).write_text((root / path).read_text())

        (tmp / 'main.swift').write_text(
            'import Foundation\n'
            'import XCTest\n'
            'let suites: [XCTestSuite] = [\n'
            '    ToolResultArtifactTests.defaultTestSuite,\n'
            ']\n'
            'var passed = true\n'
            'for suite in suites {\n'
            '    suite.run()\n'
            '    passed = passed && (suite.testRun?.hasSucceeded ?? false)\n'
            '}\n'
            'exit(passed ? 0 : 1)\n'
        )

        binary = tmp / 'tests'
        command = ['swiftc',
                   '-F', str(frameworks), '-I', str(libraries), '-L', str(libraries),
                   '-Xlinker', '-rpath', '-Xlinker', str(frameworks),
                   '-Xlinker', '-rpath', '-Xlinker', str(libraries)]
        command += sorted(str(path) for path in tmp.glob('*.swift'))
        command += ['-o', str(binary)]
        code = run(command, 'стенд не собрался')
        if code != 0:
            return 2

        code = subprocess.run([str(binary)]).returncode
        print('== GREEN — полный вывод инструмента'
              if code == 0 else '== RED — полный вывод инструмента')
        return code


if __name__ == '__main__':
    sys.exit(main())
