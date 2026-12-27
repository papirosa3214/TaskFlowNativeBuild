from pathlib import Path
import tempfile, subprocess
root=Path(__file__).resolve().parents[1]
code='''import Foundation
var partial = StableDictationText()
precondition(partial.accept("При"))
precondition(partial.accept("Привет"))
precondition(partial.accept("Привет,"))
precondition(partial.accept("Привет, Мак"))
precondition(partial.accept("Привет, Максим"))
precondition(partial.text == "Привет, Максим")
var buffer = StableDictationText()
precondition(buffer.accept("Привет мир"))
precondition(!buffer.accept("Привет другое"))
precondition(buffer.text == "Привет мир")
precondition(buffer.accept("Привет мир сегодня"))
precondition(buffer.text == "Привет мир сегодня")
precondition(StableDictationText.finalText(accepted: "Привет мир", candidate: "Привет мир сегодня") == "Привет мир сегодня")
precondition(StableDictationText.finalText(accepted: "Привет мир", candidate: "Привет другой") == "Привет мир")
precondition(StableDictationText.finalText(accepted: "Привет мир", candidate: nil) == "Привет мир")
precondition(StableDictationText.finalText(accepted: "Привет, Мак", candidate: "Привет, Максим.") == "Привет, Максим.")
precondition(StableDictationText.finalText(accepted: "Привет, Максим", candidate: "Привет, Максим.") == "Привет, Максим.")
precondition(!partial.accept("Привет, Маша"))
precondition(!partial.accept("Привет,"))
precondition(!partial.accept("Привет, Максим"))
precondition(StableDictationText.finalText(accepted: "Привет, Максим", candidate: "Привет,") == "Привет, Максим")
var precise = StableDictationText()
precondition(precise.accept("Цена 12."))
precondition(precise.accept("Цена 12.5 руб."))
precondition(precise.accept("Цена 12.5 руб.  И"))
precondition(precise.text == "Цена 12.5 руб.  И")
precondition(StableDictationText.finalText(accepted: precise.text, candidate: "Цена 12.5 руб.  И всё.") == "Цена 12.5 руб.  И всё.")
print("25 checks passed")
'''
with tempfile.TemporaryDirectory() as d:
 p=Path(d)/'main.swift';p.write_text(code);b=Path(d)/'test';subprocess.run(['swiftc','-j','2',str(root/'Sources/Core/Speech/DictationPreviewText.swift'),str(p),'-o',str(b)],check=True);subprocess.run([str(b)],check=True)

# Execute the actual production UI and engine methods against lightweight
# boundaries (no microphone, model download, simulator or whole-app build).
def extract(source, marker):
    start = source.index(marker)
    opening = source.index("{", start)
    end, depth = opening + 1, 1
    while depth:
        depth += (source[end] == "{") - (source[end] == "}")
        end += 1
    return source[start:end].replace("private func", "func", 1)

composer = (root / "Sources/Chat/Composer/ChatVoiceComposer.swift").read_text()
engine = (root / "Sources/Core/Speech/DictationEngine.swift").read_text()
stand = r'''
import Foundation
struct MoundWord {
    let id: Int
    let text: String
    let born: Date
    var sourceLevel: Double = 0
    var sourceEnvelope: Double = 1
}
@MainActor final class DictationEngine {
    static let shared = DictationEngine()
    enum RecordingState { case recording, idle }
    var recordingState = RecordingState.recording
    var previewGeneration = 7
    var stablePreview = StableDictationText()
    var partialText = ""
    var preservesLivePrefix = true
    var result: String?
    var lastFinalizationError: String?
    func stopRecordingAndTranscribe() async -> String? { result }
'''
stand += extract(engine, "private func applyServerPreview")
stand += "\n}\n" + extract(composer, "enum ChatDictationDraft")
stand += r'''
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
    var glyphBaseText = "Черновик:"
    var text = "Черновик:"
    var glyphError: String?
    func refreshGlyphLayout() {}
    func endGlyphTake() { glyphPhase = .idle }
    func scheduleGlyphErrorDismiss() {}
'''
for marker in ["private func applyGlyphPartial", "private func rebuildGlyphText", "private func finishGlyphDictation"]:
    stand += "\n" + extract(composer, marker)
stand += r'''
    func land(at time: TimeInterval) {
        for word in glyphPacer.release(at: time) {
            glyphAllWords.append(MoundWord(id: glyphNextID, text: word, born: .distantPast))
            glyphNextID += 1
        }
        glyphLandedCount = glyphAllWords.count
        rebuildGlyphText()
    }
}
@main struct Regression {
    @MainActor static func main() async {
        let engine = DictationEngine.shared
        engine.applyServerPreview(generation: 6, text: "Не тот дубль")
        precondition(engine.partialText.isEmpty)
        engine.applyServerPreview(generation: 7, text: "При")
        precondition(engine.partialText == "При")
        engine.applyServerPreview(generation: 7, text: "Привет")
        precondition(engine.partialText == "Привет")
        engine.applyServerPreview(generation: 7, text: "Привет,")
        precondition(engine.partialText == "Привет,")
        engine.applyServerPreview(generation: 7, text: "Пока")
        precondition(engine.partialText == "Привет,")
        engine.recordingState = .idle
        engine.applyServerPreview(generation: 7, text: "Привет, Максим")
        precondition(engine.partialText == "Привет,")

        let h = Presentation()
        h.applyGlyphPartial("При")
        h.land(at: 0)
        precondition(h.text == "Черновик: При")
        h.applyGlyphPartial("Привет")
        precondition(h.text == "Черновик: Привет")
        precondition(h.glyphAllWords.count == 1 && h.glyphAllWords[0].born == .distantPast)
        h.applyGlyphPartial("Привет,")
        precondition(h.text == "Черновик: Привет,")
        h.applyGlyphPartial("Привет, Мак")
        h.applyGlyphPartial("Привет, Максим")
        h.land(at: 1)
        precondition(h.text == "Черновик: Привет, Максим")
        precondition(h.glyphAllWords.count == 2)
        h.applyGlyphPartial("Привет, Маша")
        precondition(h.text == "Черновик: Привет, Максим")
        engine.result = "Привет, Максим."
        h.finishGlyphDictation()
        await h.glyphFinishTask?.value
        precondition(h.text == "Черновик: Привет, Максим.")
        precondition(h.glyphPhase == .idle)

        let interrupted = Presentation()
        interrupted.applyGlyphPartial("Диктовка раб")
        engine.result = nil
        interrupted.finishGlyphDictation()
        await interrupted.glyphFinishTask?.value
        precondition(interrupted.text == "Черновик: Диктовка раб")

        // Legacy Parakeet may revise hypotheses. This path is unchanged.
        engine.preservesLivePrefix = false
        let legacy = Presentation()
        legacy.applyGlyphPartial("я кривой")
        legacy.land(at: 0); legacy.land(at: 1)
        legacy.applyGlyphPartial("я правильно")
        precondition(legacy.text == "Черновик: я правильно")
        engine.result = "финальная фраза"
        legacy.finishGlyphDictation()
        await legacy.glyphFinishTask?.value
        precondition(legacy.text == "Черновик: финальная фраза")
        print("Production engine/composer: 18 checks passed")
    }
}
'''
with tempfile.TemporaryDirectory(prefix="tf-dictation-char-") as d:
    p = Path(d) / "Probe.swift"
    p.write_text(stand)
    b = Path(d) / "test"
    subprocess.run(["swiftc", "-j", "1", "-parse-as-library",
                    str(root / "Sources/Core/Speech/DictationPreviewText.swift"),
                    str(root / "Sources/Core/Speech/DictationWordPacer.swift"),
                    str(root / "Sources/Chat/Composer/GlyphFlight.swift"),
                    str(p), "-o", str(b)], check=True)
    subprocess.run([str(b)], check=True)
