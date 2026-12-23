import Foundation

// Compile with the DictationCaptureStart enum extracted from DictationEngine.swift.
@main
struct DictationStartStand {
    @MainActor static func main() async throws {
        let format = NSError(domain: "com.apple.coreaudio.avfaudio", code: -10868)
        let osStatusFormat = NSError(domain: NSOSStatusErrorDomain, code: -10868)
        let unrelated = NSError(domain: "Other", code: -10868)
        let unavailable = NSError(domain: "com.apple.coreaudio.avfaudio", code: -50)
        let inputNotReady = NSError(domain: "DictationEngine", code: 1)
        let unrelatedInput = NSError(domain: "Other", code: 1)

        for (failures, expected, success) in [
            ([], [false], true),
            ([format], [false, true], true),
            ([osStatusFormat], [false, true], true),
            ([inputNotReady], [false, true], true),
            ([inputNotReady, inputNotReady], [false, true], false),
            ([format, format], [false, true], false),
            ([unrelated], [false], false),
            ([unavailable], [false], false),
            ([unrelatedInput], [false], false),
        ] as [([NSError], [Bool], Bool)] {
            var attempts: [Bool] = []
            do {
                let value = try await DictationCaptureStart.run { fallback in
                    attempts.append(fallback)
                    if attempts.count <= failures.count { throw failures[attempts.count - 1] }
                    return 42
                }
                precondition(success && value == 42)
            } catch {
                precondition(!success && (error as NSError) == failures.last)
            }
            precondition(attempts == expected, "Unexpected attempts: \(attempts)")
        }
        var polls = 0
        var waits: [Int] = []
        let ready = try await DictationCaptureStart.waitForInput(check: {}, sleep: { waits.append($0) }) { 42 }
        precondition(ready == 42 && waits.isEmpty)
        let input = try await DictationCaptureStart.waitForInput(check: {}, sleep: { waits.append($0) }) {
            polls += 1
            return polls == 3 ? 42 : nil
        }
        precondition(input == 42 && polls == 3 && waits == [50, 100])
        polls = 0; waits = []
        do {
            let _: Int = try await DictationCaptureStart.waitForInput(check: {}, sleep: { waits.append($0) }) {
                polls += 1; return nil
            }
            preconditionFailure("Unavailable input must not succeed")
        } catch { precondition((error as NSError).domain == "DictationEngine" && (error as NSError).code == 1) }
        precondition(polls == 5 && waits == [50, 100, 150, 200])
        polls = 0
        do {
            let _: Int = try await DictationCaptureStart.waitForInput(check: {
                if polls > 0 { throw CancellationError() }
            }, sleep: { _ in }) { polls += 1; return nil }
            preconditionFailure("Cancelled input must not succeed")
        } catch { precondition(error is CancellationError && polls == 1) }
        print("13 capture-start cases passed")
    }
}
