#!/usr/bin/env python3
"""Точечная проверка production-пейсера на Mac, без iOS Simulator."""
from pathlib import Path
import subprocess
import tempfile
import os

root = Path(__file__).resolve().parents[1]
flight_source = Path(os.environ.get("GLYPH_FLIGHT_SOURCE", root / "Sources/Chat/Composer/GlyphFlight.swift"))
canvas_source = Path(os.environ.get("GLYPH_CANVAS_SOURCE", root / "Sources/Chat/Composer/GlyphMoundCanvas.swift")).read_text()
loudness_expression = next(line.strip().split("let loudness = ", 1)[1] for line in canvas_source.splitlines() if "let loudness = " in line)
harness = r'''
import Foundation
var failures = 0
func check(_ name: String, _ value: Bool) {
    if !value { failures += 1 }
    print("\(value ? "PASS" : "FAIL") \(name)")
}
enum TestPhase { case listening, thinking }
enum DictationEngine {
    struct Meter { var currentLevel: Double = 0.8 }
    static let shared = Meter()
}
let lastListeningLevel: Double = 0.8
let phase = TestPhase.thinking
let heldLoudness: Double = __LOUDNESS__
check("finalization retains last recorded mound amplitude", heldLoudness == lastListeningLevel)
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
var burst = DictationWordPacer()
burst.update(with: (0..<20).map(String.init))
var caught: [String] = []
for tick in 0...10 { caught += burst.release(at: Double(tick) * 0.06) }
check("large ASR burst catches up continuously within a second", caught.count >= 10)
var revision = DictationWordPacer()
revision.update(with: ["я", "кривой", "текст"])
_ = revision.release(at: 0)
_ = revision.release(at: 0.31)
revision.update(with: ["я"])
revision.update(with: ["я", "говорю", "правильно"])
check("short ASR revision does not skip next word", revision.release(at: 1) == ["говорю"])
var invalid = DictationWordPacer()
invalid.update(with: ["a", "b"])
check("invalid time releases nothing", invalid.release(at: .infinity).isEmpty)
check("quick stop keeps mound height continuous", abs(GlyphFlight.moundEnvelope(age: 0.2, thinkingAge: 0) - GlyphFlight.moundEnvelope(age: 0.2)) < 0.000001)
for stopAge in [0.2, 1.0, 20.0] {
    let atStop = GlyphFlight.moundEnvelope(age: stopAge)
    check("mound does not shrink while finalizing at \(stopAge)", abs(GlyphFlight.moundEnvelope(age: stopAge + 2, thinkingAge: 2) - atStop) < 0.000001)
}
for index in [0, 7, 14, 23] {
    let flight = GlyphParticleFlight(index: index, count: 24, glyphCount: 3, jitter: 0.5, speed: 0.5)
    check("particle disappears at its independent arrival \(index)", flight.sample(at: flight.arrival) == nil)
}
check("word stays hidden before reveal", GlyphFlight.letterOpacity(elapsed: -0.001, index: 0, count: 3) == 0)
check("word fully visible after reveal fade", GlyphFlight.letterOpacity(elapsed: 0.2, index: 2, count: 3) == 1)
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
    main.write_text(harness.replace("__LOUDNESS__", loudness_expression))
    executable = temp / "tests"
    subprocess.run(["swiftc", "-j", "1", str(flight_source), str(root / "Sources/Core/Speech/DictationWordPacer.swift"), str(main), "-o", str(executable)], check=True, timeout=30)
    subprocess.run([str(executable)], timeout=30, check=True)

# Исполняем методы живого обновления и завершения из настоящего композера.
composer_path = Path(os.environ.get("GLYPH_COMPOSER_SOURCE", root / "Sources/Chat/Composer/ChatVoiceComposer.swift"))
composer_source = composer_path.read_text()
def method_body(marker):
    start = composer_source.index(marker)
    opening = composer_source.index("{", start)
    end, depth = opening + 1, 1
    while depth:
        depth += (composer_source[end] == "{") - (composer_source[end] == "}")
        end += 1
    return composer_source[start:end].replace("private func", "func", 1)

presentation = r'''
import Foundation
struct MoundWord {
    let id: Int
    let text: String
    let born: Date
    var sourceLevel: Double = 0
    var sourceEnvelope: Double = 1
}
enum ChatDictationDraft {
    static func appending(_ transcript: String, to draft: String) -> String {
        draft.isEmpty ? transcript : draft + (transcript.isEmpty ? "" : " " + transcript)
    }
}
@MainActor final class DictationEngine {
    static let shared = DictationEngine()
    var result: String?
    func stopRecordingAndTranscribe() async -> String? { result }
}
@MainActor final class Presentation {
    enum Phase { case idle, listening, thinking }
    var glyphPhase = Phase.listening
    var glyphPhaseStart: Date?
    var glyphLandingTask: Task<Void, Never>?
    var glyphFinishTask: Task<Void, Never>?
    var glyphInserted: [String] = []
    var glyphAllWords: [MoundWord] = []
    var glyphWords: [MoundWord] = []
    var glyphPacer = DictationWordPacer()
    var glyphNextID = 0
    var glyphLandedCount = 0
    var glyphBaseText = "черновик"
    var text = "черновик"
    func refreshGlyphLayout() {}
    func rebuildGlyphText() {
        text = ChatDictationDraft.appending(glyphAllWords.prefix(glyphLandedCount).map(\.text).joined(separator: " "), to: glyphBaseText)
    }
    func endGlyphTake() { glyphPhase = .idle }
'''
presentation += method_body("private func applyGlyphPartial") + "\n" + method_body("private func finishGlyphDictation")
presentation += r'''
}
@main struct PresentationTests {
    @MainActor static func main() async {
        var failures = 0
        func check(_ name: String, _ ok: Bool) {
            print("\(ok ? "PASS" : "FAIL") \(name)")
            if !ok { failures += 1 }
        }
        let live = Presentation()
        live.applyGlyphPartial("я кривой текст")
        for tick in 0...2 {
            for word in live.glyphPacer.release(at: Double(tick)) {
                live.glyphAllWords.append(MoundWord(id: tick, text: word, born: .distantPast))
            }
        }
        live.glyphLandedCount = 3
        live.applyGlyphPartial("я говорю правильно")
        check("visible ASR revision updates immediately", live.text == "черновик я говорю правильно")
        check("revision retains flight identity", live.glyphAllWords.allSatisfy { $0.born == .distantPast })
        live.applyGlyphPartial("я")
        check("shorter hypothesis removes stale visible tail", live.text == "черновик я")

        let long = Presentation()
        for chunk in 0..<60 {
            long.applyGlyphPartial((0...chunk).map { "слово\($0)" }.joined(separator: " "))
            for word in long.glyphPacer.release(at: Double(chunk)) {
                long.glyphAllWords.append(MoundWord(id: chunk, text: word, born: .distantPast))
            }
            long.glyphLandedCount = long.glyphAllWords.count
            long.rebuildGlyphText()
        }
        check("long take keeps producing flights beyond first rows", long.glyphAllWords.count == 60)
        check("long take reaches draft before stop", long.text.hasSuffix("слово59"))
        let frames = GlyphWordLayout.frames(widths: long.glyphAllWords.map { _ in CGFloat(60) }, width: 300)
        check("live content grows beyond two rows", (frames.last?.maxY ?? 0) > GlyphWordLayout.lineHeight * 2)

        for final in [Optional("полная финальная фраза"), nil, Optional("  ")] {
            let h = Presentation()
            h.glyphInserted = ["живой", "хвост"]
            DictationEngine.shared.result = final
            h.finishGlyphDictation()
            try? await Task.sleep(for: .milliseconds(100))
            let expected = final?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            check("stop commits draft without flight queue", h.text == "черновик " + (expected.isEmpty ? "живой хвост" : expected))
            check("stop returns composer to idle", h.glyphPhase == .idle)
            h.glyphFinishTask?.cancel()
            await h.glyphFinishTask?.value
        }
        exit(failures == 0 ? 0 : 1)
    }
}
'''
with tempfile.TemporaryDirectory(prefix="tf-glyph-presentation-") as temp:
    temp = Path(temp)
    main = temp / "Presentation.swift"
    main.write_text(presentation)
    executable = temp / "tests"
    subprocess.run(["swiftc", "-j", "1", "-parse-as-library", str(flight_source), str(root / "Sources/Core/Speech/DictationWordPacer.swift"), str(root / "Sources/Core/Speech/DictationPreviewText.swift"), str(main), "-o", str(executable)], check=True, timeout=30)
    subprocess.run([str(executable)], timeout=30, check=True)

# Исполняем сам метод запуска из production; аудио и загрузка модели заменены
# границами без устройств/сети. Это проверяет отмену после каждого await.
engine_source = (root / "Sources/Core/Speech/DictationEngine.swift").read_text()
start = engine_source.index("public func startRecording(alwaysShowLiveText: Bool = false) async {")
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
@MainActor enum ClientLog {
    nonisolated static let shared = Logger()
    struct Logger: Sendable { func add(_ text: String) {} }
}
@MainActor final class Recorder {
    var onLimitReached: (() -> Void)?
    var onLevel: ((Double, Double) -> Void)?
    var starts = 0
    var stops = 0
    func start(_ check: () throws -> Void) async throws {
        await Task.yield()
        if cancelAt == "capture" { withUnsafeCurrentTask { $0?.cancel() } }
        try check()
        starts += 1
        if cancelAt == "afterCapture" { withUnsafeCurrentTask { $0?.cancel() } }
    }
    func stop() -> [Float] { stops += 1; return [] }
}
@MainActor struct PreviewPolicy { mutating func start(at: TimeInterval) {} }
@MainActor final class Engine {
    enum State: Equatable { case idle, recording, failed(String) }
    enum Source { case onDevice }
    var recordingState = State.idle
    var isStartingRecording = false
    var startGeneration = 0
    var source = Source.onDevice
    var isEnabled = true
    var asrManager: Int?
    var currentLevel: Double = 0
    var partialText = ""
    let recorder = Recorder()
    var liveTextRequestedByRecording = false
    var recordingTimeLimitReached = false
    var recordingGeneration = 0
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
        for point in ["permission", "model", "capture", "afterCapture", "none"] {
            cancelAt = point
            let engine = Engine()
            let task = Task { await engine.startRecording(alwaysShowLiveText: true) }
            await task.value
            let expected = point == "none" || point == "afterCapture" ? 1 : 0
            let ok = engine.recorder.starts == expected
                && engine.recorder.stops == (point == "afterCapture" ? 1 : 0)
                && engine.recordingState == (point == "none" ? .recording : .idle)
                && !engine.isStartingRecording
                && (point != "none" || engine.liveTextRequestedByRecording)
            print("\(ok ? "PASS" : "FAIL") microphone starts after \(point): \(engine.recorder.starts)")
            if !ok { failures += 1 }
            if point == "none" {
                engine.recordingState = .idle
                await engine.startRecording()
                let reset = !engine.liveTextRequestedByRecording
                print("\(reset ? "PASS" : "FAIL") next non-chat recording uses normal settings")
                if !reset { failures += 1 }
            }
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
    subprocess.run([str(executable)], timeout=30, check=True)
