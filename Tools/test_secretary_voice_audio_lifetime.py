#!/usr/bin/env python3
"""Compile actual call-scoped audio ownership on macOS, without an iOS build/simulator."""
from pathlib import Path
import subprocess, tempfile
root = Path(__file__).resolve().parents[1]
files = ['Sources/Core/Speech/SecretaryVoiceAudioLifetime.swift', 'Sources/Core/Models/SecretaryVoicePresentation.swift', 'Tests/SecretaryVoiceAudioLifetimeTests.swift']
parts = [((root / p).read_text() if (root / p).exists() else '') for p in files]
parts[-1] = parts[-1].replace('@testable import TaskFlow', '').replace('    func test', '    @objc func test')
parts.append('Task { @MainActor in let suite = SecretaryVoiceAudioLifetimeTests.defaultTestSuite; suite.run(); exit(suite.testRun!.hasSucceeded ? 0 : 1) }; RunLoop.main.run()')
with tempfile.TemporaryDirectory(prefix='voice-audio-lifetime-') as tmp:
    main = Path(tmp) / 'main.swift'; main.write_text('\n'.join(parts)); binary = Path(tmp) / 'tests'
    dev = Path(subprocess.check_output(['xcode-select', '-p'], text=True).strip())
    frameworks = dev / 'Platforms/MacOSX.platform/Developer/Library/Frameworks'
    libraries = dev / 'Platforms/MacOSX.platform/Developer/usr/lib'
    subprocess.run(['swiftc','-F',str(frameworks),'-I',str(libraries),'-L',str(libraries),'-Xlinker','-rpath','-Xlinker',str(frameworks),'-Xlinker','-rpath','-Xlinker',str(libraries),str(main),'-o',str(binary)], check=True)
    raise SystemExit(subprocess.run([str(binary)]).returncode)
