#!/usr/bin/env python3
"""Exercise the actual ApiTask REST decoder on macOS, without Simulator."""
from pathlib import Path
import subprocess, tempfile, sys
root=Path(__file__).resolve().parents[1]
model=(subprocess.check_output(["git","show","HEAD:Sources/Core/Models/Task.swift"],cwd=root,text=True) if "--baseline" in sys.argv else (root/"Sources/Core/Models/Task.swift").read_text())
# Unused nested DTOs are fixtures; the production ApiTask decoder is unchanged.
stubs="import Foundation\n"+"\n".join("public struct "+n+": Codable, Sendable, Hashable { public let id: String; public var done: Bool = false }" for n in ["ApiLabel","ApiSubtask","ApiComment","ApiTaskEvent","ApiTaskChat","ApiAttachment","ApiAttemptLadder"])
tests=(root/"Tests/RoutineTaskBadgeTests.swift").read_text().replace("@testable import TaskFlow","").replace("    func test","    @objc func test")
dev=Path(subprocess.check_output(["xcode-select","-p"],text=True).strip())
frameworks=dev/"Platforms/MacOSX.platform/Developer/Library/Frameworks"
libraries=dev/"Platforms/MacOSX.platform/Developer/usr/lib"
with tempfile.TemporaryDirectory(prefix="routine-task-badge-") as tmp:
    folder=Path(tmp);(folder/"Task.swift").write_text(model);(folder/"Fixtures.swift").write_text(stubs)
    (folder/"main.swift").write_text(tests+"\nlet suite=RoutineTaskBadgeTests.defaultTestSuite\nsuite.run()\nexit(suite.testRun!.hasSucceeded ? 0 : 1)\n")
    subprocess.run(["swiftc","-F",str(frameworks),"-I",str(libraries),"-L",str(libraries),"-Xlinker","-rpath","-Xlinker",str(frameworks),"-Xlinker","-rpath","-Xlinker",str(libraries),str(root/"Sources/Core/Common/CalendarDateMath.swift"),str(root/"Sources/Core/Common/TaskDay.swift"),str(root/"Sources/Core/Common/DateFormats.swift"),str(root/"Sources/Core/Common/JSONValue.swift"),str(root/"Sources/Core/Common/CodableHelpers.swift"),str(folder/"Task.swift"),str(folder/"Fixtures.swift"),str(folder/"main.swift"),"-o",str(folder/"tests")],check=True)
    raise SystemExit(subprocess.run([str(folder/"tests")]).returncode)
