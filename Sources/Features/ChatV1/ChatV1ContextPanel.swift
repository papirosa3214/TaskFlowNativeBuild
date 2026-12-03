import SwiftUI

/// One role's server snapshot. Mutations reuse the existing serialized session actions.
struct ChatV1ContextSheet: View {
    let chat: RoleChat
    let controls: ChatComposerControlStore
    @State private var selectedRoleID: String
    @State private var actions: ChatV1RoomSessionActions
    @State private var detent: PresentationDetent = .medium

    init(chat: RoleChat, controls: ChatComposerControlStore, refreshHistory: @escaping () async -> Void) {
        self.chat = chat; self.controls = controls
        let roles = chat.members.filter { $0.composerRoleKey != nil }
        _selectedRoleID = State(initialValue: roles.count == 1 ? roles[0].id : "")
        let api = APIClient()
        _actions = State(initialValue: ChatV1RoomSessionActions(
            newSession: { _ = try await api.newRoleChatSession(chatID: chat.id, roleID: $0) },
            compact: { try await api.compactRoleChatSession(chatID: chat.id, roleID: $0) },
            refreshAfterNewSession: { await refreshHistory(); await controls.load(chat: chat) },
            refreshAfterCompact: { await controls.load(chat: chat) }))
    }
    private var roles: [RoleChatMember] { chat.members.filter { $0.composerRoleKey != nil } }
    private var snapshot: ChatContextSnapshot? { controls.contexts[selectedRoleID] }
    private var compaction: ChatThreadResources.Context.Compaction? {
        guard let snapshot, ["measured", "after_compaction"].contains(snapshot.status) else { return nil }
        return snapshot.compaction
    }
    private var role: RoleChatMember? { roles.first { $0.id == selectedRoleID } }

    var body: some View {
        NavigationStack {
            List {
                if roles.count > 1 {
                    Picker("Роль", selection: $selectedRoleID) {
                        Text("Выберите роль").tag("")
                        ForEach(roles, id: \.id) { Text($0.name).tag($0.id) }
                    }.disabled(actions.isRunning)
                }
                Section("Окно контекста") {
                    Text(snapshot?.summary ?? (selectedRoleID.isEmpty ? "Выберите роль" : "Нет замера"))
                        .monospacedDigit()
                    if let snapshot, snapshot.fraction != nil {
                        contextGraph(snapshot)
                        if let measuredAt = snapshot.measuredAt {
                            Text("Замер: " + (RoleChatTime.date(measuredAt)?.formatted(date: .abbreviated, time: .shortened) ?? measuredAt))
                                .tfText(.meta).foregroundStyle(Color.tfSub)
                        }
                    }
                }
                Section("Сжатие") {
                    if let compaction, compaction.isConfirmed {
                        if let high = compaction.highTokens { metric("Порог сжатия", high) }
                        if let low = compaction.lowTokens { metric("Цель после сжатия", low) }
                        if let safe = compaction.safeInputTokens { metric("Безопасный ввод", safe) }
                        if let keep = compaction.keepRecentTokens { metric("Сохраняемый хвост", keep) }
                        if let limit = compaction.messageLimit { Text("Также сжимаем после \(limit) сообщений") }
                    } else { Text("Границы сжатия пока неизвестны").foregroundStyle(Color.tfSub) }
                    if let reason = compaction?.reason { Text(reason).tfText(.meta).foregroundStyle(Color.tfSub) }
                }
                if let snapshot, snapshot.fraction != nil, let breakdown = snapshot.breakdown {
                    Section("Состав контекста · оценка") {
                        ForEach(breakdown.parts) { part in
                            HStack {
                                Circle().fill(ChatContextPalette.color(part.id)).frame(width: 8, height: 8)
                                Text(part.title)
                                Spacer()
                                Text(ChatContextSnapshot.compact(part.tokens)).monospacedDigit().foregroundStyle(Color.tfSub)
                            }
                        }
                    }
                }
                Section {
                    if let role {
                        Button {
                            Task { await actions.run(.compact(roleID: role.id, roleName: role.name)) }
                        } label: { Label { Text("Сжать сессию") } icon: { TFActionIcon(name: "minimize-2") } }
                        .disabled(actions.isRunning).accessibilityIdentifier("chat.context.compact")
                        Button {
                            Task { await actions.run(.newSession(roleID: role.id, roleName: role.name)) }
                        } label: { Label { Text("Новая сессия") } icon: { TFActionIcon(name: "rotate-ccw") } }
                        .disabled(actions.isRunning).accessibilityIdentifier("chat.context.newSession")
                    }
                    Button("Обновить замер", systemImage: "arrow.clockwise") { Task { await controls.load(chat: chat) } }
                        .disabled(actions.isRunning).accessibilityIdentifier("chat.context.refresh")
                    if let notice = actions.errorText ?? actions.successText { Text(notice).tfText(.meta) }
                    if let error = controls.errorText { Text(error).foregroundStyle(Color.tfRed) }
                }
            }
            .navigationTitle("Контекст").navigationBarTitleDisplayMode(.inline)
            .task { await controls.load(chat: chat) }
        }
        .presentationDetents([.medium, .large], selection: $detent)
        .presentationDragIndicator(.visible)
    }
    private func metric(_ title: String, _ value: Int) -> some View {
        HStack { Text(title); Spacer(); Text(ChatContextSnapshot.compact(value)).monospacedDigit().foregroundStyle(Color.tfSub) }
    }
    private func contextGraph(_ snapshot: ChatContextSnapshot) -> some View {
        VStack(alignment: .leading, spacing: TFSpacing.sm) {
            ChatContextBar(snapshot: snapshot)
                .frame(height: 12)
                .overlay {
                    GeometryReader { geometry in
                        if let window = snapshot.contextWindow, window > 0, compaction?.isConfirmed == true {
                            if let high = compaction?.highTokens {
                                marker(at: high, window: window, width: geometry.size.width).foregroundStyle(Color.tfOrange)
                            }
                            if let low = compaction?.lowTokens {
                                marker(at: low, window: window, width: geometry.size.width).foregroundStyle(Color.tfBlue)
                            }
                        }
                    }.allowsHitTesting(false)
                }
            if compaction?.isConfirmed == true {
                HStack(spacing: TFSpacing.md) {
                    Label { Text("Порог сжатия") } icon: { Circle().fill(Color.tfOrange).frame(width: 6, height: 6) }
                    if compaction?.lowTokens != nil {
                        Label { Text("Цель") } icon: { Circle().fill(Color.tfBlue).frame(width: 6, height: 6) }
                    }
                }.tfText(.meta).foregroundStyle(Color.tfSub)
            }
        }
    }
    private func marker(at tokens: Int, window: Int, width: CGFloat) -> some View {
        Rectangle().frame(width: 2, height: 18)
            .offset(x: max(0, min(width - 2, width * Double(tokens) / Double(window))), y: -3)
    }
}
