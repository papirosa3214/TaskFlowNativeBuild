import Foundation

// Compile with the DictationCaptureStart enum extracted from DictationEngine.swift.
@main
struct DictationStartStand {
    static func main() throws {
        let format = NSError(domain: "com.apple.coreaudio.avfaudio", code: -10868)
        let osStatusFormat = NSError(domain: NSOSStatusErrorDomain, code: -10868)
        let unrelated = NSError(domain: "Other", code: -10868)
        let unavailable = NSError(domain: "com.apple.coreaudio.avfaudio", code: -50)

        for (failures, expected, success) in [
            ([], [false], true),
            ([format], [false, true], true),
            ([osStatusFormat], [false, true], true),
            ([format, format], [false, true], false),
            ([unrelated], [false], false),
            ([unavailable], [false], false),
        ] as [([NSError], [Bool], Bool)] {
            var attempts: [Bool] = []
            let result = Result {
                try DictationCaptureStart.run { fallback in
                    attempts.append(fallback)
                    if attempts.count <= failures.count { throw failures[attempts.count - 1] }
                    return 42
                }
            }
            precondition(attempts == expected, "Unexpected attempts: \(attempts)")
            switch result {
            case .success(let value): precondition(success && value == 42)
            case .failure(let error): precondition(!success && (error as NSError) == failures.last)
            }
        }
        print("6 capture-start cases passed")
    }
}
