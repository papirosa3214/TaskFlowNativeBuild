import Foundation

/// Провайдер озвучки из каталога сервера (`GET /api/speech/providers`).
/// Клиент каталог не хардкодит: список, доступность и голоса приходят с 110
/// (правило «каталог только с сервера», коммит 39c19316).
public struct SpeechProvider: Decodable, Identifiable, Sendable {
    public let id: String
    public let title: String
    /// `local` — синтез iPhone, `server` — локальный движок на .110, `cloud` — внешний провайдер.
    public let kind: String
    public let available: Bool
    public let detail: String
    public let voices: [String]
    public let defaultVoice: String?

    enum CodingKeys: String, CodingKey {
        case id, title, kind, available, detail, voices
        case defaultVoice = "default_voice"
    }

    public var isLocal: Bool { kind == "local" }
}

public struct SpeechProvidersResponse: Decodable, Sendable {
    public let providers: [SpeechProvider]
}

private struct SpeechTTSRequest: Encodable {
    let text: String
    let provider: String
    let voice: String?
}

public extension APIClient {
    /// Каталог TTS: локальные голоса устройства и облачные провайдеры с 110.
    func speechProviders() async throws -> [SpeechProvider] {
        let response: SpeechProvidersResponse = try await request(.get, "/speech/providers")
        return response.providers
    }

    /// Серверный синтез: готовый WAV локального движка либо аудио облачного провайдера.
    func speechAudio(text: String, provider: String, voice: String?) async throws -> Data {
        let (data, _) = try await requestRaw(
            .post,
            "/speech/tts",
            body: SpeechTTSRequest(text: text, provider: provider, voice: voice),
            timeout: 30
        )
        return data
    }
}
