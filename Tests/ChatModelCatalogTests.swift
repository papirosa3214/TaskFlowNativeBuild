import Foundation
import XCTest
@testable import TaskFlow

/// Каталог описаний моделей и порядок показа (LOCK-CHAT-MODEL-PICKER-20261029).
final class ChatModelCatalogTests: XCTestCase {
    private func option(_ id: String, _ title: String) -> RoleModelOption {
        RoleModelOption(id: id, title: title, provider: "anthropic", modelID: id, contextWindow: nil)
    }

    func testFreeVariantsHaveAnExplicitFreeMarker() {
        XCTAssertTrue(ChatModelCatalog.isFree("opencode/beam-free"))
        XCTAssertTrue(ChatModelCatalog.isFree("opencode/glm-5.3-flash-free"))
        XCTAssertTrue(ChatModelCatalog.isFree("openrouter/vendor/model:free"))
        XCTAssertFalse(ChatModelCatalog.isFree("opencode/beam"))
        XCTAssertFalse(ChatModelCatalog.isFree("openai/free-text-model"))
        XCTAssertFalse(ChatModelCatalog.isFree("ollama/local-free"))
    }

    func testFavoritesComeFirstThenAlphabetical() {
        let models = [
            option("anthropic/claude-sonnet-5", "Sonnet 5"),
            option("anthropic/claude-haiku-5-5", "Haiku 5.5"),
            option("anthropic/claude-opus-5", "Opus 5")
        ]
        let ordered = ChatModelCatalog.ordered(models, favorites: ["anthropic/claude-opus-5"])
        XCTAssertEqual(ordered.map(\.id), ["anthropic/claude-opus-5", "anthropic/claude-haiku-5-5", "anthropic/claude-sonnet-5"])
    }

    func testWithoutFavoritesOrderIsAlphabetical() {
        let models = [
            option("anthropic/claude-sonnet-5", "Sonnet 5"),
            option("anthropic/claude-haiku-5-5", "Haiku 5.5")
        ]
        let ordered = ChatModelCatalog.ordered(models, favorites: [])
        XCTAssertEqual(ordered.map(\.id), ["anthropic/claude-haiku-5-5", "anthropic/claude-sonnet-5"])
    }

    func testKnownModelHasOwnDescription() {
        let profile = ChatModelCatalog.profile(for: "anthropic/claude-opus-5")
        XCTAssertEqual(profile.kind, .advanced)
        XCTAssertFalse(profile.summary.isEmpty)
    }

    func testFamilyDescribesOtherVersionsOfSameModel() {
        // Версии той же модели характер не меняют — описание по семейству.
        let known = ChatModelCatalog.profile(for: "anthropic/claude-opus-5")
        let sibling = ChatModelCatalog.profile(for: "anthropic/claude-opus-4-8")
        XCTAssertEqual(known.kind, sibling.kind)
    }

    func testCodingModelsAreMarkedSpecialized() {
        XCTAssertEqual(ChatModelCatalog.profile(for: "openai-codex/gpt-5.3-codex-spark").kind, .specialized)
        XCTAssertEqual(ChatModelCatalog.profile(for: "kimi-coding/k3").kind, .specialized)
    }

    func testCheapAndFastModelsAreLightweight() {
        XCTAssertEqual(ChatModelCatalog.profile(for: "anthropic/claude-haiku-5-5").kind, .lightweight)
        XCTAssertEqual(ChatModelCatalog.profile(for: "openai-codex/gpt-6-luna").kind, .lightweight)
    }

    /// Столбики в списке моделей: дешёвые — 1, дорогие — 4 (владелец 03.11.2026).
    func testCostLevelFollowsKind() {
        XCTAssertEqual(ChatModelCatalog.profile(for: "anthropic/claude-haiku-5-5").costLevel, 1)
        XCTAssertEqual(ChatModelCatalog.profile(for: "openai-codex/gpt-5.3-codex-spark").costLevel, 2)
        XCTAssertEqual(ChatModelCatalog.profile(for: "anthropic/claude-sonnet-5").costLevel, 3)
        XCTAssertEqual(ChatModelCatalog.profile(for: "anthropic/claude-opus-5").costLevel, 4)
        XCTAssertEqual(
            ChatModelCatalog.profile(for: "anthropic/claude-haiku-5-5").costAccessibilityLabel,
            "Стоимость: низкая")
        XCTAssertEqual(
            ChatModelCatalog.profile(for: "anthropic/claude-opus-5").costAccessibilityLabel,
            "Стоимость: высокая")
    }

    func testUnknownModelWithoutFamilyHasNoProfile() {
        XCTAssertFalse(ChatModelCatalog.hasProfile(for: "some-provider/some-model-42"))
    }

    /// Актуализация 21.12.2026: у каждой модели, которую отдаёт сервер, свои
    /// «палочки» — по классу модели, а не одинаковые у всех и не скрытые.
    func testEveryProviderModelShownByServerHasOwnBars() {
        let expected: [(String, Int)] = [
            ("minimax/MiniMax-M2", 1), ("minimax/MiniMax-M2.1", 1), ("minimax/MiniMax-M2.5", 1),
            ("minimax/MiniMax-M2.5-highspeed", 1), ("minimax/MiniMax-M2.7", 1),
            ("minimax/MiniMax-M2.7-highspeed", 1), ("minimax/MiniMax-M3", 3),
            ("minimax/MiniMax-M3.1-Flash", 1), ("minimax/MiniMax-M4", 4),
            ("minimax/MiniMax-M4-Highspeed", 4), ("minimax/DeepSeek-Flash", 1),
            ("opencode-go/claude-haiku-5-5", 1), ("opencode-go/kimi-k3", 4),
            ("opencode-go/kimi-k3.1-pro", 4), ("opencode-go/grok-4.7", 4),
            ("opencode-go/qwen4-max", 4), ("opencode-go/qwen3.8-max", 4),
            ("opencode-go/gemini-4-argon", 4), ("opencode-go/glm-5.3", 3),
            ("opencode-go/glm-5.3-flash", 1), ("opencode-go/deepseek-v4-pro", 3),
            ("opencode-go/deepseek-v4.1-flash", 1), ("opencode-go/mimo-v2.6-pro", 3),
            ("opencode-go/mimo-v2.6-flash", 1), ("opencode-go/hy4", 3),
            ("opencode-go/qwen3.7-plus", 3), ("opencode-go/qwen3.8-flash", 1),
            ("opencode-go/iceman-contributor-free", 1), ("opencode-go/minimax-m3", 3),
            ("opencode-go/minimax-m3.1-flash", 1), ("opencode-go/gpt-5.6-luna", 1),
            ("opencode-go/gpt-6-luna", 1),
            ("xai/grok-4.3", 3), ("xai/grok-4.5", 3), ("xai/grok-4.6", 4), ("xai/grok-4.7", 4),
            ("openai-codex/gpt-6.1-terra", 3), ("openai-codex/gpt-6.2-sol", 3),
            ("openai-codex/gpt-6.2-astra", 4),
            ("modelgo/claude-opus-5", 4), ("modelgo/claude-fable-5.2", 4),
            ("modelgo/claude-sonnet-5.5", 3), ("modelgo/gpt-5.3-codex", 2),
            ("modelgo/gpt-5.4-pro", 4), ("modelgo/gpt-5.6-luna", 1),
            ("modelgo/glm-5.3-flash", 1), ("modelgo/glm-5.3-prime", 4),
            ("modelgo/gemini-4-argon", 4), ("modelgo/gemini-3.5-flash-lite", 1),
            ("modelgo/deepseek-v4-pro", 3), ("modelgo/kimi-k3.1-pro-highspeed", 4),
            ("modelgo/kimi-k2.7-code", 2), ("modelgo/minimax-m3", 3),
            ("modelgo/qwen4-max", 4), ("modelgo/step-5-preview", 3)
        ]
        for (id, level) in expected {
            XCTAssertTrue(ChatModelCatalog.hasProfile(for: id), "нет своего профиля: \(id)")
            XCTAssertEqual(ChatModelCatalog.profile(for: id).costLevel, level, "палочки \(id)")
        }
        // Модель без профиля всё равно получает шкалу: общий баланс, 3.
        XCTAssertEqual(ChatModelCatalog.profile(for: "some-provider/some-model-42").costLevel, 3)
    }

    func testEveryKnownModelHasNonEmptySummary() {
        for id in ["anthropic/claude-opus-5", "anthropic/claude-sonnet-5-5", "anthropic/claude-haiku-4-5",
                   "anthropic/claude-fable-5-1", "openai-codex/gpt-6-astra", "openai-codex/gpt-6-luna",
                   "minimax/MiniMax-M3", "kimi-coding/k3"] {
            let profile = ChatModelCatalog.profile(for: id)
            XCTAssertFalse(profile.summary.isEmpty, "у модели \(id) пустое описание")
        }
    }
}
