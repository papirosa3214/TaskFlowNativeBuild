import AVFoundation
import Foundation
import Observation

@MainActor
@Observable
final class VoicePlayer: NSObject, AVAudioPlayerDelegate {
    private(set) var playingURL: URL?
    private var player: AVAudioPlayer?
    private var ownsAudioSession = false
    private static weak var activePlayer: VoicePlayer?

    private enum PlaybackFailure: LocalizedError {
        case callActive, cannotPlay
        var errorDescription: String? {
            switch self {
            case .callActive: "Завершите голосовой разговор перед воспроизведением"
            case .cannotPlay: "Не удалось запустить воспроизведение"
            }
        }
    }

    /// The call acquires its own LiveKit audio requirement after this cleanup.
    static func stopActivePlayback() {
        activePlayer?.stop()
    }

    func toggle(url: URL) throws {
        if playingURL == url {
            stop()
            return
        }
        guard !SecretaryVoiceAudioLifetime.shared.isOwned else { throw PlaybackFailure.callActive }
        Self.stopActivePlayback()
        stop()
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)
            ownsAudioSession = true
            let player = try AVAudioPlayer(contentsOf: url)
            self.player = player
            player.delegate = self
            guard player.play() else { throw PlaybackFailure.cannotPlay }
            playingURL = url
            Self.activePlayer = self
        } catch {
            stop()
            throw error
        }
    }

    func stop() {
        player?.stop()
        player = nil
        playingURL = nil
        if Self.activePlayer === self { Self.activePlayer = nil }
        // Navigation runs stop() even for a player that never acquired audio.
        // Never disable another owner’s AVAudioSession (especially LiveKit).
        guard ownsAudioSession else { return }
        ownsAudioSession = false
        guard !SecretaryVoiceAudioLifetime.shared.isOwned else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let identity = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            guard let self, self.player.map(ObjectIdentifier.init) == identity else { return }
            self.stop()
        }
    }
}
