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
check(!follower.observe(sample(800)), "first layout is native")
check(!follower.observe(sample(820)), "first wrapped line fits in the reserve")
check(follower.observe(sample(839)), "accumulated growth follows once")
check(!follower.observe(sample(839, 410)), "animation feedback cannot retrigger it")
check(!follower.observe(sample(852, 410)), "do not retarget by a partial line while animating")
check(follower.observe(sample(875, 439)), "one more band of height may retarget")
follower.userScrollBegan()
check(!follower.canFollow, "deferred follow cannot override a new finger gesture")
check(!follower.observe(sample(975, 200)), "do not fight dragging or deceleration")
follower.userScrollEnded(at: sample(975, 200))
check(!follower.observe(sample(1_100, 200)), "reading older messages stays put")
follower.resume()
check(follower.observe(sample(1_150, 700)), "follow works after clicking down")
follower.userScrollBegan()
follower.userScrollEnded(at: sample(1_150, 740))
check(follower.observe(sample(1_195, 740)), "manual return near the end resumes following")
let short = ChatV1ScrollFollower.Sample(
    contentHeight: 100, viewportHeight: 400, offsetY: -10, topInset: 10, bottomInset: 12
)
check(short.distance == 0 && short.bottomExtent == 0, "short feed does not jump")
let insets = ChatV1ScrollFollower.Sample(
    contentHeight: 900, viewportHeight: 400, offsetY: 430, topInset: 10, bottomInset: 20
)
check(insets.distance == 90 && insets.bottomExtent == 530, "respect composer and safe-area insets")
check(ChatV1ScrollFollower.reserve > ChatV1ScrollFollower.step, "reserve absorbs wraps before moving")
let reflow = ChatV1ScrollFollower()
_ = reflow.observe(sample(800))
check(reflow.observe(sample(850)), "first growth sets a bookmark")
check(!reflow.observe(sample(790, 390)), "final layout shrinking never scrolls back")
check(reflow.observe(sample(829, 390)), "after reflow the next band uses the new end")
let clipped = sample(960, 440)
check(!clipped.isNearEnd, "an estimated offset can still say the end is far away")
let visibleMarker = ChatV1ScrollFollower()
visibleMarker.userScrollBegan()
visibleMarker.userScrollEnded(at: clipped, endMarkerVisible: true)
check(ChatV1ScrollFollower.isNearEnd(estimated: clipped.isNearEnd, endMarkerVisible: true), "actual end hides the arrow regardless of estimated offset")
check(!ChatV1ScrollFollower.isNearEnd(estimated: clipped.isNearEnd, endMarkerVisible: false), "arrow remains available when the last marker is out of sight")
check(visibleMarker.observe(sample(1_000, 440)), "user can reattach by actually reaching the last marker")


// Клавиатура: якорь чуть выше середины, и после него лента не следует сама.
check(ChatV1ScrollFollower.keyboardAnchorFraction > 0
      && ChatV1ScrollFollower.keyboardAnchorFraction < 0.5,
      "keyboard anchor stays above the middle, clear of the keyboard")
let held = ChatV1ScrollFollower()
_ = held.observe(sample(800))
check(held.canFollow, "feed follows before the keyboard")
held.hold()
check(!held.canFollow, "after the keyboard anchor the feed no longer jumps by itself")
check(!held.observe(sample(900, 440)), "new text under the keyboard does not move the anchor")
held.userScrollBegan()
held.userScrollEnded(at: sample(900, 460))
check(held.canFollow, "owner can come back to the tail by hand")

"""
with tempfile.TemporaryDirectory(prefix="v1-scroll-") as tmp:
    main = Path(tmp) / "main.swift"
    main.write_text(MAIN)
    binary = main.parent / "run"
    subprocess.run(["swiftc", str(ROOT / "Sources/Chat/Feed/ChatV1ScrollFollower.swift"),
                    str(main), "-o", str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
