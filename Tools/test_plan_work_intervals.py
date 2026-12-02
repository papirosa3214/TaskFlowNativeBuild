#!/usr/bin/env python3
"""Compile the actual Gantt presentation logic as macOS XCTest; no simulator."""
from pathlib import Path
import re
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
text = (root / 'Sources/DesignSystem/Components/TaskPlanStepRow.swift').read_text()
def declaration(marker, text=text):
    start = text.index(marker)
    opening = text.index('{', start)
    end, depth = opening + 1, 1
    while depth:
        depth += (text[end] == '{') - (text[end] == '}')
        end += 1
    return text[start:end]
source = (root / 'Sources/Core/Common/CalendarDateMath.swift').read_text() + '\n' + (root / 'Sources/Core/Common/DateFormats.swift').read_text()
for marker in ['struct TFPlanStepSpan', 'struct TaskPlanStepLine', 'enum TFPlanStepState', 'struct TFPlanStepWindow', 'enum TFPlanStepTime']:
    source += '\n' + declaration(marker)
if 'var showsRework' not in text:
    # Exercise the original production visibility branch for RED, not a copied policy.
    condition = re.search(r'if (line\.reworkCount > 0) \{', text).group(1)
    source += '\nextension TaskPlanStepLine { var showsRework: Bool { let line = self; return ' + condition + ' } }\n'
source += '\nenum APIClient {\n' + declaration('struct ExecutorIntervalStep:', (root / 'Sources/Core/Networking/APIClient+Executors.swift').read_text()) + '\n}\n'
source += '\n' + (root / 'Tests/PlanWorkIntervalsPresentationTests.swift').read_text().replace('@testable import TaskFlow', '').replace('    func test', '    @objc func test')
source += '\nlet suite = PlanWorkIntervalsPresentationTests.defaultTestSuite\nsuite.run()\nexit(suite.testRun!.hasSucceeded ? 0 : 1)\n'
dev = Path(subprocess.check_output(['xcode-select', '-p'], text=True).strip())
f = dev / 'Platforms/MacOSX.platform/Developer/Library/Frameworks'
l = dev / 'Platforms/MacOSX.platform/Developer/usr/lib'
with tempfile.TemporaryDirectory(prefix='gantt-host-') as tmp:
    main = Path(tmp) / 'main.swift'; main.write_text(source)
    binary = Path(tmp) / 'tests'
    subprocess.run(['swiftc', '-F', str(f), '-I', str(l), '-L', str(l), '-Xlinker', '-rpath', '-Xlinker', str(f), '-Xlinker', '-rpath', '-Xlinker', str(l), str(main), '-o', str(binary)], check=True, timeout=30)
    raise SystemExit(subprocess.run([str(binary)], timeout=30).returncode)
