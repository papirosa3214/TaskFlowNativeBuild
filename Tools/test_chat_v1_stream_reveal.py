#!/usr/bin/env python3
"""Pure timing tests for the active V1 stream reveal (no simulator)."""
from pathlib import Path
import subprocess
import tempfile
ROOT = Path(__file__).resolve().parents[1]
source = (ROOT / 'Sources/Features/ChatV1/ChatV1StreamReveal.swift').read_text() if (ROOT / 'Sources/Features/ChatV1/ChatV1StreamReveal.swift').exists() else ''
production = source.split('// MARK: - Native drawing')[0].replace('import SwiftUI', 'import Foundation')
main = r'''
import Foundation
func check(_ value: @autoclosure () -> Bool, _ label: String) {
    guard value() else { print("FAIL " + label); exit(1) }
    print("ok " + label)
}
let t = Date(timeIntervalSince1970: 100)
var wave = ChatV1RevealWave()
wave = wave.advanced(to: 24, streaming: true, animate: true, now: t)
let first = wave.window(charactersAfter: 0, visibleLength: 24)!
check(first.opacity(at: 0, glyphCount: 24, now: t) == 0, "first glyph starts with zero opacity")
check(first.opacity(at: 0, glyphCount: 24, now: t.addingTimeInterval(0.10)) > first.opacity(at: 12, glyphCount: 24, now: t.addingTimeInterval(0.10)), "glyphs appear consecutively rather than together")
check(first.opacity(at: 23, glyphCount: 24, now: t.addingTimeInterval(0.10)) == 0, "later glyph has not begun yet")
check(first.opacity(at: 23, glyphCount: 24, now: t.addingTimeInterval(0.60)) == 1, "entire first batch reaches full opacity")
let earlierTime = first.opacity(at: 5, glyphCount: 24, now: t.addingTimeInterval(0.15))
wave = wave.advanced(to: 40, streaming: true, animate: true, now: t.addingTimeInterval(0.10))
let grown = wave.window(charactersAfter: 0, visibleLength: 40)!
check(abs(grown.opacity(at: 5, glyphCount: 40, now: t.addingTimeInterval(0.15)) - earlierTime) < 0.001, "new batch does not restart earlier glyphs")
check(grown.opacity(at: 23, glyphCount: 40, now: t.addingTimeInterval(0.25)) >= grown.opacity(at: 24, glyphCount: 40, now: t.addingTimeInterval(0.25)), "successive batches obey one forward order")
let before = wave.window(charactersAfter: 16, visibleLength: 24)!
let after = wave.window(charactersAfter: 0, visibleLength: 16)!
check(before.opacity(at: 23, glyphCount: 24, now: t.addingTimeInterval(0.25)) >= after.opacity(at: 0, glyphCount: 16, now: t.addingTimeInterval(0.25)), "different formatted paragraphs share the same reveal schedule")
let unchanged = wave.advanced(to: 40, streaming: true, animate: true, now: t.addingTimeInterval(0.15))
check(unchanged == wave, "server markup-only update does not restart animation")
wave = wave.advanced(to: 42, streaming: false, animate: true, now: t.addingTimeInterval(0.20))
check(wave.window(charactersAfter: 0, visibleLength: 42) != nil, "last live batch still animates after completion")
check(wave.advanced(to: 20, streaming: false, animate: true, now: t).window(charactersAfter: 0, visibleLength: 20) == nil, "shortening clears stale animation")
check(ChatV1RevealWave().advanced(to: 2_000, streaming: false, animate: true, now: t).window(charactersAfter: 0, visibleLength: 2_000) == nil, "saved history never animates")
check(wave.advanced(to: 43, streaming: true, animate: false, now: t).window(charactersAfter: 0, visibleLength: 43) == nil, "Reduce Motion disables effect")
let restored = ChatV1RevealWave.seeded(count: 2_000, streaming: true)
check(restored.window(charactersAfter: 0, visibleLength: 2_000) == nil, "existing live snapshot is not replayed")
let nextLive = restored.advanced(to: 2_010, streaming: true, animate: true, now: t)
check(nextLive.window(charactersAfter: 0, visibleLength: 2_010) != nil, "new delta after reopening still animates")
let large = ChatV1RevealWave().advanced(to: 5_000, streaming: true, animate: true, now: t)
let window = large.window(charactersAfter: 0, visibleLength: 5_000)!
check(window.opacity(at: 0, glyphCount: 5_000, now: t) == 1, "large snapshot does not replay old prefix")
check(large.deadline.timeIntervalSince(t) <= 0.55, "large chunks cannot build an unbounded animation backlog")
check(large.window(charactersAfter: 500, visibleLength: 4_000) == nil, "settled paragraphs have no timeline")
check(window.opacity(at: 4_999, glyphCount: 5_000, now: t.addingTimeInterval(0.60)) == 1, "big chunk is fully readable within bounded time")
check(large.settled().window(charactersAfter: 0, visibleLength: 5_000) == nil, "idle response stops frame updates")
let burst = ChatV1RevealWave().advanced(to: 180, streaming: true, animate: true, now: t)
    .advanced(to: 220, streaming: true, animate: true, now: t.addingTimeInterval(0.01))
let burstWindow = burst.window(charactersAfter: 0, visibleLength: 220)!
check(burstWindow.opacity(at: 39, glyphCount: 220, now: t.addingTimeInterval(0.01)) == 1, "rapid bursts never retain more than the bounded active suffix")
check(burst.window(charactersAfter: 180, visibleLength: 40) == nil, "older blocks are stripped of their active timeline")
'''
with tempfile.TemporaryDirectory(prefix='v1-reveal-') as tmp:
    p = Path(tmp) / 'main.swift'; p.write_text(production + '\n' + main)
    binary = Path(tmp) / 'test'
    subprocess.run(['swiftc', str(p), '-o', str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
