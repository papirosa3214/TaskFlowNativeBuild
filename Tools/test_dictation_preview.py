#!/usr/bin/env python3
"""Run the production preview reader with successive low-confidence ASR windows.

No audio, CoreML, simulator or network: only the delivery/display boundary is
stubbed. Token pieces preserve library-provided leading spaces and subwords.
"""
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
source = (ROOT / 'Sources/Core/Speech/DictationEngine.swift').read_text()

def block_after(marker):
    start = source.index(marker) + len(marker)
    end, depth = start, 1
    while depth:
        depth += (source[end] == '{') - (source[end] == '}')
        end += 1
    return source[start:end - 1]

fluid = ROOT / 'build_device/SourcePackages/checkouts/FluidAudio/Sources/FluidAudio/ASR/Parakeet'
def swift_type(path, marker):
    text = path.read_text()
    start = text.index(marker)
    opening = text.index('{', start)
    end, depth = opening + 1, 1
    while depth:
        depth += (text[end] == '{') - (text[end] == '}')
        end += 1
    return text[start:end]

# Public data definitions from the installed dependency, not a substitute for
# its tokens property. Recognition itself remains outside this host test.
upstream_types = swift_type(fluid / 'AsrTypes.swift', 'public struct TokenTiming:') + '\n'
upstream_types += swift_type(fluid / 'SlidingWindow/SlidingWindowAsrManager.swift', 'public struct SlidingWindowTranscriptionUpdate:')

reader = block_after('previewTasks.append(Task { [weak self, manager] in')
marker = 'private func applyPreview('
start = source.index(marker)
opening = source.index('{', start)
method = source[start:opening + 1] + block_after(source[start:opening + 1]) + '}'

harness = r'''
import Foundation
__UPSTREAM_TYPES__
typealias Update = SlidingWindowTranscriptionUpdate
extension SlidingWindowTranscriptionUpdate {
    init(text: String, tokens: [String]) {
        self.init(text: text, isConfirmed: false, confidence: 0.2, timestamp: Date(),
                  tokenTimings: tokens.enumerated().map { index, piece in
            TokenTiming(token: piece, tokenId: index, startTime: Double(index),
                        endTime: Double(index) + 1, confidence: 0.2)
        })
    }
}
actor Manager {
    var confirmedTranscript: String { "" }
    let windows: [Update]
    init(_ windows: [Update]) { self.windows = windows }
    var transcriptionUpdates: AsyncStream<Update> {
        AsyncStream { continuation in
            for update in windows { continuation.yield(update) }
            continuation.finish()
        }
    }
}
@MainActor final class Engine {
    enum State { case recording, idle }
    var previewGeneration = 1
    var recordingState = State.recording
    var previewText = DictationPreviewText()
    var partialText = ""
    var snapshots: [String] = []
    func read(_ manager: Manager, generation: Int = 1) async {
        let task = Task { [weak self, manager] in
            __READER__
        }
        await task.value
    }
    __METHOD__
}
@main struct PreviewTests {
    @MainActor static func main() async {
        var failures = 0
        func check(_ name: String, _ ok: Bool) {
            print("\(ok ? "PASS" : "FAIL") \(name)")
            if !ok { failures += 1 }
        }
        let windows = [
            Update(text: "я говорю", tokens: [" я", " гово", "рю"]),
            Update(text: "дальше", tokens: [" даль", "ше"]),
            Update(text: "весь текст", tokens: [" весь", " текст"])
        ]
        let e = Engine()
        await e.read(Manager(windows))
        check("unconfirmed windows accumulate beyond initial fragment", e.partialText == "я говорю дальше весь текст")
        let repeated = Engine()
        await repeated.read(Manager([
            Update(text: "да", tokens: [" да"]),
            Update(text: "да", tokens: [" да"]),
            Update(text: "", tokens: [])
        ]))
        check("genuine repeated words survive", repeated.partialText == "да да")
        let subword = Engine()
        await subword.read(Manager([
            Update(text: "рас", tokens: [" рас"]),
            Update(text: "познавание", tokens: ["позна", "вание"])
        ]))
        check("subword across windows has no invented space", subword.partialText == "распознавание")
        let long = Engine()
        for chunk in 0..<40 {
            await long.read(Manager([Update(text: "слово\(chunk)", tokens: [" слово\(chunk)"])]))
            check("live transcript keeps growing at window \(chunk)", DictationWordReveal.words(in: long.partialText).count == chunk + 1)
        }
        let stale = Engine()
        await stale.read(Manager(windows), generation: 0)
        check("old take cannot update current draft", stale.partialText.isEmpty)
        let stopped = Engine()
        stopped.recordingState = .idle
        await stopped.read(Manager(windows))
        check("stopped recording ignores delayed update", stopped.partialText.isEmpty)
        exit(failures == 0 ? 0 : 1)
    }
}
'''.replace('__READER__', reader).replace('__METHOD__', method).replace('__UPSTREAM_TYPES__', upstream_types)
with tempfile.TemporaryDirectory(prefix='tf-preview-windows-') as tmp:
    tmp = Path(tmp)
    main = tmp / 'Preview.swift'
    main.write_text(harness)
    binary = tmp / 'preview'
    subprocess.run(['swiftc', '-j', '1', '-parse-as-library',
                    str(ROOT / 'Sources/Core/Speech/DictationPreviewText.swift'),
                    str(main), '-o', str(binary)], check=True, timeout=30)
    subprocess.run([str(binary)], check=True, timeout=30)
