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
let actionFollower = ChatV1ScrollFollower()
check(!actionFollower.showsDownButton(estimatedNearEnd: false, endMarkerVisible: false), "growing actions cannot split the pill while following")
actionFollower.userScrollBegan()
check(actionFollower.showsDownButton(estimatedNearEnd: false, endMarkerVisible: false), "manual history scroll shows down button")
actionFollower.resume()
check(!actionFollower.showsDownButton(estimatedNearEnd: false, endMarkerVisible: false), "tapping down hides button immediately, not after layout")
check(visibleMarker.observe(sample(1_000, 440)), "user can reattach by actually reaching the last marker")


var turn = ChatV1TurnAnchor()
turn.updateViewport(400)
turn.begin("draft")
check(turn.spacerHeight == 400 && turn.blocksTailFollow, "reserve a viewport for the first outgoing row")
turn.requestPositionIfPresent(false)
check(turn.positionRequest == nil, "wait for the actual projected row")
turn.requestPositionIfPresent(true)
check(turn.positionRequest == "draft", "the outgoing draft requests top alignment")
turn.didPosition("draft")
check(turn.positionRequest == "draft" && turn.blocksTailFollow, "scroll request alone is not proof of actual position")
turn.updateRowTop(.init(id: "draft", y: 1200, viewportY: 210))
turn.updateTailBottom(.init(id: "draft", y: 1320))
check(turn.spacerHeight == 400 && turn.blocksTailFollow, "preserve full native scroll range until actual top alignment")
check(!turn.didPosition("draft"), "clamped scroll cannot consume the request")
turn.updateRowTop(.init(id: "draft", y: 1200, viewportY: 14))
check(!turn.didPosition("draft"), "a top safe-area inset is not the local scroll-view origin")
turn.updateRowTop(.init(id: "draft", y: 1200, viewportY: 0))
check(turn.didPosition("draft"), "measured alignment at the local scroll-view origin confirms position")
check(turn.spacerHeight == 280, "only the unfilled part of the viewport stays reserved")
check(turn.positionRequest == nil && turn.blocksTailFollow, "short answer consumes reserve without moving viewport")
turn.requestPositionIfPresent(true)
check(turn.positionRequest == nil, "do not snap to the owner on every snapshot")
turn.accept(localID: "draft", savedID: "saved", queued: false)
turn.requestPositionIfPresent(true)
check(turn.positionRequest == "saved" && turn.spacerHeight == 400, "server receipt reserves a full scroll range until replacement is aligned")
turn.updateRowTop(.init(id: "draft", y: 1))
turn.updateRowTop(.init(id: "saved", y: 1200, viewportY: 0))
turn.updateTailBottom(.init(id: "saved", y: 1530))
turn.didPosition("saved")
check(turn.spacerHeight == 70, "stream grows downward below the owner")
turn.updateTailBottom(.init(id: "saved", y: 1600))
check(turn.spacerHeight == 0 && !turn.blocksTailFollow && turn.rowID == nil, "when the viewport fills existing smooth tail follow resumes")
turn.begin("large-chunk")
turn.requestPositionIfPresent(true)
turn.updateRowTop(.init(id: "large-chunk", y: 1200, viewportY: 0))
turn.updateTailBottom(.init(id: "large-chunk", y: 1320))
turn.didPosition("large-chunk")
check(turn.updateTailBottom(.init(id: "large-chunk", y: 1700)), "a large streamed block beyond the reserve asks for one tail adjustment")
check(!turn.updateTailBottom(.init(id: "large-chunk", y: 1800)), "overflow cannot request twice after release")
turn.begin("long")
turn.requestPositionIfPresent(true)
turn.updateRowTop(.init(id: "long", y: 300, viewportY: 0))
turn.updateTailBottom(.init(id: "long", y: 900))
check(turn.positionRequest == "long" && turn.blocksTailFollow, "long owner message still positions its beginning first")
turn.didPosition("long")
check(!turn.blocksTailFollow, "long owner releases reserve after first top alignment")
turn.begin("manual")
turn.requestPositionIfPresent(true)
turn.detachForUserScroll()
check(turn.positionRequest == nil && turn.rowID == nil, "manual scroll cancels a late initial jump")
turn.begin("queued")
turn.requestPositionIfPresent(true)
turn.accept(localID: "queued", savedID: "other", queued: true)
check(turn.rowID == nil && turn.spacerHeight == 0, "queued message removes its placeholder reserve")
turn.begin("fresh")
turn.accept(localID: "old", savedID: "old-server", queued: false)
check(turn.rowID == "fresh", "older acknowledgements can't reanchor newer messages")
turn.requestPositionIfPresent(true)
turn.updateRowTop(.init(id: "fresh", y: 800, viewportY: 0))
turn.updateTailBottom(.init(id: "fresh", y: 900))
turn.didPosition("fresh")
turn.updateViewport(300)
check(turn.spacerHeight == 200, "keyboard and composer height change recalculate the visible reserve")
turn.detachForUserScroll()
turn.accept(localID: "fresh", savedID: "fresh-saved", queued: false)
turn.requestPositionIfPresent(true)
check(turn.positionRequest == nil, "manual history reading never reanchors on server replacement")
turn.clear()
check(!turn.blocksTailFollow && turn.spacerHeight == 0, "explicit down clears anchor and filler")
turn.begin("never-laid-out")
turn.requestPositionIfPresent(true)
check(!turn.didPosition("never-laid-out"), "a missing row cannot be confirmed after a retry")
turn.abandonPosition("stale")
check(turn.positionRequest == "never-laid-out", "stale retry cannot abandon a newer turn")
turn.abandonPosition("never-laid-out")
check(turn.positionRequest == nil && !turn.blocksTailFollow, "bounded retry failure releases the feed")



"""
with tempfile.TemporaryDirectory(prefix="v1-scroll-") as tmp:
    main = Path(tmp) / "main.swift"
    main.write_text(MAIN)
    binary = main.parent / "run"
    subprocess.run(["swiftc", str(ROOT / "Sources/Chat/Feed/ChatV1ScrollFollower.swift"),
                    str(main), "-o", str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
