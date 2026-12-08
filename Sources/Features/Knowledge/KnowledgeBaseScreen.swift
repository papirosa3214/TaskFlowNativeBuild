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
            if viewModel.isLoading && viewModel.datasets.isEmpty { TFLoading(.inline) }
            ForEach(viewModel.shelves) { shelf in
                VStack(alignment: .leading, spacing: TFSpacing.xs) {
                    if shelf.sectionId != nil {
                        Text(shelf.title)
                            .tfText(.action)
                            .foregroundStyle(Color.tfSub)
                            .contextMenu { sectionMenu(shelf) }
                    }
                    ForEach(viewModel.datasets(on: shelf)) { dataset in
                        KnowledgeDatasetBranch(dataset: dataset, revision: revision, open: open)
                            .contextMenu { datasetMenu(dataset) }
                    }
                }
            }
            ForEach(viewModel.disabledDatasets) { dataset in
                HStack {
                    Label(dataset.name, systemImage: "folder")
                    Spacer()
                    Button("Вернуть в поиск") { Task { await viewModel.setEnabled(dataset, true) } }
                }
                .tfText(.action)
                .foregroundStyle(Color.tfSub)
            }
            KnowledgeEmbedStatusRow(label: viewModel.embedLabel, state: viewModel.embedState)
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
        } message: { Text("Датасеты и документы останутся без раздела.") }
    }

    @ViewBuilder private func sectionMenu(_ shelf: KnowledgeShelf) -> some View {
        if let section = viewModel.sections.first(where: { $0.id == shelf.sectionId }) {
            Button("Переименовать", systemImage: "pencil") {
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
    let label: String
    let state: String

    private var color: Color {
        switch state {
        case "ready": Color.tfGreen
        case "busy": Color.tfOrange
        default: Color.tfSub
        }
    }

    var body: some View {
        HStack(spacing: TFSpacing.sm) {
            Circle()
                .fill(color)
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
                Text("Раздел — это полка датасетов по теме: «Документация», «Код», «Исследования».")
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
