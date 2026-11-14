#!/usr/bin/env python3
"""Правила «Входящих» на macOS, без симулятора.

Проверяем чистую логику: час на вопрос, «новое = не нажатое», подпись времени
как в почте. Модель и правила — обычный Swift без SwiftUI.
"""
from pathlib import Path
import subprocess, tempfile

root = Path(__file__).resolve().parents[1]
model = root / 'Sources/Core/Models/AttentionFeed.swift'
tests = root / 'Tests/AttentionInboxTests.swift'
if not model.exists():
    raise SystemExit(f'нет модели: {model}')

source = (root / 'Sources/Core/Models/ChatQuestion.swift').read_text() + '\n'
source += model.read_text()
source += '\n' + tests.read_text().replace('@testable import TaskFlow', '').replace('    func test', '    @objc func test')
source += '\nlet suite = AttentionInboxTests.defaultTestSuite\nsuite.run()\nexit(suite.testRun!.hasSucceeded ? 0 : 1)\n'

d = Path(subprocess.check_output(['xcode-select', '-p'], text=True).strip())
f = d / 'Platforms/MacOSX.platform/Developer/Library/Frameworks'
l = d / 'Platforms/MacOSX.platform/Developer/usr/lib'
with tempfile.TemporaryDirectory(prefix='tf-attention-inbox-') as tmp:
    p = Path(tmp)
    (p / 'main.swift').write_text(source)
    subprocess.run(['swiftc', '-F', str(f), '-I', str(l), '-L', str(l),
                    '-Xlinker', '-rpath', '-Xlinker', str(f),
                    '-Xlinker', '-rpath', '-Xlinker', str(l),
                    '-o', str(p / 'tests'), str(p / 'main.swift')], check=True)
    raise SystemExit(subprocess.run([str(p / 'tests')]).returncode)
