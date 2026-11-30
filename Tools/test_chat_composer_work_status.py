#!/usr/bin/env python3
"""Пилюля хода и ключевая фраза размышления.

Чистая логика без SwiftUI — собирается swiftc на хосте, без симулятора и без
Xcode (правило владельца 25.10.2026). Тесты — те же, что в
`Tests/ChatComposerWorkStatusTests.swift` и `Tests/ThinkingPhraseTests.swift`.
"""
from pathlib import Path
import subprocess
import tempfile
import sys

root = Path(__file__).resolve().parents[1]
sources = [
    root / "Sources/DesignSystem/Components/TFActivityWords.swift",
    root / "Sources/Chat/Output/ChatComposerWorkStatus.swift",
    root / "Sources/Chat/Output/ThinkingPhrase.swift",
]
tests = [
    root / "Tests/ChatComposerWorkStatusTests.swift",
    root / "Tests/ThinkingPhraseTests.swift",
]

for path in sources + tests:
    if not path.exists():
        print(f"FAIL: нет {path.relative_to(root)}")
        sys.exit(1)

driver = """
import XCTest
import Foundation

let suites = [
    ("ChatComposerWorkStatusTests", ChatComposerWorkStatusTests.defaultTestSuite),
    ("ThinkingPhraseTests", ThinkingPhraseTests.defaultTestSuite),
]
var failed = false
for (name, suite) in suites {
    print(name, "tests:", suite.testCaseCount)
    if suite.testCaseCount == 0 { print("FAIL: тесты не найдены:", name); exit(1) }
    suite.run()
    if suite.testRun?.hasSucceeded != true { failed = true }
}
exit(failed ? 1 : 0)
"""

with tempfile.TemporaryDirectory(prefix="work-status-") as tmp:
    work = Path(tmp)
    prepared = []
    for index, test in enumerate(tests):
        target = work / f"prepared{index}.swift"
        target.write_text(
            test.read_text()
            .replace("@testable import TaskFlow", "")
            .replace("import Foundation\nimport XCTest\n", "import XCTest\nimport Foundation\n")
            .replace("    func test", "    @objc func test")
        )
        prepared.append(target)
    (work / "main.swift").write_text(driver)
    binary = work / "run"
    toolchain = Path(subprocess.check_output(["xcode-select", "-p"], text=True).strip())
    frameworks = toolchain / "Platforms/MacOSX.platform/Developer/Library/Frameworks"
    libs = toolchain / "Platforms/MacOSX.platform/Developer/usr/lib"
    build = subprocess.run(
        ["swiftc", "-F", str(frameworks), "-I", str(libs), "-L", str(libs),
         "-Xlinker", "-rpath", "-Xlinker", str(frameworks),
         "-Xlinker", "-rpath", "-Xlinker", str(libs)]
        + [str(p) for p in sources] + [str(p) for p in prepared] + [str(work / "main.swift"), "-o", str(binary)],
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

print("PASS: секундомер хода, словечки и ключевая фраза размышления")
