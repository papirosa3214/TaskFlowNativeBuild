#!/usr/bin/env python3
"""Host-only checks for Chat V1's presentation clock; no app or simulator."""
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
MAIN = """
import Foundation

func check(_ condition: @autoclosure () -> Bool, _ label: String) {
    guard condition() else {
        print("FAIL " + label)
        exit(1)
    }
    print("ok " + label)
}

var clock = ChatV1ProseTimeline()
clock.observe(4, at: 10)
check(clock.opacity(of: 0, at: 10) > 0, "first glyph visible in the first frame")
check(clock.opacity(of: 3, at: 10) == 0, "incoming burst starts in order")
check(clock.opacity(of: 0, at: 10.031) == 1, "glyph fully visible after 30 ms")
check(clock.opacity(of: 1, at: 10.035) > clock.opacity(of: 3, at: 10.035), "prose staggers smoothly")
let old = clock.opacity(of: 1, at: 10.05)
clock.observe(9, at: 10.05)
check(clock.opacity(of: 1, at: 10.05) == old, "new words do not restart already visible text")
clock.observe(9, at: 10.25)
check(clock.settledCount == 9 && clock.waitingCount == 0, "a pause settles the entire tail")
clock.observe(5_000, at: 11)
check(clock.waitingCount <= 72 && clock.opacity(of: 9, at: 11) == 1, "long bursts catch up without building a queue")
clock.observe(5_000, at: 11.17)
check(clock.settledCount == 5_000, "a long burst has a fixed visual deadline")
clock.observe(5_012, at: 12)
clock.observe(5_004, at: 12.02)
check(clock.waitingCount <= 4 && clock.opacity(of: 4_999, at: 12.02) == 1, "shorter text preserves visible prefix")
clock.observe(5_006, at: 12.03, animated: false)
check(clock.settledCount == 5_006 && clock.waitingCount == 0, "completion and Reduce Motion never wait")
var dense = ChatV1ProseTimeline()
for frame in 0..<90 {
    dense.observe((frame + 1) * 11, at: 20 + Double(frame) * 0.016)
}
check(dense.waitingCount <= 72 && dense.settledCount > 900, "continuous input cannot accumulate backpressure")
dense.observe(990, at: 21.60)
check(dense.settledCount == 990, "the last steady-stream glyphs settle without more input")

"""
with tempfile.TemporaryDirectory(prefix="v1-prose-") as tmp:
    main = Path(tmp) / "main.swift"
    main.write_text(MAIN)
    binary = main.parent / "run"
    subprocess.run(["swiftc", str(ROOT / "Sources/Core/Text/ChatV1ProseTimeline.swift"),
                    str(main), "-o", str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
