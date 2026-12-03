import SwiftUI

struct ChatV1RenameSheet: View {
    let initialTitle: String
    let onSave: (String) async -> String?
    @Environment(\.dismiss) private var dismiss
    @State private var draft: String
    @State private var saving = false
    @State private var errorText: String?
    @FocusState private var focused: Bool
    init(initialTitle: String, onSave: @escaping (String) async -> String?) {
        self.initialTitle = initialTitle; self.onSave = onSave
        _draft = State(initialValue: initialTitle)
    }
    private var trimmed: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }
    var body: some View {
        NavigationStack {
            Form {
                TextField("Название треда", text: $draft).focused($focused)
                    .accessibilityIdentifier("chat.renameField")
                if let errorText { Text(errorText).foregroundStyle(Color.tfRed) }
            }
            .navigationTitle("Переименовать").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") {
                        guard !saving else { return }
                        saving = true
                        Task { @MainActor in
                            errorText = await onSave(trimmed)
                            saving = false
                            if errorText == nil { dismiss() }
                        }
                    }.disabled(saving || trimmed.isEmpty || trimmed == initialTitle)
                    .accessibilityIdentifier("chat.renameSave")
                }
            }
        }.interactiveDismissDisabled(saving)
    }
}
