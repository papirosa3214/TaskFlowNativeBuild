import SwiftUI

/// Каталог чистых тредов ChatV1 (`GET /api/threads`).
/// Заменяет старый список комнат: одна кнопка «Новый чат», без участников,
/// комнат, архива и старого ACL.
struct PureThreadsScreen: View {
    @Environment(\.openRoute) private var openRoute
    @State private var threads: [PureThread] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var showingCreate = false
    @State private var newTitle = ""
    @State private var isCreating = false
    @State private var renameTarget: PureThread?
    @State private var renameTitle = ""
    @State private var isMutating = false

    private let client = APIClient()

    var body: some View {
        Group {
            if isLoading && threads.isEmpty {
                TFLoading(.block)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if threads.isEmpty {
                emptyState
            } else {
                threadList
            }
        }
        .tfScreenBackground()
        .tfNativeHeader("Чаты")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    newTitle = ""
                    showingCreate = true
                } label: {
                    Image(systemName: "square.and.pencil")
                }
                .accessibilityLabel("Новый чат")
                .accessibilityIdentifier("threads.newChat")
            }
        }
        .task { await load() }
        .refreshable { await load() }
        .alert("Новый чат", isPresented: $showingCreate) {
            TextField("Название", text: $newTitle)
            Button("Создать") { Task { await createThread() } }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Название можно оставить пустым — сервер подставит своё.")
        }
        .alert("Переименовать чат", isPresented: Binding(
            get: { renameTarget != nil },
            set: { if !$0 { renameTarget = nil } }
        )) {
            TextField("Название", text: $renameTitle)
            Button("Сохранить") { Task { await renameThread() } }
            Button("Отмена", role: .cancel) { renameTarget = nil }
        }
    }

    private var emptyState: some View {
        VStack(spacing: TFSpacing.md) {
            Image(systemName: "bubble.left.and.bubble.right")
                .font(.system(size: 32, weight: .regular))
                .foregroundStyle(Color.tfDim)
            Text("Чатов пока нет")
                .font(TFFont.title)
                .foregroundStyle(Color.tfText)
            Text("Создайте первый чат и напишите сообщение — ответит штатный агент.")
                .font(TFFont.action)
                .foregroundStyle(Color.tfSub)
                .multilineTextAlignment(.center)
            Button("Новый чат") {
                newTitle = ""
                showingCreate = true
            }
            .font(TFFont.body)
            .padding(.top, TFSpacing.xs)
        }
        .padding(.horizontal, TFSpacing.screenHorizontal)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var threadList: some View {
        List {
            if let errorMessage {
                Section {
                    errorRow(errorMessage)
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
            Section {
                ForEach(threads) { thread in
                    NavigationLink(value: AppRoute.roleChat(id: thread.threadID)) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(thread.displayTitle)
                                .font(TFFont.body)
                                .foregroundStyle(Color.tfText)
                                .lineLimit(2)
                            Text("Чат")
                                .font(TFFont.action)
                                .foregroundStyle(Color.tfSub)
                        }
                        .padding(.vertical, TFSpacing.xs)
                    }
                    .listRowBackground(Color.tfCard)
                    .accessibilityIdentifier("threads.row.\(thread.threadID)")
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            Task { await deleteThread(thread) }
                        } label: {
                            Label("Удалить", systemImage: "trash")
                        }
                        Button {
                            renameTitle = thread.displayTitle
                            renameTarget = thread
                        } label: {
                            Label("Переименовать", systemImage: "pencil")
                        }
                        .tint(Color.tfOrange)
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .tfScreenBackground()
    }

    private func errorRow(_ message: String) -> some View {
        HStack(alignment: .top, spacing: TFSpacing.sm) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Color.tfOrange)
            Text(message)
                .font(TFFont.action)
                .foregroundStyle(Color.tfSub)
            Spacer(minLength: 0)
            Button("Повторить") { Task { await load() } }
                .font(TFFont.action)
        }
    }

    @MainActor
    private func load() async {
        isLoading = threads.isEmpty
        do {
            threads = try await client.pureThreads()
            errorMessage = nil
        } catch {
            errorMessage = Self.message(for: error)
        }
        isLoading = false
    }

    @MainActor
    private func renameThread() async {
        guard let target = renameTarget, !isMutating else { return }
        let title = renameTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        isMutating = true
        defer { isMutating = false }
        do {
            let updated = try await client.renamePureThread(threadID: target.threadID, title: title)
            if let index = threads.firstIndex(where: { $0.threadID == updated.threadID }) {
                threads[index] = updated
            }
            renameTarget = nil
            errorMessage = nil
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    @MainActor
    private func deleteThread(_ thread: PureThread) async {
        guard !isMutating else { return }
        isMutating = true
        defer { isMutating = false }
        do {
            try await client.deletePureThread(threadID: thread.threadID)
            threads.removeAll { $0.threadID == thread.threadID }
            errorMessage = nil
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    @MainActor
    private func createThread() async {
        guard !isCreating else { return }
        isCreating = true
        defer { isCreating = false }
        do {
            let thread = try await client.createPureThread(title: newTitle)
            newTitle = ""
            openRoute?(.roleChat(id: thread.threadID))
            await load()
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    private static func message(for error: Error) -> String {
        if let localized = error as? LocalizedError, let text = localized.errorDescription, !text.isEmpty {
            return text
        }
        return error.localizedDescription
    }
}
