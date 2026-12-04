import SwiftUI

/// Настройки → «База знаний»: те же заготовки промптов, что в композере чата,
/// но списком с правкой, созданием, импортом из файла и удалением
/// (владелец 04.12.2026: «просты добавь и их сохранение в настройках»).
struct PromptLibrarySettingsScreen: View {
    @Environment(APIClient.self) private var api
    @State private var snippets: [PromptSnippet] = []
    @State private var editing: PromptSnippet?
    @State private var isEditorOpen = false
    @State private var isImportOpen = false
    @State private var errorText: String?
    @State private var isLoading = true

    var body: some View {
        List {
            Section {
                Text("Заготовки подкрепляют запрос ожидаемым действием роли. В чате они открываются кнопкой-книжкой рядом с «+».")
                    .tfText(.meta).foregroundStyle(Color.tfSub)
            }
            Section("Заготовки") {
                ForEach(snippets) { snippet in
                    Button { editing = snippet; isEditorOpen = true } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(snippet.title).tfText(.body).foregroundStyle(Color.tfText)
                            if !snippet.whenToUse.isEmpty {
                                Text(snippet.whenToUse).tfText(.meta).foregroundStyle(Color.tfSub)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("settings.prompt.\(snippet.title)")
                    .swipeActions {
                        Button(role: .destructive) {
                            Task { try? await api.deletePromptSnippet(id: snippet.id); await reload() }
                        } label: { Label("Удалить", systemImage: "trash") }
                    }
                }
                if isLoading { ProgressView() }
                if let errorText { Text(errorText).tfText(.meta).foregroundStyle(Color.tfCoral) }
            }
            Section {
                Button { editing = nil; isEditorOpen = true } label: { Label("Новая заготовка", systemImage: "plus") }
                Button { isImportOpen = true } label: { Label("Импорт из файла", systemImage: "doc.badge.plus") }
            }
        }
        .navigationTitle("База знаний")
        .navigationBarTitleDisplayMode(.inline)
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

    private func reload() async {
        isLoading = true
        defer { isLoading = false }
        do { snippets = try await api.promptSnippets(); errorText = nil }
        catch { errorText = error.localizedDescription }
    }
}

/// Форма заготовки для настроек: название, «когда применять», текст.
struct PromptSnippetEditor: View {
    let snippet: PromptSnippet?
    let onSave: (String, String, String) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var when = ""
    @State private var bodyText = ""
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Название") { TextField("Коротко, 2–3 слова", text: $title) }
                Section("Когда применять") { TextField("Одна строка, по ней и выбираю", text: $when) }
                Section("Текст") { TextEditor(text: $bodyText).frame(minHeight: 160) }
                if let errorText { Text(errorText).foregroundStyle(Color.tfCoral) }
            }
            .navigationTitle(snippet == nil ? "Новая заготовка" : "Правка")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") {
                        Task {
                            do { try await onSave(title, when, bodyText); dismiss() }
                            catch { errorText = error.localizedDescription }
                        }
                    }.disabled(title.isEmpty || bodyText.isEmpty)
                }
            }
            .onAppear {
                guard let snippet else { return }
                title = snippet.title; when = snippet.whenToUse; bodyText = snippet.body
            }
        }
    }
}

/// Импорт из файла: владелец вставляет текст файла (JSON-массив или блоки
/// «Заголовок :: когда» + тело) — разбор делает сервер. Тот же импорт
/// доступен в шторке чата; сама форма живёт здесь одна, без копий.
struct PromptSnippetImport: View {
    let onImport: (String) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Содержимое файла") { TextEditor(text: $text).frame(minHeight: 220) }
                Section {
                    Text("JSON: [{\"title\": \"…\", \"when_to_use\": \"…\", \"body\": \"…\"}] или блоки текста: заголовок, затем текст.")
                        .tfText(.meta).foregroundStyle(Color.tfSub)
                }
                if let errorText { Text(errorText).foregroundStyle(Color.tfCoral) }
            }
            .navigationTitle("Импорт из файла")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Импортировать") {
                        Task {
                            do { try await onImport(text); dismiss() }
                            catch { errorText = error.localizedDescription }
                        }
                    }.disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
