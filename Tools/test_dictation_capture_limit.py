#!/usr/bin/env python3
"""Exercise the actual mic append path with AVFoundation buffers, without a mic."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
source = (root / "Sources/Core/Speech/DictationEngine.swift").read_text()
start = source.index("    private func append(_ tapBuffer: AVAudioPCMBuffer)")
end = source.index("    /// Децибелы", start)
append = source[start:end].replace("private func append", "func append", 1)
harness = '''
import AVFoundation
import Foundation

final class Recorder {
    private static let maxDuration = 0.01
    var buffer: AVAudioPCMBuffer?
    var writeOffset: AVAudioFrameCount = 0
    var limitReported = false
    var onLimitReached: (() -> Void)?
    var onChunk: ((AVAudioPCMBuffer) -> Void)?
    private let lock = NSLock()
    func reportLevel(_ samples: UnsafeMutablePointer<Float>, frameCount: Int) {}
    __APPEND__
}

@main
struct CaptureTest {
    static func main() {
        let recorder = Recorder()
        let format = AVAudioFormat(standardFormatWithSampleRate: 1000, channels: 1)!
        let tap = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 6)!
        tap.frameLength = 6
        for index in 0..<6 { tap.floatChannelData![0][index] = Float(index) }
        var events: [String] = []
        recorder.onLimitReached = { events.append("limit") }
        recorder.onChunk = { events.append("chunk-\($0.frameLength)") }
        recorder.append(tap)
        precondition(events == ["chunk-6"])
        recorder.append(tap)
        recorder.append(tap)
        precondition(events == ["chunk-6", "chunk-4", "limit"])
        precondition(recorder.writeOffset == 10)
        precondition(recorder.buffer?.floatChannelData?[0][9] == 3)
        print("PASS capture retains and sends the same last frames before a single limit event")
    }
}
'''
with tempfile.TemporaryDirectory() as temp:
    file = Path(temp) / "stand.swift"
    exe = Path(temp) / "stand"
    file.write_text(harness.replace("__APPEND__", append))
    subprocess.run(["xcrun", "swiftc", "-parse-as-library", str(file), "-o", str(exe)], check=True, timeout=20)
    subprocess.run([str(exe)], check=True, timeout=8)
