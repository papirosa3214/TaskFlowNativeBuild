import SwiftUI

enum ChatV1ThreadResourceSection: String, CaseIterable, Identifiable {
    case roleContacts, files, attachments
    var id: String { rawValue }
    var title: String {
        switch self { case .roleContacts: "Обращения к ролям"; case .files: "Файлы"; case .attachments: "Вложения" }
    }
    var symbol: String {
        switch self { case .roleContacts: "person.2"; case .files: "folder"; case .attachments: "paperclip" }
    }
}

struct ChatV1ThreadResourcesSheet: View {
    let chatID: String
    let section: ChatV1ThreadResourceSection
    var workspaceChoice: ChatWorkspaceChoice? = nil
    let onOpenDestination: (ChatV1ThreadDestination) -> Void
    @Environment(\.openURL) private var openURL
    @State private var resources: ChatThreadResources?
    @State private var listing: ChatThreadFileList?
    @State private var errorText: String?
    @State private var loading = false
    @State private var path = ""
    @State private var showsWorkspacePicker = false
    @State private var pickerSelection: String?
    private let api = APIClient()

    var body: some View {
        NavigationStack {
            List {
                if loading { TFLoading(.inline) }
                if let errorText {
                    Text(errorText).foregroundStyle(Color.tfRed)
                    Button("Повторить") { Task { await load() } }
                }
                switch section {
                case .roleContacts:
                    Section("Вызовы и поручения") { subagents }
                    Section("Входящие и исходящие обращения") { colleagues }
                case .files: files
                case .attachments: attachments
                }
            }
            .disabled(loading)
            .tfSheet(isPresented: $showsWorkspacePicker, onDismiss: {
                if pickerSelection != workspaceChoice?.selected {
                    path = ""
                    listing = nil
                    Task { await load() }
                }
            }) {
                if let workspaceChoice {
                    ChatWorkspaceBrowser(choice: workspaceChoice)
                        .presentationDetents([.medium, .large]).presentationDragIndicator(.hidden)
                }
            }
            .navigationTitle(workspaceChoice == nil ? section.title : "Рабочая папка").navigationBarTitleDisplayMode(.inline)
            .task { await load() }
            .refreshable { await load() }
        }
        .presentationDetents([.medium, .large]).presentationDragIndicator(.hidden)
    }

    @ViewBuilder private var subagents: some View {
        if let resources {
            if resources.subagents.isEmpty { Text("Нет веток и фоновых поручений").foregroundStyle(Color.tfSub) }
            ForEach(resources.subagents) { item in
                Button { onOpenDestination(.chat(item.chatID)) } label: {
                    row(item.title ?? "Без названия", subtitle: subagentState(item), icon: "bot")
                }
            }
        }
    }
    @ViewBuilder private var colleagues: some View {
        if let resources {
            if resources.colleagues.isEmpty { Text("Входящих и исходящих обращений не было").foregroundStyle(Color.tfSub) }
            ForEach(resources.colleagues) { item in
                let subtitle = (item.direction == "incoming" ? "К нам" : "От нас") + " · " + String(item.count)
                if let target = item.chatID {
                    Button { onOpenDestination(.chat(target)) } label: { row(item.title ?? item.roleID, subtitle: subtitle, icon: "users") }
                } else { row(item.title ?? item.roleID, subtitle: subtitle, icon: "users") }
            }
        }
    }
    @ViewBuilder private var files: some View {
        if let workspaceChoice, !workspaceChoice.environmentLocked {
            Button {
                pickerSelection = workspaceChoice.selected
                showsWorkspacePicker = true
            } label: {
                row("Сменить папку", subtitle: workspaceChoice.selected == nil ? "Файлы сессии" : workspaceChoice.title, icon: "folder")
            }
            .accessibilityIdentifier("chat.workspace.change")
        }
        if let workspaceChoice, workspaceChoice.environmentLocked {
            row("Рабочая папка", subtitle: workspaceChoice.environmentName + " · " + workspaceChoice.title, icon: "folder")
        }
        if let listing {
            if let parent = listing.parent {
                Button { path = parent; Task { await load() } } label: { row("Наверх", icon: "chevron-left") }
            }
            if listing.entries?.isEmpty == true { Text("Папка пуста").foregroundStyle(Color.tfSub) }
            ForEach(listing.entries ?? []) { entry in
                if entry.kind == "directory" {
                    Button {
                        guard let child = entry.path else { return }
                        path = child; Task { await load() }
                    } label: { row(entry.name, icon: "folder") }
                } else if let filePath = entry.path {
                    NavigationLink {
                        ChatFileScreen(path: filePath, chatID: chatID)
                    } label: { row(entry.name, icon: "file") }
                }
            }
        }
    }
    @ViewBuilder private var attachments: some View {
        if let resources {
            let userArtifacts = resources.artifacts.filter { $0.kind != "tool_output" }
            if resources.attachments.isEmpty && userArtifacts.isEmpty {
                Text("Вложений и артефактов нет").foregroundStyle(Color.tfSub)
            }
            ForEach(resources.attachments) { item in
                ChatV1AttachmentPreview(attachment: ApiChatAttachment(id: item.id, fileName: item.name, mime: item.mime, size: item.size))
            }
            ForEach(userArtifacts) { item in
                if item.kind == "html_artifact" {
                    NavigationLink {
                        ChatV1ThreadArtifactView(chatID: chatID, artifactID: item.id, isHTML: true, title: item.title ?? "HTML-артефакт")
                    } label: { row(item.title ?? "HTML-артефакт", icon: "file") }
                } else if let destination = ChatMaterialDestination.resolve(item.url ?? item.path, kind: item.kind ?? "artifact") {
                    if case let .file(path, line) = destination {
                        NavigationLink { ChatFileScreen(path: path, chatID: chatID, line: line) } label: { row(item.title ?? item.path, icon: "file") }
                    } else {
                        Button { open(destination) } label: { row(item.title ?? item.path, icon: "file") }
                    }
                } else {
                    NavigationLink {
                        ChatV1ThreadArtifactView(chatID: chatID, artifactID: item.id)
                    } label: { row(item.title ?? item.path, icon: "file") }
                }
            }
        }
    }
    private func subagentState(_ item: ChatThreadResources.Subagent) -> String {
        switch item.state {
        case "running", "working": "В работе"
        case "done", "completed", "finished": "Завершён"
        case "error", "failed": "Ошибка"
        case "queued": "В очереди"
        case "open": "Открыт"
        default: item.kind == "branch" ? "Ветка" : "Фоновое поручение"
        }
    }
    private func row(_ title: String, subtitle: String? = nil, icon: String) -> some View {
        HStack(spacing: TFSpacing.sm) {
            TFActionIcon(name: icon)
            VStack(alignment: .leading, spacing: TFSpacing.xs) {
                Text(title).tfText(.body)
                if let subtitle { Text(subtitle).tfText(.meta).foregroundStyle(Color.tfSub) }
            }
        }.foregroundStyle(Color.primary).padding(.vertical, TFSpacing.xs)
    }
    private func open(_ destination: ChatMaterialDestination) {
        switch destination {
        case .note(let id): onOpenDestination(.note(id))
        case .task(let id): onOpenDestination(.task(id))
        case .web(let url): openURL(url)
        case .file: break // File references use a native NavigationLink below.
        }
    }
    private func load() async {
        guard !loading else { return }
        loading = true; errorText = nil
        defer { loading = false }
        do {
            if section == .files {
                listing = try await api.chatThreadFiles(chatID: chatID, path: path)
            } else {
                resources = try await api.chatThreadResources(chatID: chatID)
            }
        } catch {
            errorText = error.localizedDescription
            if section == .files, let listing { path = listing.path }
        }
    }
}

private struct ChatV1ThreadArtifactView: View {
    let chatID: String
    let artifactID: String
    var isHTML = false
    var title = "Артефакт"
    @State private var text: String?
    @State private var errorText: String?
    var body: some View {
        ScrollView {
            if let text {
                if isHTML { ChatHTMLView(html: text, allowsCommands: false).padding() }
                else { Text(text).textSelection(.enabled).padding() }
            }
            else if let errorText { Text(errorText).foregroundStyle(Color.tfRed).padding() }
            else { TFLoading(.block) }
        }
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .task {
            do { text = try await APIClient().chatThreadArtifact(chatID: chatID, artifactID: artifactID) }
            catch { errorText = error.localizedDescription }
        }
    }
}
