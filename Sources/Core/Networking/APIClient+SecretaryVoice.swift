import Foundation

/// Ответ `POST /api/secretary/voice-token` (Задача 1 плана Супер Помощник владельца) —
/// параметры комнаты LiveKit для голосового разговора с Помощником владельца.
public struct SecretaryVoiceToken: Decodable, Sendable {
    public let url: String
    public let token: String
    public let room: String
}

/// Голоса Gemini Live для Помощника владельца. Список закрытый и совпадает с серверным
/// (`secretary-voice.ts`) и воркером: незнакомое имя Gemini молча подменяет
/// голосом по умолчанию.
public enum SecretaryVoice: String, CaseIterable, Identifiable, Sendable {
    case puck = "Puck", charon = "Charon", fenrir = "Fenrir", orus = "Orus"
    case kore = "Kore", aoede = "Aoede", leda = "Leda", zephyr = "Zephyr"

    public static let storageKey = "secretary.voice"
    public static let `default` = SecretaryVoice.puck

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .puck, .charon, .fenrir, .orus: "\(rawValue) · мужской"
        case .kore, .aoede, .leda, .zephyr: "\(rawValue) · женский"
        }
    }

    /// Образец «Привет! Я твой Помощник владельца. Чем помочь?» этим голосом — записан
    /// один раз через Gemini Live, лежит в бандле (`Resources/SecretaryVoices`).
    public var sampleURL: URL? {
        Bundle.main.url(forResource: "secretary-voice-\(rawValue.lowercased())", withExtension: "m4a")
    }

    public static var current: SecretaryVoice {
        UserDefaults.standard.string(forKey: storageKey).flatMap(SecretaryVoice.init(rawValue:)) ?? .default
    }
}

public extension APIClient {
    /// Голос уходит в атрибуты участника внутри подписанного токена — воркер
    /// читает его при входе владельца в комнату.
    func secretaryVoiceToken(voice: SecretaryVoice, chatID: String, mode: SecretaryVoiceMode = .standard) async throws -> SecretaryVoiceToken {
        try await request(.post, "/secretary/voice-token", body: mode.requestFields(voice: voice.rawValue, chatID: chatID))
    }

    /// Явный отбой фиксирует окончание; сохранение текста завершает серверный воркер.
    func endSecretaryVoiceCall(roomID: String) async throws {
        let allowed = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))
        guard let id = roomID.addingPercentEncoding(withAllowedCharacters: allowed) else { return }
        try await requestVoid(.post, "/secretary/voice-calls/\(id)/end")
    }
}

private struct SecretaryVisionAck: Decodable { let ok: Bool }
public extension APIClient {
    func startSecretaryVision(chatID: String) async throws -> SecretaryVisionToken {
        try await request(.post, "/secretary/vision/start", body: ["chat_id": chatID], timeout: 10, caching: false)
    }
    func heartbeatSecretaryVision(chatID: String, room: String) async throws {
        let _: SecretaryVisionAck = try await request(.post, "/secretary/vision/heartbeat", body: ["chat_id": chatID, "room": room], timeout: 8, caching: false)
    }
    func stopSecretaryVision(chatID: String, room: String) async throws {
        let _: SecretaryVisionAck = try await request(.post, "/secretary/vision/stop", body: ["chat_id": chatID, "room": room], timeout: 8, caching: false)
    }
}

private struct SecretaryPoseUpload: Encodable {
    let chat_id: String
    let room: String
    let pose: SecretaryPoseFrame
}
extension APIClient {
    func putSecretaryPose(chatID: String, room: String, pose: SecretaryPoseFrame) async throws {
        let _: SecretaryVisionAck = try await request(.post, "/secretary/vision/pose", body: SecretaryPoseUpload(chat_id: chatID, room: room, pose: pose), timeout: 5, caching: false)
    }
}
