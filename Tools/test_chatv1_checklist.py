#!/usr/bin/env python3
"""Отметки чек-листа в ленте нового чата (v1): XCTest на macOS без Xcode.

Собирает НАСТОЯЩИЙ проверяемый файл, без копий production-логики в стенде:
  • `Packages/NewChatCore` — реальный модуль `NewChatCore` как в приложении;
  • `Sources/Features/ChatV1/ChatV1Checklist.swift` — ключ виджета и набор
    отметок (история, оптимистичное нажатие, запросы в пути);
  • `Sources/Core/Models/ChecklistKeyRule.swift` — само правило ключа (выбор
    поля, обрезка до 80, номер 0-based): одно место на оба пути;
  • `Tools/chatv1_checklist_stand.swift` — стендовые тесты и заглушки того,
    что лежит вне проверяемого слоя: `ChecklistItemState` приложения
    (`Sources/Core/Models/RoleChat.swift`) и `ChecklistSyncContext` виджета
    (`Sources/Chat/Output/ChatChecklistSync.swift`). Заглушки повторяют
    сигнатуры один в один; настоящее совпадение проверяет сборка приложения.

Коды выхода: 0 — GREEN (все тесты прошли), 1 — тесты упали,
2 — стенд не собрался (это не результат тестов).

`--root ПУТЬ` — прогон против копии дерева (так доказывается RED: тот же стенд
на испорченной копии проверяемого файла).

Симулятор, Xcode, UI-тесты и установка не используются.
"""
from pathlib import Path
import argparse
import subprocess
import sys
import tempfile

REPO_ROOT = Path(__file__).resolve().parents[1]

PACKAGE = 'Packages/NewChatCore/Sources/NewChatCore'
CHECKLIST = 'Sources/Features/ChatV1/ChatV1Checklist.swift'
CHECKLIST_KEY_RULE = 'Sources/Core/Models/ChecklistKeyRule.swift'
STAND_TESTS = 'Tools/chatv1_checklist_stand.swift'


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
    parser = argparse.ArgumentParser(add_help=True)
    parser.add_argument('--root', default=str(REPO_ROOT))
    root = Path(parser.parse_args().root).resolve()

    missing = [path for path in [PACKAGE, CHECKLIST, CHECKLIST_KEY_RULE, STAND_TESTS]
               if not (root / path).exists()]
    if missing:
        print('ОШИБКА: нет файлов для стенда: ' + ', '.join(missing))
        return 2

    frameworks, libraries = dev_frameworks()
    with tempfile.TemporaryDirectory(prefix='chat-v1-checklist-') as tmp_dir:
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

        for path in [CHECKLIST_KEY_RULE, CHECKLIST, STAND_TESTS]:
            (tmp / Path(path).name).write_text((root / path).read_text())

        (tmp / 'main.swift').write_text(
            'import Foundation\n'
            'import XCTest\n'
            'let suites: [XCTestSuite] = [\n'
            '    ChatV1ChecklistStandTests.defaultTestSuite,\n'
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

        code = subprocess.run([str(binary)]).returncode
        print(
            '== GREEN — отметки чек-листа в ленте v1'
            if code == 0 else '== RED — отметки чек-листа в ленте v1'
        )
        return code


if __name__ == '__main__':
    sys.exit(main())
