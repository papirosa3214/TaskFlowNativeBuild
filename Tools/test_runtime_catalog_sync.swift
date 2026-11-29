import Foundation

/// Host-тест правила владельца 29.11.2026: список моделей и провайдеров —
/// серверный, клиент своего перечня не держит; экран обновляется только
/// когда серверный список отличается от показанного.
/// Компилируется вместе с `Sources/Core/Models/RuntimeModels.swift`, без симулятора.
@main
struct RuntimeCatalogSyncHostTests {
    static var failures = 0

    static func expect(_ ok: Bool, _ message: String) {
        if !ok { failures += 1; print("FAIL \(message)") }
    }

    static func model(_ provider: String, _ id: String, name: String? = nil, available: Bool = true) -> RuntimeModel {
        RuntimeModel(id: id, provider: provider, runtimeID: "runtime:pi", available: available,
                     name: name, contextWindow: nil, maxTokens: nil, thinking: nil, images: nil)
    }

    static func provider(_ id: String, _ name: String, _ status: ProviderStatus, auth: ProviderAuthMethod? = nil) -> RuntimeProvider {
        RuntimeProvider(id: id, name: name, status: status, authType: auth, authMethods: [])
    }

    static func main() {
        // 1. Кастомный провайдер владельца не отсекается клиентом.
        let custom = model("modelgo", "claude-opus-5", name: "Claude Opus 5")
        expect(custom.isSelectable, "модель кастомного провайдера должна быть доступна для выбора")
        expect(custom.routeRef == "modelgo/claude-opus-5", "запись в маршрут — провайдер/id, получено \(custom.routeRef)")

        // 2. Недоступная модель сервера остаётся недоступной: решает сервер, не клиент.
        expect(!model("modelgo", "x", available: false).isSelectable, "недоступная модель не выбирается")
        expect(model("any-new-provider", "y").isSelectable, "любой провайдер из каталога сервера выбирается без списка в клиенте")

        // 3. Совпавший каталог не считается изменением — экран не перерисовывается.
        let a = [model("opencode-go", "beam-free"), custom]
        let b = [custom, model("opencode-go", "beam-free")]
        expect(!RuntimeCatalogSync.changed(a, to: b), "тот же каталог в другом порядке — не изменение")
        expect(!RuntimeCatalogSync.changed(a, to: a), "тот же каталог — не изменение")

        // 4. Изменился состав, имя или доступность — обновляем.
        expect(RuntimeCatalogSync.changed(a, to: a + [model("xai", "grok-5")]), "новая модель — изменение")
        expect(RuntimeCatalogSync.changed(a, to: [model("opencode-go", "beam-free"), custom, model("modelgo", "new")]), "добавленный провайдер — изменение")
        expect(RuntimeCatalogSync.changed(a, to: [model("opencode-go", "beam-free"), model("modelgo", "claude-opus-5", name: "Claude Opus 5.1")]), "переименование модели — изменение")
        expect(RuntimeCatalogSync.changed(a, to: [model("modelgo", "claude-opus-5", available: false), model("opencode-go", "beam-free")]), "смена доступности — изменение")
        expect(RuntimeCatalogSync.changed([], to: a), "пустой кэш и непустой сервер — изменение")

        // 5. Список провайдеров сверяется так же.
        let p1 = [provider("openai-codex", "ChatGPT", .connected, auth: .oauth)]
        expect(!RuntimeCatalogSync.changedProviders(p1, to: p1), "те же провайдеры — не изменение")
        expect(RuntimeCatalogSync.changedProviders(p1, to: [provider("openai-codex", "ChatGPT", .expired, auth: .oauth)]), "истёкший токен — изменение")
        expect(RuntimeCatalogSync.changedProviders(p1, to: p1 + [provider("modelgo", "ModelGo", .connected, auth: .apiKey)]), "подключённый кастомный провайдер — изменение")

        if failures == 0 {
            print("PASS runtime catalog sync")
            exit(0)
        }
        print("FAILED \(failures)")
        exit(1)
    }
}
