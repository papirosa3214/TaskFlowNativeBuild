#!/usr/bin/env python3
"""Вложения композера чата v1: XCTest на macOS без Xcode и симулятора.

Собирает НАСТОЯЩИЙ проверяемый файл, без копии логики в стенде:
  • `Sources/Core/Models/Attachment.swift` — модель `ApiChatAttachment`
    (метаданные загруженного файла, только Foundation);
  • `Sources/Features/ChatV1/ChatV1Attachments.swift` — состояние вложений
    (что догружено, сколько загрузок в пути, что не догрузилось) и сама
    загрузка. Часть с `UIKit`/`PhotosUI` на хосте не компилируется: она под
    `#if canImport(UIKit)`, и стенду она не нужна;
  • `Tests/ChatV1AttachmentsTests.swift` — поведенческие тесты: отправка
    закрыта, пока идёт хоть одна загрузка (счётчик, а не флаг), и успешная
    отправка снимает только отправленный список.

Коды выхода: 0 — GREEN (все тесты прошли), 1 — тесты упали,
2 — стенд не собрался (это не результат тестов).

`--root ПУТЬ` — прогон против копии дерева. Так доказывается RED: тот же
стенд против испорченной копии проверяемого файла (флаг вместо счётчика и
очистка всего списка) падает на тех же тестах.

Симулятор, Xcode, UI-тесты и установка не используются.
"""
from pathlib import Path
import argparse
import subprocess
import sys
import tempfile

REPO_ROOT = Path(__file__).resolve().parents[1]

MODEL = 'Sources/Core/Models/Attachment.swift'
ATTACHMENTS = 'Sources/Features/ChatV1/ChatV1Attachments.swift'
TESTS = 'Tests/ChatV1AttachmentsTests.swift'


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

    missing = [path for path in [MODEL, ATTACHMENTS, TESTS] if not (root / path).exists()]
    if missing:
        print('ОШИБКА: нет файлов для стенда: ' + ', '.join(missing))
        return 2

    frameworks, libraries = dev_frameworks()
    with tempfile.TemporaryDirectory(prefix='chat-v1-attachments-') as tmp_dir:
        tmp = Path(tmp_dir)

        (tmp / Path(MODEL).name).write_text((root / MODEL).read_text())
        (tmp / Path(ATTACHMENTS).name).write_text((root / ATTACHMENTS).read_text())
        # Стенд компилирует исходники напрямую: модуля `TaskFlow` здесь нет,
        # поэтому импорт приложения снимается — как в остальных стендах.
        (tmp / Path(TESTS).name).write_text(
            (root / TESTS).read_text().replace('@testable import TaskFlow', '')
        )

        (tmp / 'main.swift').write_text(
            'import Foundation\n'
            'let suite = ChatV1AttachmentsTests.defaultTestSuite\n'
            'suite.run()\n'
            'exit(suite.testRun!.hasSucceeded ? 0 : 1)\n'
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

        print('== стенд собран — вложения композера v1')
        code = subprocess.run([str(binary)]).returncode
        print('== GREEN — вложения композера v1' if code == 0 else '== RED — вложения композера v1')
        return code


if __name__ == '__main__':
    sys.exit(main())
