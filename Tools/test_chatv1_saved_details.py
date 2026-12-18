#!/usr/bin/env python3
"""Поля сохранённой строки чата v1 — XCTest на macOS без Xcode и симулятора.

Что проверяется (решение владельца 19.11.2026): в новом чате роли снова видны
карточка обращения роли к роли, чип «Память обновлена», метка новой сессии,
тихая служебная строка, карточка сдачи, полоса работы с расходом, изменённые
файлы, цитата «В ответ на» и подпись «кто ответил, сколько думал».

Проверяемое правило — не разметка, а чтение готовых полей строки сервера
(`coordination`, `memory_update`, `service_turn`, `handoff`, `steps`,
`reply_to_message_id`, `from_user_name`) и выбор вида строки по ним.

Собираются НАСТОЯЩИЕ файлы, без копии production-логики:
  • `Sources/Features/ChatV1/ChatV1MessageSavedDetails.swift` — проверяемый хелпер;
  • `Sources/Core/Models/RoleChat.swift` — модель строки (`RoleChatMessage`);
  • его model-зависимости, которые тянет прежняя комната;
  • `Tests/ChatV1MessageSavedDetailsTests.swift` — тесты на JSON строки.

Коды выхода: 0 — GREEN, 1 — тесты упали, 2 — стенд не собрался (не результат
тестов).

`--root <каталог>` прогоняет тот же стенд против копии кода: копия без
распознавания `coordination` обязана упасть — так проверка получает настоящий
RED.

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

SAVED_DETAILS = 'Sources/Features/ChatV1/ChatV1MessageSavedDetails.swift'
SCREEN = 'Sources/Features/ChatV1/ChatV1ChatScreen.swift'
ROW = 'Sources/Features/ChatV1/ChatV1MessageRow.swift'
TESTS = 'Tests/ChatV1MessageSavedDetailsTests.swift'

# Модель строки прежней комнаты и то, что она тянет. Тот же файл разбирает
# сохранённую строку и в приложении: копии модели в стенде нет.
MODELS = [
    'Sources/Core/Models/RoleChat.swift',
    'Sources/Core/Models/Attachment.swift',
    'Sources/Core/Models/AgentComponent.swift',
    'Sources/Core/Models/ChatComposerControls.swift',
    'Sources/Core/Models/ChatExecutionMode.swift',
    'Sources/Core/Models/ChatMessageDeliveryState.swift',
    'Sources/Core/Models/ChatMessageInterruption.swift',
    'Sources/Core/Models/ChatQuestion.swift',
    'Sources/Core/Models/ChatRooms.swift',
    'Sources/Core/Models/ChatServerBlock.swift',
    'Sources/Core/Models/ChatQuickReplyPolicy.swift',
    'Sources/Core/Models/NoteDocument.swift',
    'Sources/Core/Models/RoleChatStartAnew.swift',
    'Sources/Core/Models/RoleSessionList.swift',
    'Sources/Core/Models/TaskCodeChanges.swift',
    'Sources/Core/Common/CalendarDateMath.swift',
    'Sources/Core/Common/DateFormats.swift',
    'Sources/Core/Common/JSONValue.swift',
    'Sources/Core/Common/ParsedValueCache.swift',
    'Sources/Chat/Feed/ChatRichContent.swift',
]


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


def read(rel: str) -> str:
    return (root / rel).read_text()


def static_checks() -> list[str]:
    """Связка с видами прежней комнаты: общие вью не скопированы, а взяты."""
    failures: list[str] = []

    def expect(condition: bool, message: str) -> None:
        print(('  ✓ ' if condition else '  ✗ ') + message)
        if not condition:
            failures.append(message)

    row = read(ROW)
    screen = read(SCREEN)
    details = read(SAVED_DETAILS)

    expect('RoleCoordinationCard(' in row, 'карточка обращения — прежний вид, а не копия')
    expect('ChatHandoffCard(handoff:' in row, 'карточка сдачи — прежний вид')
    expect('RoleWorkBar(message:' in row, 'полоса работы — прежний вид')
    expect('RoleTurnUsageRow(usage:' in row, 'расход токенов — прежняя строка')
    expect('RoleTurnResourceUsageRow(usage:' in row, 'расход ресурсов — прежняя строка')
    expect('TurnCodeChangesRow(changes:' in row, 'изменённые файлы — прежний вид')
    expect('RoleChatAvatar(message:' in row, 'подпись роли с иконкой автора')
    expect('RoleCoordinationCard.swift' not in details, 'в хелпере нет своей карточки')
    expect('stopRoleCoordination' in screen, '«Остановить обращение» — прежний API')
    expect('api.messageStep' in screen, 'тело шага — прежний API')
    expect('RoleFeedExpansion' in screen, 'раскрытие карточки живёт на экране')
    expect('RoleFeedExpansionKey.turnReview(message:' in screen,
           'раскрытие трудностей хода — тот же механизм ленты')
    expect('ChatV1TurnReviewRow(' in row, 'плашка «как шла работа» — своя строка ленты')
    expect('chat.saveSkill' in row and 'Записать как навык' in row,
           'кнопка навыка — нативная в строке')
    expect('Записываю навык…' in row, 'после 202 — «Записываю навык…»')
    expect('Навык уже записан' in row, '409 — тихо «уже записан»')
    expect('api.saveRoleChatSkill' in screen, 'запись навыка — тот же APIClient')
    expect('message.coordination != nil || message.memoryUpdate != nil' in screen,
           'повторный chat:new переписывает строку в базе и для строк без черновика')
    return failures


def main() -> int:
    required = [SAVED_DETAILS, TESTS, SCREEN, ROW] + MODELS
    missing = [path for path in required if not (root / path).exists()]
    if missing:
        print('ОШИБКА: нет файлов для стенда: ' + ', '.join(missing))
        return 2

    print('Связка с прежними видами комнаты:')
    failures = static_checks()
    if failures:
        print('== RED — поля сохранённой строки (связка)')
        return 1

    frameworks, libraries = dev_frameworks()
    with tempfile.TemporaryDirectory(prefix='chatv1-saved-') as tmp_dir:
        tmp = Path(tmp_dir)
        for path in [SAVED_DETAILS, TESTS] + MODELS:
            (tmp / Path(path).name).write_text((root / path).read_text())

        (tmp / 'main.swift').write_text(
            'import Foundation\n'
            'import XCTest\n'
            'let suite = ChatV1MessageSavedDetailsTests.defaultTestSuite\n'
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
        print('== GREEN — поля сохранённой строки'
              if code == 0 else '== RED — поля сохранённой строки')
        return code


if __name__ == '__main__':
    sys.exit(main())
