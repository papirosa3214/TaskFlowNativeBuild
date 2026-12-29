import Foundation

/// Эксклюзивное владение общим AVAudioSession на время голосового звонка.
/// Директива LiveKit живёт отдельно от SwiftUI-представления и снимается
/// только тем звонком, который её приобрёл.
@MainActor
final class SecretaryVoiceAudioLifetime {
    static let shared = SecretaryVoiceAudioLifetime()

    private(set) var callID: UUID?
    private var release: (() -> Void)?
    var isOwned: Bool { callID != nil }

    enum Failure: LocalizedError {
        case busy
        var errorDescription: String? { "Предыдущий разговор ещё завершает аудиосессию" }
    }

    func begin(_ id: UUID, prepare: () -> Void, acquire: () throws -> (() -> Void)) throws {
        guard callID == nil else { throw Failure.busy }
        callID = id
        do {
            prepare()
            release = try acquire()
        } catch {
            callID = nil
            throw error
        }
    }

    func end(_ id: UUID) {
        guard callID == id else { return }
        let relinquish = release
        release = nil
        relinquish?()
        callID = nil
    }
}
