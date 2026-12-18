#!/usr/bin/env python3
"""Слой базы нового чата: поведение на настоящем GRDB, а не текст исходника.

Зачем этот стенд. До 17.11.2026 слой базы проверялся двумя способами, и ни один
не исполнял SQL: `Tools/test_chatv1_local_db.py` сканировал исходники текстом
(`check('mergeSaved' not in sources, …)`), а `Tools/test_chat_v1_live_store.py`
подставлял `FakeDraftStore`, потому что «GRDB в стенде не нужен». В результате
`ORDER BY sequence DESC LIMIT ?`, удаление черновика в транзакции сохранения и
пейджинг по курсору не исполнялись ни разу, а `Tests/ChatV1LocalFeedTests.swift`
на этом дереве не собирается (посторонние файлы в таргете `Tests/`).

Что делает стенд:
  1. собирает настоящий GRDB из чекаута пакета (`SourcePackages/checkouts` или
     `$TF_GRDB_CHECKOUT`) — сборка кешируется;
  2. собирает модуль `NewChatCore` из пакета;
  3. компилирует НАСТОЯЩИЕ `Sources/Core/Store/LocalDatabase.swift`,
     `Sources/Core/Store/LocalStore.swift`, `Sources/Core/Store/ChatCacheRow.swift`,
     модели, `Sources/Features/ChatV1/ChatV1FeedWindow.swift`, хранилище живого
     хода `Sources/Features/ChatV1/ChatV1LiveStore.swift` и стендовые тесты
     `Tools/chatv1_feed_window_stand.swift`, `Tools/chatv1_turn_close_stand.swift`
     в XCTest-бинарь;
  4. гоняет его на ВРЕМЕННОЙ базе: `HOME` подменяется до первого обращения
     к `LocalStore.shared`, поэтому файл базы и WAL ложатся в каталог стенда,
     а настоящая база приложения не трогается ни на байт.

Коды выхода: 0 — GREEN (все тесты прошли), 1 — тесты упали,
2 — стенд не собрался (это не результат тестов).

`--root <каталог>` прогоняет тот же стенд против копии кода — так проверка
получает настоящий RED (`git archive HEAD` или намеренно испорченная копия).

Симулятор, Xcode, UI-тесты и установка не используются.
"""
from __future__ import annotations

import argparse
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

parser = argparse.ArgumentParser()
parser.add_argument('--root', default=None, help='каталог копии репозитория')
args = parser.parse_args()

root = Path(args.root).resolve() if args.root else Path(__file__).resolve().parents[1]

ROCK = 'GRDB'
GRDB_CACHE = Path.home() / 'Library' / 'Caches' / 'taskflow-stand'
NEWCHAT = 'Packages/NewChatCore/Sources/NewChatCore'
STAND_TESTS = 'Tools/chatv1_feed_window_stand.swift'
# Стенды, которые гоняются в одном бинаре: порядок задан явно, чтобы второй
# сценарий не потерялся при добавлении третьего.
STAND_SUITES = [
    ('ChatV1FeedWindowStandTests', STAND_TESTS),
    ('ChatV1TurnCloseStandTests', 'Tools/chatv1_turn_close_stand.swift'),
]
# Порядок не важен, но список явный: случайно забытый файл даёт ошибку сборки,
# а не тихо другой стенд.
STORE_SOURCES = [
    'Sources/Core/Store/LocalDatabase.swift',
    'Sources/Core/Store/LocalStore.swift',
    'Sources/Core/Store/ChatCacheRow.swift',
    'Sources/Core/Store/ChatV1DraftStore.swift',
    'Sources/Core/Store/TaskSyncCachePolicy.swift',
    'Sources/Core/Common/JSONValue.swift',
    'Sources/Core/Common/DateFormats.swift',
    'Sources/Core/Common/CalendarDateMath.swift',
    'Sources/Core/Common/CodableHelpers.swift',
    'Sources/Chat/Feed/ChatRichContent.swift',
    'Sources/Core/Common/ParsedValueCache.swift',
    'Sources/Core/Common/TaskNumber.swift',
    'Sources/Core/Common/AgentTextSanitizer.swift',
    'Sources/Core/Common/TaskDay.swift',
    'Sources/Features/ChatV1/ChatV1FeedWindow.swift',
    # Стор сверяет черновик с сохранённой строкой через ChatV1Outgoing
    # (`commitSavedRow`), поэтому тип нужен настоящий, а не копия.
    'Sources/Features/ChatV1/ChatV1Outgoing.swift',
    'Sources/Features/ChatV1/ChatV1OlderPage.swift',
    # Живой ход пишет ответ черновиком в ту же базу: без него не проверить
    # сценарий «черновик в хвосте, сохранённый вопрос владельца — с номером».
    'Sources/Core/Store/DraftWriteBatch.swift',
    'Sources/Features/ChatV1/ChatV1LiveStore.swift',
]
# Модели, которые трогает стор. Берём каталог целиком, КРОМЕ файлов, которые
# тянут экраны и runtime: иначе стенд собирал бы половину приложения ради
# одного типа. Исключения — явные и с причиной.
MODEL_EXCLUDED = {
    'AgentTrace.swift': 'TaskLiveTurn из runtime экрана',
}
MODEL_SOURCES = [
    f'Sources/Core/Models/{path.name}'
    for path in sorted((root / 'Sources/Core/Models').glob('*.swift'))
    if path.name not in MODEL_EXCLUDED
]


def run(command: list[str], what: str, cwd: Path | None = None) -> int:
    result = subprocess.run(command, capture_output=True, text=True, cwd=cwd)
    if result.returncode != 0:
        print(f'ОШИБКА: {what}')
        print(result.stderr[-6000:])
    return result.returncode


def grdb_checkout() -> Path | None:
    """Чекаут GRDB: явная переменная, иначе SourcePackages последней сборки."""
    explicit = os.environ.get('TF_GRDB_CHECKOUT')
    if explicit:
        path = Path(explicit)
        return path if path.is_dir() else None
    derived = Path.home() / 'Library' / 'Developer' / 'Xcode' / 'DerivedData'
    candidates = sorted(
        derived.glob('*/SourcePackages/checkouts/GRDB.swift'),
        key=lambda path: path.stat().st_mtime,
        reverse=True,
    )
    return candidates[0] if candidates else None


def build_grdb(checkout: Path) -> Path | None:
    """Собрать GRDB один раз и переиспользовать: сборка ~6 с, но не в каждом прогоне."""
    stamp = GRDB_CACHE / 'grdb.stamp'
    product = GRDB_CACHE / 'grdb' / 'debug'
    module = product / 'GRDB.swiftmodule'
    expected = f'{checkout}\n'
    if module.exists() and stamp.exists() and stamp.read_text() == expected:
        return product
    GRDB_CACHE.mkdir(parents=True, exist_ok=True)
    code = run(
        ['swift', 'build', '--package-path', str(checkout), '--scratch-path', str(GRDB_CACHE / 'grdb')],
        'GRDB не собрался',
    )
    if code != 0:
        return None
    stamp.write_text(expected)
    return product if module.exists() else None


def dev_frameworks() -> tuple[Path, Path]:
    developer = Path(subprocess.check_output(['xcode-select', '-p'], text=True).strip())
    frameworks = developer / 'Platforms/MacOSX.platform/Developer/Library/Frameworks'
    libraries = developer / 'Platforms/MacOSX.platform/Developer/usr/lib'
    return frameworks, libraries


def main() -> int:
    checkout = grdb_checkout()
    if checkout is None:
        print('ОШИБКА: не найден чекаут GRDB.swift; укажите TF_GRDB_CHECKOUT')
        return 2
    grdb = build_grdb(checkout)
    if grdb is None:
        return 2

    missing = [path for path in STORE_SOURCES + MODEL_SOURCES + [suite for _, suite in STAND_SUITES]
               if not (root / path).exists()]
    if missing:
        print('ОШИБКА: нет файлов для стенда: ' + ', '.join(missing))
        return 2
    if not (root / NEWCHAT).is_dir():
        print(f'ОШИБКА: нет пакета {NEWCHAT}')
        return 2

    grdbsqlite = checkout / 'Sources' / 'GRDBSQLite'
    frameworks, libraries = dev_frameworks()

    with tempfile.TemporaryDirectory(prefix='chatv1-feed-window-') as tmp_dir:
        tmp = Path(tmp_dir)
        build = tmp / 'build'
        build.mkdir()

        # 1. Модуль ядра — так же, как в приложении: те же исходники пакета.
        package_sources = sorted(str(path) for path in (root / NEWCHAT).glob('*.swift'))
        module = build / 'NewChatCore.swiftmodule'
        library = build / 'libNewChatCore.dylib'
        code = run(
            ['swiftc', '-emit-library', '-emit-module', '-module-name', 'NewChatCore',
             '-swift-version', '5', '-emit-module-path', str(module),
             '-o', str(library), *package_sources],
            'модуль NewChatCore не собрался',
        )
        if code != 0:
            return 2

        # 2. Стенд: настоящие файлы стора и модели, без копий правил хранения.
        sources = [str(root / path) for path in STORE_SOURCES + MODEL_SOURCES]
        sources.extend(str(root / suite) for _, suite in STAND_SUITES)
        suites = ''.join(
            f'let {name.lower()} = {name}.defaultTestSuite\n'
            f'{name.lower()}.run()\n'
            for name, _ in STAND_SUITES
        )
        verdicts = ' && '.join(f'{name.lower()}.testRun!.hasSucceeded' for name, _ in STAND_SUITES)
        (build / 'main.swift').write_text(
            'import Foundation\n'
            '// База стенда — во временном каталоге: HOME подменяется ДО первого\n'
            '// обращения к LocalStore.shared, иначе стенд открыл бы базу приложения.\n'
            'LocalDatabaseSandbox.install()\n'
            + suites
            + f'exit(({verdicts}) ? 0 : 1)\n'
        )
        (build / 'Sandbox.swift').write_text(
            'import Foundation\n\n'
            'enum LocalDatabaseSandbox {\n'
            '    static func install() {\n'
            '        let args = CommandLine.arguments\n'
            '        guard let index = args.firstIndex(of: "--home"), index + 1 < args.count else {\n'
            '            FileHandle.standardError.write(Data("нет --home\\n".utf8))\n'
            '            exit(2)\n'
            '        }\n'
            '        // На macOS путь .applicationSupportDirectory берётся не из HOME: подменять надо CFFIXED_USER_HOME, иначе стенд пишет в настоящую базу приложения.\n'
            '        setenv("CFFIXED_USER_HOME", args[index + 1], 1)\n'
            '        setenv("HOME", args[index + 1], 1)\n'
            '        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?.path ?? ""\n'
            '        guard support.hasPrefix(args[index + 1]) else {\n'
            '            FileHandle.standardError.write(Data("стенд пишет мимо временного каталога: \\(support)\\n".utf8))\n'
            '            exit(2)\n'
            '        }\n'
            '    }\n'
            '}\n'
        )

        binary = build / 'stand'
        command = ['swiftc', '-g',
                   '-I', str(build), '-L', str(build), '-lNewChatCore',
                   '-I', str(grdb), '-L', str(grdb), '-lGRDB',
                   '-I', str(grdbsqlite),
                   '-F', str(frameworks), '-I', str(libraries), '-L', str(libraries),
                   '-Xlinker', '-rpath', '-Xlinker', str(build),
                   '-Xlinker', '-rpath', '-Xlinker', str(frameworks),
                   '-Xlinker', '-rpath', '-Xlinker', str(libraries),
                   *sources,
                   str(build / 'main.swift'), str(build / 'Sandbox.swift'),
                   '-o', str(binary)]
        code = run(command, 'стенд не собрался', cwd=build)
        if code != 0:
            return 2

        home = tmp / 'home'
        home.mkdir()
        print('== стенд собран — слой базы нового чата на настоящем GRDB')
        result = subprocess.run([str(binary), '--home', str(home)])
        print('== GREEN' if result.returncode == 0 else '== RED')
        return result.returncode


if __name__ == '__main__':
    sys.exit(main())
