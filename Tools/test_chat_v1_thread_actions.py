#!/usr/bin/env python3
"""Run the thread action tests against production Swift on the host."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
developer = Path(subprocess.check_output(["xcode-select", "-p"], text=True).strip())
platform = developer / "Platforms/MacOSX.platform/Developer"
frameworks = platform / "Library/Frameworks"
libraries = platform / "usr/lib"
with tempfile.TemporaryDirectory() as temp_dir:
    temp = Path(temp_dir)
    runner = temp / "main.swift"
    runner.write_text(
        """import Foundation
import XCTest

let suite = ChatV1ThreadActionsTests.defaultTestSuite
suite.run()
exit(suite.testRun?.hasSucceeded == true ? 0 : 1)
""",
        encoding="utf-8",
    )
    executable = temp / "tests"
    subprocess.run(
        [
            "swiftc", "-D", "CHAT_THREAD_ACTIONS_HOST_TEST",
            "-F", str(frameworks), "-I", str(libraries), "-L", str(libraries),
            "-Xlinker", "-rpath", "-Xlinker", str(frameworks),
            "-Xlinker", "-rpath", "-Xlinker", str(libraries),
            str(root / "Sources/Features/ChatV1/ChatV1ThreadActions.swift"),
            str(root / "Tests/ChatV1ThreadActionsTests.swift"),
            str(runner), "-o", str(executable),
        ],
        check=True,
    )
    subprocess.run([executable], check=True)
