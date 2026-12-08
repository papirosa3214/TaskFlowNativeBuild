"""Execute production mound profile/emission geometry on the host."""
from pathlib import Path
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parents[1]
source = Path(sys.argv[1]).read_text() if len(sys.argv) > 1 else (root / "Sources/Chat/Composer/GlyphMoundCanvas.swift").read_text()


def method(name):
    start = source.index("private func " + name + "(")
    opening = source.index("{", start)
    end, depth = opening + 1, 1
    while depth:
        depth += (source[end] == "{") - (source[end] == "}")
        end += 1
    return source[start:end]


launch = next(line.strip().split("let localStartX = ", 1)[1] for line in source.splitlines() if "let localStartX = " in line)
harness = '''import Foundation
import CoreGraphics
struct Profile {
__METHODS__
    func height(_ x: CGFloat, _ w: CGFloat, _ t: Double) -> CGFloat { moundHeight(x, w, t, 1, loudness: 0) }
    func launchX(_ w: CGFloat, _ launchTime: Double, _ r3: Double) -> CGFloat { __LAUNCH__ }
}
var failures = 0
func check(_ name: String, _ ok: Bool) {
    if !ok { failures += 1 }
    print("\\(ok ? "PASS" : "FAIL") \\(name)")
}
let profile = Profile()
for width: CGFloat in [180, 280, 400] {
    for time in [0.0, 1.3, 4.7] {
        check("ridge is still visible inside the tapered edges \\(width)/\\(time)",
            [0.12, 0.88].allSatisfy { profile.height(width * $0, width, time) >= 4.5 })
        check("edge drops smoothly without a vertical cut \(width)/\(time)",
            profile.height(0, width, time) == 0 &&
            profile.height(width, width, time) == 0 &&
            profile.height(width * 0.97, width, time) < profile.height(width * 0.90, width, time))
        let left = profile.launchX(width, time, 0.05)
        let right = profile.launchX(width, time, 0.95)
        check("emission uses most of the lower width \\(width)/\\(time)", right - left >= width * 0.6)
        check("emission stays inside mound \\(width)/\\(time)", left >= 0 && right <= width)
        check("profile keeps original height bound \\(width)/\\(time)",
            (0...100).allSatisfy { profile.height(width * CGFloat($0) / 100, width, time) <= GlyphComposerGeometry.moundPeakHeight })
    }
}
exit(failures == 0 ? 0 : 1)
'''.replace("__METHODS__", "\n".join(method(name) for name in ["moundHeight", "moundCentre", "shape"])).replace("__LAUNCH__", launch)
with tempfile.TemporaryDirectory(prefix="tf-glyph-wide-") as temp:
    temp = Path(temp)
    main = temp / "main.swift"
    main.write_text(harness)
    binary = temp / "checks"
    subprocess.run(["swiftc", "-j", "1", str(root / "Sources/Chat/Composer/GlyphFlight.swift"), str(main),
                    "-o", str(binary)], check=True, timeout=30)
    raise SystemExit(subprocess.run([str(binary)], timeout=30).returncode)
