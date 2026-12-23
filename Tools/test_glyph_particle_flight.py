"""Regression: dense independent grains, no stationary landing line."""
from pathlib import Path
import tempfile
import subprocess
root = Path(__file__).resolve().parents[1]
src = (root / "Sources/Chat/Composer/GlyphMoundCanvas.swift").read_text()
draw = src[src.index("    private func drawParticles("):src.index("    private var accentColor:")]
assert "sample.progress > 0.06, sample.progress < 1" in draw, "FAIL: missing short in-flight-only tail"
assert "GlyphParticleFlight" in draw, "FAIL: particles share the old word clock"
harness = r"""
import Foundation
func check(_ name: String, _ result: @autoclosure () -> Bool) {
    guard result() else { print("FAIL " + name); exit(1) }
    print("ok " + name)
}
let glyphCount = 8
let count = GlyphParticleFlight.count(for: glyphCount)
check("eight grains per ordinary letter", count == 64)
check("short word has a visible burst", GlyphParticleFlight.count(for: 1) >= 24)
check("long words are bounded", GlyphParticleFlight.count(for: Int.max) == 72)
check("empty word has no grains", GlyphParticleFlight.count(for: 0) == 0)
let flights = (0..<count).map {
    GlyphParticleFlight(index: $0, count: count, glyphCount: glyphCount, jitter: 0.5, speed: Double($0 % 8)/7)
}
check("flight time is short", flights.allSatisfy { $0.arrival - $0.launch >= 0.159 && $0.arrival - $0.launch <= 0.261 })
check("starts within the same word clock", flights.allSatisfy { $0.launch >= 0 && $0.arrival <= GlyphFlight.duration + GlyphFlight.fadeDuration })
check("distinct arrival times", Set(flights.map(\.arrival)).count > 20)
check("many grains target each normal letter", (0..<glyphCount).allSatisfy { j in flights.filter { $0.letter == j }.count == 8 })
check("each impact stays close to the letter reveal", flights.allSatisfy {
    let reveal = GlyphFlight.duration + GlyphFlight.letterStartOffset(index: $0.letter, count: glyphCount)
    return $0.arrival >= reveal - 0.045 && $0.arrival <= reveal + 0.075
})
check("first grains hit just before blurred letters appear", flights.contains { $0.arrival < GlyphFlight.duration && $0.arrival > GlyphFlight.duration - 0.045 })
check("last grains arrive while the last letters appear", flights.contains { $0.arrival > 0.70 })
check("grain never lingers on letter", flights.allSatisfy { $0.sample(at: $0.arrival) == nil && $0.sample(at: $0.arrival + 0.1) == nil })
check("no grain before launch", flights.allSatisfy { $0.sample(at: $0.launch - 0.01) == nil })
check("grain moves briskly during flight", flights.allSatisfy { f in
    let sample = f.sample(at: (f.launch + f.arrival)/2)
    return abs((sample?.progress ?? 0) - 0.5) < 0.00001 && (sample?.opacity ?? 0) > 0.9
})
check("grains fade away just before hit", flights.allSatisfy { ($0.sample(at: $0.arrival - 0.001)?.opacity ?? 1) < 0.1 })
check("text clock does not change", GlyphFlight.duration == 0.62 && GlyphFlight.fadeDuration == 0.18 && GlyphFlight.wordStep == 0.22)
"""
with tempfile.TemporaryDirectory(prefix="tf-grain-flight-") as tmp:
    path = Path(tmp) / "main.swift"
    path.write_text(harness)
    binary = path.parent / "checks"
    subprocess.run(["swiftc", "-j", "1", str(root / "Sources/Chat/Composer/GlyphFlight.swift"), str(path), "-o", str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
