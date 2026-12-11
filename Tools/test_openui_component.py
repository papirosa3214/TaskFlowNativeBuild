#!/usr/bin/env python3
"""Compile the agent component registry and XCTest on macOS; no simulator."""
from pathlib import Path
import subprocess
import tempfile
root = Path(__file__).resolve().parents[1]
source = root / 'Sources/Core/Models/OpenUIComponent.swift'
if not source.exists():
    raise SystemExit('RED: OpenUIComponent.swift is absent')
with tempfile.TemporaryDirectory(prefix='agent-component-') as tmp:
    main = Path(tmp) / 'main.swift'
    binary = Path(tmp) / 'tests'
    main.write_text((root / 'Tests/OpenUIComponentTests.swift').read_text() + '\nlet suite = OpenUIComponentTests.defaultTestSuite\nsuite.run()\nexit(suite.testRun!.hasSucceeded ? 0 : 1)\n')
    developer = Path(subprocess.check_output(['xcode-select', '-p'], text=True).strip())
    frameworks = developer / 'Platforms/MacOSX.platform/Developer/Library/Frameworks'
    libraries = developer / 'Platforms/MacOSX.platform/Developer/usr/lib'
    subprocess.run(['swiftc', '-F', str(frameworks), '-I', str(libraries), '-L', str(libraries), '-Xlinker', '-rpath', '-Xlinker', str(frameworks), '-Xlinker', '-rpath', '-Xlinker', str(libraries), str(source), str(root / 'Sources/Core/Models/AgentComponent.swift'), str(root / 'Sources/Core/Common/JSONValue.swift'), str(main), '-o', str(binary)], check=True)
    raise SystemExit(subprocess.run([str(binary)]).returncode)
