#!/usr/bin/env python3
"""Exercise the actual VoicePlayer with simulated AVFoundation boundaries on macOS."""
from pathlib import Path
import tempfile, subprocess

root = Path(__file__).resolve().parents[1]
source = (root / "VoiceMessageLab/Audio/VoicePlayer.swift").read_text().replace("import AVFoundation\n", "")
lease = (root / "Sources/Core/Speech/SecretaryVoiceAudioLifetime.swift").read_text()
harness = r'''
import Foundation
protocol AVAudioPlayerDelegate: AnyObject {}
final class AVAudioSession {
    static let session = AVAudioSession()
    static func sharedInstance() -> AVAudioSession { session }
    var active = false
    var deactivations = 0
    var categories = 0
    enum Category { case playback }
    enum Mode { case `default` }
    struct Options: OptionSet {
        let rawValue: Int
        static let notifyOthersOnDeactivation = Self(rawValue: 1)
    }
    func setCategory(_ category: Category, mode: Mode) throws { categories += 1 }
    func setActive(_ value: Bool, options: Options = []) throws {
        if !value { deactivations += 1 }
        active = value
    }
}
final class AVAudioPlayer {
    static var latest: AVAudioPlayer?
    static var failDecode = false
    static var playSucceeds = true
    weak var delegate: AVAudioPlayerDelegate?
    init(contentsOf url: URL) throws {
        if Self.failDecode { throw NSError(domain: "decode", code: 1) }
        Self.latest = self
    }
    @discardableResult func play() -> Bool { Self.playSucceeds }
    func stop() {}
}

__LEASE__
__PLAYER__

@main struct Regression {
    @MainActor static func main() async throws {
        let session = AVAudioSession.session
        var failures = 0
        func check(_ name: String, _ ok: Bool) {
            print("\(ok ? "PASS" : "FAIL") \(name)")
            if !ok { failures += 1 }
        }
        let url = URL(fileURLWithPath: "/sample-a.m4a")
        let other = URL(fileURLWithPath: "/sample-b.m4a")
        let call = UUID()
        let chat = VoicePlayer()
        session.active = true
        try SecretaryVoiceAudioLifetime.shared.begin(call, prepare: {}, acquire: { {} })
        let before = session.deactivations
        chat.stop() // ChatV1ChatScreen.onDisappear, even without playback.
        check("leaving idle chat preserves live call audio", session.active && session.deactivations == before)
        let beforeCategory = session.categories
        do { try chat.toggle(url: url); check("playback during call rejected", false) }
        catch { check("playback during call rejected", session.categories == beforeCategory && chat.playingURL == nil) }
        chat.stop()
        check("repeated navigation cleanup preserves call", session.active && session.deactivations == before)
        SecretaryVoiceAudioLifetime.shared.end(call)

        try chat.toggle(url: url)
        check("ordinary playback works after call", session.active && chat.playingURL == url)
        let previous = AVAudioPlayer.latest!
        try chat.toggle(url: other)
        chat.audioPlayerDidFinishPlaying(previous, successfully: true)
        for _ in 0..<20 { await Task.yield() }
        check("old playback callback cannot stop new playback", chat.playingURL == other && session.active)
        chat.stop()
        check("owned playback releases its session", !session.active && chat.playingURL == nil)
        let releases = session.deactivations
        chat.stop()
        check("idle cleanup is idempotent", session.deactivations == releases)
        AVAudioPlayer.failDecode = true
        do { try chat.toggle(url: url); check("decode failure is reported", false) }
        catch { check("decode failure releases activated playback session", !session.active && chat.playingURL == nil) }
        AVAudioPlayer.failDecode = false
        AVAudioPlayer.playSucceeds = false
        do { try chat.toggle(url: url); check("failed play is reported", false) }
        catch { check("failed play releases activated playback session", !session.active && chat.playingURL == nil) }
        AVAudioPlayer.playSucceeds = true
        try chat.toggle(url: url)
        let nextCall = UUID()
        try SecretaryVoiceAudioLifetime.shared.begin(nextCall, prepare: {
            VoicePlayer.stopActivePlayback()
        }, acquire: { session.active = true; return {} })
        check("starting call stops old clip without disabling call audio", chat.playingURL == nil && session.active)
        chat.stop()
        check("leaving originating chat after clip-to-call handoff keeps audio", session.active)
        SecretaryVoiceAudioLifetime.shared.end(nextCall)
        exit(failures == 0 ? 0 : 1)
    }
}
'''.replace("__LEASE__", lease).replace("__PLAYER__", source)
with tempfile.TemporaryDirectory(prefix="voice-player-isolation-") as temp:
    swift = Path(temp) / "Regression.swift"
    binary = Path(temp) / "test"
    swift.write_text(harness)
    subprocess.run(["swiftc", "-parse-as-library", str(swift), "-o", str(binary)], check=True)
    raise SystemExit(subprocess.run([str(binary)]).returncode)
