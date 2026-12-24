import Foundation
import SwiftUI
import Observation

/// Рабочая папка в окне ввода чата с ролью (владелец 27.10.2026: «как во всех
/// других системах»). Выбор хранится на сервере за чатом и действует со
/// следующего хода роли.
@MainActor
@Observable
final class ChatWorkspaceChoice {
    private(set) var state: ChatWorkspaceState?
    private(set) var errorText: String?
    private(set) var remoteEnvironments: [ChatRemoteEnvironment] = []
    private(set) var environmentSelectionPending = false
    private var chatID: String?
    private let api = APIClient()

    var isAvailable: Bool { !(state?.options.isEmpty ?? true) }
    var title: String { state?.title ?? "Папка" }
    var selected: String? { state?.selected }
    var environmentID: String? { state?.environmentId }
    var environmentName: String { state?.environmentName ?? "Linux-ВМ" }
    var environmentLocked: Bool { state?.environmentLocked == true }

    func loadRemoteEnvironments() async {
        guard let chatID else { return }
        do {
            let status: ChatRemotePlacementStatus = try await api.request(
                .get, "/threads/\(chatID)/remote-placement", caching: false)
            guard self.chatID == chatID else { return }
            remoteEnvironments = status.enabled ? status.environments : []
            if environmentSelectionPending { await recoverEnvironment(chatID) }
        } catch { remoteEnvironments = [] }
    }

    private func recoverEnvironment(_ chatID: String) async {
        do {
            let restored: ChatWorkspaceState = try await api.request(
                .get, "/threads/\(chatID)/workspace", caching: false)
            guard self.chatID == chatID else { return }
            state = restored
            environmentSelectionPending = false
        } catch {
            // The change may already be committed. Do not send a message
            // under an unverified environment label.
            errorText = "Не удалось подтвердить выбранную машину. Открой выбор машины и повтори."
        }
    }

    @discardableResult
    func selectEnvironment(_ id: String?, root: String?) async -> Bool {
        guard let chatID, !environmentLocked else { return false }
        if id == nil, environmentID == nil, !environmentSelectionPending { return true }
        environmentSelectionPending = true
        do {
            struct SelectionReceipt: Decodable {
                let draft: Draft?
                let workspace: ChatWorkspaceState
                struct Draft: Decodable { let environmentId: String; let workspaceRoot: String }
            }
            let receipt: SelectionReceipt = try await api.request(.put, "/threads/\(chatID)/remote-placement",
                body: ChatRemoteSelection(environmentID: id, root: root))
            guard self.chatID == chatID else { return false }
            guard receipt.draft?.environmentId == id, receipt.workspace.environmentId == id else {
                await recoverEnvironment(chatID)
                return false
            }
            state = receipt.workspace
            environmentSelectionPending = false
            errorText = nil
            return true
        } catch {
            errorText = error.localizedDescription
            await recoverEnvironment(chatID)
            return false
        }
    }

    func refreshAfterSend() async {
        guard environmentID != nil, let chatID else { return }
        await recoverEnvironment(chatID)
    }

    /// Рабочая папка есть в личном чате с одной ролью — у любой роли, а не
    /// только у Помощника (владелец 29.10.2026: «с другими всеми ролями
    /// должна быть именно та схема — мозг и папка»). В комнате ролей выбор
    /// папки не показывается: там своя схема (кольца контекста).
    func load(chat: RoleChat) async {
        if chatID != chat.id { state = nil; errorText = nil; environmentSelectionPending = false }
        remoteEnvironments = []
        guard chat.composerRoleKeys.count == 1 else {
            state = nil
            chatID = nil
            errorText = nil
            return
        }
        chatID = chat.id
        do {
            let loaded: ChatWorkspaceState = try await api.request(.get, "/threads/\(chat.id)/workspace", caching: false)
            guard chatID == chat.id else { return }
            state = loaded
            environmentSelectionPending = false
            errorText = nil
        } catch { state = nil; errorText = error.localizedDescription }
    }

    /// Содержимое папки для шторки; nil — папки нет или сервер недоступен.
    func browse(_ path: String) async -> ChatFolderListing? {
        guard let chatID else { return nil }
        do {
            let listing: ChatFolderListing = try await api.request(.get, "/threads/\(chatID)/workspace/browse",
                query: [URLQueryItem(name: "path", value: path)])
            errorText = nil
            return listing
        } catch { errorText = error.localizedDescription; return nil }
    }

    @discardableResult
    func select(_ name: String?) async -> Bool {
        guard let chatID else { errorText = "Настройки рабочей папки ещё не загружены"; return false }
        guard !environmentLocked else { errorText = "Папка закреплена за этим тредом"; return false }
        if name == nil, environmentID != nil { return await selectEnvironment(nil, root: nil) }
        let isRemote = environmentID != nil
        if isRemote { environmentSelectionPending = true }
        do {
            let updated: ChatWorkspaceState = try await api.request(
                .put, "/threads/\(chatID)/workspace", body: ["name": name ?? ""])
            guard self.chatID == chatID else { return false }
            state = updated
            environmentSelectionPending = false
            errorText = nil
            return true
        } catch {
            errorText = error.localizedDescription
            if isRemote { await recoverEnvironment(chatID) }
            return false
        }
    }

}

/// Чип открывает шторку снизу с обзором папок (владелец 27.10.2026: «как
/// обычный состав папок — выходить в корень, заходить в папку, выходить»).
struct ChatWorkspaceMenu<MenuLabel: View>: View {
    @Bindable var choice: ChatWorkspaceChoice
    @ViewBuilder let label: () -> MenuLabel
    @State private var isPresented = false
    @State private var presentationDetent: PresentationDetent = .medium

    var body: some View {
        Button { presentationDetent = .medium; isPresented = true } label: { label() }
            .buttonStyle(.plain)
            .disabled(choice.environmentLocked)
            .accessibilityIdentifier("chat.workspace")
            .accessibilityLabel("Рабочая папка: " + choice.title)
            .tfSheet(isPresented: $isPresented) {
                ChatWorkspaceBrowser(choice: choice)
                    .presentationDetents([.medium, .large], selection: $presentationDetent)
                    .presentationDragIndicator(.hidden)
            }
    }
}

/// Один список: внутри папки — её папки, строка «Наверх» ведёт к родителю,
/// внизу — выбрать текущую. Без стопки экранов: заходишь и выходишь на месте.
struct ChatWorkspaceBrowser: View {
    @Bindable var choice: ChatWorkspaceChoice
    @Environment(\.dismiss) private var dismiss
    @State private var path = ""
    @State private var listing: ChatFolderListing?
    @State private var isLoading = true

    var body: some View {
        NavigationStack {
            List {
                if let error = choice.errorText {
                    Text(error).tfText(.body).foregroundStyle(Color.tfRed)
                    Button("Повторить") { open(path) }
                }
                Section {
                    if let parent = listing?.parent {
                        Button { open(parent) } label: {
                            folderRow("Наверх", symbol: "arrow.turn.left.up")
                        }
                        .buttonStyle(.plain)
                        .tfSettingsListRow(background: .clear)
                    }
                    ForEach(listing?.entries ?? []) { entry in
                        Button { open(entry.path) } label: {
                            folderRow(entry.name, selected: entry.path == choice.selected)
                        }
                        .buttonStyle(.plain)
                        .tfSettingsListRow(background: .clear)
                        .accessibilityAddTraits(entry.path == choice.selected ? .isSelected : [])
                    }
                    if !isLoading, listing?.entries.isEmpty ?? true {
                        Text(listing == nil ? "Папка недоступна" : "Внутри папок нет")
                            .tfText(.body)
                            .foregroundStyle(Color.tfSub)
                            .frame(minHeight: 40)
                            .tfSettingsListRow(background: .clear)
                    }
                }
                if !path.isEmpty {
                    Section {
                        Button {
                            Task { if await choice.select(path) { dismiss() } }
                        } label: {
                            Text(path == choice.selected ? "Выбрана: \(path)" : "Работать в «\(path)»")
                                .tfText(.body)
                                .foregroundStyle(path == choice.selected ? Color.tfSub : Color.tfText)
                                .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(path == choice.selected || choice.environmentLocked)
                        .tfSettingsListRow(background: .clear)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .listSectionSpacing(TFSpacing.sm)
            .environment(\.defaultMinListRowHeight, 40)
            .tfScreenBackground()
            .overlay { if isLoading && listing == nil { ProgressView() } }
            .navigationTitle(listing?.title ?? "Проекты")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(choice.environmentID == nil ? "По умолчанию" : "Вернуться на Linux-ВМ") {
                        Task { if await choice.select(nil) { dismiss() } }
                    }
                }
            }
        }
        .environment(\.tfTypeSettingsEnabled, true)
        .task {
            // Открываем там, где выбрано сейчас; нет выбора — корень проектов.
            await load(choice.selected ?? "")
        }
    }

    private func folderRow(_ title: String, selected: Bool = false, symbol: String = "checkmark") -> some View {
        HStack(spacing: TFSpacing.sm) {
            Image(systemName: symbol)
                .tfTypeFont(size: TFIconSize.xs, weight: .semibold)
                .foregroundStyle(Color.tfText)
                .frame(width: 18, height: 40)
                .opacity(selected || symbol != "checkmark" ? 1 : 0)
                .accessibilityHidden(!selected && symbol == "checkmark")
            Text(title)
                .tfText(.body)
                .foregroundStyle(Color.tfText)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right") // design-system-guard: ignore — владелец 07.11: компоновка строки как у выбора модели
                .tfTypeFont(size: TFIconSize.xs, weight: .semibold)
                .foregroundStyle(Color.tfSub)
        }
        .frame(minHeight: 40)
        .contentShape(Rectangle())
    }

    private func open(_ next: String) {
        Task { await load(next) }
    }

    private func load(_ next: String) async {
        isLoading = true
        defer { isLoading = false }
        if let result = await choice.browse(next) {
            listing = result
            path = result.path
        } else if listing == nil, let root = await choice.browse("") {
            listing = root
            path = ""
        }
    }
}
