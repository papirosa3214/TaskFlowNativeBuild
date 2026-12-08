#!/usr/bin/env python3
"""Check scroll decisions, not simulator visuals."""
from pathlib import Path
import tempfile
import subprocess

ROOT = Path(__file__).resolve().parents[1]
MAIN = """
import Foundation

func check(_ value: @autoclosure () -> Bool, _ label: String) {
    guard value() else { print("FAIL " + label); exit(1) }
    print("ok " + label)
}

func sample(_ height: CGFloat, _ y: CGFloat = 400, viewport: CGFloat = 400)
    -> ChatV1ScrollFollower.Sample {
    .init(contentHeight: height, viewportHeight: viewport, offsetY: y, topInset: 0, bottomInset: 0)
}
let follower = ChatV1ScrollFollower()
check(follower.observe(sample(800)) == nil, "first layout is native")
check(follower.observe(sample(820)) == nil, "first wrapped line fits in the reserve")
check(follower.observe(sample(839)) == 439, "accumulated growth follows once")
check(follower.observe(sample(839, 410)) == nil, "animation feedback cannot retrigger it")
check(follower.observe(sample(852, 410)) == nil, "do not retarget by a partial line while animating")
check(follower.observe(sample(875, 439)) == 475, "one more band of height may retarget")
follower.userScrollBegan()
check(follower.observe(sample(975, 200)) == nil, "do not fight dragging or deceleration")
follower.userScrollEnded(at: sample(975, 200))
check(follower.observe(sample(1_100, 200)) == nil, "reading older messages stays put")
check(follower.resume() == 700, "down button resumes and returns the latest numeric position")
check(follower.observe(sample(1_150, 700)) == 750, "follow works after clicking down")
follower.userScrollBegan()
follower.userScrollEnded(at: sample(1_150, 740))
check(follower.observe(sample(1_195, 740)) == 795, "manual return near the end resumes following")
let short = ChatV1ScrollFollower.Sample(
    contentHeight: 100, viewportHeight: 400, offsetY: -10, topInset: 10, bottomInset: 12
)
check(short.distance == 0 && short.targetY == 0, "short feed does not jump")
let insets = ChatV1ScrollFollower.Sample(
    contentHeight: 900, viewportHeight: 400, offsetY: 430, topInset: 10, bottomInset: 20
)
check(insets.distance == 90 && insets.targetY == 530, "respect composer and safe-area insets")
check(ChatV1ScrollFollower.reserve > ChatV1ScrollFollower.step, "reserve absorbs wraps before moving")
let reflow = ChatV1ScrollFollower()
_ = reflow.observe(sample(800))
check(reflow.observe(sample(850)) == 450, "first growth sets a bookmark")
check(reflow.observe(sample(790, 390)) == nil, "final layout shrinking never scrolls back")
check(reflow.observe(sample(829, 390)) == 429, "after reflow the next band uses the new end")

"""
with tempfile.TemporaryDirectory(prefix="v1-scroll-") as tmp:
    main = Path(tmp) / "main.swift"
    main.write_text(MAIN)
    binary = main.parent / "run"
    subprocess.run(["swiftc", str(ROOT / "Sources/Chat/Feed/ChatV1ScrollFollower.swift"),
                    str(main), "-o", str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
