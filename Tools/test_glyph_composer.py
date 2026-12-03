#!/usr/bin/env python3
"""Точечная проверка production-пейсера на Mac, без iOS Simulator."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
harness = r'''
import Foundation
var failures = 0
func check(_ name: String, _ value: Bool) {
    if !value { failures += 1 }
    print("\(value ? "PASS" : "FAIL") \(name)")
}
var pacer = DictationWordPacer()
_ = pacer.release(at: 0)
pacer.update(with: ["раз", "два", "три"])
check("ASR after silence releases one word", pacer.release(at: 10) == ["раз"])
check("next frame does not catch up stale time", pacer.release(at: 10.01).isEmpty)
check("next word waits its interval", pacer.release(at: 10.31) == ["два"])
check("frame stall never bursts remaining words", pacer.release(at: 20) == ["три"])
var corrected = DictationWordPacer()
corrected.update(with: ["один", "старый", "хвост"])
_ = corrected.release(at: 0)
corrected.update(with: ["один"])
check("shorter ASR clears stale pending words", corrected.release(at: 1).isEmpty)
var invalid = DictationWordPacer()
invalid.update(with: ["a", "b"])
check("invalid time releases nothing", invalid.release(at: .infinity).isEmpty)
check("quick stop keeps mound height continuous", abs(GlyphFlight.moundEnvelope(age: 0.2, thinkingAge: 0) - GlyphFlight.moundEnvelope(age: 0.2)) < 0.000001)
for delay in [0.0, 0.05, 0.14, 0.3] {
    check("particle arrives at the common deadline \(delay)", GlyphFlight.progress(age: GlyphFlight.duration, delay: delay) == 1)
}
check("word stays hidden before arrival", GlyphFlight.opacity(age: GlyphFlight.duration - 0.001) == 0)
check("word fully visible after arrival fade", GlyphFlight.opacity(age: GlyphFlight.duration + 0.2) == 1)
for width: CGFloat in [180, 280, 320, 420] {
    let frames = GlyphWordLayout.frames(widths: [30, 70, 3000, 40, 100], width: width)
    check("all words fit container \(width)", frames.allSatisfy { $0.minX >= 0 && $0.maxX <= width })
    check("text grows by lines \(width)", frames.last!.maxY > frames.first!.maxY)
}
exit(failures == 0 ? 0 : 1)
'''
with tempfile.TemporaryDirectory(prefix="tf-glyph-host-") as temp:
    temp = Path(temp)
    main = temp / "main.swift"
    main.write_text(harness)
    executable = temp / "tests"
    subprocess.run(["swiftc", "-j", "1", str(root / "Sources/Chat/Composer/GlyphFlight.swift"), str(root / "Sources/Core/Speech/DictationWordPacer.swift"), str(main), "-o", str(executable)], check=True, timeout=30)
    subprocess.run([str(executable)], timeout=30, check=True)

# Исполняем сам метод запуска из production; аудио и загрузка модели заменены
# границами без устройств/сети. Это проверяет отмену после каждого await.
engine_source = (root / "Sources/Core/Speech/DictationEngine.swift").read_text()
start = engine_source.index("public func startRecording() async {")
opening = engine_source.index("{", start)
depth = 1
end = opening + 1
while depth:
    depth += (engine_source[end] == "{") - (engine_source[end] == "}")
    end += 1
method = engine_source[start:end]
stubs = r'''import Foundation
@MainActor var cancelAt = ""
@MainActor enum AVAudioApplication {
    static func requestRecordPermission() async -> Bool {
        await Task.yield()
        if cancelAt == "permission" { withUnsafeCurrentTask { $0?.cancel() } }
        return true
    }
}
@MainActor enum VoiceWaveform {
    static func recordingLevel(previous: Double, averageDecibels: Double, peakDecibels: Double) -> Double { 0 }
}
@MainActor final class Recorder {
    var onLevel: ((Double, Double) -> Void)?
    var starts = 0
    func start() throws { starts += 1 }
}
@MainActor struct PreviewPolicy { mutating func start(at: TimeInterval) {} }
@MainActor final class Engine {
    enum State: Equatable { case idle, recording, failed(String) }
    enum Source { case onDevice }
    var recordingState = State.idle
    var source = Source.onDevice
    var isEnabled = true
    var asrManager: Int?
    var currentLevel: Double = 0
    var partialText = ""
    let recorder = Recorder()
    var previewPolicy = PreviewPolicy()
    func previewReset() {}
    func installPreviewFeed() {}
    static func message(_ error: Error) -> String { "error" }
    func downloadModelIfNeeded() async {
        await Task.yield()
        asrManager = 1
        if cancelAt == "model" { withUnsafeCurrentTask { $0?.cancel() } }
    }
'''
runner = r'''
}
@main struct CancellationTests {
    @MainActor static func main() async {
        var failures = 0
        for point in ["permission", "model", "none"] {
            cancelAt = point
            let engine = Engine()
            let task = Task { await engine.startRecording() }
            await task.value
            let expected = point == "none" ? 1 : 0
            let ok = engine.recorder.starts == expected
            print("\(ok ? "PASS" : "FAIL") microphone starts after \(point): \(engine.recorder.starts)")
            if !ok { failures += 1 }
        }
        exit(failures == 0 ? 0 : 1)
    }
}
'''
with tempfile.TemporaryDirectory(prefix="tf-dictation-cancel-") as temp:
    temp = Path(temp)
    main = temp / "Cancellation.swift"
    main.write_text(stubs + method + runner)
    executable = temp / "tests"
    subprocess.run(["swiftc", "-j", "1", "-parse-as-library", str(main), "-o", str(executable)], check=True, timeout=30)
    raise SystemExit(subprocess.run([str(executable)], timeout=30).returncode)
