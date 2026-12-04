import SwiftUI

/// «База знаний» композера (владелец 04.12.2026): заготовки промптов и навыки
/// роли в одном месте — между «+» и кольцом контекста.
///
/// Владелец выбирает заготовку по короткому названию и строке «когда
/// применять», отмечает нужные и вставляет их в поле ввода. Правку, создание
/// и импорт из файла делает сервер (`/api/prompt-snippets`), телефон только
/// показывает пришедшее и передаёт действия — своей логики тут нет.
struct ChatPromptLibrarySheet: View {
    let role: String
    let onInsert: (String) -> Void

    @Environment(APIClient.self) private var api
    @Environment(\.dismiss) private var dismiss
    @State private var snippets: [PromptSnippet] = []
    @State private var skills: [PromptLibrarySkill] = []
    @State private var query = ""
    @State private var section: Section = .snippets
    @State private var selected: Set<String> = []
    @State private var errorText: String?
    @State private var editing: PromptSnippet?
    @State private var isEditorOpen = false
    @State private var isImportOpen = false
    @State private var importText = ""
    @State private var isLoading = true

    private enum Section: String, CaseIterable { case snippets = "Заготовки", skills = "Навыки" }

    var body: some View {
        NavigationStack {
            List {
                Picker("Раздел", selection: $section) {
                    ForEach(Section.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)

                switch section {
                case .snippets: snippetRows
                case .skills: skillRows
                }
            }
            .searchable(text: $query, prompt: "Поиск")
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
            .sheet(isPresented: $isEditorOpen) {
                PromptSnippetEditor(snippet: editing) { title, when, body in
                    if let editing {
                        try await api.updatePromptSnippet(id: editing.id, title: title, whenToUse: when, body: body)
                    } else {
                        try await api.createPromptSnippet(title: title, whenToUse: when, body: body)
                    }
                    await reload()
                }
            }
            .sheet(isPresented: $isImportOpen) {
                PromptSnippetImport { text in
                    _ = try await api.importPromptSnippets(text: text)
                    await reload()
                }
            }
        }
    }

    @ViewBuilder
    private var snippetRows: some View {
        if isLoading {
            ProgressView().listRowBackground(Color.clear)
        }
        ForEach(filteredSnippets) { snippet in
            Button {
                selected.formSymmetricDifference([snippet.id])
            } label: {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: selected.contains(snippet.id) ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(selected.contains(snippet.id) ? Color.tfAccent : Color.tfDim)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(snippet.title).tfText(.body).foregroundStyle(Color.tfText)
                        if !snippet.whenToUse.isEmpty {
                            Text(snippet.whenToUse).tfText(.meta).foregroundStyle(Color.tfSub)
                        }
                        Text(snippet.body).tfText(.meta).foregroundStyle(Color.tfDim).lineLimit(2)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("prompt.snippet.\(snippet.title)")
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
            Text(errorText).tfText(.meta).foregroundStyle(Color.tfSub)
        }
    }

    @ViewBuilder
    private var skillRows: some View {
        ForEach(filteredSkills) { skill in
            VStack(alignment: .leading, spacing: 3) {
                Text(skill.name).tfText(.body).foregroundStyle(Color.tfText)
                if let description = skill.description, !description.isEmpty {
                    Text(description).tfText(.meta).foregroundStyle(Color.tfSub).lineLimit(3)
                }
            }
        }
    }

    private var filteredSnippets: [PromptSnippet] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return snippets }
        return snippets.filter {
            $0.title.lowercased().contains(q) || $0.whenToUse.lowercased().contains(q) || $0.body.lowercased().contains(q)
        }
    }

    private var filteredSkills: [PromptLibrarySkill] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return skills }
        return skills.filter { $0.name.lowercased().contains(q) || ($0.description ?? "").lowercased().contains(q) }
    }

    private func reload() async {
        isLoading = true
        defer { isLoading = false }
        do {
            snippets = try await api.promptSnippets()
            skills = try await api.promptLibrarySkills(role: role)
            errorText = nil
        } catch {
            errorText = "Не удалось загрузить: \(error.localizedDescription)"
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
