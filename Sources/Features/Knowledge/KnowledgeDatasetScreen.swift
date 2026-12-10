import SwiftUI
import UniformTypeIdentifiers

/// Файлы датасета раскрываются в общем дереве, без второго списка-экрана.
/// Владелец (09.11.2026): «Могу сам загружать туда документы для ченкования».
struct KnowledgeDatasetBranch: View {
    let dataset: ApiKnowledgeDataset
    let revision: Int
    let open: (KnowledgeDocumentDestination) -> Void
    @State private var viewModel: KnowledgeDatasetViewModel
    @State private var isExpanded = false
    @State private var isPickingFile = false
    @State private var isAskOpen = false
    @State private var pendingDeletion: ApiKnowledgeDocument?
    @State private var htmlDocument: KnowledgeDocumentRef?

    init(dataset: ApiKnowledgeDataset, revision: Int,
         open: @escaping (KnowledgeDocumentDestination) -> Void) {
        self.dataset = dataset
        self.revision = revision
        self.open = open
        _viewModel = State(initialValue: KnowledgeDatasetViewModel(datasetId: dataset.id))
    }

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            VStack(alignment: .leading, spacing: TFSpacing.sm) {
                controls
                TFErrorBanner(viewModel.errorMessage, variant: .inline)
                if let message = viewModel.uploadMessage {
                    Text(message).tfText(.caption).foregroundStyle(Color.tfSub)
                }
                if viewModel.isLoading && viewModel.documents.isEmpty {
                    TFLoading(.inline)
                } else if viewModel.documents.isEmpty {
                    Text("Документов пока нет").tfText(.action).foregroundStyle(Color.tfSub)
                }
                ForEach(viewModel.documents) { document in
                    documentRow(document)
                }
                if viewModel.hasMore {
                    Button("Показать ещё") { Task { await viewModel.loadMore() } }
                        .disabled(viewModel.isLoadingMore || viewModel.isLoading)
                }
                if viewModel.total > 0 {
                    Text("Показано \(viewModel.documents.count) из \(viewModel.total)")
                        .tfText(.meta).foregroundStyle(Color.tfSub)
                }
            }
            .padding(.leading, TFSpacing.md)
            .padding(.vertical, TFSpacing.sm)
        } label: {
            Label {
                VStack(alignment: .leading, spacing: TFSpacing.xs) {
                    Text(dataset.name).tfText(.body).foregroundStyle(Color.tfText)
                    Text("\(dataset.documentCount ?? 0) док.")
                        .tfText(.caption).foregroundStyle(Color.tfSub)
                }
            } icon: { Image(systemName: "folder").foregroundStyle(Color.tfSub) }
        }
        .task(id: "\(isExpanded)-\(revision)") {
            guard isExpanded else { return }
            await viewModel.load()
        }
        .fileImporter(isPresented: $isPickingFile, allowedContentTypes: [.data], allowsMultipleSelection: false) { result in
            Task { await handleFile(result) }
        }
        .tfSheet(isPresented: $isAskOpen) {
            KnowledgeAskSheet(datasets: [dataset], preselecting: dataset.id)
        }
        .tfSheet(item: $htmlDocument) { KnowledgeDocumentReader(ref: $0) }
        .confirmationDialog("Удалить документ из датасета?", isPresented: Binding(
            get: { pendingDeletion != nil },
            set: { if !$0 { pendingDeletion = nil } }
        ), titleVisibility: .visible) {
            Button("Удалить из датасета", role: .destructive) {
                guard let document = pendingDeletion else { return }
                pendingDeletion = nil
                Task { await viewModel.delete(document) }
            }
        }
    }

    private var controls: some View {
        HStack {
            Button("Загрузить файл", systemImage: "plus") { isPickingFile = true }
                .disabled(viewModel.isUploading)
            Spacer()
            Menu("Действия", systemImage: "ellipsis") {
                Button("Спросить по датасету", systemImage: "text.magnifyingglass") { isAskOpen = true }
                Button("Обновить", systemImage: "arrow.clockwise") { Task { await viewModel.load() } }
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
                Button("Переразобрать загруженные документы") {
                    Task { await viewModel.reparse(viewModel.documents) }
                }.disabled(viewModel.documents.isEmpty)
            }
        }
        .tfText(.action)
    }

    private func viewBinding<Value>(_ keyPath: WritableKeyPath<KnowledgeDocumentView, Value>) -> Binding<Value> {
        Binding(get: { viewModel.view[keyPath: keyPath] }, set: { value in
            var next = viewModel.view
            next[keyPath: keyPath] = value
            Task { await viewModel.setView(next) }
        })
    }

    private func documentRow(_ document: ApiKnowledgeDocument) -> some View {
        let destination = KnowledgeDocumentDestination.resolve(
            noteId: document.docId, archived: document.archived,
            documentId: document.ragflowId, datasetId: dataset.id
        )
        let isHTML = KnowledgeHTMLPresentation.isHTML(filename: document.name)
        let title = KnowledgeDocumentDisplay.title(document.title, name: document.name)
        let displayTitle = isHTML && (document.title?.isEmpty ?? true)
            ? "HTML-артефакт"
            : title
        let subtitle = isHTML
            ? "HTML · " + (document.updatedAt.map { String($0.prefix(10)) } ?? "Предпросмотр")
            : KnowledgeDocumentDisplay.subtitle(indexed: document.indexed, status: viewModel.status(for: document))
        return TFListRow(
            icon: isHTML ? "doc.richtext" : "doc.text",
            iconStyle: .plain,
            title: displayTitle,
            subtitle: subtitle,
            subtitleStyle: .caption,
            verticalPadding: TFSpacing.sm,
            horizontalPadding: TFSpacing.sm,
            action: {
                if isHTML, case .indexed(let id, let datasetId) = destination {
                    htmlDocument = KnowledgeDocumentRef(id: id, title: displayTitle,
                                                        datasetId: datasetId, filename: document.name)
                } else if let destination {
                    open(destination)
                }
            }
        )
        .disabled(destination == nil)
        .contextMenu {
            Button("Переразобрать") { Task { await viewModel.reparse([document]) } }
            Button("Удалить из датасета", role: .destructive) { pendingDeletion = document }
        }
    }

    private func handleFile(_ result: Result<[URL], Error>) async {
        do {
            guard let url = try result.get().first else { return }
            let isScoped = url.startAccessingSecurityScopedResource()
            defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
            let data = try Data(contentsOf: url)
            await viewModel.upload(name: url.lastPathComponent, data: data,
                                   mime: UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream")
        } catch { viewModel.uploadMessage = error.localizedDescription }
    }
}

/// Что открыть в читалке: документ базы знаний и набор, где он лежит.
struct KnowledgeDocumentRef: Identifiable, Hashable {
    let id: String
    let title: String
    let datasetId: String?
    var filename: String? = nil
}

/// Просмотр и редактирование текстового документа (владелец 02.12.2026).
/// Возможность правки и ревизию определяет сервер; PDF/DOCX остаются на чтение.
struct KnowledgeDocumentReader: View {
    let ref: KnowledgeDocumentRef
    @State private var viewModel: KnowledgeDocumentEditorViewModel
    @State private var showDiscardConfirmation = false

    init(ref: KnowledgeDocumentRef) {
        self.ref = ref
        let api = APIClient()
        _viewModel = State(initialValue: KnowledgeDocumentEditorViewModel(
            fetch: { try await api.knowledgeDocumentBody(ragflowId: ref.id, datasetId: ref.datasetId) },
            replace: { text, revision in
                try await api.updateKnowledgeDocument(ragflowId: ref.id, datasetId: ref.datasetId,
                                                       text: text, revision: revision)
            }
        ))
    }

    private var isHTML: Bool { KnowledgeHTMLPresentation.isHTML(filename: ref.filename ?? ref.title) }

    var body: some View {
        NavigationStack {
            ZStack {
                TFScreenFill()
                VStack(alignment: .leading, spacing: TFSpacing.sm) {
                    TFErrorBanner(viewModel.errorMessage, variant: .inline)
                        .padding(.horizontal, TFSpacing.screenHorizontal)
                    content
                }
            }
            .tfNativeHeader(viewModel.document?.title.isEmpty == false ? viewModel.document!.title : ref.title,
                            displayMode: .inline)
            .toolbar {
                if viewModel.isEditing {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Отмена") {
                            if viewModel.hasChanges { showDiscardConfirmation = true }
                            else { viewModel.cancelEditing() }
                        }.disabled(viewModel.isSaving)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(viewModel.isSaving ? "Сохранение…" : "Сохранить") {
                            Task { await viewModel.save() }
                        }.disabled(viewModel.isSaving)
                    }
                } else if isHTML, let document = viewModel.document {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Скопировать исходник", systemImage: "doc.on.doc") {
                            UIPasteboard.general.string = document.sourceText ?? document.markdown
                        }
                    }
                } else if viewModel.canEdit {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Редактировать", systemImage: "pencil") { viewModel.beginEditing() }
                    }
                }
            }
            .confirmationDialog("Отменить изменения?", isPresented: $showDiscardConfirmation, titleVisibility: .visible) {
                Button("Отменить изменения", role: .destructive) { viewModel.cancelEditing() }
            }
            .accessibilityIdentifier("knowledge-document-reader")
        }
        .interactiveDismissDisabled(viewModel.isEditing || viewModel.isSaving)
        .task { await viewModel.load() }
    }

    @ViewBuilder private var content: some View {
        if viewModel.isEditing {
            TFMarkdownSourceEditor(text: $viewModel.draft)
                .padding(.horizontal, TFSpacing.screenHorizontal)
                .disabled(viewModel.isSaving)
        } else if let document = viewModel.document, isHTML {
            KnowledgeHTMLPreview(source: document.sourceText ?? document.markdown)
        } else if let document = viewModel.document {
            ScrollView {
                MarkdownDocumentRenderer(markdown: document.markdown)
                    .textSelection(.enabled)
                    .padding(.horizontal, TFSpacing.screenHorizontal)
                    .padding(.vertical, TFSpacing.md)
            }
        } else if viewModel.isLoading {
            TFLoading(.inline).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            TFEmptyState(icon: "doc.text", text: "Документ не открылся", actionTitle: "Повторить",
                         action: { Task { await viewModel.load() } })
        }
    }
}
