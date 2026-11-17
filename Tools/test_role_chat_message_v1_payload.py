#!/usr/bin/env python3
"""Каноническая сохранённая реплика v1 в `RoleChatMessage`: XCTest на macOS.

Собирает НАСТОЯЩИЕ файлы, без копий production-логики в стенде:
  • `Packages/NewChatCore` — реальный модуль `NewChatCore` (ChatMessageV1,
    MessageBlockV1, JSONValue) как в приложении;
  • `Sources/Core/Models/RoleChat.swift` — настоящая модель сообщения: тесты
    декодируют её `JSONDecoder`-ом, а не копией DTO;
  • `Sources/Core/Models/RoleChatMessageV1Payload.swift` — проверяемая обёртка;
  • `Sources/Core/Models/ChatMessageV1RenderBridge.swift` — существующий мост;
  • остальные модели `Sources/Core/Models` и `Sources/Core/Common` — их типы
    (`AgentTrace` тянет сеть, `SafePasteboard` — UIKit: как в
    `Tools/test_chat_live_block_scope.py`, они пропускаются);
  • `Tests/RoleChatMessageV1PayloadTests.swift` — целевые тесты.

Режимы:
  (по умолчанию)  GREEN на текущем дереве — 0 зелёные, 1 тесты упали,
                  2 стенд не собрался.
  --against=SHA   RED на явном базовом коммите: исходники приложения из
                  `git show SHA:<файл>`, тесты текущие. Коды: 0 — RED
                  воспроизведён, 1 — RED не воспроизведён (на базе всё
                  прошло), 2 — базу не удалось прочитать (не RED).
                  Важно: если на базе ещё нет поля `message_v1`, RED
                  компиляционный — тесты обращаются к отсутствующему API;
                  это и фиксирует отчёт, поведенческим такой RED не называть.

Симулятор, Xcode, UI-тесты и установка не используются.
"""
from pathlib import Path
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parents[1]

PACKAGE = 'Packages/NewChatCore/Sources/NewChatCore'
MODEL_DIR = 'Sources/Core/Models'
COMMON_DIR = 'Sources/Core/Common'
PAYLOAD = 'Sources/Core/Models/RoleChatMessageV1Payload.swift'
BRIDGE = 'Sources/Core/Models/ChatMessageV1RenderBridge.swift'
MODEL = 'Sources/Core/Models/RoleChat.swift'
TESTS = 'Tests/RoleChatMessageV1PayloadTests.swift'
# Модели ссылаются на языки блоков и куски ответа (парсер Markdown в пакете
# ядра её не заменяет).
RICH = 'Sources/Chat/Feed/ChatRichContent.swift'

# AgentTrace требует TaskLiveTurn из сетевого слоя, SafePasteboard — UIKit.
SKIP = {f'{MODEL_DIR}/AgentTrace.swift', f'{COMMON_DIR}/SafePasteboard.swift'}

APP_SOURCES = (
    sorted(f'{MODEL_DIR}/{path.name}' for path in (root / MODEL_DIR).glob('*.swift'))
    + sorted(f'{COMMON_DIR}/{path.name}' for path in (root / COMMON_DIR).glob('*.swift'))
)
APP_SOURCES = [path for path in APP_SOURCES if path not in SKIP] + [RICH]


def dev_frameworks() -> tuple[Path, Path]:
    developer = Path(subprocess.check_output(['xcode-select', '-p'], text=True).strip())
    frameworks = developer / 'Platforms/MacOSX.platform/Developer/Library/Frameworks'
    libraries = developer / 'Platforms/MacOSX.platform/Developer/usr/lib'
    return frameworks, libraries


def argument(prefix: str) -> str | None:
    for value in sys.argv[1:]:
        if value.startswith(prefix):
            return value.split('=', 1)[1]
    return None


def show(path: str, at: str) -> str | None:
    result = subprocess.run(['git', '-C', str(root), 'show', f'{at}:{path}'],
                            capture_output=True, text=True)
    return result.stdout if result.returncode == 0 else None


def build_core(tmp: Path) -> int:
    package_sources = sorted(str(path) for path in (root / PACKAGE).glob('*.swift'))
    build = subprocess.run(
        ['swiftc', '-emit-library', '-emit-module', '-module-name', 'NewChatCore',
         '-swift-version', '5', '-emit-module-path', str(tmp / 'NewChatCore.swiftmodule'),
         '-o', str(tmp / 'libNewChatCore.dylib'), *package_sources],
        capture_output=True, text=True)
    if build.returncode != 0:
        print('ОШИБКА: модуль NewChatCore не собрался')
        print(build.stderr[-4000:])
    return build.returncode


def compile_and_run(tmp: Path, sources: dict[str, str], label: str) -> tuple[int, int]:
    """(код сборки, код тестов). Сборка != 0 — тесты не запускались."""
    for index, (path, text) in enumerate(sorted(sources.items())):
        (tmp / f'source{index:03d}.swift').write_text(text)
    (tmp / 'main.swift').write_text(
        (root / TESTS).read_text()
        + '\nlet suite = RoleChatMessageV1PayloadTests.defaultTestSuite\n'
        + 'suite.run()\n'
        + 'exit(suite.testRun!.hasSucceeded ? 0 : 1)\n'
    )
    frameworks, libraries = dev_frameworks()
    binary = tmp / 'tests'
    build = subprocess.run(
        ['swiftc', '-I', str(tmp), '-L', str(tmp), '-lNewChatCore',
         '-F', str(frameworks), '-I', str(libraries), '-L', str(libraries),
         '-Xlinker', '-rpath', '-Xlinker', str(tmp),
         '-Xlinker', '-rpath', '-Xlinker', str(frameworks),
         '-Xlinker', '-rpath', '-Xlinker', str(libraries),
         *sorted(str(path) for path in tmp.glob('*.swift')), '-o', str(binary)],
        capture_output=True, text=True)
    if build.returncode != 0:
        print(f'ОШИБКА: стенд не собрался ({label})')
        print(build.stderr[-5000:])
        return build.returncode, -1
    print(f'== {label}')
    return 0, subprocess.run([str(binary)]).returncode


def current_sources() -> dict[str, str]:
    sources = {path: (root / path).read_text() for path in APP_SOURCES if (root / path).exists()}
    return sources


def main() -> int:
    missing = [path for path in [TESTS, MODEL, BRIDGE, RICH] if not (root / path).exists()]
    if missing:
        print('ОШИБКА: нет файлов для стенда: ' + ', '.join(missing))
        return 2

    at = argument('--against=')
    with tempfile.TemporaryDirectory(prefix='role-message-v1-') as raw_tmp:
        tmp = Path(raw_tmp)
        if build_core(tmp) != 0:
            return 2

        if at:
            sources: dict[str, str] = {}
            for path in APP_SOURCES:
                if path == PAYLOAD:
                    continue
                text = show(path, at)
                if text is None:
                    print(f'ОШИБКА: {path} нет в {at} — стенд не собрать (это не RED)')
                    return 2
                sources[path] = text
            payload = show(PAYLOAD, at)
            if payload:
                sources[PAYLOAD] = payload
            built, code = compile_and_run(tmp, sources, f'RED — исходники {at[:12]}')
            if built != 0:
                print('RED воспроизведён (компиляционный): на базе нет поля message_v1/обёртки')
                return 0
            return 0 if code != 0 else 1

        sources = current_sources()
        if PAYLOAD not in sources:
            print(f'ОШИБКА: нет {PAYLOAD} — реализация ещё не написана')
            return 2
        built, code = compile_and_run(tmp, sources, 'GREEN — сохранённая реплика v1 в RoleChatMessage')
        if built != 0:
            print('ОШИБКА: текущее дерево не собралось — это поломка стенда, а не результат тестов')
            return 2
        print('GREEN: все тесты прошли' if code == 0 else f'GREEN не достигнут: тесты упали (код {code})')
        return code


if __name__ == '__main__':
    sys.exit(main())
