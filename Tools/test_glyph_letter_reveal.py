"""Host tests for the bounded, arrival-synchronized per-letter reveal."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
source = root / "Sources/Chat/Composer/GlyphMoundCanvas.swift"
harness = r"""
import Foundation
func check(_ name: String, _ result: @autoclosure () -> Bool) {
    guard result() else { print("FAIL " + name); exit(1) }
    print("ok " + name)
}
let duration = GlyphFlight.fadeDuration
func value(_ i: Int, _ count: Int, _ elapsed: Double) -> Double {
    GlyphFlight.letterOpacity(elapsed: elapsed, index: i, count: count)
}
check("no glyph before particle arrival", (0..<8).allSatisfy { value($0,8,-0.001) == 0 })
check("all glyphs start hidden at arrival", (0..<8).allSatisfy { value($0,8,0) == 0 })
check("first glyph appears ahead of the next", value(0,8,0.07) > value(1,8,0.07))
check("middle remains behind first", value(0,8,0.09) > value(3,8,0.09))
check("last glyph has not begun before its slot", value(7,8,0.065) == 0)
check("all glyphs are settled at original deadline", (0..<8).allSatisfy { value($0,8,duration) == 1 })
check("very long words never extend the original deadline", (0..<200).allSatisfy { value($0,200,duration) == 1 })
check("long words still have a sequential wave", value(0,200,0.07) > value(199,200,0.07))
check("one-letter word is visible but not fully sharp midway", value(0,1,duration/2) > 0.5 && value(0,1,duration/2) < 1)
let early = GlyphFlight.letterAppearance(elapsed: 0.025, index: 0, count: 8)
let middle = GlyphFlight.letterAppearance(elapsed: 0.060, index: 0, count: 8)
let sharp = GlyphFlight.letterAppearance(elapsed: duration, index: 0, count: 8)
check("early glyph visibly blooms with blur", early.opacity > 0.3 && early.blur > 2)
check("blur decreases as the glyph becomes readable", middle.blur < early.blur && middle.opacity > early.opacity)
check("settled glyph has no filter", sharp.opacity == 1 && sharp.blur == 0)
check("later glyph is still hidden when earlier glyph blooms", GlyphFlight.letterAppearance(elapsed: 0.025, index: 7, count: 8).opacity == 0)
check("focus is monotonic throughout the existing window", (0..<80).allSatisfy { i in
    let a = GlyphFlight.letterAppearance(elapsed: Double(i)*0.002, index: 0, count: 8)
    let b = GlyphFlight.letterAppearance(elapsed: Double(i+1)*0.002, index: 0, count: 8)
    return b.blur <= a.blur && b.opacity >= a.opacity
})
check("outdated corrections render immediately", value(3,6,5) == 1)
check("monotonic and bounded opacity", (0..<20).allSatisfy { i in
    (0..<100).allSatisfy { j in
        let now = value(i,20,Double(j)*0.002)
        let next = value(i,20,Double(j+1)*0.002)
        return now >= 0 && next <= 1 && next >= now
    }
})
check("flight stays unchanged", GlyphFlight.duration == 0.62 && duration == 0.18)
"""
text = source.read_text()
assert "GlyphWordRevealRenderer" in text, "FAIL: production still reveals the entire word at once"
assert "copy.addFilter(.blur(" in text, "FAIL: no native focus effect in the actual renderer"
with tempfile.TemporaryDirectory(prefix="tf-dictation-reveal-") as tmp:
    path = Path(tmp) / "main.swift"
    path.write_text(harness)
    exe = path.parent / "checks"
    subprocess.run(["swiftc", "-j", "1", str(root / "Sources/Chat/Composer/GlyphFlight.swift"),
                    str(path), "-o", str(exe)], check=True)
    subprocess.run([str(exe)], check=True)
