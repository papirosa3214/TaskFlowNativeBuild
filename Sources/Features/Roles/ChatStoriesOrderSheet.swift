import SwiftUI

/// Separate editor so reordering does not compete with chat scroll gestures.
struct ChatStoriesOrderSheet: View {
    private let isManual: Bool
    private let onSave: ([String]) -> Void
    @State private var draft: [ChatStory]
    @Environment(\.dismiss) private var dismiss

    init(stories: [ChatStory], isManual: Bool, onSave: @escaping ([String]) -> Void) {
        self.isManual = isManual
        self.onSave = onSave
        _draft = State(initialValue: stories)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(draft) { story in
                        HStack(spacing: TFSpacing.sm) {
                            RoleMemberAvatar(member: story.member, size: .lg)
                                .accessibilityHidden(true)
                            Text(story.name)
                                .tfText(.body)
                                .foregroundStyle(Color.tfText)
                        }
                        .listRowBackground(Color.clear)
                    }
                    .onMove { from, to in draft.move(fromOffsets: from, toOffset: to) }
                } footer: {
                    Text("Перетащи роли. Верхние будут первыми в ряду чатов.")
                        .tfText(.meta)
                        .foregroundStyle(Color.tfSub)
                }
                if isManual {
                    Button("Вернуть автоматический порядок") { save([]) }
                        .tfText(.action)
                        .listRowBackground(Color.clear)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .tfScreenBackground()
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Порядок аватарок")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { save(draft.map(\.id)) }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.hidden)
    }

    private func save(_ ids: [String]) {
        onSave(ids)
        dismiss()
    }
}
