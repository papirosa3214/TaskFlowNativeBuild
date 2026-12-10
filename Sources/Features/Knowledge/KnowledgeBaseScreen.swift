import SwiftUI

/// Узлы AgentMemory в общем дереве NotesScreen. Папки и заметки дневника
/// остаются исходниками; управление наборами отправляет решения серверу.
struct KnowledgeLibraryBranches: View {
    @Bindable var viewModel: KnowledgeBaseViewModel
    let revision: Int
    let open: (KnowledgeDocumentDestination) -> Void
    @State private var sectionEditor: SectionEditorState?
    @State private var rolesEditor: ApiKnowledgeDataset?
    @State private var pendingSectionDeletion: KnowledgeSection?

    var body: some View {
        VStack(alignment: .leading, spacing: TFSpacing.sm) {
            TFErrorBanner(viewModel.errorMessage, variant: .block)
            if viewModel.isLoading && viewModel.datasets.isEmpty {
                TFLoading(.inline)
            } else if viewModel.shelves.isEmpty && viewModel.disabledDatasets.isEmpty && viewModel.errorMessage == nil {
                TFCard(surface: .grouped) {
                    Text("Коллекций пока нет")
                        .tfText(.body)
                        .foregroundStyle(Color.tfSub)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            ForEach(viewModel.shelves) { shelf in
                collectionShelf(shelf)
            }
            if !viewModel.disabledDatasets.isEmpty {
                disabledCollections
            }
            if viewModel.embedState == "busy" || viewModel.embedState == "down" {
                KnowledgeEmbedStatusRow(state: viewModel.embedState)
            }
        }
        .padding(.horizontal, TFSpacing.screenHorizontal)
        .hintAnchor(HintAnchorID.knowledgeShelves)
        .tfSheet(item: $sectionEditor) { state in
            KnowledgeSectionEditorSheet(state: state) { title in
                guard let title else { return }
                if let section = state.section { await viewModel.renameSection(section, title: title) }
                else { await viewModel.createSection(title) }
            }
        }
        .tfSheet(item: $rolesEditor) { dataset in
            KnowledgeRolesSheet(dataset: dataset, roles: viewModel.roles) { keys in
                await viewModel.setRoles(dataset, keys: keys)
            }
        }
        .confirmationDialog("Удалить раздел?", isPresented: Binding(
            get: { pendingSectionDeletion != nil },
            set: { if !$0 { pendingSectionDeletion = nil } }
        ), titleVisibility: .visible) {
            Button("Удалить раздел", role: .destructive) {
                guard let section = pendingSectionDeletion else { return }
                pendingSectionDeletion = nil
                Task { await viewModel.deleteSection(section) }
            }
        } message: { Text("Коллекции и документы останутся без раздела.") }
    }

    private func collectionShelf(_ shelf: KnowledgeShelf) -> some View {
        let collections = viewModel.datasets(on: shelf)
        // Один и тот же заголовок не повторяем; действия раздела остаются
        // доступны из контекстного меню единственной строки.
        let combinesMenus = shelf.sectionId != nil && collections.count == 1
            && collections.first?.name.trimmingCharacters(in: .whitespacesAndNewlines)
                .localizedCaseInsensitiveCompare(shelf.title.trimmingCharacters(in: .whitespacesAndNewlines)) == .orderedSame

        return VStack(alignment: .leading, spacing: TFSpacing.xs) {
            if shelf.sectionId != nil && !combinesMenus {
                Text(shelf.title)
                    .tfText(.action)
                    .foregroundStyle(Color.tfSub)
                    .accessibilityAddTraits(.isHeader)
                    .contextMenu { sectionMenu(shelf) }
            }
            if collections.isEmpty {
                Text("Коллекций пока нет")
                    .tfText(.caption)
                    .foregroundStyle(Color.tfDim)
            } else {
                TFCard(padding: 0, surface: .grouped) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(collections) { dataset in
                            if dataset.id != collections.first?.id {
                                TFDivider(inset: TFSpacing.lg)
                            }
                            KnowledgeDatasetBranch(dataset: dataset, revision: revision, open: open)
                                .frame(minHeight: 44)
                                .padding(.horizontal, TFSpacing.md)
                                .padding(.vertical, TFSpacing.xs)
                                .contextMenu {
                                    datasetMenu(dataset)
                                    if combinesMenus {
                                        Divider()
                                        sectionMenu(shelf)
                                    }
                                }
                        }
                    }
                }
            }
        }
    }

    private var disabledCollections: some View {
        VStack(alignment: .leading, spacing: TFSpacing.xs) {
            Text("Исключены из поиска")
                .tfText(.action)
                .foregroundStyle(Color.tfSub)
                .accessibilityAddTraits(.isHeader)
            TFCard(padding: 0, surface: .grouped) {
                VStack(spacing: 0) {
                    ForEach(viewModel.disabledDatasets) { dataset in
                        if dataset.id != viewModel.disabledDatasets.first?.id {
                            TFDivider(inset: TFSpacing.lg)
                        }
                        HStack(spacing: TFSpacing.sm) {
                            Label(dataset.name, systemImage: "folder")
                                .foregroundStyle(Color.tfText)
                            Spacer()
                            Button("Вернуть в поиск") { Task { await viewModel.setEnabled(dataset, true) } }
                        }
                        .tfText(.action)
                        .padding(.horizontal, TFSpacing.md)
                        .frame(minHeight: 44)
                    }
                }
            }
        }
    }

    @ViewBuilder private func sectionMenu(_ shelf: KnowledgeShelf) -> some View {
        if let section = viewModel.sections.first(where: { $0.id == shelf.sectionId }) {
            Button("Переименовать раздел", systemImage: "pencil") {
                sectionEditor = SectionEditorState(section: section, title: section.title)
            }
            Button("Удалить раздел", systemImage: "trash", role: .destructive) {
                pendingSectionDeletion = section
            }
        }
    }

    private func datasetMenu(_ dataset: ApiKnowledgeDataset) -> some View {
        Group {
            Button("Исключить из поиска", role: .destructive) {
                Task { await viewModel.setEnabled(dataset, false) }
            }
            Menu("Раздел") {
                Button("Без раздела") { Task { await viewModel.setSection(dataset, nil) } }
                ForEach(viewModel.sections) { section in
                    Button(section.title) { Task { await viewModel.setSection(dataset, section.id) } }
                }
            }
            Button("Доступ ролям") { rolesEditor = dataset }
        }
    }
}

/// Готовность модели эмбеддингов: можно ли прямо сейчас спрашивать базу.
private struct KnowledgeEmbedStatusRow: View {
    let state: String

    private var label: String {
        state == "busy" ? "Поиск по документам обновляется" : "Поиск по документам сейчас недоступен"
    }

    var body: some View {
        HStack(spacing: TFSpacing.sm) {
            Circle()
                .fill(state == "busy" ? Color.tfOrange : Color.tfSub)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            Text(label)
                .tfText(.action)
                .foregroundStyle(Color.tfText)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Состояние шторки раздела: `section == nil` — создание нового.
struct SectionEditorState: Identifiable, Hashable {
    var id: Int { section?.id ?? 0 }
    let section: KnowledgeSection?
    let title: String
}

/// Шторка «название раздела»: системная, закрывается свайпом, кнопок
/// «Готово»/«Закрыть» внизу нет (правило владельца 05.11.2026).
struct KnowledgeSectionEditorSheet: View {
    let state: SectionEditorState
    let onSubmit: (String?) async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var isSaving = false

    init(state: SectionEditorState, onSubmit: @escaping (String?) async -> Void) {
        self.state = state
        self.onSubmit = onSubmit
        _title = State(initialValue: state.title)
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Название раздела", text: $title)
                    .textInputAutocapitalization(.sentences)
                Text("Раздел объединяет коллекции по теме, например «Инструкции» или «Проекты».")
                    .tfText(.action)
                    .foregroundStyle(Color.tfSub)
            }
            .navigationTitle(state.section == nil ? "Новый раздел" : "Название раздела")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") {
                        isSaving = true
                        Task {
                            await onSubmit(title)
                            dismiss()
                        }
                    }
                    .disabled(isSaving || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.height(260)])
        .presentationDragIndicator(.hidden)
    }
}

/// Шторка доступов: какие роли видят датасет в поиске. Набор отправляется
/// целиком — что не выбрано, доступа не имеет.
struct KnowledgeRolesSheet: View {
    let dataset: ApiKnowledgeDataset
    let roles: [KnowledgeRole]
    let onSubmit: ([String]) async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selected: Set<String>

    init(dataset: ApiKnowledgeDataset, roles: [KnowledgeRole], onSubmit: @escaping ([String]) async -> Void) {
        self.dataset = dataset
        self.roles = roles
        self.onSubmit = onSubmit
        _selected = State(initialValue: Set((dataset.roles ?? []).map(\.key)))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(roles) { role in
                        Button {
                            if selected.contains(role.key) { selected.remove(role.key) }
                            else { selected.insert(role.key) }
                        } label: {
                            HStack {
                                Text(role.title).tfText(.body).foregroundStyle(Color.tfText)
                                Spacer()
                                if selected.contains(role.key) {
                                    Image(systemName: "checkmark").foregroundStyle(Color.tfRed)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                } footer: {
                    Text("Роль ищет только в выданных датасетах. Не отмеченные роли этот датасет не видят — так чужая тематика не засоряет им поиск.")
                        .tfText(.action)
                }
            }
            .navigationTitle(dataset.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") {
                        Task {
                            await onSubmit(Array(selected))
                            dismiss()
                        }
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.hidden)
    }
}

/// Прозрачная кнопка с кромкой. На iOS 26 это системное стекло, раньше —
/// та же подпись без заливки и с тонкой светлой кромкой. Иконка системная.
struct KnowledgeRimButton: View {
    let title: String
    var systemImage: String?
    let action: () -> Void

    var body: some View {
        if #available(iOS 26.0, *) {
            Button(action: action) { label }
                .buttonStyle(.glass)
        } else {
            Button(action: action) {
                label
                    .padding(.horizontal, TFSpacing.md)
                    .padding(.vertical, TFSpacing.xs)
            }
            .buttonStyle(.plain)
            .overlay {
                RoundedRectangle(cornerRadius: TFRadius.lg, style: .continuous)
                    .strokeBorder(Color.tfStroke, lineWidth: TFBorder.width)
            }
        }
    }

    private var label: some View {
        Group {
            if let systemImage {
                Label(title, systemImage: systemImage)
            } else {
                Text(title)
            }
        }
        .tfText(.action)
        .foregroundStyle(Color.tfText)
    }
}

extension View {
    /// Строка без своей подложки: сквозь неё виден фон экрана.
    func knowledgeRow() -> some View {
        listRowBackground(Color.clear)
            .listRowSeparatorTint(Color.tfStroke)
    }
}
