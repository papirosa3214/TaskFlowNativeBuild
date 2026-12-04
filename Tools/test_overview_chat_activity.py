#!/usr/bin/env python3
"""Run Overview API projection XCTest on macOS, without an iOS Simulator."""
from pathlib import Path
import subprocess
import tempfile
root = Path(__file__).resolve().parents[1]
model = root / 'Sources/Core/Models/OverviewChatActivity.swift'
source = (model.read_text() if model.exists() else 'import Foundation\n')
source += '\n' + (root / 'Tests/OverviewActivityTests.swift').read_text().replace('@testable import TaskFlow', '').replace('    func test', '    @objc func test')
source += '\nlet suite = OverviewActivityTests.defaultTestSuite\nsuite.run()\nexit(suite.testRun!.hasSucceeded ? 0 : 1)\n'
dev = Path(subprocess.check_output(['xcode-select', '-p'], text=True, timeout=30).strip())
frameworks = dev / 'Platforms/MacOSX.platform/Developer/Library/Frameworks'
libs = dev / 'Platforms/MacOSX.platform/Developer/usr/lib'
with tempfile.TemporaryDirectory(prefix='tf-overview-activity-') as tmp:
    path = Path(tmp)
    (path / 'main.swift').write_text(source)
    subprocess.run(['swiftc', '-F', str(frameworks), '-I', str(libs), '-L', str(libs), '-Xlinker', '-rpath', '-Xlinker', str(frameworks), '-Xlinker', '-rpath', '-Xlinker', str(libs), str(path / 'main.swift'), '-o', str(path / 'tests')], check=True, timeout=30)
    raise SystemExit(subprocess.run([str(path / 'tests')], timeout=30).returncode)
