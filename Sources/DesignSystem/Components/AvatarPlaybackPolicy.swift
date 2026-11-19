/// Единый предикат воспроизведения. Статичный список не занимает видеобюджет.
enum AvatarPlaybackPolicy {
    static func shouldPlay(settingEnabled: Bool, liveTurn: Bool, allowed: Bool, hasLoop: Bool) -> Bool {
        allowed && (settingEnabled || liveTurn) && hasLoop
    }
}
