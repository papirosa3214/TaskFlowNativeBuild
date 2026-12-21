import Foundation

// Стенд: форма `RoleModelOption` приложения (`Sources/Core/Models/ChatComposerControls.swift`),
// нужная каталогу. Проверяется настоящий `Sources/Core/Models/ChatModelCatalog.swift`.
public struct RoleModelOption: Equatable {
    public let id: String
    public let title: String
    public init(id: String, title: String) { self.id = id; self.title = title }
}

@main
struct ChatModelCatalogStand {
    static func check(_ id: String, _ kind: ModelProfile.Kind, _ level: Int) {
        precondition(ChatModelCatalog.hasProfile(for: id), "нет точного профиля: \(id)")
        let profile = ChatModelCatalog.profile(for: id)
        precondition(profile.kind == kind, "класс \(id): \(profile.kind) != \(kind)")
        precondition(profile.costLevel == level, "палочки \(id): \(profile.costLevel) != \(level)")
        precondition(!profile.summary.isEmpty, "пустое описание: \(id)")
    }

    static func main() {
        // MiniMax: все модели, что отдаёт сервер.
        check("minimax/MiniMax-M2", .lightweight, 1)
        check("minimax/MiniMax-M2.1", .lightweight, 1)
        check("minimax/MiniMax-M2.5", .lightweight, 1)
        check("minimax/MiniMax-M2.5-highspeed", .lightweight, 1)
        check("minimax/MiniMax-M2.7", .lightweight, 1)
        check("minimax/MiniMax-M2.7-highspeed", .lightweight, 1)
        check("minimax/MiniMax-M3", .balanced, 3)
        check("minimax/MiniMax-M3.1-Flash", .lightweight, 1)
        check("minimax/MiniMax-M4", .advanced, 4)
        check("minimax/MiniMax-M4-Highspeed", .advanced, 4)
        check("minimax/DeepSeek-Flash", .lightweight, 1)

        // OpenCode Go.
        check("opencode-go/claude-haiku-5-5", .lightweight, 1)
        check("opencode-go/kimi-k3", .advanced, 4)
        check("opencode-go/kimi-k3.1-pro", .advanced, 4)
        check("opencode-go/grok-4.7", .advanced, 4)
        check("opencode-go/qwen4-max", .advanced, 4)
        check("opencode-go/qwen3.8-max", .advanced, 4)
        check("opencode-go/gemini-4-argon", .advanced, 4)
        check("opencode-go/glm-5.3", .balanced, 3)
        check("opencode-go/glm-5.3-flash", .lightweight, 1)
        check("opencode-go/deepseek-v4-pro", .balanced, 3)
        check("opencode-go/deepseek-v4.1-flash", .lightweight, 1)
        check("opencode-go/mimo-v2.6-pro", .balanced, 3)
        check("opencode-go/mimo-v2.6-flash", .lightweight, 1)
        check("opencode-go/hy4", .balanced, 3)
        check("opencode-go/qwen3.7-plus", .balanced, 3)
        check("opencode-go/qwen3.8-flash", .lightweight, 1)
        check("opencode-go/iceman-contributor-free", .lightweight, 1)
        check("opencode-go/minimax-m3", .balanced, 3)
        check("opencode-go/minimax-m3.1-flash", .lightweight, 1)
        check("opencode-go/gpt-5.6-luna", .lightweight, 1)
        check("opencode-go/gpt-6-luna", .lightweight, 1)

        // xAI.
        check("xai/grok-4.3", .balanced, 3)
        check("xai/grok-4.5", .balanced, 3)
        check("xai/grok-4.6", .advanced, 4)
        check("xai/grok-4.7", .advanced, 4)

        // OpenAI Codex (новые семейства — без догадки по умолчанию).
        check("openai-codex/gpt-6.1-terra", .balanced, 3)
        check("openai-codex/gpt-6.2-sol", .balanced, 3)
        check("openai-codex/gpt-6.2-astra", .advanced, 4)
        check("openai-codex/gpt-5.6-sol", .balanced, 3)

        // modelgo.
        check("modelgo/claude-opus-5", .advanced, 4)
        check("modelgo/claude-fable-5.2", .advanced, 4)
        check("modelgo/claude-sonnet-5.5", .balanced, 3)
        check("modelgo/gpt-5.3-codex", .specialized, 2)
        check("modelgo/gpt-5.4-pro", .advanced, 4)
        check("modelgo/gpt-5.6-luna", .lightweight, 1)
        check("modelgo/glm-5.3-flash", .lightweight, 1)
        check("modelgo/glm-5.3-prime", .advanced, 4)
        check("modelgo/gemini-4-argon", .advanced, 4)
        check("modelgo/gemini-3.5-flash-lite", .lightweight, 1)
        check("modelgo/deepseek-v4-pro", .balanced, 3)
        check("modelgo/kimi-k3.1-pro-highspeed", .advanced, 4)
        check("modelgo/kimi-k2.7-code", .specialized, 2)
        check("modelgo/minimax-m3", .balanced, 3)
        check("modelgo/qwen4-max", .advanced, 4)
        check("modelgo/step-5-preview", .balanced, 3)

        // Неизвестная модель не остаётся без палочек: общий баланс — 3.
        let unknown = ChatModelCatalog.profile(for: "some-provider/some-model-42")
        precondition(unknown.costLevel == 3)
        precondition(!ChatModelCatalog.hasProfile(for: "some-provider/some-model-42"))

        // Все id, что приходят с сервера 21.12.2026, имеют свой профиль.
        let serverIds = [
            "minimax/MiniMax-M2.7", "minimax/MiniMax-M2.7-highspeed", "minimax/MiniMax-M3",
            "minimax/MiniMax-M3.1-Flash", "minimax/MiniMax-M2", "minimax/MiniMax-M2.1",
            "minimax/MiniMax-M2.5", "minimax/MiniMax-M2.5-highspeed", "minimax/MiniMax-M4",
            "minimax/MiniMax-M4-Highspeed", "minimax/DeepSeek-Flash"
        ]
        for id in serverIds { precondition(ChatModelCatalog.hasProfile(for: id), id) }

        print("PASS: каталог моделей — у каждой строки свои палочки")
    }
}
