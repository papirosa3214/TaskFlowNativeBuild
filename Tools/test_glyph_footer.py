#!/usr/bin/env python3
"""Host-проверки production-остановки диктовки и геометрии нижнего ряда."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
source = (root / "Sources/Chat/Composer/ChatVoiceComposer.swift").read_text()
start = source.index("private func toggleGlyphDictation()")
opening = source.index("{", start)
end, depth = opening + 1, 1
while depth:
    depth += (source[end] == "{") - (source[end] == "}")
    end += 1
method = source[start:end]
harness = r'''
import Foundation
final class FooterHarness {
    enum MoundPhase { case idle, preparing, listening, thinking }
    var glyphPhase = MoundPhase.idle
    var glyphError: String?
    var cancelled = false
    var finished = false
    var started = false
    func startGlyphDictation() { started = true }
    func finishGlyphDictation() { finished = true }
    func cancelGlyphDictation() { cancelled = true; glyphPhase = .idle }
    func press() { toggleGlyphDictation() }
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
exit(failures == 0 ? 0 : 1)
'''
with tempfile.TemporaryDirectory(prefix="tf-glyph-footer-") as temp:
    temp = Path(temp)
    main = temp / "main.swift"
    main.write_text(harness + method + runner)
    executable = temp / "tests"
    subprocess.run(["swiftc", "-j", "1", str(main), "-o", str(executable)], check=True, timeout=30)
    subprocess.run([str(executable)], timeout=30, check=True)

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
        check("same bottom baseline \(width)x\(height)", f.stop.maxY == f.mound.maxY && f.stop.height == 44)
        check("mound does not cover stop \(width)x\(height)", f.mound.maxX <= f.stop.minX - 12)
        check("footer inside panel \(width)x\(height)", f.mound.maxX <= width && f.stop.maxY <= height && f.mound.maxY <= height)
        check("footer stays anchored at bottom \(width)x\(height)", height - f.stop.midY == 34)
    }
}
check("text grows before scrolling", GlyphComposerGeometry.textHeight(for: 100) > GlyphComposerGeometry.textHeight(for: 50))
check("text height capped for long dictation", GlyphComposerGeometry.textHeight(for: 10000, availableHeight: 600) == GlyphComposerGeometry.maximumTextHeight(availableHeight: 600))
let original = CGRect(x: 16, y: 190, width: 70, height: 22)
let visible = GlyphComposerGeometry.visibleWordFrames([original], scrollOffset: 150)[0]
check("particles use visible scrolled word coordinates", visible.minY == 40 && visible.minX == original.minX)
exit(failures == 0 ? 0 : 1)
'''
with tempfile.TemporaryDirectory(prefix="tf-glyph-geometry-") as temp:
    temp = Path(temp)
    main = temp / "main.swift"
    main.write_text(geometry)
    executable = temp / "tests"
    subprocess.run(["swiftc", "-j", "1", str(root / "Sources/Chat/Composer/GlyphFlight.swift"), str(main), "-o", str(executable)], check=True, timeout=30)
    raise SystemExit(subprocess.run([str(executable)], timeout=30).returncode)
