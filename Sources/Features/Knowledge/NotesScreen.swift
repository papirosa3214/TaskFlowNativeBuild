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
    @Environment(RealtimeClient.self) private var realtime
    @State private var opensNotes = false
    @State private var notebookPage: KnowledgeWebPage?
    private let startsNewNote: Bool
    @State private var hasStartedNewNote = false
    @State private var pendingNoteID: String?
    @State private var isCreatingNote = false

    public init(startsNewNote: Bool = false) { self.startsNewNote = startsNewNote }

    public var body: some View {
        ZStack {
            TFScreenFill()
            ScrollView {
                VStack(alignment: .leading, spacing: TFSpacing.sm) {
                    TFSectionHeader("Хранилище", style: .inbox, trailing: { AnyView(TFInfoHint("Исследования — завершённые проверенные отчёты. Документы и источники — единая библиотека оригиналов, тематических папок и доказательств, которые можно выбирать для блокнота. Заметки — самостоятельные короткие записи. Память агентов хранится отдельно.")) })
                    TFCard(padding: 0, surface: .grouped) {
                        TFListRow(icon: "doc.text.magnifyingglass", iconStyle: .plain, title: "Исследования", subtitle: "Готовые отчёты", subtitleStyle: .caption) { notebookPage = .reports }
                            .hintAnchor(HintAnchorID.knowledgeAsk)
                            .accessibilityIdentifier("knowledge.openResearch")
                        TFDivider(inset: TFSpacing.lg)
                        TFListRow(icon: "books.vertical", iconStyle: .plain, title: "Документы и источники", subtitle: "Единая библиотека и оригиналы", subtitleStyle: .caption) { notebookPage = .materials }
                            .hintAnchor(HintAnchorID.knowledgeShelves)
                            .accessibilityIdentifier("knowledge.materialLibrary")
                        TFDivider(inset: TFSpacing.lg)
                        TFListRow(icon: "note.text", iconStyle: .plain, title: "Заметки", subtitle: "Личные записи и папки", subtitleStyle: .caption) { opensNotes = true }
                    }
                }
                .padding(.horizontal, TFSpacing.screenHorizontal)
                .padding(.vertical, TFSpacing.sm)
            }
            .refreshable { await reload() }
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
                Button { Task { await createNoteAndNavigate() } } label: {
                    Label("Новая заметка", systemImage: "plus")
                }
                .hintAnchor(HintAnchorID.knowledgeCreate)
            }
        }
        .navigationDestination(isPresented: $opensNotes) {
            NotesDirectoryPage(viewModel: viewModel, materials: false, reload: reload)
        }
        .navigationDestination(item: $pendingNoteID) { id in routeDestination(.noteEditor(noteID: id)) }
        .fullScreenCover(item: $notebookPage) { page in NotebookResearchScreen(page: page) }
        .onChange(of: opensNotes) { _, isOpen in
            if !isOpen {
                viewModel.exitSelecting()
                viewModel.isCreatingFolder = false
                viewModel.newFolderName = ""
            }
        }
        .onChange(of: realtime.entityRevision) { _, _ in Task { await reload() } }
    }

    private func reload() async { await viewModel.load() }
    private func createNoteAndNavigate() async {
        guard !isCreatingNote, pendingNoteID == nil else { return }
        isCreatingNote = true
        defer { isCreatingNote = false }
        if let id = await viewModel.createNote() { pendingNoteID = id }
    }
}

private enum KnowledgeWebPage: String, Identifiable {
    case reports = "/research/reports"
    case materials = "/research/library"
    var id: String { rawValue }
}

/// Отдельный View назначения: состояние дерева читается в его body, а не
/// в отложенном замыкании navigationDestination родительского экрана.
/// Тогда Observation перерисовывает открытый список сразу после изменения.
private struct NotesDirectoryPage: View {
    @Bindable var viewModel: NotesViewModel
    let materials: Bool
    let reload: @MainActor () async -> Void
    @State private var openedNoteID: String?
    @State private var isCreatingNote = false

    @State private var showRenameSheet = false
    @State private var renameText = ""
    @State private var showMovePicker = false
    @State private var showDeleteConfirm = false
    @State private var shareURLs: [URL] = []

    var body: some View {
        let groups = NotesTreeRow.groupRootFolders(viewModel.rows)
        let expanded = viewModel.expandedFolderIDs
        Group {
            if materials {
                materialsPage(rows: groups.artifacts, expanded: expanded)
            } else {
                notesPage(rows: groups.regular, expanded: expanded)
            }
        }
        // Вложенный список владеет своим редактором. Переход через корневой
        // NavigationPath или состояние родителя открывал экран под списком.
        .navigationDestination(item: $openedNoteID) { id in
            NoteEditorScreen(noteID: id)
        }
    }

    private func openNote(_ id: String) {
        guard openedNoteID == nil else { return }
        openedNoteID = id
    }

    private func createNoteAndNavigate() async {
        guard !isCreatingNote, openedNoteID == nil else { return }
        isCreatingNote = true
        defer { isCreatingNote = false }
        if let id = await viewModel.createNote() { openNote(id) }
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
                Button { openNote(note.id) } label: {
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
    let page: KnowledgeWebPage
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
        NotebookResearchView(navigation: navigation, entryPath: page.rawValue, onExportFailure: { showsExportError = true })
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { Color(uiColor: Self.canvas).ignoresSafeArea() }
            .overlay(alignment: .topLeading) {
                TFIconButton("chevron.left", label: "Назад") {
                    if !navigation.returnToLibrary(entryPath: page.rawValue) { dismiss() }
                }
                .padding(.leading, TFSpacing.xs)
            }
            .alert("Не удалось сохранить файл", isPresented: $showsExportError) {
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
    func returnToLibrary(entryPath: String) -> Bool {
        guard let webView, let current = webView.url else { return false }
        let origin = APIClient.baseURL
        guard NotebookDownloadPolicy.sameOrigin(current, as: origin),
              current.path.hasPrefix("/research/"),
              current.path != entryPath,
              let library = URL(string: entryPath, relativeTo: origin)?.absoluteURL
        else { return false }
        if returning { return true }
        if entryPath != "/research/" { webView.load(URLRequest(url: library)); return true }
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
    let entryPath: String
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
              let url = URL(string: entryPath, relativeTo: APIClient.baseURL)?.absoluteURL,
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
                  let url = response.url, NotebookDownloadPolicy.allows(url, method: "GET", origin: origin),
                  NotebookDownloadPolicy.validContentType(http.mimeType, for: url)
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
                let file = directory.appendingPathComponent(NotebookDownloadPolicy.filename(suggestedFilename, for: url))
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
