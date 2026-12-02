import Foundation
import Observation

/// Отдельное UI-состояние журнала: ошибки поиска памяти не стирают ошибки выгрузки.
@MainActor
@Observable
final class MemoryEssenceViewModel {
    private(set) var chats: [MemoryEssenceChat] = []
    private(set) var isLoading = true
    private(set) var hasLoaded = false
    private(set) var exportingChatId: String?
    private(set) var errorMessage: String?
    private let fetch: () async throws -> MemoryEssenceEnvelope
    private let send: (String) async throws -> MemoryEssenceExportResult

    init(fetch: @escaping () async throws -> MemoryEssenceEnvelope,
         send: @escaping (String) async throws -> MemoryEssenceExportResult) {
        self.fetch = fetch
        self.send = send
    }

    func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            chats = try await fetch().chats
            hasLoaded = true
            errorMessage = nil
        } catch { errorMessage = error.localizedDescription }
    }

    func export(chatId: String) async {
        guard exportingChatId == nil else { return }
        exportingChatId = chatId
        defer { exportingChatId = nil }
        do {
            let result = try await send(chatId)
            await load()
            if result.failed > 0 {
                let warning = "Не удалось выгрузить записей: \(result.failed). Повторите выгрузку."
                errorMessage = [warning, errorMessage].compactMap { $0 }.joined(separator: " ")
            }
        } catch { errorMessage = error.localizedDescription }
    }
}
