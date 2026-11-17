#!/usr/bin/env python3
"""Правила ввода нового экрана чата v1 на macOS, без симулятора.

Экран `ChatV1ChatScreen` решает сам немного: годен ли ввод к отправке, какой
режим работы показать из сохранённого и когда личная переписка ролей доступна
только на чтение. Эти правила — чистая логика без SwiftUI, поэтому
проверяются на хосте вместе с настоящими моделями (`RoleChatWorkMode`,
`ChatSessionWorkModePolicy`).

Проверка поведения, а не текста исходника: тесты исполняются.
"""
from pathlib import Path
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parents[1]
models = [
    root / 'Sources/Core/Models/ChatComposerStyle.swift',
    root / 'Sources/Core/Models/ChatComposerControls.swift',
    root / 'Sources/Core/Models/ChatComposerLayout.swift',
]
policy = root / 'Sources/Features/ChatV1/ChatV1ComposerPolicy.swift'
tests = root / 'Tests/ChatV1ComposerPolicyTests.swift'
for f in (*models, policy, tests):
    if not f.exists():
        raise SystemExit(f'нет файла: {f}')

source = '\n'.join(m.read_text() for m in models) + '\n' + policy.read_text() + '\n'
source += tests.read_text().replace('@testable import TaskFlow', '').replace('    func test', '    @objc func test')
source += '\nlet suite = ChatV1ComposerPolicyTests.defaultTestSuite\nsuite.run()\nexit(suite.testRun!.hasSucceeded ? 0 : 1)\n'

d = Path(subprocess.check_output(['xcode-select', '-p'], text=True).strip())
f = d / 'Platforms/MacOSX.platform/Developer/Library/Frameworks'
l = d / 'Platforms/MacOSX.platform/Developer/usr/lib'
with tempfile.TemporaryDirectory(prefix='tf-chatv1-composer-') as tmp:
    p = Path(tmp)
    (p / 'main.swift').write_text(source)
    build = subprocess.run(
        ['swiftc', '-F', str(f), '-I', str(l), '-L', str(l),
         '-Xlinker', '-rpath', '-Xlinker', str(f),
         '-Xlinker', '-rpath', '-Xlinker', str(l),
         str(p / 'main.swift'), '-o', str(p / 'tests')],
        capture_output=True, text=True)
    if build.returncode != 0:
        sys.stderr.write(build.stderr)
        raise SystemExit('стенд не собрался')
    raise SystemExit(subprocess.run([str(p / 'tests')]).returncode)
