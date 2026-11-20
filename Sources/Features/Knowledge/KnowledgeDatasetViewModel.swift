import Foundation
import Observation

/// Документы одного датасета: что лежит, что разбирается, что сорвалось.
///
/// Загрузка и разбор — серверные: телефон отправляет байты, а ход разбора
/// спрашивает у сервера (`run`: DONE / RUNNING / FAIL). Своего состояния
/// индекса на телефоне нет — иначе «загрузил, а в поиске нет» объяснить нечем.
@MainActor
@Observable
public final class KnowledgeDatasetViewModel {
    private let api = APIClient()
    private let datasetId: String

    public private(set) var documents: [ApiKnowledgeDocument] = []
    /// Сколько документов в наборе всего — сервер отдаёт страницами по 50.
    public private(set) var total = 0
    public private(set) var isLoadingMore = false
    private var loadedPages = 1
    private let pageSize = 50
    public var hasMore: Bool { documents.count < total }
    /// Сортировка и фильтры считает сервер; смена вида начинает список с первой страницы.
    public private(set) var view = KnowledgeDocumentView()
    public private(set) var projects: [KnowledgeProjectCount] = []

    public func setView(_ newView: KnowledgeDocumentView) async {
        guard newView != view else { return }
        view = newView
        loadedPages = 1
        await load()
    }
    /// Ход разбора по `ragflow_id` — только для документов в работе.
    public private(set) var statuses: [String: KnowledgeDocumentStatus] = [:]
    public private(set) var isLoading = false
    public private(set) var isUploading = false
    public private(set) var errorMessage: String?
    public var uploadMessage: String?

    /// Поиск внутри датасета: владелец проваливается сюда именно чтобы
    /// искать не везде, а по этой теме.
    public private(set) var isSearching = false
    /// Какой запрос сейчас в поле и чей ответ актуален — правило живёт в
    /// модели (`KnowledgeSearch`) и проверяется тестом.
    private var searchState = KnowledgeSearch()

    public init(datasetId: String) {
        self.datasetId = datasetId
        // Прошлый ответ — сразу, свежий приходит следом (владелец, 10.11.2026:
        // «почему каждый раз что-то грузится»).
        documents = api.cachedKnowledgeDatasetDocuments(datasetId: datasetId) ?? []
    }

    /// Что ещё не в поиске: разбирается или сорвалось. По этому набору экран
    /// решает, показывать ли полосу хода и опрос статуса.
    public var inProgress: [ApiKnowledgeDocument] {
        documents.filter { !$0.indexed }
    }

    public func status(for document: ApiKnowledgeDocument) -> KnowledgeDocumentStatus? {
        statuses[document.ragflowId]
    }

    public func search(_ text: String) async {
        guard case let .ready(token, query) = searchState.begin(text) else {
            isSearching = false
            return
        }
        isSearching = true
        do {
            let found = try await api.knowledgeSearch(
                query: query, topK: 20, datasetIds: [datasetId]
            )
            guard searchState.accept(token: token, query: query, results: found) else { return }
            errorMessage = nil
        } catch {
            // Отмена — не ошибка: `.task(id: query)` гасит предыдущий поиск,
            // когда в поле появился новый символ.
            guard !Task.isCancelled, !(error is CancellationError) else {
                isSearching = false
                return
            }
            // Ошибка сервера — это ошибка, а не «ничего не нашлось».
            guard searchState.accept(token: token, query: query, results: []) else { return }
            errorMessage = error.localizedDescription
        }
        if searchState.isCurrent(token) { isSearching = false }
    }

    public func results(for text: String) -> [ApiKnowledgeChunk] {
        searchState.results(for: text)
    }

    public func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            try await reloadDocuments()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        await refreshStatuses()
    }

    /// Заново прочитать уже открытые страницы (после разбора или загрузки), чтобы
    /// список не схлопывался до первых 50.
    private func reloadDocuments() async throws {
        var all: [ApiKnowledgeDocument] = []
        var total = 0
        for page in 1...max(loadedPages, 1) {
            let result = try await api.knowledgeDatasetDocumentsPage(datasetId: datasetId, page: page, pageSize: pageSize, view: view)
            all += result.documents
            projects = result.projects.isEmpty ? projects : result.projects
            total = result.total
            if result.documents.count < pageSize { break }
        }
        documents = all
        self.total = total
    }

    /// Подгрузить следующую страницу, когда экран дошёл до конца списка.
    public func loadMore() async {
        guard hasMore, !isLoadingMore, !isLoading else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let result = try await api.knowledgeDatasetDocumentsPage(
                datasetId: datasetId, page: loadedPages + 1, pageSize: pageSize, view: view
            )
            let known = Set(documents.map(\.id))
            documents += result.documents.filter { !known.contains($0.id) }
            total = result.total
            loadedPages += 1
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Один заход по документам в работе. Экран зовёт повторно, пока в
    /// `inProgress` есть разбирающиеся: так видно, когда документ попал в
    /// поиск, без ручного обновления.
    public func refreshStatuses() async {
        let pending = documents.filter { !$0.indexed }
        guard !pending.isEmpty else {
            statuses = [:]
            return
        }
        var updated: [String: KnowledgeDocumentStatus] = [:]
        for document in pending {
            if let status = try? await api.knowledgeDocumentStatus(
                datasetId: datasetId, ragflowId: document.ragflowId
            ) {
                updated[document.ragflowId] = status
            }
        }
        statuses = updated
        if updated.values.contains(where: \.isIndexed) {
            // Документ дошёл до DONE — перечитываем список, чтобы он перестал
            // считаться документом «в работе».
            try? await reloadDocuments()
        }
    }

    @discardableResult
    public func upload(name: String, data: Data, mime: String) async -> Bool {
        isUploading = true
        defer { isUploading = false }
        do {
            _ = try await api.uploadKnowledgeDocument(
                datasetId: datasetId, name: name, data: data, mime: mime
            )
            uploadMessage = "«\(name)» отправлен на разбор"
            errorMessage = nil
            try await reloadDocuments()
            await refreshStatuses()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    public func delete(_ document: ApiKnowledgeDocument) async {
        do {
            try await api.deleteKnowledgeDocument(datasetId: datasetId, ragflowId: document.ragflowId)
            documents.removeAll { $0.ragflowId == document.ragflowId }
            statuses[document.ragflowId] = nil
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func reparse(_ documents: [ApiKnowledgeDocument]) async {
        guard !documents.isEmpty else { return }
        do {
            try await api.reparseKnowledgeDocuments(
                datasetId: datasetId, documentIds: documents.map(\.ragflowId)
            )
            errorMessage = nil
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
