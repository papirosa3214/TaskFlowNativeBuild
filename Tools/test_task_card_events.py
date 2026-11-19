#!/usr/bin/env python3
"""Стенд карточки из «Состояния системы» — на macOS, без симулятора.

Проверяет разбор настоящего ответа `GET /api/tasks/:id` по карточке
`2d86599a-…` (incident_key `worktree-merge`): журнал приходит с записями без
`id`, и карточка обязана остаться с названием и описанием.

Запуск: python3 Tools/test_task_card_events.py
"""
from pathlib import Path
import subprocess, sys, tempfile

root = Path(__file__).resolve().parents[1]

common = [
    'Sources/Core/Common/JSONValue.swift',
    'Sources/Core/Common/TaskDay.swift',
    'Sources/Core/Common/DateFormats.swift',
    'Sources/Core/Common/CodableHelpers.swift',
    'Sources/Core/Common/CalendarDateMath.swift',
    'Sources/Core/Common/AgentTextSanitizer.swift',
]
models = [
    'Sources/Core/Models/Task.swift',
    'Sources/Core/Models/NoteDocument.swift',
    'Sources/Core/Models/Note.swift',
    'Sources/Core/Models/Label.swift',
    'Sources/Core/Models/Subtask.swift',
    'Sources/Core/Models/Comment.swift',
    'Sources/Core/Models/TaskEvent.swift',
    'Sources/Core/Models/Attachment.swift',
    'Sources/Core/Models/AttemptLadder.swift',
]
test = root / 'Tests/TaskCardEventsDecodingTests.swift'
fixture = root / 'Tools/fixtures/task-card-2d86599a.json'
for path in common + models + ['Tests/TaskCardEventsDecodingTests.swift',
                               'Tools/fixtures/task-card-2d86599a.json']:
    if not (root / path).exists():
        raise SystemExit(f'нет файла: {path}')


def api_task_chat() -> str:
    """`ApiTaskChat` объявлен в RoleChat.swift, который тянет чат-модели и
    UIKit: на хосте его целиком не собрать. В свою сборку стенд берёт ОДНО
    объявление оттуда — исходник репозитория не меняется (тот же приём, что
    у стендов ChatV1 для NewChatCore)."""
    text = (root / 'Sources/Core/Models/RoleChat.swift').read_text()
    start = text.find('public struct ApiTaskChat')
    if start < 0:
        raise SystemExit('RoleChat.swift: не найдено объявление ApiTaskChat')
    depth, index = 0, text.index('{', start)
    while True:
        depth += (text[index] == '{') - (text[index] == '}')
        index += 1
        if depth == 0:
            break
    print('стенд: ApiTaskChat взят из RoleChat.swift (чат-модели на хосте не собираются)')
    return text[start:index]


source = '\n'.join((root / path).read_text() for path in common + models)
source += '\n' + api_task_chat() + '\n'
source += test.read_text().replace('@testable import TaskFlow', '')
source += '''
let suites = [TaskCardEventsDecodingTests.defaultTestSuite]
for suite in suites { suite.run() }
exit(suites.allSatisfy { $0.testRun!.hasSucceeded } ? 0 : 1)
'''

d = Path(subprocess.check_output(['xcode-select', '-p'], text=True).strip())
f = d / 'Platforms/MacOSX.platform/Developer/Library/Frameworks'
l = d / 'Platforms/MacOSX.platform/Developer/usr/lib'
with tempfile.TemporaryDirectory(prefix='tf-card-events-') as tmp:
    p = Path(tmp)
    (p / 'main.swift').write_text(source)
    started = subprocess.run(
        ['swiftc', '-F', str(f), '-I', str(l), '-L', str(l),
         '-Xlinker', '-rpath', '-Xlinker', str(f),
         '-Xlinker', '-rpath', '-Xlinker', str(l),
         str(p / 'main.swift'), '-o', str(p / 'tests')],
        capture_output=True, text=True)
    if started.returncode != 0:
        sys.stderr.write(started.stderr)
        raise SystemExit(started.returncode)
    env = {'TASK_CARD_FIXTURE': str(fixture), 'PATH': '/usr/bin:/bin:/usr/sbin:/sbin'}
    raise SystemExit(subprocess.run([str(p / 'tests')], cwd=str(root), env=env).returncode)
