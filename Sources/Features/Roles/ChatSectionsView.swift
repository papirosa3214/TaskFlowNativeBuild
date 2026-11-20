import SwiftUI

/// Изменяется только один раздел: другие привязки выбранных разговоров сохраняются.
struct ChatSectionEditor: View {
    let section: ChatSection?
    let chats: [RoleChat]
    let save: (String, [String]) async throws -> Void
    let remove: (() async throws -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var selected: Set<String>
    @State private var saving = false
    @State private var error: String?
    @State private var confirmRemoval = false

    init(section: ChatSection?, chats: [RoleChat],
         save: @escaping (String, [String]) async throws -> Void,
         remove: (() async throws -> Void)? = nil) {
        self.section = section
        self.chats = chats
        self.save = save
        self.remove = remove
        _name = State(initialValue: section?.name ?? "")
        _selected = State(initialValue: Set(section?.chatIDs ?? []))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Название раздела", text: $name)
                        .tfText(.input)
                        .accessibilityIdentifier("chats.section.name")
                }
                .listRowBackground(Color.tfFieldDark)
                Section("Разговоры") {
                    ForEach(chats) { chat in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text((chat.title ?? "").isEmpty ? "Разговор" : (chat.title ?? ""))
                                    .tfText(.row)
                                Text(chat.members.filter { $0.roleKey != nil }.map(\.name).joined(separator: " · "))
                                    .tfText(.caption)
                                    .foregroundStyle(Color.tfDim)
                            }
                            Spacer()
                            TFToggle(isOn: Binding(get: { selected.contains(chat.id) }, set: { on in
                                if on { selected.insert(chat.id) } else { selected.remove(chat.id) }
                            }))
                            .accessibilityLabel(chat.title ?? "Разговор")
                        }
                    }
                }
                .listRowBackground(Color.tfFieldDark)
                if let error { Text(error).foregroundStyle(Color.tfRed) }
                if remove != nil {
                    Button("Удалить раздел", role: .destructive) { confirmRemoval = true }
                }
            }
            .tfScreenBackground()
            .navigationTitle(section == nil ? "Новый раздел" : "Изменить раздел")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Сохранить") { perform { try await save(name, Array(selected).sorted()) } }
                        .disabled(saving || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .confirmationDialog("Удалить только раздел?", isPresented: $confirmRemoval) {
                Button("Удалить раздел", role: .destructive) {
                    if let remove { perform(remove) }
                }
            } message: { Text("Разговоры и их история сохранятся.") }
        }
    }

    private func perform(_ work: @escaping () async throws -> Void) {
        saving = true
        Task {
            do { try await work(); dismiss() }
            catch { self.error = error.localizedDescription }
            saving = false
        }
    }
}
