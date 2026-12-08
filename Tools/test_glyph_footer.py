#!/usr/bin/env python3
"""Host-проверки production-остановки диктовки и геометрии нижнего ряда."""
from pathlib import Path
import subprocess
import re
import tempfile

root = Path(__file__).resolve().parents[1]
source = (root / "Sources/Chat/Composer/ChatVoiceComposer.swift").read_text()
def method_named(name):
    start = source.index("private func " + name + "(")
    opening = source.index("{", start)
    end, depth = opening + 1, 1
    while depth:
        depth += (source[end] == "{") - (source[end] == "}")
        end += 1
    return source[start:end]

methods = "\n".join(method_named(name) for name in ["toggleGlyphDictation", "handleGlyphTimeLimit"])
harness = r'''
import Foundation
final class FooterHarness {
    enum MoundPhase { case idle, preparing, listening, thinking }
    var glyphPhase = MoundPhase.idle
    var glyphError: String?
    var glyphReachedDurationLimit = false
    var cancelled = false
    var finished = false
    var started = false
    func startGlyphDictation() { started = true }
    func finishGlyphDictation() { finished = true }
    func cancelGlyphDictation() { cancelled = true; glyphPhase = .idle }
    func press() { toggleGlyphDictation() }
    func cap(_ reached: Bool) { handleGlyphTimeLimit(reached) }
'''
runner = r'''
}
var failures = 0
for phase in [FooterHarness.MoundPhase.preparing, .thinking, .listening, .idle] {
    let h = FooterHarness()
    h.glyphPhase = phase
    h.press()
    let ok: Bool
    switch phase {
    case .preparing, .thinking: ok = h.cancelled && h.glyphPhase == .idle
    case .listening: ok = h.finished && !h.cancelled
    case .idle: ok = h.started
    }
    print("\(ok ? "PASS" : "FAIL") stop action in \(phase)")
    if !ok { failures += 1 }
}
for phase in [FooterHarness.MoundPhase.preparing, .thinking, .listening, .idle] {
    let h = FooterHarness()
    h.glyphPhase = phase
    h.cap(false)
    if h.finished || h.glyphReachedDurationLimit { failures += 1 }
    h.cap(true)
    let ok = h.finished == (phase == .listening) && h.glyphReachedDurationLimit == (phase == .listening) && !h.cancelled
    print("\(ok ? "PASS" : "FAIL") time limit uses stop-to-draft only in \(phase)")
    if !ok { failures += 1 }
}
exit(failures == 0 ? 0 : 1)
'''
with tempfile.TemporaryDirectory(prefix="tf-glyph-footer-") as temp:
    temp = Path(temp)
    main = temp / "main.swift"
    main.write_text(harness + methods + runner)
    executable = temp / "tests"
    subprocess.run(["swiftc", "-j", "1", str(main), "-o", str(executable)], check=True, timeout=30)
    subprocess.run([str(executable)], timeout=30, check=True)

renderer = (root / "Sources/Chat/Composer/GlyphMoundCanvas.swift").read_text()
global_base = re.search(r"let base = (.+)", renderer).group(1).strip()
local_base = re.search(r"drawMound\(&moundContext,.*base: (.+?), grid:", renderer).group(1).strip()
geometry = r'''import Foundation
import CoreGraphics
var failures = 0
func check(_ name: String, _ ok: Bool) {
    if !ok { failures += 1 }
    print("\(ok ? "PASS" : "FAIL") \(name)")
}
for width: CGFloat in [180, 280, 320, 430] {
    for height: CGFloat in [100, 160, 248] {
        let f = GlyphComposerGeometry.footerFrames(in: CGSize(width: width, height: height))
        check("mound reaches panel floor \(width)x\(height)", f.mound.maxY == height)
        let moundFrame = f.mound
        let globalBase: CGFloat = __GLOBAL_BASE__
        let localBase: CGFloat = __LOCAL_BASE__
        check("render and particle base touch floor \(width)x\(height)", globalBase == height && localBase + moundFrame.minY == height)
        check("mound continues behind stop \(width)x\(height)", f.mound.maxX > f.stop.midX && f.mound.intersects(f.stop))
        check("footer inside panel \(width)x\(height)", f.mound.maxX <= width && f.stop.maxY <= height && f.mound.maxY <= height)
        check("footer stays anchored at bottom \(width)x\(height)", height - f.stop.midY == GlyphComposerGeometry.footerBottomInset + GlyphComposerGeometry.controlSize / 2)
    }
}
check("text grows before scrolling", GlyphComposerGeometry.textHeight(for: 100) > GlyphComposerGeometry.textHeight(for: 50))
check("text height capped for long dictation", GlyphComposerGeometry.textHeight(for: 10000, availableHeight: 600) == GlyphComposerGeometry.maximumTextHeight(availableHeight: 600))
let original = CGRect(x: 16, y: 190, width: 70, height: 22)
let visible = GlyphComposerGeometry.visibleWordFrame(original, scrollOffset: 150)
check("particles use visible scrolled word coordinates", visible.minY == 40 && visible.minX == original.minX)
exit(failures == 0 ? 0 : 1)
'''
with tempfile.TemporaryDirectory(prefix="tf-glyph-geometry-") as temp:
    temp = Path(temp)
    main = temp / "main.swift"
    main.write_text(geometry.replace("__GLOBAL_BASE__", global_base).replace("__LOCAL_BASE__", local_base))
    executable = temp / "tests"
    subprocess.run(["swiftc", "-j", "1", str(root / "Sources/Chat/Composer/GlyphFlight.swift"), str(main), "-o", str(executable)], check=True, timeout=30)
    raise SystemExit(subprocess.run([str(executable)], timeout=30).returncode)
