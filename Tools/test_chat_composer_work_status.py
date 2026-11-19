#!/usr/bin/env python3
"""Пилюля хода: секундомер «0:42» и живые словечки вместо «Работает».

Чистая логика без SwiftUI — собирается swiftc на хосте, без симулятора и без
Xcode (правило владельца 25.10.2026). Тесты — те же, что в
`Tests/ChatComposerWorkStatusTests.swift`.
"""
from pathlib import Path
import subprocess
import tempfile
import sys

root = Path(__file__).resolve().parents[1]
sources = [
    root / "Sources/DesignSystem/Components/TFActivityWords.swift",
    root / "Sources/Chat/Output/ChatComposerWorkStatus.swift",
]
tests = root / "Tests/ChatComposerWorkStatusTests.swift"

for path in sources + [tests]:
    if not path.exists():
        print(f"FAIL: нет {path.relative_to(root)}")
        sys.exit(1)

driver = """
import XCTest
import Foundation

let suite = ChatComposerWorkStatusTests.defaultTestSuite
print("tests:", suite.testCaseCount)
if suite.testCaseCount == 0 { print("FAIL: тесты не найдены"); exit(1) }
suite.run()
exit(suite.testRun!.hasSucceeded ? 0 : 1)
"""

with tempfile.TemporaryDirectory(prefix="work-status-") as tmp:
    work = Path(tmp)
    prepared = work / "ChatComposerWorkStatusTests.swift"
    prepared.write_text(
        tests.read_text()
        .replace("@testable import TaskFlow", "")
        .replace("import Foundation\nimport XCTest\n", "import XCTest\nimport Foundation\n")
        .replace("    func test", "    @objc func test")
    )
    (work / "main.swift").write_text(driver)
    binary = work / "run"
    toolchain = Path(subprocess.check_output(["xcode-select", "-p"], text=True).strip())
    frameworks = toolchain / "Platforms/MacOSX.platform/Developer/Library/Frameworks"
    libs = toolchain / "Platforms/MacOSX.platform/Developer/usr/lib"
    build = subprocess.run(
        ["swiftc", "-F", str(frameworks), "-I", str(libs), "-L", str(libs),
         "-Xlinker", "-rpath", "-Xlinker", str(frameworks),
         "-Xlinker", "-rpath", "-Xlinker", str(libs)]
        + [str(p) for p in sources] + [str(prepared), str(work / "main.swift"), "-o", str(binary)],
        capture_output=True, text=True,
    )
    if build.returncode != 0:
        print("FAIL: стенд не собрался")
        print("\n".join(build.stderr.splitlines()[:20]))
        sys.exit(1)
    run = subprocess.run([str(binary)], capture_output=True, text=True)
    print(run.stdout, end="")
    if run.returncode != 0:
        print(run.stderr, end="")
        sys.exit(1)

print("PASS: секундомер хода и словечки пилюли")
