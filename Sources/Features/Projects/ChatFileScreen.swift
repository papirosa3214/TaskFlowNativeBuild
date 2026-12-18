import SwiftUI

/// Файл, открытый из ответа роли (`filepath:…`, владелец 01.12.2026).
///
/// Экран ничего не решает: сервер говорит, внутри какого проекта файл, и
/// отдаёт текст. Файл проекта читается прежним маршрутом проекта — тем же,
/// что и «Файлы проекта»; файл машины или сервера — маршрутом `/api/files/text`.
struct ChatFileScreen: View {
    let path: String
    var chatID: String? = nil
    /// Строка из чипа (`a.ts:23`) — на неё прокручиваем, когда файл показан.
    var line: Int? = nil
    var pureThreadRoleID: String? = nil

    @State private var target: ChatFileResolve?
    @State private var text: ChatFileText?
    @State private var errorMessage: String?
    private let apiClient = APIClient()

    private var isMarkdown: Bool {
        let lower = path.lowercased()
        return lower.hasSuffix(".md") || lower.hasSuffix(".markdown")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: TFSpacing.sm) {
                if let absolute = target?.absolute ?? text?.absolute {
                    Text(absolute)
                        .tfText(.meta)
                        .foregroundStyle(Color.tfSub)
                        .textSelection(.enabled)
                }
                if let body = text?.text, isMarkdown {
                    MarkdownDocumentRenderer(markdown: body)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else if let body = text?.text {
                    Text(body)
                        .tfText(.caption)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding()
        }
        .tfScreenBackground()
        .overlay {
            if let errorMessage {
                TFEmptyState(icon: "doc.badge.ellipsis", text: "Файл недоступен", description: errorMessage)
            } else if let text, text.binary {
                TFEmptyState(icon: "doc", text: "Двоичный файл", description: "Просмотр доступен только для текста")
            } else if text == nil {
                TFLoading(.block)
            }
        }
        .tfNativeHeader(headerTitle, displayMode: .inline)
        .task { await load() }
    }

    /// Имя файла и строка из чипа (`a.ts:23`): номер строки сервер прислал в
    /// ссылке, файл показываем целиком.
    private var headerTitle: String {
        let name = target?.name ?? (path as NSString).lastPathComponent
        return line.map { name + ":" + String($0) } ?? name
    }

    private func load() async {
        do {
            if let pureThreadRoleID, let chatID {
                text = try await apiClient.pureThreadFileText(threadID: chatID, roleID: pureThreadRoleID, path: path)
                return
            }
            let resolved = try await apiClient.resolveChatFile(path: path, chatID: chatID)
            target = resolved
            if resolved.isProject, let projectID = resolved.projectId {
                // Тот же вызов, что у экрана «Файлы проекта»: логика чтения одна.
                let content = try await apiClient.projectFile(projectID: projectID, path: resolved.path)
                text = ChatFileText(path: content.path, absolute: resolved.absolute, machine: nil,
                                    size: content.size, binary: content.binary, text: content.text)
            } else {
                text = try await apiClient.chatFileText(path: resolved.absolute, chatID: chatID)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
