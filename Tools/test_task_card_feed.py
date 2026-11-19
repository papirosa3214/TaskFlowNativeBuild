#!/usr/bin/env python3
"""Витрина карточки и ленты задачи — стенд без симулятора (swiftc + XCTest).

Владелец 19.11.2026: статус «ждёт ответа владельца» на карточке и в списках,
адресный комментарий роли к роли «X → Y», ответ на комментарий с цитатой.

Проверяется ровно то, что не рисуется: терпимое декодирование новых полей
(`awaiting_owner`, `clarification_question`, `addressee_*`, `reply_to_id`) и
выбор вида — показывать ли статус, как подписать автора, что писать в цитате.
Собираются модели из `Sources/Core/Models`, SwiftUI не нужен.

Тот же приём, что в Tools/test_window_payloads.py: swiftc + XCTest на маке.
"""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]

SOURCES = [
    'Sources/Core/Models/Task.swift',
    'Sources/Core/Models/Subtask.swift',
    'Sources/Core/Models/Label.swift',
    'Sources/Core/Models/Comment.swift',
    'Sources/Core/Models/TaskEvent.swift',
    'Sources/Core/Models/Attachment.swift',
    'Sources/Core/Models/AttemptLadder.swift',
    'Sources/Core/Models/RoleProfile.swift',
    'Sources/Core/Models/RoleChat.swift',
    'Sources/Core/Models/ChatExecutionMode.swift',
    'Sources/Core/Models/ChatRooms.swift',
    'Sources/Core/Models/ChatMessageDeliveryState.swift',
    'Sources/Core/Models/ChatMessageInterruption.swift',
    'Sources/Core/Models/ChatQuestion.swift',
    'Sources/Core/Models/ChatServerBlock.swift',
    'Sources/Core/Models/ChatComposerControls.swift',
    'Sources/Core/Models/ChatQuickReplyPolicy.swift',
    'Sources/Core/Models/TaskCodeChanges.swift',
    'Sources/Core/Models/RoleSessionList.swift',
    'Sources/Core/Models/RoleChatStartAnew.swift',
    'Sources/Core/Models/TaskCardFeedPresentation.swift',
    'Sources/Core/Common/TaskDay.swift',
    'Sources/Core/Common/CalendarDateMath.swift',
    'Sources/Core/Common/DateFormats.swift',
    'Sources/Core/Common/CodableHelpers.swift',
    'Sources/Core/Common/JSONValue.swift',
    'Sources/Core/Common/AgentTextSanitizer.swift',
    'Sources/Core/Common/LastValueCache.swift',
    'Sources/Core/Common/ParsedValueCache.swift',
    'Sources/Core/Models/AgentComponent.swift',
    'Sources/Core/Models/RuntimeModels.swift',
    'Sources/Core/Models/NoteDocument.swift',
    'Sources/Chat/Feed/ChatRichContent.swift',
]
TEST_FILES = [
    'Tests/TaskCardFeedPresentationTests.swift',
]

for path in SOURCES + TEST_FILES:
    if not (root / path).exists():
        raise SystemExit(f'RED: {path} отсутствует — правка не реализована')

source = 'import Foundation\n'
for path in SOURCES:
    source += (root / path).read_text() + '\n'
for path in TEST_FILES:
    text = (root / path).read_text()
    source += text.replace('import XCTest\n@testable import TaskFlow\n', 'import XCTest\n') + '\n'
source += (
    '\nlet suite = TaskCardFeedPresentationTests.defaultTestSuite\n'
    'suite.run()\n'
    'exit(suite.testRun!.hasSucceeded ? 0 : 1)\n'
)

with tempfile.TemporaryDirectory(prefix='task-card-feed-') as tmp:
    main = Path(tmp) / 'main.swift'
    binary = Path(tmp) / 'tests'
    main.write_text(source)
    developer = Path(subprocess.check_output(['xcode-select', '-p'], text=True).strip())
    frameworks = developer / 'Platforms/MacOSX.platform/Developer/Library/Frameworks'
    libraries = developer / 'Platforms/MacOSX.platform/Developer/usr/lib'
    result = subprocess.run(
        ['swiftc', '-F', str(frameworks), '-I', str(libraries), '-L', str(libraries),
         '-Xlinker', '-rpath', '-Xlinker', str(frameworks),
         '-Xlinker', '-rpath', '-Xlinker', str(libraries),
         str(main), '-o', str(binary)],
        capture_output=True, text=True,
    )
    if result.returncode != 0:
        print(result.stderr[-4000:])
        raise SystemExit(1)
    raise SystemExit(subprocess.run([str(binary)]).returncode)
