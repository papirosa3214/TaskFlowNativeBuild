import SwiftUI
import UIKit

public extension EnvironmentValues {
    @Entry var chatForkAction: ((String) -> Void)? = nil
}

private struct ChatV1ThreadMenuModifier: ViewModifier {
    let chat: RoleChat
    let isReadOnly: Bool
    let composerSession: ChatV1ComposerSession
    @Binding var workMode: RoleChatWorkMode
    let onOpenChat: (RoleChat) -> Void
    let onRenamed: (String?) -> Void
    let onShowCommands: () -> Void
    let onCall: (() -> Void)?
    @Environment(\.openRoute) private var openRoute
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @AppStorage("chats.pinned") private var pinnedRaw = ""
    @State private var actions = ChatV1ThreadActions()
    @State private var resourceSection: ChatV1ThreadResourceSection?
    @State private var showsModel = false
    @State private var showsWorkspace = false
    @State private var showsRename = false
    @State private var confirmedTitle: String?
    @State private var confirmsArchive = false
    @State private var errorText: String?
    private let api = APIClient()

    private var canEdit: Bool { session.currentUser?.role == .owner && !isReadOnly }
    private var roles: [RoleChatMember] {
        chat.others(excluding: session.currentUser?.id).filter { $0.composerRoleKey != nil }
    }
    private var pinned: Bool { pinnedRaw.split(separator: ",").contains(Substring(chat.id)) }

    func body(content: Content) -> some View {
        content
            .toolbar(.hidden, for: .tabBar)
            .toolbar {
                if canEdit { ToolbarItem(placement: .topBarTrailing) { newThreadButton } }
                if let onCall {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(action: onCall) { TFActionIcon(name: "phone") }
                            .accessibilityLabel("Голосовой разговор")
                            .accessibilityIdentifier("chat.voiceCall")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) { menu }
            }
            .tfSheet(isPresented: $showsModel) { ChatModelPickerSheet(choice: composerSession.modelChoice) }
            .tfSheet(isPresented: $showsWorkspace) {
                ChatWorkspaceBrowser(choice: composerSession.workspaceChoice)
                    .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
            }
            .tfSheet(isPresented: $showsRename) {
                ChatV1RenameSheet(initialTitle: confirmedTitle ?? chat.title ?? "") { title in await rename(title) }
            }
            .tfSheet(item: $resourceSection, onDismiss: navigateAfterDismiss) { section in
                ChatV1ThreadResourcesSheet(chatID: chat.id, section: section) { target in
                    guard actions.prepareNavigation(target) else { return }
                    resourceSection = nil
                }
            }
            .confirmationDialog("Архивировать этот тред?", isPresented: $confirmsArchive, titleVisibility: .visible) {
                Button("Архивировать", role: .destructive) { Task { await archive() } }
            }
            .overlay(alignment: .top) {
                TFErrorBanner(errorText, variant: .inline).padding(.horizontal, TFSpacing.screenHorizontal)
            }
    }

    @ViewBuilder private var newThreadButton: some View {
        if roles.count == 1, let role = roles.first {
            Button { Task { await createThread(roleID: role.id) } } label: { TFActionIcon(name: "square-pen") }
                .accessibilityLabel("Новый тред").accessibilityIdentifier("chat.threadNew")
                .disabled(actions.pending != nil)
        } else if !roles.isEmpty {
            Menu {
                ForEach(roles, id: \.id) { role in
                    Button(role.name) { Task { await createThread(roleID: role.id) } }
                }
            } label: { TFActionIcon(name: "square-pen") }
            .accessibilityLabel("Новый тред с ролью").accessibilityIdentifier("chat.threadNew")
            .disabled(actions.pending != nil)
        }
    }

    private var menu: some View {
        Menu {
            if canEdit, chat.hasOwnSettings {
                Section {
                    Button { showsModel = true } label: {
                        Label("Модель: " + (composerSession.modelChoice.effectiveTitle ?? "Нет данных"), systemImage: "cpu")
                    }.accessibilityIdentifier("chat.session.model")
                    Button { showsWorkspace = true } label: {
                        Label { Text("Рабочая папка: " + composerSession.workspaceChoice.title) } icon: { TFActionIcon(name: "folder") }
                    }.accessibilityIdentifier("chat.workspace")
                    Picker("Режим работы", selection: $workMode) {
                        ForEach(RoleChatWorkMode.available(in: chat), id: \.self) { Text($0.title).tag($0) }
                    }.accessibilityIdentifier("chat.session.workMode")
                    Button("Навыки и инструменты", systemImage: "slash", action: onShowCommands)
                }
            }
            Section {
                if canEdit {
                    Button { togglePin() } label: {
                        Label { Text(pinned ? "Открепить" : "Закрепить") } icon: { TFActionIcon(name: pinned ? "pin-off" : "pin") }
                    }.accessibilityIdentifier("chat.threadPin")
                    Button { showsRename = true } label: {
                        Label { Text("Переименовать") } icon: { TFActionIcon(name: "pencil") }
                    }.accessibilityIdentifier("chat.threadRename")
                }
                Button { UIPasteboard.general.string = chat.id } label: {
                    Label { Text("Скопировать ID треда") } icon: { TFActionIcon(name: "copy") }
                }.accessibilityIdentifier("chat.threadCopyID")
                if canEdit {
                    Button { confirmsArchive = true } label: {
                        Label { Text("Архивировать") } icon: { TFActionIcon(name: "archive") }
                    }.accessibilityIdentifier("chat.threadArchive")
                }
            }
            Section {
                ForEach(ChatV1ThreadResourceSection.allCases) { section in
                    Button { resourceSection = section } label: {
                        Label { Text(section.title) } icon: { TFActionIcon(name: section.icon) }
                    }.accessibilityIdentifier("chat.thread." + section.rawValue)
                }
            }
        } label: { Image(systemName: "ellipsis") }
        .disabled(actions.pending != nil)
        .accessibilityLabel("Меню треда").accessibilityIdentifier("chat.threadMenu")
    }

    private func navigateAfterDismiss() {
        guard let destination = actions.takeNavigationAfterDismiss() else { return }
        switch destination {
        case .chat(let id): openRoute?(.roleChat(id: id))
        case .note(let id): openRoute?(.noteEditor(noteID: id))
        case .task(let id): openRoute?(.taskDetail(taskID: id))
        }
    }
    private func togglePin() {
        var ids = Set(pinnedRaw.split(separator: ",").map(String.init))
        if !ids.insert(chat.id).inserted { ids.remove(chat.id) }
        pinnedRaw = ids.sorted().joined(separator: ",")
    }
    private func createThread(roleID: String) async {
        guard actions.begin(.newThread(memberIDs: [roleID])) else { return }
        defer { actions.finish() }
        do { onOpenChat(try await api.createRoleChat(title: nil, memberIDs: [roleID])) }
        catch { errorText = error.localizedDescription }
    }
    private func rename(_ title: String) async -> String? {
        guard actions.begin(.rename(title: title)) else { return "Дождитесь завершения текущего действия" }
        defer { actions.finish() }
        do {
            let updated = try await api.renameRoleChat(id: chat.id, title: title)
            confirmedTitle = updated.title
            onRenamed(updated.title)
            return nil
        } catch { return error.localizedDescription }
    }
    private func archive() async {
        guard actions.begin(.archive) else { return }
        defer { actions.finish() }
        do { _ = try await api.archiveRoleChat(id: chat.id); dismiss() }
        catch { errorText = error.localizedDescription }
    }
}

extension View {
    func chatV1ThreadMenu(chat: RoleChat, isReadOnly: Bool, composerSession: ChatV1ComposerSession,
                         workMode: Binding<RoleChatWorkMode>, onOpenChat: @escaping (RoleChat) -> Void,
                         onRenamed: @escaping (String?) -> Void, onShowCommands: @escaping () -> Void,
                         onCall: (() -> Void)? = nil) -> some View {
        modifier(ChatV1ThreadMenuModifier(chat: chat, isReadOnly: isReadOnly, composerSession: composerSession,
                 workMode: workMode, onOpenChat: onOpenChat, onRenamed: onRenamed, onShowCommands: onShowCommands, onCall: onCall))
    }
}
