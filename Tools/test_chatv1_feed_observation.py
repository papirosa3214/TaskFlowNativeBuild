#!/usr/bin/env python3
'''Только lifecycle наблюдения v1; production Swift, macOS, без симулятора.'''
import subprocess
import tempfile
from pathlib import Path

root = Path(__file__).resolve().parents[1]
program = r'''import Foundation

@main struct Probe {
    enum Failure: Error { case read }
    @MainActor static func main() async {
        var failures = 0
        func check(_ value: Bool, _ name: String) {
            print("\(value ? "PASS" : "FAIL") \(name)")
            if !value { failures += 1 }
        }
        var received: [Int] = []
        var errors = 0
        let broken = AsyncThrowingStream<Int, Error> { c in
            c.yield(78)
            c.finish(throwing: Failure.read)
        }
        await ChatV1FeedObservation.run(broken, onSnapshot: { received.append($0) }, onFailure: { errors += 1 })
        check(received == [78] && errors == 1, "snapshot then failure is visible")
        let finished = AsyncThrowingStream<Int, Error> { $0.finish() }
        await ChatV1FeedObservation.run(finished, onSnapshot: { received.append($0) }, onFailure: { errors += 1 })
        check(errors == 2, "unexpected completion is visible")
        errors = 0
        let waiting = AsyncThrowingStream<Int, Error> { _ in }
        let task = Task { @MainActor in
            await ChatV1FeedObservation.run(waiting, onSnapshot: { received.append($0) }, onFailure: { errors += 1 })
        }
        task.cancel()
        await task.value
        check(errors == 0, "leaving screen does not report a failure")
        let replacement = AsyncThrowingStream<Int, Error> { c in
            c.yield(79)
            c.finish(throwing: Failure.read)
        }
        let cancelled = Task { @MainActor in
            await ChatV1FeedObservation.run(replacement, onSnapshot: { received.append($0) }, onFailure: { errors += 1 })
        }
        cancelled.cancel()
        await cancelled.value
        check(received == [78] && errors == 0, "cancelled subscription cannot apply stale snapshot")
        exit(failures == 0 ? 0 : 1)
    }
}
'''
with tempfile.TemporaryDirectory(prefix="chatv1-observation-") as directory:
    tmp = Path(directory)
    (tmp / "Probe.swift").write_text(program)
    subprocess.run(["xcrun", "swiftc", "-parse-as-library", str(root / "Sources/Features/ChatV1/ChatV1FeedObservation.swift"), str(tmp / "Probe.swift"), "-o", str(tmp / "probe")], check=True)
    raise SystemExit(subprocess.run([str(tmp / "probe")]).returncode)
