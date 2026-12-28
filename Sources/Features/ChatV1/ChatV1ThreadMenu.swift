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
    let onShowPrompts: () -> Void
    let onCall: (() -> Void)?
    @Environment(\.openRoute) private var openRoute
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @AppStorage("chats.pinned") private var pinnedRaw = ""
    @State private var actions = ChatV1ThreadActions()
    @State private var resourceSection: ChatV1ThreadResourceSection?
    @State private var showsModel = false
    @State private var showsEssence = false
    @State private var showsWorkspace = false
    @State private var showsRename = false
    @State private var confirmedTitle: String?
    @State private var confirmsArchive = false
    @State private var confirmsDelete = false
    @State private var errorText: String?
    private let api = APIClient()

    private var isOwner: Bool { session.currentUser?.role == .owner }
    private var canEdit: Bool { isOwner && !isReadOnly }
    private var roles: [RoleChatMember] {
        chat.others(excluding: session.currentUser?.id).filter { $0.composerRoleKey != nil }
    }
    private var pinned: Bool { pinnedRaw.split(separator: ",").contains(Substring(chat.id)) }

    func body(content: Content) -> some View {
        content
            .toolbar(.hidden, for: .tabBar)
            .toolbar {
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
            .tfSheet(isPresented: $showsEssence) { ChatV1EssenceSheet(chatID: chat.id) }
            .tfSheet(isPresented: $showsWorkspace) {
                ChatV1ThreadResourcesSheet(chatID: chat.id, section: .files, workspaceChoice: composerSession.workspaceChoice) { _ in }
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
            .tfPromptSheet(isPresented: $confirmsArchive, title: "Архивировать тред?", showsCloseButton: false) {
                [TFPromptSheetRow("Архивировать", icon: "archive", isDestructive: true) { Task { await archive() } }]
            }
            .tfPromptSheet(isPresented: $confirmsDelete, title: "Удалить чат навсегда?",
                           message: "Переписку и вложения этого чата нельзя будет вернуть.",
                           showsCloseButton: false) {
                [TFPromptSheetRow("Удалить навсегда", icon: "trash-2", isDestructive: true) { Task { await purge() } }]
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
                    Button { Task { await createThread(roleID: role.id) } } label: {
                        Label { Text(role.name) } icon: { TFActionIcon(name: "bot") }
                    }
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
                    Button { showsWorkspace = true } label: {
                        Label(composerSession.workspaceChoice.selected == nil ? "Рабочая папка" : "Рабочая папка: " + composerSession.workspaceChoice.title, systemImage: "folder")
                    }.accessibilityIdentifier("chat.workspace")
                    Button(action: onShowPrompts) {
                        Label("Промпты", systemImage: "book")
                    }.accessibilityIdentifier("chat.thread.prompts")
                }
            }
            Section {
                if canEdit {
                    Button { togglePin() } label: {
                        Label(pinned ? "Открепить" : "Закрепить", systemImage: pinned ? "pin.slash" : "pin")
                    }.accessibilityIdentifier("chat.threadPin")
                    Button { showsRename = true } label: {
                        Label("Переименовать", systemImage: "pencil")
                    }.accessibilityIdentifier("chat.threadRename")
                }
                Button { UIPasteboard.general.string = chat.id } label: {
                    Label("Скопировать ID треда", systemImage: "doc.on.doc")
                }.accessibilityIdentifier("chat.threadCopyID")
            }
            Section {
                ForEach(ChatV1ThreadResourceSection.allCases.filter { $0 != .files || !(canEdit && chat.hasOwnSettings) }) { section in
                    Button { resourceSection = section } label: {
                        Label(section.title, systemImage: section.symbol)
                    }.accessibilityIdentifier("chat.thread." + section.rawValue)
                }
            }
            if isOwner {
                Section {
                    Button { showsEssence = true } label: {
                        Label("Журнал смыслов", systemImage: "text.book.closed")
                    }.accessibilityIdentifier("chat.thread.essence")
                }
                Section {
                    if !chat.isArchived && (canEdit || chat.roomKind == "personal") { archiveButton }
                    deleteButton
                }
            }
        // Системное троеточие, как в шапке списка чатов и комнат ролей:
        // нарисованное Lucide рядом с ними заметно отличалось (владелец 06.12.2026).
        } label: { Image(systemName: "ellipsis") }
        .menuOrder(.fixed)
        .disabled(actions.pending != nil)
        .accessibilityLabel("Меню треда").accessibilityIdentifier("chat.threadMenu")
        .hintAnchor(isOwner ? HintAnchorID.chatEssenceMenu : "")
    }

    private var archiveButton: some View {
        Button { confirmsArchive = true } label: {
            Label("Архивировать", systemImage: "archivebox")
        }.accessibilityIdentifier("chat.threadArchive")
    }

    private var deleteButton: some View {
        Button(role: .destructive) { confirmsDelete = true } label: {
            Label("Удалить навсегда", systemImage: "trash")
        }.accessibilityIdentifier("chat.threadPurge")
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
    private func purge() async {
        guard actions.begin(.purge) else { return }
        defer { actions.finish() }
        do {
            try await api.purgeRoleChat(id: chat.id)
            if pinned { togglePin() }
            dismiss()
        } catch { errorText = error.localizedDescription }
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
                         onShowPrompts: @escaping () -> Void,
                         onCall: (() -> Void)? = nil) -> some View {
        modifier(ChatV1ThreadMenuModifier(chat: chat, isReadOnly: isReadOnly, composerSession: composerSession,
                 workMode: workMode, onOpenChat: onOpenChat, onRenamed: onRenamed, onShowCommands: onShowCommands, onShowPrompts: onShowPrompts, onCall: onCall))
    }
}
