#!/usr/bin/env python3
"""Движок подсказок без симулятора: компилирует HintCenter + сценарии и XCTest под macOS."""
from pathlib import Path
import subprocess, tempfile, argparse, re

root = Path(__file__).resolve().parents[1]
sources = [
    root / "Sources/DesignSystem/Hints/HintModels.swift",
    root / "Sources/DesignSystem/Hints/HintCenter.swift",
    root / "Sources/DesignSystem/Hints/HintScenarios.swift",
]
for source in sources:
    if not source.exists():
        raise SystemExit("RED: missing " + str(source))
parser = argparse.ArgumentParser()
parser.add_argument("--only", help="Run exactly one named test method")
args = parser.parse_args()
test = (root / "Tests/HintCenterTests.swift").read_text()
if args.only:
    method = re.search(r"(?ms)^    func " + re.escape(args.only) + r"\(.*?^    }", test)
    if not method:
        raise SystemExit("No test: " + args.only)
    test = "import XCTest\n@MainActor final class HintCenterTests: XCTestCase {\n" + method.group() + "\n}\n"
test = test.replace("@testable import TaskFlow", "").replace("    func test", "    @objc func test")
developer = Path(subprocess.check_output(["xcode-select", "-p"], text=True).strip())
frameworks = developer / "Platforms/MacOSX.platform/Developer/Library/Frameworks"
libraries = developer / "Platforms/MacOSX.platform/Developer/usr/lib"
with tempfile.TemporaryDirectory(prefix="hints-") as tmp:
    path = Path(tmp)
    (path / "main.swift").write_text(
        test
        + "\nlet suite = HintCenterTests.defaultTestSuite\nsuite.run()\nexit(suite.testRun!.totalFailureCount == 0 ? 0 : 1)\n"
    )
    subprocess.run(
        ["swiftc", "-swift-version", "5",
         "-F", str(frameworks), "-I", str(libraries), "-L", str(libraries),
         "-Xlinker", "-rpath", "-Xlinker", str(frameworks),
         "-Xlinker", "-rpath", "-Xlinker", str(libraries),
         *[str(s) for s in sources], str(path / "main.swift"), "-o", str(path / "tests")],
        check=True)
    raise SystemExit(subprocess.run([str(path / "tests")]).returncode)
