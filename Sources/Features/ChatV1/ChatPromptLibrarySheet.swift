import SwiftUI

struct ChatPromptLibraryRole: Identifiable, Hashable {
    let id: String
    let key: String
    let title: String
}

/// «База знаний» композера (владелец 04.12.2026): заготовки промптов и навыки
/// роли в одном месте — между «+» и кольцом контекста.
///
/// Владелец выбирает заготовку по короткому названию и строке «когда
/// применять», отмечает нужные и вставляет их в поле ввода. Правку, создание
/// и импорт из файла делает сервер (`/api/prompt-snippets`), телефон только
/// показывает пришедшее и передаёт действия — своей логики тут нет.
struct ChatPromptLibrarySheet: View {
    let chatID: String
    let skillRoles: [ChatPromptLibraryRole]
    let onInsert: (String) -> Void
    let onSelectSkill: (ChatSlashCommand, ChatPromptLibraryRole) -> Void

    private let api = APIClient()
    @Environment(\.dismiss) private var dismiss
    @State private var snippets: [PromptSnippet] = []
    @State private var skills: [ChatSlashCommand] = []
    @State private var pickedRoleID: String?
    @State private var loadedRoleID: String?
    @State private var skillErrorText: String?
    @State private var query = ""
    @State private var section: Section = .snippets
    @State private var selected: Set<String> = []
    @State private var errorText: String?
    @State private var editing: PromptSnippet?
    @State private var isEditorOpen = false
    @State private var isImportOpen = false
    @State private var isLoading = true

    private enum Section: String, CaseIterable { case snippets = "Заготовки", skills = "Навыки" }

    var body: some View {
        NavigationStack {
            List {
                Picker("Раздел", selection: $section) {
                    ForEach(Section.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .listRowInsets(rowInsets)

                switch section {
                case .snippets: snippetRows
                case .skills: skillRows
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Поиск")
            .navigationTitle("База знаний")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button { isImportOpen = true } label: { Image(systemName: "doc.badge.plus") }
                        .accessibilityLabel("Импорт из файла")
                    Button { editing = nil; isEditorOpen = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel("Новая заготовка")
                    if section == .snippets && !selected.isEmpty {
                        Button("Вставить") { insertSelected() }.bold()
                    }
                }
            }
            .task { await reload() }
            .task(id: section == .skills ? effectiveRole?.id : nil) {
                guard section == .skills, let role = effectiveRole, loadedRoleID != role.id else { return }
                await loadSkills(for: role)
            }
            .tfSheet(isPresented: $isEditorOpen) {
                PromptSnippetEditor(snippet: editing) { title, when, body in
                    if let editing {
                        try await api.updatePromptSnippet(id: editing.id, title: title, whenToUse: when, body: body)
                    } else {
                        try await api.createPromptSnippet(title: title, whenToUse: when, body: body)
                    }
                    await reload()
                }
            }
            .tfSheet(isPresented: $isImportOpen) {
                PromptSnippetImport { text in
                    _ = try await api.importPromptSnippets(text: text)
                    await reload()
                }
            }
        }
    }

    private var rowInsets: EdgeInsets {
        EdgeInsets(top: TFSpacing.sm, leading: TFSpacing.lg,
                   bottom: TFSpacing.sm, trailing: TFSpacing.lg)
    }

    @ViewBuilder
    private var snippetRows: some View {
        if isLoading {
            TFLoading(.inline).listRowBackground(Color.clear)
        }
        ForEach(filteredSnippets) { snippet in
            let isSelected = selected.contains(snippet.id)
            Button {
                selected.formSymmetricDifference([snippet.id])
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: TFSpacing.sm) {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(isSelected ? Color.accentColor : Color.tfDim)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: TFSpacing.xs) {
                        rowTitle(snippet.title)
                        if !snippet.whenToUse.isEmpty {
                            rowDetail(snippet.whenToUse, color: .tfSub)
                        }
                        if !snippet.body.isEmpty {
                            rowDetail(snippet.body, color: .tfDim)
                        }
                    }
                    .layoutPriority(1)
                }
                .frame(maxWidth: .infinity, minHeight: TFHitTarget.min, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityIdentifier("prompt.snippet.\(snippet.title)")
            .listRowBackground(Color.clear)
            .listRowInsets(rowInsets)
            .swipeActions {
                Button(role: .destructive) {
                    Task { try? await api.deletePromptSnippet(id: snippet.id); await reload() }
                } label: { Label("Удалить", systemImage: "trash") }
                Button {
                    editing = snippet; isEditorOpen = true
                } label: { Label("Править", systemImage: "pencil") }
            }
        }
        if let errorText {
            rowDetail(errorText, color: .tfSub).listRowBackground(Color.clear)
        } else if !isLoading && filteredSnippets.isEmpty {
            rowDetail(query.isEmpty ? "Нет заготовок" : "Ничего не найдено", color: .tfSub)
                .listRowBackground(Color.clear)
        }
    }

    private var effectiveRole: ChatPromptLibraryRole? {
        skillRoles.first { $0.id == pickedRoleID } ?? skillRoles.first
    }

    @ViewBuilder
    private var skillRows: some View {
        if let role = effectiveRole {
            if skillRoles.count > 1 {
                Picker("Роль", selection: Binding(
                    get: { effectiveRole?.id ?? role.id },
                    set: { pickedRoleID = $0 }
                )) {
                    ForEach(skillRoles) { candidate in
                        Text(candidate.title).tag(candidate.id)
                    }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(rowInsets)
                .accessibilityIdentifier("prompt.skills.role")
            }

            if loadedRoleID != role.id {
                TFLoading(.inline).listRowBackground(Color.clear)
            } else if let skillErrorText {
                rowDetail(skillErrorText, color: .tfSub).listRowBackground(Color.clear)
                Button("Повторить") {
                    Task { await loadSkills(for: role) }
                }
                .listRowBackground(Color.clear)
            } else if filteredSkills.isEmpty {
                rowDetail(query.isEmpty ? "У этой роли нет доступных навыков" : "Ничего не найдено", color: .tfSub)
                    .listRowBackground(Color.clear)
            } else {
                ForEach(filteredSkills) { skill in
                    Button {
                        onSelectSkill(skill, role)
                        dismiss()
                    } label: {
                        VStack(alignment: .leading, spacing: TFSpacing.xs) {
                            rowTitle(skill.title)
                            if !skill.description.isEmpty {
                                rowDetail(skill.description, color: .tfSub)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: TFHitTarget.min, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Добавить навык в черновик сообщения")
                    .accessibilityIdentifier("prompt.skill.\(skill.id)")
                    .listRowBackground(Color.clear)
                    .listRowInsets(rowInsets)
                }
            }
        } else {
            rowDetail("В этом чате нет роли, для которой можно выбрать навык", color: .tfSub)
                .listRowBackground(Color.clear)
        }
    }

    private func rowTitle(_ title: String) -> some View {
        Text(title)
            .tfText(.body)
            .foregroundStyle(Color.tfText)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func rowDetail(_ text: String, color: Color) -> some View {
        Text(text)
            .tfText(.action)
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var filteredSnippets: [PromptSnippet] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return snippets }
        return snippets.filter {
            $0.title.lowercased().contains(q) || $0.whenToUse.lowercased().contains(q) || $0.body.lowercased().contains(q)
        }
    }

    private var filteredSkills: [ChatSlashCommand] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return skills }
        return skills.filter {
            $0.title.localizedCaseInsensitiveContains(q)
                || $0.description.localizedCaseInsensitiveContains(q)
                || $0.invocation.localizedCaseInsensitiveContains(q)
        }
    }

    private func reload() async {
        isLoading = true
        defer { isLoading = false }
        do {
            snippets = try await api.promptSnippets()
            errorText = nil
        } catch {
            errorText = "Не удалось загрузить заготовки: \(error.localizedDescription)"
        }
    }

    private func loadSkills(for role: ChatPromptLibraryRole) async {
        guard effectiveRole?.id == role.id else { return }
        loadedRoleID = nil
        skillErrorText = nil
        do {
            let controls = try await api.chatComposerControls(chatID: chatID, roleID: role.id)
            guard !Task.isCancelled, effectiveRole?.id == role.id else { return }
            skills = controls.commands.filter { $0.kind == "skill" }
            loadedRoleID = role.id
        } catch {
            guard !Task.isCancelled, effectiveRole?.id == role.id else { return }
            skillErrorText = "Не удалось загрузить навыки: \(error.localizedDescription)"
            loadedRoleID = role.id
        }
    }

    /// Вставляет выбранные заготовки текстом в поле ввода — подряд, каждая с
    /// новой строки; ничего скрытого не отправляется.
    private func insertSelected() {
        let text = snippets
            .filter { selected.contains($0.id) }
            .sorted { $0.sortOrder < $1.sortOrder }
            .map(\.body)
            .joined(separator: "\n\n")
        guard !text.isEmpty else { return }
        onInsert(text)
        dismiss()
    }
}
