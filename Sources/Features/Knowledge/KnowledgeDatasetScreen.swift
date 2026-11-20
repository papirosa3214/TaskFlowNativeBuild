import SwiftUI
import UniformTypeIdentifiers

/// Один датасет: что в нём лежит и как положить туда файл.
///
/// Владелец (09.11.2026): «Могу сам загружать туда документы для ченкования».
/// Поэтому здесь две вещи: список документов с ходом разбора и «Добавить
/// документ». Разбор идёт на сервере — экран лишь спрашивает у него статус,
/// пока документ не попал в поиск.
public struct KnowledgeDatasetScreen: View {
    private let dataset: ApiKnowledgeDataset
    @State private var viewModel: KnowledgeDatasetViewModel
    @State private var isPickingFile = false
    @State private var isAskOpen = false
    @State private var askQuestion = ""
    @State private var pendingDeletion: ApiKnowledgeDocument?
    @State private var query = ""
    @State private var openedDocument: KnowledgeDocumentRef?

    public init(dataset: ApiKnowledgeDataset) {
        self.dataset = dataset
        _viewModel = State(initialValue: KnowledgeDatasetViewModel(datasetId: dataset.id))
    }

    public var body: some View {
        List {
            if viewModel.errorMessage != nil {
                Section { TFErrorBanner(viewModel.errorMessage, variant: .block).knowledgeRow() }
            }
            if let uploadMessage = viewModel.uploadMessage {
                Section {
                    Text(uploadMessage)
                        .tfText(.action)
                        .foregroundStyle(Color.tfSub)
                        .knowledgeRow()
                }
            }

            if viewModel.isLoading && viewModel.documents.isEmpty {
                Section { TFLoading(.block).frame(maxWidth: .infinity).knowledgeRow() }
            } else if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                searchResults
            } else if viewModel.documents.isEmpty {
                Section {
                    VStack(alignment: .leading, spacing: TFSpacing.sm) {
                        Label("Документов нет", systemImage: "doc.badge.plus")
                            .tfText(.body)
                            .foregroundStyle(Color.tfText)
                        Text("Файл, положенный сюда, сервер разобьёт на фрагменты и добавит в поиск.")
                            .tfText(.action)
                            .foregroundStyle(Color.tfSub)
                        KnowledgeRimButton(title: "Добавить документ", systemImage: "plus") {
                            isPickingFile = true
                        }
                    }
                    .listRowInsets(EdgeInsets(top: TFSpacing.sm, leading: TFSpacing.sm, bottom: TFSpacing.sm, trailing: TFSpacing.sm))
                    .knowledgeRow()
                }
            } else {
                documentsCard
            }

            if !dataset.roleTitles.isEmpty {
                Section {
                    Text("Доступ ролям: \(dataset.roleTitles.joined(separator: ", "))")
                        .tfText(.action)
                        .foregroundStyle(Color.tfSub)
                        .knowledgeRow()
                }
            }
        }
        .listStyle(.plain)
        .listSectionSpacing(TFSpacing.xs)
        .tfScreenBackground()
        .tint(Color.tfText)
        .refreshable { await viewModel.load() }
        .tfNativeHeader(dataset.name, displayMode: .inline)
        .searchable(
            text: $query,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Поиск по этому датасету"
        )
        .task(id: query) {
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                await viewModel.search("")
                return
            }
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            await viewModel.search(trimmed)
        }
        .task { await viewModel.load() }
        .task(id: viewModel.inProgress.count) {
            // Пока есть документы в работе — спрашиваем сервер, пока они не
            // станут DONE или FAIL. Пауза 2 с: разбор небольшого текста обычно
            // укладывается в первую-вторую попытку.
            guard !viewModel.inProgress.isEmpty else { return }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                await viewModel.refreshStatuses()
                if viewModel.inProgress.isEmpty { return }
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    isPickingFile = true
                } label: {
                    Image(systemName: "plus")
                        .foregroundStyle(Color.tfText)
                }
                .accessibilityLabel("Добавить документ")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Сортировка", selection: viewBinding(\.sort)) {
                        ForEach(KnowledgeDocumentView.Sort.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    Picker("Статус", selection: viewBinding(\.status)) {
                        ForEach(KnowledgeDocumentView.Status.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    Picker("Проект", selection: viewBinding(\.project)) {
                        Text("Все проекты").tag(String?.none)
                        Text("Без проекта").tag(String?.some("__none__"))
                        ForEach(viewModel.projects, id: \.name) { Text("\($0.name) · \($0.count)").tag(String?.some($0.name)) }
                    }
                } label: {
                    Image(systemName: viewModel.view.isDefault
                        ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                        .foregroundStyle(Color.tfText)
                }
                .accessibilityLabel("Сортировка и фильтры")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Переразобрать всё", systemImage: "arrow.clockwise") {
                        Task { await viewModel.reparse(viewModel.documents) }
                    }
                    .disabled(viewModel.documents.isEmpty)
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .foregroundStyle(Color.tfText)
                }
                .accessibilityLabel("Действия датасета")
            }
        }
        .fileImporter(
            isPresented: $isPickingFile,
            allowedContentTypes: [.plainText, .pdf, .rtf, .html, .spreadsheet, .presentation, .text],
            allowsMultipleSelection: false
        ) { result in
            Task { await handleFile(result) }
        }
        .tfSheet(item: $openedDocument) { KnowledgeDocumentReader(ref: $0) }
        .tfSheet(isPresented: $isAskOpen) {
            KnowledgeAskSheet(
                datasets: [dataset], preselecting: dataset.id, initialQuestion: askQuestion
            )
        }
        .confirmationDialog(
            "Удалить «\(pendingDeletion?.name ?? "")»?",
            isPresented: Binding(
                get: { pendingDeletion != nil },
                set: { if !$0 { pendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Удалить документ", role: .destructive) {
                if let document = pendingDeletion {
                    pendingDeletion = nil
                    Task { await viewModel.delete(document) }
                }
            }
        } message: {
            Text("Документ исчезнет из индекса. Если его положил TaskFlow, суточный прогон вернёт его снова.")
        }
    }

    /// Результаты поиска внутри датасета: тот же вид строк, что на экране
    /// базы знаний.
    @ViewBuilder
    private var searchResults: some View {
        let found = viewModel.results(for: query)
        Section {
            KnowledgeRimButton(title: "Спросить по этому датасету", systemImage: "text.magnifyingglass") {
                askQuestion = query
                isAskOpen = true
            }
            .knowledgeRow()
            .listRowInsets(EdgeInsets(top: TFSpacing.xs, leading: TFSpacing.sm, bottom: TFSpacing.xs, trailing: TFSpacing.sm))
            if viewModel.isSearching && found.isEmpty {
                TFLoading(.inline).frame(maxWidth: .infinity).knowledgeRow()
            } else if found.isEmpty {
                Text("В этом датасете ничего не нашлось.")
                    .tfText(.action)
                    .foregroundStyle(Color.tfSub)
                    .knowledgeRow()
            } else {
                ForEach(found) { chunk in
                    VStack(alignment: .leading, spacing: 2) {
                        Label {
                            Text(chunk.title?.isEmpty == false ? chunk.title! : chunk.documentName)
                                .tfText(.body)
                                .foregroundStyle(Color.tfText)
                                .lineLimit(1)
                        } icon: {
                            Image(systemName: "text.quote")
                                .foregroundStyle(Color.tfSub)
                        }
                        Text(chunk.text.trimmingCharacters(in: .whitespacesAndNewlines))
                            .tfText(.caption)
                            .foregroundStyle(Color.tfSub)
                            .lineLimit(3)
                    }
                    .listRowInsets(EdgeInsets(top: TFSpacing.sm, leading: TFSpacing.sm, bottom: TFSpacing.sm, trailing: TFSpacing.sm))
                    .knowledgeRow()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        guard let id = chunk.ragflowId else { return }
                        openedDocument = KnowledgeDocumentRef(
                            id: id,
                            title: chunk.title?.isEmpty == false ? chunk.title! : chunk.documentName,
                            datasetId: chunk.datasetId ?? dataset.id
                        )
                    }
                }
            }
        } header: {
            if !found.isEmpty {
                Text("Найдено: \(found.count)")
                    .tfText(.action)
                    .foregroundStyle(Color.tfSub)
            }
        }
    }

    private func viewBinding<Value>(_ keyPath: WritableKeyPath<KnowledgeDocumentView, Value>) -> Binding<Value> {
        Binding(
            get: { viewModel.view[keyPath: keyPath] },
            set: { value in
                var next = viewModel.view
                next[keyPath: keyPath] = value
                Task { await viewModel.setView(next) }
            }
        )
    }

    private var documentsCard: some View {
        Section {
            ForEach(viewModel.documents) { document in
                documentRow(document)
                    .onAppear {
                        if document.id == viewModel.documents.last?.id { Task { await viewModel.loadMore() } }
                    }
            }
            if viewModel.isLoadingMore { TFLoading(.inline) }
        } footer: {
            if viewModel.total > 0 {
                Text("Показано \(viewModel.documents.count) из \(viewModel.total)")
                    .tfText(.meta)
                    .foregroundStyle(Color.tfSub)
            }
        }
    }

    private func documentRow(_ document: ApiKnowledgeDocument) -> some View {
        let status = viewModel.status(for: document)
        return HStack(spacing: TFSpacing.xs) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(displayTitle(document))
                        .tfText(.body)
                        .foregroundStyle(Color.tfText)
                        .lineLimit(1)
                    if let subtitle = subtitle(for: document, status: status) {
                        Text(subtitle)
                            .tfText(.action)
                            .foregroundStyle(Color.tfSub)
                            .lineLimit(2)
                    }
                }
            } icon: {
                Image(systemName: document.indexed ? "doc.text" : "clock.arrow.circlepath")
                    .foregroundStyle(Color.tfSub)
            }
        }
        .listRowInsets(EdgeInsets(top: TFSpacing.xs, leading: TFSpacing.sm, bottom: TFSpacing.xs, trailing: TFSpacing.sm))
        .knowledgeRow()
        // Нажатие открывает документ в читалке (владелец 20.11.2026).
        .contentShape(Rectangle())
        .onTapGesture {
            openedDocument = KnowledgeDocumentRef(id: document.ragflowId, title: displayTitle(document), datasetId: dataset.id)
        }
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("knowledge.document.open")
        .contextMenu {
            Button("Разобрать заново", systemImage: "arrow.clockwise") {
                Task { await viewModel.reparse([document]) }
            }
            Button("Удалить", systemImage: "trash", role: .destructive) {
                pendingDeletion = document
            }
        }
    }

    /// Имя документа в индексе: у заметок TaskFlow это `taskflow-<uuid>.md`, у
    /// остальных — их собственный файл. Правило (заголовок важнее, расширение
    /// отбрасываем) живёт в модели и под тестом.
    private func displayTitle(_ document: ApiKnowledgeDocument) -> String {
        KnowledgeDocumentDisplay.title(document.title, name: document.name)
    }

    /// Подпись только когда она что-то значит: «в поиске» — это норма, о ней
    /// молчим (владелец: «зачем ты мне это говоришь»).
    private func subtitle(for document: ApiKnowledgeDocument, status: KnowledgeDocumentStatus?) -> String? {
        KnowledgeDocumentDisplay.subtitle(indexed: document.indexed, status: status)
    }

    private func handleFile(_ result: Result<[URL], Error>) async {
        do {
            guard let url = try result.get().first else { return }
            let isScoped = url.startAccessingSecurityScopedResource()
            defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
            let data = try Data(contentsOf: url)
            await viewModel.upload(
                name: url.lastPathComponent, data: data, mime: Self.mime(for: url)
            )
        } catch {
            viewModel.uploadMessage = error.localizedDescription
        }
    }

    /// Тип файла выбирает сервер по расширению; здесь нужно лишь честно
    /// сказать, что именно отправляется.
    private static func mime(for url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "md", "markdown": return "text/markdown"
        case "txt": return "text/plain"
        case "pdf": return "application/pdf"
        case "docx": return "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
        case "doc": return "application/msword"
        case "html", "htm": return "text/html"
        case "csv": return "text/csv"
        default: return "application/octet-stream"
        }
    }
}

/// Что открыть в читалке: документ базы знаний и набор, где он лежит.
struct KnowledgeDocumentRef: Identifiable, Hashable {
    let id: String
    let title: String
    let datasetId: String?
}

/// Читалка документа базы знаний (владелец 20.11.2026: документы надо читать с
/// телефона, как обычную документацию). Текст приходит с сервера целиком и
/// рисуется тем же отрисовщиком markdown, что отчёты и заметки: заголовки,
/// списки, таблицы, код.
struct KnowledgeDocumentReader: View {
    let ref: KnowledgeDocumentRef
    @Environment(\.dismiss) private var dismiss
    @State private var markdown: String?
    @State private var errorText: String?
    private let api = APIClient()

    var body: some View {
        NavigationStack {
            ZStack {
                TFScreenFill()
                if let markdown {
                    ScrollView {
                        MarkdownDocumentRenderer(markdown: markdown)
                            .textSelection(.enabled)
                            .padding(.horizontal, TFSpacing.screenHorizontal)
                            .padding(.vertical, TFSpacing.md)
                    }
                } else if let errorText {
                    TFEmptyState(
                        icon: "doc.text",
                        text: "Документ не открылся",
                        description: errorText,
                        actionTitle: "Повторить",
                        action: { Task { await load() } }
                    )
                } else {
                    TFLoading(.inline).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .tfNativeHeader(ref.title, displayMode: .inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                }
            }
            .accessibilityIdentifier("knowledge-document-reader")
        }
        .task { await load() }
    }

    private func load() async {
        errorText = nil
        do {
            let body = try await api.knowledgeDocumentBody(ragflowId: ref.id, datasetId: ref.datasetId)
            let text = body.markdown.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { errorText = "В документе нет текста." } else { markdown = body.markdown }
        } catch {
            errorText = error.localizedDescription
        }
    }
}
