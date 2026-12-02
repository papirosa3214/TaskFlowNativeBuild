import Foundation
import Observation

/// Оригинал и версия определяются сервером. Черновик живёт только до закрытия редактора.
@MainActor
@Observable
final class KnowledgeDocumentEditorViewModel {
    private(set) var document: ApiKnowledgeDocumentBody?
    var draft = ""
    private(set) var isEditing = false
    private(set) var isLoading = false
    private(set) var isSaving = false
    private(set) var errorMessage: String?
    private let fetch: () async throws -> ApiKnowledgeDocumentBody
    private let replace: (String, String) async throws -> ApiKnowledgeDocumentBody

    init(fetch: @escaping () async throws -> ApiKnowledgeDocumentBody,
         replace: @escaping (String, String) async throws -> ApiKnowledgeDocumentBody) {
        self.fetch = fetch
        self.replace = replace
    }
    var canEdit: Bool { document?.editable == true && document?.sourceText != nil && document?.revision != nil }
    var hasChanges: Bool { draft != document?.sourceText }

    func load() async {
        isLoading = true
        defer { isLoading = false }
        do { document = try await fetch(); errorMessage = nil }
        catch { errorMessage = error.localizedDescription }
    }
    func beginEditing() {
        guard canEdit, !isSaving else { return }
        draft = document?.sourceText ?? ""
        isEditing = true
        errorMessage = nil
    }
    func cancelEditing() {
        guard !isSaving else { return }
        draft = document?.sourceText ?? ""
        isEditing = false
        errorMessage = nil
    }
    func save() async {
        guard isEditing, canEdit, !isSaving, let revision = document?.revision else { return }
        isSaving = true
        defer { isSaving = false }
        let snapshot = draft
        do {
            document = try await replace(snapshot, revision)
            isEditing = draft != snapshot
            errorMessage = nil
        } catch { errorMessage = error.localizedDescription }
    }
}
