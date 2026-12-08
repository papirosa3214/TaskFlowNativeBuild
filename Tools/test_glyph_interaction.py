"""Run production glyph geometry and interaction policy on the host."""
from pathlib import Path
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parents[1]
composer = Path(sys.argv[1]) if len(sys.argv) > 1 else root / "Sources/Chat/Composer/ChatVoiceComposer.swift"
source = composer.read_text()
viewport = source[source.index("private var glyphDictationViewport:"):source.index("private var glyphToolbar:")]
marker = "} action: { old, current in\n"
if marker not in viewport:
    marker = '.onChange(of: glyphAllWords.count) { _, _ in '
start = viewport.index(marker) + len(marker)
end, depth = start, 1
while depth:
    depth += (viewport[end] == "{") - (viewport[end] == "}")
    end += 1
callback = viewport[start:end - 1]
checks = r'''
import Foundation
import CoreGraphics
var failures = 0
func check(_ name: String, _ ok: Bool) {
    print("\(ok ? "PASS" : "FAIL") \(name)")
    if !ok { failures += 1 }
}
let frames = GlyphComposerGeometry.footerFrames(in: CGSize(width: 390, height: 300))
check("stop occupies the rightmost control position", frames.stop.maxX == 390 - GlyphComposerGeometry.horizontalInset)
check("mound fades near panel edge, behind stop", frames.mound.maxX > frames.stop.midX && frames.mound.intersects(frames.stop))
check("mound reaches floor while stop keeps its inset", frames.mound.maxY == 300 && frames.stop.maxY == 300 - GlyphComposerGeometry.footerBottomInset)
check("short voice footer is exactly the typing footer", frames.mound.height == GlyphComposerGeometry.footerHeight)

for available: CGFloat in [300, 600, 900] {
    let budget = GlyphComposerGeometry.maximumTextHeight(availableHeight: available)
    check("height budget fits keyboard/screen \(available)", budget + GlyphComposerGeometry.footerHeight == available)
    check("long dictation grows to available height \(available)", GlyphComposerGeometry.textHeight(for: 10000, availableHeight: available) == budget)
}
check("zero available budget never falls back to 192pt", GlyphComposerGeometry.maximumTextHeight(availableHeight: 0) == GlyphComposerGeometry.minimumTextHeight)
check("legacy caller alone keeps previous budget", GlyphComposerGeometry.maximumTextHeight(availableHeight: nil) == 192)
check("mound clipping frame contains the full peak", frames.mound.height >= GlyphComposerGeometry.moundPeakHeight + 6)
check("growth exceeds the former 192pt ceiling", GlyphComposerGeometry.textHeight(for: 500, availableHeight: 900) == 500)
let shortLine = GlyphWordLayout.frames(widths: [80], width: 390).last!
let shortTextHeight = max(GlyphComposerGeometry.minimumTextHeight, shortLine.maxY + 12)
check("first dictated line keeps the normal composer height", shortTextHeight == GlyphComposerGeometry.minimumTextHeight)
let longLines = GlyphWordLayout.frames(widths: Array(repeating: 100, count: 1000), width: 390)
let fullTextHeight = max(GlyphComposerGeometry.minimumTextHeight, longLines.last!.maxY + 12)
let viewportHeight = GlyphComposerGeometry.textHeight(for: fullTextHeight, availableHeight: 500)
check("capped display still lays out all dictated words", longLines.count == 1000 && fullTextHeight > viewportHeight)
check("empty resting input has no send slot", !GlyphComposerGeometry.showsSend(isFocused: false, hasDraft: false))
check("caret shows send", GlyphComposerGeometry.showsSend(isFocused: true, hasDraft: false))
check("unfocused dictated draft can be sent", GlyphComposerGeometry.showsSend(isFocused: false, hasDraft: true))
var follow = GlyphScrollFollowState()
check("new dictation follows bottom", follow.shouldFollow)
follow.beginInteraction()
check("incoming text never interrupts a gesture", !follow.shouldFollow)
follow.updateDistanceToBottom(150)
follow.endInteraction(distanceToBottom: 150)
check("release above bottom preserves the reading position", !follow.shouldFollow)
follow.updateDistanceToBottom(0)
check("programmatic geometry does not rearm follow", !follow.shouldFollow)
follow.beginInteraction()
follow.updateDistanceToBottom(0)
follow.endInteraction(distanceToBottom: 0)
check("manual return to bottom restores follow", follow.shouldFollow)
let viewport = CGRect(x: 0, y: 0, width: 360, height: 200)
check("visible word accepts particles", GlyphComposerGeometry.flightTargetIsVisible(CGRect(x: 16, y: 120, width: 50, height: 22), viewport: viewport))
check("footer word receives no particles", !GlyphComposerGeometry.flightTargetIsVisible(CGRect(x: 16, y: 210, width: 50, height: 22), viewport: viewport))
check("word above viewport receives no particles", !GlyphComposerGeometry.flightTargetIsVisible(CGRect(x: 16, y: -30, width: 50, height: 22), viewport: viewport))
check("clipped word receives no particles", !GlyphComposerGeometry.flightTargetIsVisible(CGRect(x: 16, y: 190, width: 50, height: 22), viewport: viewport))
let metrics = GlyphScrollMetrics(offset: 150, contentHeight: 500, containerHeight: 200)
check("viewport shrink requests bottom realignment", GlyphScrollMetrics(offset: 150, contentHeight: 500, containerHeight: 100).needsBottomAlignment(comparedTo: metrics))
check("new lines request bottom realignment", GlyphScrollMetrics(offset: 150, contentHeight: 600, containerHeight: 200).needsBottomAlignment(comparedTo: metrics))
check("scroll offset alone never causes another jump", !GlyphScrollMetrics(offset: 200, contentHeight: 500, containerHeight: 200).needsBottomAlignment(comparedTo: metrics))
check("distance to bottom reflects visible content", metrics.distanceToBottom == 150)

struct ScrollProbe {
    enum Anchor { case bottom }
    var calls = 0
    mutating func scrollTo(_ id: String, anchor: Anchor) { calls += 1 }
}
final class ScrollCallbackHarness {
    var glyphScrollMetrics = GlyphScrollMetrics()
    var glyphScrollOffset: CGFloat = 0
    var glyphScrollFollow = GlyphScrollFollowState()
    var proxy = ScrollProbe()
    func contentChanged(old: GlyphScrollMetrics, current: GlyphScrollMetrics) {
        __PRODUCTION_CALLBACK__
    }
}
let oldContent = GlyphScrollMetrics(offset: 0, contentHeight: 200, containerHeight: 200)
let newContent = GlyphScrollMetrics(offset: 0, contentHeight: 500, containerHeight: 200)
let gesture = ScrollCallbackHarness()
gesture.glyphScrollFollow.beginInteraction()
gesture.contentChanged(old: oldContent, current: newContent)
check("production callback preserves an active swipe", gesture.proxy.calls == 0)
let reader = ScrollCallbackHarness()
reader.glyphScrollFollow.beginInteraction()
reader.glyphScrollFollow.endInteraction(distanceToBottom: 150)
reader.contentChanged(old: oldContent, current: newContent)
check("production callback preserves reading above bottom", reader.proxy.calls == 0)
let bottom = ScrollCallbackHarness()
bottom.contentChanged(old: oldContent, current: newContent)
check("production callback follows new content at bottom", bottom.proxy.calls == 1)

exit(failures == 0 ? 0 : 1)
'''
with tempfile.TemporaryDirectory(prefix="tf-glyph-interaction-") as temp:
    temp = Path(temp)
    main = temp / "main.swift"
    main.write_text(checks.replace("__PRODUCTION_CALLBACK__", callback))
    binary = temp / "checks"
    subprocess.run(["swiftc", "-j", "1", str(root / "Sources/Chat/Composer/GlyphFlight.swift"),
                    str(main), "-o", str(binary)], check=True, timeout=30)
    raise SystemExit(subprocess.run([str(binary)], timeout=30).returncode)
