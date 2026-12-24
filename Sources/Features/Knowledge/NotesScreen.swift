import Foundation
import SwiftUI
import WebKit

// ═══════════ NotesScreen — единая «База знаний» ═══════════
//
// Была своя рисованная шапка (обходила то, что у `TFScreenHeader.large`
// нет leading-слота под стрелку «Назад») — просьба владельца 03.09.2026
// («шапка кривущая, нужны нативные кнопки») перевела её на `tfNativeHeader`
// + системный `Menu` вместо самодельного `.popover`, тем же приёмом, что
// уже стоит на Today/Settings/Upcoming/Agents. Системная стрелка «Назад»
// подставляется стеком навигации сама — свою больше не рисуем.
public struct NotesScreen: View {
    @State private var viewModel = NotesViewModel()
    @State private var library = KnowledgeBaseViewModel()
    @State private var libraryRevision = 0
    @State private var openedDocument: KnowledgeDocumentRef?
    @State private var isAskOpen = false
    @State private var isNotebookOpen = false
    @State private var isDatasetCreationOpen = false
    @State private var newDatasetName = ""
    @State private var sectionEditor: SectionEditorState?
    @Environment(RealtimeClient.self) private var realtime
    @State private var knowledgeQuery = ""
    @State private var area: KnowledgeArea?
    @State private var questionSeed = ""

    private enum KnowledgeArea: Hashable {
        case notes, materials, collections
    }
    private var knowledgeChunks: [ApiKnowledgeChunk] { library.results(for: trimmedKnowledgeQuery) }
    private var isSearchingKnowledge: Bool { library.isSearching }
    private var knowledgeSearchError: String? { library.errorMessage }

    /// Сценарий центрального «+»: не просто открыть базу, а сразу завести
    /// документ и перейти в его редактор.
    private let startsNewNote: Bool
    @State private var hasStartedNewNote = false

    @State private var pendingNoteID: String?

    private var trimmedKnowledgeQuery: String {
        knowledgeQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isKnowledgeSearchActive: Bool { !trimmedKnowledgeQuery.isEmpty }

    public init(startsNewNote: Bool = false) {
        self.startsNewNote = startsNewNote
    }

    public var body: some View {
        knowledgePage {
            TFCard(padding: 0, surface: .grouped) {
                TFListRow(icon: "text.magnifyingglass", iconStyle: .plain,
                          title: "Спросить базу", subtitle: "Ответ с источниками",
                          subtitleStyle: .caption) { askBase(question: "") }
                    .hintAnchor(HintAnchorID.knowledgeAsk)
            }
            .padding(.horizontal, TFSpacing.screenHorizontal)

            directoryGroup("Мои материалы", icon: "folder", hint: """
                Заметки и папки — ваши записи, отчёты и документы, которые сохраняете вы или агенты. Плюс создаёт документ, меню «…» в списке позволяет создать документ или папку.

                Материалы задач — сохранённые результаты прежних задач из связанных с ними папок. Новые личные материалы создавайте в «Заметках и папках».
                """) {
                TFListRow(icon: "folder", iconStyle: .plain, title: "Заметки и папки") { area = .notes }
                TFDivider(inset: TFSpacing.lg)
                TFListRow(icon: "tray.full", iconStyle: .plain, title: "Материалы задач") { area = .materials }
                    .accessibilityIdentifier("knowledge.taskMaterials")
            }
            directoryGroup("Работа с источниками", icon: "books.vertical", hint: """
                Коллекции документов — общая библиотека для поиска по смыслу. Создайте коллекцию через «…» и загрузите файл внутри неё. Доступные коллекции могут использовать агенты.

                Блокноты исследований — отдельное пространство для изучения выбранных источников. Создайте блокнот, добавьте PDF, статьи, ссылки или видео и задавайте вопросы по материалам со ссылками на оригиналы.
                """) {
                TFListRow(icon: "books.vertical", iconStyle: .plain, title: "Коллекции документов") { area = .collections }
                    .hintAnchor(HintAnchorID.knowledgeShelves)
                TFDivider(inset: TFSpacing.lg)
                TFListRow(icon: "book.closed", iconStyle: .plain, title: "Блокноты исследований") {
                    isNotebookOpen = true
                }
                .accessibilityIdentifier("knowledge.openResearch")
            }
        }
        .task {
            await reload()
            if startsNewNote && !hasStartedNewNote {
                hasStartedNewNote = true
                await createNoteAndNavigate()
            }
        }
        .tfNativeHeader("База знаний", caps: true)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await createNoteAndNavigate() }
                } label: {
                    Label("Новый документ", systemImage: "plus")
                }
                .hintAnchor(HintAnchorID.knowledgeCreate)
            }
        }
        .navigationDestination(item: $area) { area in
            switch area {
            case .notes:
                NotesDirectoryPage(viewModel: viewModel, materials: false, reload: reload, createNoteAndNavigate: createNoteAndNavigate)
            case .materials:
                NotesDirectoryPage(viewModel: viewModel, materials: true, reload: reload, createNoteAndNavigate: createNoteAndNavigate)
            case .collections: collectionsPage
            }
        }
        .navigationDestination(item: $pendingNoteID) { id in
            routeDestination(.noteEditor(noteID: id))
        }
        .fullScreenCover(isPresented: $isNotebookOpen) { NotebookResearchScreen() }
        .onChange(of: area) { _, current in
            if current != .collections { knowledgeQuery = "" }
            if current != .notes {
                viewModel.exitSelecting()
                viewModel.isCreatingFolder = false
                viewModel.newFolderName = ""
            }
        }
        .onChange(of: realtime.entityRevision) { _, _ in
            Task { await reload() }
        }
        .tfSheet(isPresented: $isAskOpen) {
            KnowledgeAskSheet(datasets: library.datasets.filter(\.isEnabled), preselecting: nil,
                              initialQuestion: questionSeed)
        }
    }

    private func askBase(question: String) {
        questionSeed = question
        isAskOpen = true
    }

    private func knowledgePage<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ZStack {
            TFScreenFill()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: TFSpacing.lg, content: content)
                    .padding(.vertical, TFSpacing.sm)
            }
            .refreshable { await reload() }
        }
    }

    private func directoryGroup<Content: View>(
        _ title: String, icon: String, hint: String, @ViewBuilder _ content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: TFSpacing.sm) {
            knowledgeSectionTitle(title, icon: icon, hint: hint)
            TFCard(padding: 0, surface: .grouped) { VStack(spacing: 0, content: content) }
                .padding(.horizontal, TFSpacing.screenHorizontal)
        }
    }

    private var collectionsPage: some View {
        knowledgePage {
            if isKnowledgeSearchActive {
                knowledgeSearchContent
            } else {
                KnowledgeLibraryBranches(viewModel: library, revision: libraryRevision, open: open)
                    .padding(.top, TFSpacing.sm)
            }
        }
        .tfNativeHeader("Коллекции документов")
        .searchable(
            text: $knowledgeQuery,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Поиск по коллекциям"
        )
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if isKnowledgeSearchActive {
                    Button("Спросить базу", systemImage: "text.magnifyingglass") {
                        askBase(question: trimmedKnowledgeQuery)
                    }
                } else {
                    collectionsMenu
                }
            }
        }
        .tfSheet(item: $openedDocument, onDismiss: {
            Task {
                await reload()
                if isKnowledgeSearchActive { await library.search(trimmedKnowledgeQuery) }
            }
        }) { KnowledgeDocumentReader(ref: $0) }
        .alert("Новая коллекция", isPresented: $isDatasetCreationOpen) {
            TextField("Название", text: $newDatasetName)
            Button("Создать") { Task { await library.createDataset(newDatasetName) } }
            Button("Отмена", role: .cancel) {}
        }
        .tfSheet(item: $sectionEditor) { state in
            KnowledgeSectionEditorSheet(state: state) { title in
                if let title { await library.createSection(title) }
            }
        }
        // Поиск использует серверный индекс; результат открывает исходник.
        // Дебаунс бережёт серверный retrieval.
        .task(id: trimmedKnowledgeQuery) {
            if trimmedKnowledgeQuery.count >= 2 {
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
            }
            await library.search(trimmedKnowledgeQuery)
        }
    }

    private func knowledgeSectionTitle(_ title: String, icon: String, hint: String) -> some View {
        TFSectionHeader(title, style: .inbox, leading: AnyView(
            Image(systemName: icon)
                .imageScale(.large)
                .foregroundStyle(Color.tfTeal)
                .accessibilityHidden(true)
        ), trailing: { AnyView(TFInfoHint(hint)) })
        .padding(.horizontal, TFSpacing.screenHorizontal)
    }

    // MARK: - Меню «…» (нативные, см. комментарий в начале файла)

    private var collectionsMenu: some View {
        Menu {
            Button("Новая коллекция", systemImage: "square.stack.badge.plus") {
                newDatasetName = ""
                isDatasetCreationOpen = true
            }
            .disabled(library.isSaving)
            Button("Новый раздел", systemImage: "folder.badge.plus") {
                sectionEditor = SectionEditorState(section: nil, title: "")
            }
            .disabled(library.isSaving)
        } label: {
            Image(systemName: "ellipsis")
        }
        .accessibilityLabel("Действия с коллекциями")
    }

    private func open(_ destination: KnowledgeDocumentDestination) {
        switch destination {
        case .note(let id): pendingNoteID = id
        case .indexed(let id, let datasetId):
            openedDocument = KnowledgeDocumentRef(id: id, title: "Документ базы знаний", datasetId: datasetId)
        }
    }

    private func reload() async {
        async let notes: Void = viewModel.load()
        async let datasets: Void = library.load()
        _ = await (notes, datasets)
        libraryRevision += 1
    }

    private func createNoteAndNavigate() async {
        if let id = await viewModel.createNote() {
            pendingNoteID = id
        }
    }

    // MARK: - Смысловой поиск в той же базе

    @ViewBuilder
    private var knowledgeSearchContent: some View {
        VStack(alignment: .leading, spacing: TFSpacing.sm) {
            if trimmedKnowledgeQuery.count < 2 {
                TFEmptyState(
                    icon: "magnifyingglass",
                    text: "Введите минимум два символа для поиска по содержимому документов"
                )
            } else if isSearchingKnowledge && knowledgeChunks.isEmpty {
                TFLoading(.block)
            } else if knowledgeChunks.isEmpty && knowledgeSearchError == nil {
                TFEmptyState(
                    icon: "magnifyingglass",
                    text: "В коллекциях не найдено похожих фрагментов"
                )
            } else {
                ForEach(knowledgeChunks) { chunk in
                    knowledgeChunkCard(chunk)
                }
            }

            TFErrorBanner(knowledgeSearchError, variant: .block)
        }
        .padding(.horizontal, TFSpacing.screenHorizontal)
        .padding(.top, TFSpacing.sm)
    }

    private func knowledgeChunkCard(_ chunk: ApiKnowledgeChunk) -> some View {
        Button {
            if let destination = KnowledgeDocumentDestination.resolve(
                noteId: chunk.docId, documentId: chunk.ragflowId, datasetId: chunk.datasetId
            ) { open(destination) }
        } label: {
            TFCard {
                VStack(alignment: .leading, spacing: TFSpacing.sm) {
                    HStack(spacing: TFSpacing.sm) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(chunk.title?.isEmpty == false ? chunk.title! : "Документ")
                                .tfText(.caption)
                                .foregroundStyle(Color.tfText)
                                .lineLimit(1)
                            Text(chunk.docId != nil ? "Дневник" : (library.datasets.first { $0.id == chunk.datasetId }?.name ?? "AgentMemory"))
                                .tfText(.caption)
                                .foregroundStyle(Color.tfSub)
                            if let project = chunk.project, !project.isEmpty {
                                Text(project)
                                    .tfText(.caption)
                                    .foregroundStyle(Color.tfSub)
                                    .lineLimit(1)
                            }
                        }
                        Spacer(minLength: 0)
                        if let score = chunk.score {
                            Text(String(format: "%.0f%%", score * 100))
                                .tfText(.caption)
                                .foregroundStyle(Color.tfDim)
                                .monospacedDigit()
                        }
                    }
                    Text(Self.cleanedKnowledgeSnippet(chunk.text))
                        .tfText(.body)
                        .foregroundStyle(Color.tfText)
                        .lineLimit(6)
                        .multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .buttonStyle(TFTapRowStyle())
        .disabled(KnowledgeDocumentDestination.resolve(
            noteId: chunk.docId, documentId: chunk.ragflowId, datasetId: chunk.datasetId
        ) == nil)
    }

    private static func cleanedKnowledgeSnippet(_ text: String) -> String {
        var body = text
        if body.hasPrefix("---") {
            let parts = body.components(separatedBy: "\n---")
            if parts.count > 1 {
                body = parts.dropFirst().joined(separator: "\n---")
            }
        }
        return body.trimmingCharacters(in: .whitespacesAndNewlines)
    }

}

/// Отдельный View назначения: состояние дерева читается в его body, а не
/// в отложенном замыкании navigationDestination родительского экрана.
/// Тогда Observation перерисовывает открытый список сразу после изменения.
private struct NotesDirectoryPage: View {
    @Bindable var viewModel: NotesViewModel
    let materials: Bool
    let reload: @MainActor () async -> Void
    let createNoteAndNavigate: @MainActor () async -> Void

    @State private var showRenameSheet = false
    @State private var renameText = ""
    @State private var showMovePicker = false
    @State private var showDeleteConfirm = false
    @State private var shareURLs: [URL] = []

    var body: some View {
        let groups = NotesTreeRow.groupRootFolders(viewModel.rows)
        let expanded = viewModel.expandedFolderIDs
        if materials {
            materialsPage(rows: groups.artifacts, expanded: expanded)
        } else {
            notesPage(rows: groups.regular, expanded: expanded)
        }
    }

    private func knowledgePage<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ZStack {
            TFScreenFill()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: TFSpacing.lg, content: content)
                    .padding(.vertical, TFSpacing.sm)
            }
            .refreshable { await reload() }
        }
    }

    private func notesPage(rows: [NotesTreeRow], expanded: Set<Int>) -> some View {
        knowledgePage {
            VStack(alignment: .leading, spacing: TFSpacing.sm) {
                notesErrors
                if viewModel.isCreatingFolder { createFolderRow }

                if viewModel.isLoading && !viewModel.hasAnyContent {
                    TFLoading(.block).frame(maxWidth: .infinity)
                } else if rows.isEmpty && !viewModel.isCreatingFolder {
                    TFEmptyState(
                        icon: "doc.text",
                        text: "Заметок и папок пока нет",
                        description: "Создайте документ или папку, чтобы начать собирать материалы.",
                        actionTitle: "Создать документ"
                    ) { Task { await createNoteAndNavigate() } }
                    .padding(.horizontal, TFSpacing.screenHorizontal)
                } else if !rows.isEmpty {
                    TFCard(padding: 0, surface: .grouped) { knowledgeRows(rows, expanded: expanded) }
                        .padding(.horizontal, TFSpacing.screenHorizontal)
                }
            }
        }
        .tfNativeHeader("Заметки и папки")
        .toolbar {
            if viewModel.isSelecting {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Отмена") { viewModel.exitSelecting() }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                if viewModel.isSelecting { selectionMenu } else { notesMenu }
            }
        }
        .tfSheet(isPresented: $showMovePicker) {
            FolderPickerSheet(folders: viewModel.folders, title: "Переместить в папку") { folderID in
                Task { await viewModel.moveSelectedNotes(toFolderID: folderID) }
            }
        }
        .alert("Переименовать папку", isPresented: $showRenameSheet) {
            TextField("Название", text: $renameText)
            Button("Отмена", role: .cancel) {}
            Button("Сохранить") { Task { await viewModel.renameSelectedFolder(to: renameText); viewModel.exitSelecting() } }
        }
        .alert("Удалить отмеченное?", isPresented: $showDeleteConfirm) {
            Button("Отмена", role: .cancel) {}
            Button("Удалить", role: .destructive) { Task { await viewModel.deleteSelected() } }
        } message: {
            Text(viewModel.deleteConfirmDescription)
        }
    }

    private func materialsPage(rows: [NotesTreeRow], expanded: Set<Int>) -> some View {
        knowledgePage {
            notesErrors
            if viewModel.isLoading && !viewModel.hasAnyContent {
                TFLoading(.block).frame(maxWidth: .infinity)
            } else if rows.isEmpty {
                TFEmptyState(icon: "tray.full", text: "Материалов задач пока нет")
                    .padding(.horizontal, TFSpacing.screenHorizontal)
            } else {
                TFCard(padding: 0, surface: .grouped) { knowledgeRows(rows, expanded: expanded) }
                    .padding(.horizontal, TFSpacing.screenHorizontal)
            }
        }
        .tfNativeHeader("Материалы задач")
    }

    private var notesErrors: some View {
        VStack(spacing: TFSpacing.xs) {
            TFErrorBanner(viewModel.foldersErrorMessage)
            TFErrorBanner(viewModel.notesErrorMessage)
            TFErrorBanner(viewModel.actionErrorMessage)
        }
        .padding(.horizontal, TFSpacing.screenHorizontal)
    }

    private func knowledgeRows(_ rows: [NotesTreeRow], expanded: Set<Int>) -> some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(rows) { row in
                if row.id != rows.first?.id {
                    TFDivider(inset: TFSpacing.lg)
                }
                rowView(row, expanded: expanded)
            }
        }
    }

    private var notesMenu: some View {
        @Bindable var notes = viewModel
        return Menu {
            Button { Task { await createNoteAndNavigate() } } label: {
                Label("Новый документ", systemImage: "doc.text")
            }
            Button { viewModel.isCreatingFolder = true } label: {
                Label("Создать папку", systemImage: "folder")
            }
            Button { viewModel.enterSelecting() } label: {
                Label("Выбрать элементы", systemImage: "checklist")
            }
            Menu("Сортировка", systemImage: "arrow.up.arrow.down") {
                Picker("Порядок заметок", selection: $notes.noteDateOrder) {
                    ForEach(NotesDateOrder.allCases) { order in
                        Text(order.title).tag(order)
                    }
                }
            }
            Divider()
            Button {
                Task {
                    shareURLs = await viewModel.exportAllToMarkdownFiles()
                    if !shareURLs.isEmpty { presentShareSheet(urls: shareURLs) }
                }
            } label: {
                Label("Экспорт заметок в Markdown", systemImage: "square.and.arrow.up")
            }
            .disabled(viewModel.isExporting)
        } label: {
            Image(systemName: "ellipsis")
        }
        .accessibilityLabel("Действия с заметками")
    }

    private var selectionMenu: some View {
        Menu {
            Button {
                renameText = ""
                showRenameSheet = true
            } label: {
                Label("Переименовать", systemImage: "pencil")
            }
            .disabled(!viewModel.canRenameSelection)

            Button { showMovePicker = true } label: {
                Label("Переместить в папку", systemImage: "folder")
            }
            .disabled(viewModel.selectedNoteIDs.isEmpty)

            Button {
                Task {
                    var urls: [URL] = []
                    for id in viewModel.selectedNoteIDs {
                        if let note = viewModel.notes.first(where: { $0.id == id }),
                           let url = await viewModel.exportNoteToMarkdownFile(noteID: id, title: note.title) {
                            urls.append(url)
                        }
                    }
                    shareURLs = urls
                    if !shareURLs.isEmpty { presentShareSheet(urls: shareURLs) }
                }
            } label: {
                Label("Выгрузить в Markdown", systemImage: "square.and.arrow.up")
            }

            Divider()

            Button(role: .destructive) { showDeleteConfirm = true } label: {
                Label("Удалить", systemImage: "trash")
            }
        } label: {
            Image(systemName: "ellipsis")
        }
        .accessibilityLabel("Ещё")
        .disabled(!viewModel.hasSelection)
        .accessibilityLabel("Действия с выбранным")
    }

    // MARK: - Инлайн-форма «Создать папку»

    private var createFolderRow: some View {
        HStack(spacing: TFSpacing.sm) {
            TFTextField("Название папки", text: $viewModel.newFolderName)
            Button(viewModel.isSavingFolder ? "Создаём…" : "Создать") {
                Task { await viewModel.submitCreateFolder() }
            }
            .tfText(.body)
            .foregroundStyle(Color.tfRed)
            .disabled(viewModel.isSavingFolder || viewModel.newFolderName.trimmingCharacters(in: .whitespaces).isEmpty)
            Button("Отмена") { viewModel.isCreatingFolder = false; viewModel.newFolderName = "" }
                .tfText(.body)
                .foregroundStyle(Color.tfSub)
        }
        .padding(.horizontal, TFSpacing.screenHorizontal)
        .padding(.vertical, TFSpacing.sm)
    }

    // MARK: - Строка дерева

    @ViewBuilder
    private func rowView(_ row: NotesTreeRow, expanded: Set<Int>) -> some View {
        switch row.kind {
        case .folder(let folder, let noteCount, let latestNote):
            folderRow(row, folder: folder, noteCount: noteCount, latestNote: latestNote, isExpanded: expanded.contains(folder.id))
        case .note(let note):
            noteRow(row, note: note)
        }
    }

    private func folderRow(
        _ row: NotesTreeRow,
        folder: ApiJournalFolder,
        noteCount: Int,
        latestNote: NoteListItem?,
        isExpanded: Bool
    ) -> some View {
        Button {
            if viewModel.isSelecting { viewModel.toggleSelected(row) }
            else { viewModel.toggleExpanded(folder.id) }
        } label: {
            HStack(spacing: TFSpacing.sm) {
                indentGuides(row)
                if viewModel.isSelecting {
                    TFCheckbox(isChecked: viewModel.isSelected(row))
                }
                Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                    .tfTypeFont(size: 12, weight: .semibold)
                    .foregroundStyle(Color.tfDim)
                    .frame(width: 16)
                Image(systemName: "folder")
                    .foregroundStyle(Color.tfSub)
                VStack(alignment: .leading, spacing: 2) {
                    Text(folder.name)
                        .tfText(.body)
                        .foregroundStyle(Color.tfText)
                        .lineLimit(1)
                    if let latestNote {
                        Text(latestNote.title.isEmpty ? "Документ без названия" : latestNote.title)
                            .tfText(.caption)
                            .foregroundStyle(Color.tfSub)
                            .lineLimit(1)
                        Text("Обновлено \(updatedDateText(for: latestNote))")
                            .tfText(.caption)
                            .foregroundStyle(Color.tfDim)
                    } else {
                        Text("Документов пока нет")
                            .tfText(.caption)
                            .foregroundStyle(Color.tfDim)
                    }
                }
                Spacer()
                Text("\(noteCount)")
                    .tfText(.action)
                    .foregroundStyle(Color.tfDim)
            }
            .padding(.horizontal, TFSpacing.screenHorizontal)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(TFTapRowStyle())
        // Чекбокс внутри строки — индикатор (создаётся без `action` и сам
        // скрыт от VoiceOver), поэтому состояние отметки объявляет кнопка
        // строки: без этого пользователь не слышит, выбрана папка или нет.
        .accessibilityAddTraits(viewModel.isSelecting && viewModel.isSelected(row) ? .isSelected : [])
    }

    private func noteRow(_ row: NotesTreeRow, note: NoteListItem) -> some View {
        Group {
            if viewModel.isSelecting {
                Button { viewModel.toggleSelected(row) } label: { noteRowContent(row, note: note) }
                    .buttonStyle(TFTapRowStyle())
                    // См. комментарий в `folderRow`: состояние отметки несёт
                    // кнопка строки, а не скрытый от VoiceOver чекбокс.
                    .accessibilityAddTraits(viewModel.isSelected(row) ? .isSelected : [])
            } else {
                NavigationLink(value: AppRoute.noteEditor(noteID: note.id)) {
                    noteRowContent(row, note: note)
                }
                .buttonStyle(TFTapRowStyle())
            }
        }
    }

    private func noteRowContent(_ row: NotesTreeRow, note: NoteListItem) -> some View {
        HStack(spacing: TFSpacing.sm) {
            indentGuides(row)
            if viewModel.isSelecting {
                TFCheckbox(isChecked: viewModel.isSelected(row))
            }
            Image(systemName: "doc.text")
                .foregroundStyle(Color.tfDim)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 2) {
                Text(note.title.isEmpty ? "Без названия" : note.title)
                    .tfText(.body)
                    .foregroundStyle(Color.tfText)
                    .lineLimit(1)
                if !note.preview.isEmpty {
                    Text(note.preview)
                        .tfText(.action)
                        .foregroundStyle(Color.tfSub)
                        .lineLimit(1)
                }
                // Заметка могла не попасть в смысловой поиск — человек должен
                // это видеть там, где список, а не искать в другом месте
                // (сервер отдаёт состояние в самом списке с 09.11.2026).
                if note.index.needsAttention {
                    Text(note.index.label)
                        .tfText(.caption)
                        .foregroundStyle(Color.tfDim)
                        .lineLimit(1)
                }
                Text("Обновлено \(updatedDateText(for: note))")
                    .tfText(.caption)
                    .foregroundStyle(Color.tfDim)
                    .lineLimit(1)
            }
            Spacer()
        }
        .padding(.horizontal, TFSpacing.screenHorizontal)
        .frame(minHeight: 56)
        .contentShape(Rectangle())
    }

    /// Направляющие линии вложенности — 18px на уровень (spec «INDENT»).
    /// Упрощение против «уголков» файлового менеджера: рисуем сплошную
    /// вертикальную чёрточку на каждом уровне-предке, у которого после
    /// текущей строки ещё есть соседи (иначе — пусто, как и должно быть
    /// у последнего элемента ветки).
    private func indentGuides(_ row: NotesTreeRow) -> some View {
        HStack(spacing: 0) {
            ForEach(0..<row.depth, id: \.self) { level in
                Rectangle()
                    .fill(level < row.ancestorContinues.count && row.ancestorContinues[level] ? Color.tfStroke : Color.clear)
                    .frame(width: 1)
                    .frame(width: 18)
            }
        }
    }

    private func updatedDateText(for note: NoteListItem) -> String {
        let date = NotesDateOrder.date(of: note)
        guard date != .distantPast else { return "дата неизвестна" }
        return Self.updatedDateFormatter.string(from: date)
    }

    private static let updatedDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateFormat = "d MMM yyyy, HH:mm"
        return formatter
    }()

}

/// Системный лист «Поделиться» показываем НАПРЯМУЮ, а не через SwiftUI
/// `.sheet`: вложенный в шторку `UIActivityViewController` рисовался серой
/// пустой панелью без действий (жалоба владельца 20.09.2026) — он рассчитан
/// на собственное модальное представление.
private func presentShareSheet(urls: [URL], completion: (() -> Void)? = nil) {
    guard let scene = UIApplication.shared.connectedScenes
        .compactMap({ $0 as? UIWindowScene })
        .first(where: { $0.activationState == .foregroundActive }),
        let root = scene.keyWindow?.rootViewController
    else {
        completion?()
        return
    }
    var top = root
    while let presented = top.presentedViewController { top = presented }
    let controller = UIActivityViewController(activityItems: urls, applicationActivities: nil)
    if let completion {
        controller.completionWithItemsHandler = { _, _, _, _ in completion() }
    }
    if let popover = controller.popoverPresentationController {
        popover.sourceView = top.view
        popover.sourceRect = CGRect(
            x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0
        )
        popover.permittedArrowDirections = []
    }
    top.present(controller, animated: true)
}


private struct NotebookResearchScreen: View {
    @Environment(\.dismiss) private var dismiss
    @State private var showsExportError = false
    @StateObject private var navigation = NotebookResearchNavigation()

    // Match Notebook’s canvas in both system appearances. Only the background
    // extends under the status and home indicators; controls stay in bounds.
    private static let canvas = UIColor { traits in
        if traits.userInterfaceStyle == .dark {
            return UIColor(red: 25.0 / 255, green: 27.0 / 255, blue: 30.0 / 255, alpha: 1)
        }
        return UIColor(red: 244.0 / 255, green: 240.0 / 255, blue: 232.0 / 255, alpha: 1)
    }

    var body: some View {
        NotebookResearchView(navigation: navigation, onExportFailure: { showsExportError = true })
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { Color(uiColor: Self.canvas).ignoresSafeArea() }
            .overlay(alignment: .topLeading) {
                TFIconButton("chevron.left", label: "Назад") {
                    if !navigation.returnToLibrary() { dismiss() }
                }
                .padding(.leading, TFSpacing.xs)
            }
            .alert("Не удалось сохранить Markdown", isPresented: $showsExportError) {
                Button("Закрыть", role: .cancel) {}
            } message: {
                Text("Проверьте соединение и попробуйте ещё раз.")
            }
    }
}

@MainActor
private final class NotebookResearchNavigation: ObservableObject {
    weak var webView: WKWebView?
    private var returning = false

    // An inner screen always returns to the library, even on a deep link.
    // The browser history may contain another section or an external page.
    func returnToLibrary() -> Bool {
        guard let webView, let current = webView.url else { return false }
        let origin = APIClient.baseURL
        guard NotebookDownloadPolicy.sameOrigin(current, as: origin),
              current.path.hasPrefix("/research/"),
              current.path != "/research/",
              let library = URL(string: "/research/", relativeTo: origin)?.absoluteURL
        else { return false }
        if returning { return true }
        returning = true
        webView.evaluateJavaScript(
            "!window.dispatchEvent(new Event('taskflow:notebook-home', { cancelable: true }))"
        ) { [weak self, weak webView] handled, _ in
            self?.returning = false
            guard (handled as? Bool) != true, let webView,
                  webView.url == current else { return }
            // Older cached web bundles have no router bridge.
            webView.load(URLRequest(url: library))
        }
        return true
    }
}

private struct NotebookResearchView: UIViewRepresentable {
    let navigation: NotebookResearchNavigation
    let onExportFailure: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(origin: APIClient.baseURL, onExportFailure: onExportFailure)
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.applicationNameForUserAgent = "TaskFlowNotebook TaskFlowNotebookNativeBack"
        let view = WKWebView(frame: .zero, configuration: configuration)
        navigation.webView = view
        view.navigationDelegate = context.coordinator
        view.scrollView.contentInsetAdjustmentBehavior = .never
        view.scrollView.bounces = false
        view.isOpaque = false
        view.backgroundColor = .clear
        guard let token = KeychainService.shared.token,
              let host = APIClient.baseURL.host,
              let url = URL(string: "/research/", relativeTo: APIClient.baseURL)?.absoluteURL,
              let cookie = HTTPCookie(properties: [
                .domain: host, .path: "/research/", .name: "tf_notebook",
                .value: token, .expires: Date().addingTimeInterval(3600),
                HTTPCookiePropertyKey("HttpOnly"): "TRUE",
                HTTPCookiePropertyKey("SameSite"): "Strict"
              ]) else { return view }
        configuration.websiteDataStore.httpCookieStore.setCookie(cookie) {
            view.load(URLRequest(url: url))
        }
        return view
    }
    func updateUIView(_ uiView: WKWebView, context: Context) {
        context.coordinator.onExportFailure = onExportFailure
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.navigationDelegate = nil
        coordinator.cancelDownloads()
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKDownloadDelegate {
        private let origin: URL
        private var destinations: [ObjectIdentifier: URL] = [:]
        private var downloads: [ObjectIdentifier: WKDownload] = [:]
        var onExportFailure: () -> Void

        init(origin: URL, onExportFailure: @escaping () -> Void) {
            self.origin = origin
            self.onExportFailure = onExportFailure
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if isArtifactLink(action) {
                decisionHandler(.download)
            } else {
                decisionHandler(action.shouldPerformDownload ? .cancel : .allow)
            }
        }

        func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
            guard isArtifactLink(navigationAction) else {
                download.cancel { _ in }
                return
            }
            downloads[ObjectIdentifier(download)] = download
            download.delegate = self
        }

        func download(_ download: WKDownload, willPerformHTTPRedirection response: HTTPURLResponse,
                      newRequest request: URLRequest, decisionHandler: @escaping (WKDownload.RedirectPolicy) -> Void) {
            decisionHandler(allows(request) ? .allow : .cancel)
        }

        func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                      suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
            let id = ObjectIdentifier(download)
            guard downloads[id] != nil,
                  let http = response as? HTTPURLResponse, http.statusCode == 200,
                  http.mimeType?.lowercased() == "text/markdown",
                  let url = response.url, NotebookDownloadPolicy.allows(url, method: "GET", origin: origin)
            else {
                downloads.removeValue(forKey: id)
                completionHandler(nil)
                onExportFailure()
                return
            }

            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("TaskFlow-Notebook-\(UUID().uuidString)", isDirectory: true)
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
                let file = directory.appendingPathComponent(NotebookDownloadPolicy.markdownFilename(suggestedFilename))
                destinations[id] = file
                completionHandler(file)
            } catch {
                downloads.removeValue(forKey: id)
                completionHandler(nil)
                onExportFailure()
            }
        }

        func downloadDidFinish(_ download: WKDownload) {
            let id = ObjectIdentifier(download)
            guard downloads.removeValue(forKey: id) != nil,
                  let file = destinations.removeValue(forKey: id) else { return }
            presentShareSheet(urls: [file]) {
                try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
            }
        }

        func download(_ download: WKDownload, didFailWithError error: any Error, resumeData: Data?) {
            let id = ObjectIdentifier(download)
            guard downloads.removeValue(forKey: id) != nil else { return }
            removeTemporaryFile(id)
            onExportFailure()
        }

        func cancelDownloads() {
            let pending = downloads
            downloads.removeAll()
            for (id, download) in pending {
                download.cancel { _ in }
                removeTemporaryFile(id)
            }
        }

        private func isArtifactLink(_ action: WKNavigationAction) -> Bool {
            guard action.navigationType == .linkActivated, action.sourceFrame.isMainFrame,
                  action.targetFrame?.isMainFrame != false, let source = action.sourceFrame.request.url,
                  NotebookDownloadPolicy.sameOrigin(source, as: origin) else { return false }
            return allows(action.request)
        }

        private func allows(_ request: URLRequest) -> Bool {
            guard let url = request.url, let method = request.httpMethod else { return false }
            return NotebookDownloadPolicy.allows(url, method: method, origin: origin)
        }

        private func removeTemporaryFile(_ id: ObjectIdentifier) {
            if let file = destinations.removeValue(forKey: id) {
                try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
            }
        }
    }
}
