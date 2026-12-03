"""Host regression: execute production landing expression and count old-word reads."""
from pathlib import Path
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parents[1]
composer = Path(sys.argv[1]) if len(sys.argv) > 1 else root / "Sources/Chat/Composer/ChatVoiceComposer.swift"
source = composer.read_text()
line = next(line.strip() for line in source.splitlines() if "let landed = " in line)
expression = line.split("let landed = ", 1)[1]
start = source.index("private var glyphTextHeight: CGFloat {")
opening = source.index("{", start)
end, depth = opening + 1, 1
while depth:
    depth += (source[end] == "{") - (source[end] == "}")
    end += 1
height_getter = source[start:end]
harness = r'''
import Foundation
import CoreGraphics
var failures = 0
func check(_ name: String, _ ok: Bool) {
    print("\(ok ? "PASS" : "FAIL") \(name)")
    if !ok { failures += 1 }
}
final class ReadCounter { var count = 0 }
struct Word {
    let counter: ReadCounter
    let timestamp: Date
    var born: Date { counter.count += 1; return timestamp }
}
let reads = ReadCounter()
let glyphAllWords = (0..<10000).map { _ in Word(counter: reads, timestamp: Date().addingTimeInterval(-10)) }
let glyphLandedCount = 9998
let landed = __PRODUCTION_EXPRESSION__
check("landing result preserves the full ready prefix", landed == 10000)
check("landing checks only the two pending words", reads.count == 2)
enum FontMeasureProbe { static var calls = 0 }
enum DictationWordReveal {
    static func words(in text: String) -> [String] { text.split(separator: " ").map(String.init) }
}
extension GlyphWordLayout {
    static func frames(for words: [String], width: CGFloat) -> [CGRect] {
        FontMeasureProbe.calls += 1
        return [CGRect(x: 16, y: 12, width: 50, height: 22)]
    }
}
final class HeightHarness {
    var glyphLayoutText = "already laid out words"
    var glyphAvailableWidth: CGFloat = 300
    var glyphLayoutFrames = [CGRect(x: 16, y: 12, width: 50, height: 22)]
    __PRODUCTION_HEIGHT_GETTER__
    func readHeight() -> CGFloat { glyphTextHeight }
}
let height = HeightHarness()
for _ in 0..<100 { _ = height.readHeight() }
check("100 frame/scroll reads perform no font measurement", FontMeasureProbe.calls == 0)
let grid = GlyphMoundGrid(width: 300)
check("original six-point column spacing", grid.columns.count == 48 && grid.columns[1].x - grid.columns[0].x == 6)
check("original ten rows at seven-point spacing", grid.columns.allSatisfy { $0.cells.count == 10 && $0.cells[1].y - $0.cells[0].y == 7 })
check("empty geometry has no cells", GlyphMoundGrid(width: 0).columns.isEmpty)
check("all cached glyph IDs resolve", grid.columns.allSatisfy { $0.cells.allSatisfy { cell in [-1.0, 0.2, 0.5, 1.0].allSatisfy { GlyphMoundStyle.characters.indices.contains(cell.glyphIndex(level: $0)) } } })
let waiting = GlyphFlight.revealTiming(age: 0.2)
check("word reveal waits for particle arrival", abs(waiting.delay - 0.42) < 0.000001 && waiting.fade == 0.18)
check("settled word schedules no animation", GlyphFlight.revealTiming(age: 10).delay == 0 && GlyphFlight.revealTiming(age: 10).fade == 0)
check("late frame only animates remaining fade", abs(GlyphFlight.revealTiming(age: 0.72).fade - 0.08) < 0.000001)
exit(failures == 0 ? 0 : 1)
'''
with tempfile.TemporaryDirectory(prefix="tf-glyph-render-") as temp:
    temp = Path(temp)
    main = temp / "main.swift"
    main.write_text(harness.replace("__PRODUCTION_EXPRESSION__", expression).replace("__PRODUCTION_HEIGHT_GETTER__", height_getter))
    binary = temp / "checks"
    subprocess.run(["swiftc", "-j", "1", str(root / "Sources/Chat/Composer/GlyphFlight.swift"),
                    str(main), "-o", str(binary)], check=True, timeout=30)
    raise SystemExit(subprocess.run([str(binary)], timeout=30).returncode)
