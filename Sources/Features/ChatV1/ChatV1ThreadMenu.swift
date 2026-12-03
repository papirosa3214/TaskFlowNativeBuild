import SwiftUI

/// Действие «Ветка от сообщения»: строка ленты про сеть не знает, обработчик
/// ставит экран через окружение (Task 2 плана композера).
public extension EnvironmentValues {
    @Entry var chatForkAction: ((String) -> Void)? = nil
}

/// Верхнее меню треда Chat V1: ресурсы, новый тред, закрытие и архив.
///
/// Только существующие серверные операции (`APIClient+RoleChats`): новых
/// маршрутов меню не придумывает. Мутация одна за раз — `ChatV1ThreadActions`
/// держит `pending`, повторное нажатие и второе действие до ответа не проходят
/// (Task 2 плана композера).
private struct ChatV1ThreadMenuModifier: ViewModifier {
    let chat: RoleChat

    @Environment(SessionStore.self) private var session
    @State private var actions = ChatV1ThreadActions()
    @State private var isResourcesOpen = false
    @State private var isBusy = false
    @State private var errorText: String?
    @State private var confirmArchive = false

    private let api = APIClient()

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                TFErrorBanner(errorText, variant: .inline)
                    .padding(.horizontal, TFSpacing.screenHorizontal)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            isResourcesOpen = true
                        } label: {
                            Label("Ресурсы треда", systemImage: "square.stack.3d.up")
                        }
                        .accessibilityIdentifier("chat.threadResources")

                        Button {
                            Task { await run(.newThread(memberIDs: otherMemberIDs)) }
                        } label: {
                            Label("Новый тред", systemImage: "plus.bubble")
                        }
                        .disabled(isBusy || otherMemberIDs.isEmpty)
                        .accessibilityIdentifier("chat.threadNew")

                        Button {
                            Task { await run(.archive) }
                        } label: {
                            Label(chat.isArchived ? "Вернуть из архива" : "В архив", systemImage: "archivebox")
                        }
                        .disabled(isBusy)
                        .accessibilityIdentifier("chat.threadArchive")
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("Меню треда")
                    .accessibilityIdentifier("chat.threadMenu")
                }
            }
            .tfSheet(isPresented: $isResourcesOpen) {
                ChatV1ThreadResourcesSheet(chatID: chat.id)
            }
    }

    /// Участники-роли текущего треда без себя: из них собирается новый тред.
    private var otherMemberIDs: [String] {
        let selfID = session.currentUser?.id
        return chat.members.map(\.id).filter { $0 != selfID }
    }

    private func run(_ operation: ChatV1ThreadActions.Operation) async {
        guard actions.begin(operation) else { return }
        isBusy = true
        defer {
            isBusy = false
            actions.finish()
        }
        do {
            switch operation {
            case .newThread(let memberIDs):
                _ = try await api.createRoleChat(title: nil, memberIDs: memberIDs, taskID: chat.taskID)
            case .archive:
                if chat.isArchived {
                    _ = try await api.unarchiveRoleChatBody(id: chat.id)
                } else {
                    _ = try await api.archiveRoleChat(id: chat.id)
                }
            case .fork, .rename:
                // Fork запускается из строки сообщения, переименование ждёт
                // серверного маршрута — здесь их нет намеренно.
                break
            }
        } catch {
            errorText = error.localizedDescription
        }
    }
}

extension View {
    /// Верхнее меню треда Chat V1 — одно подключение в экране.
    func chatV1ThreadMenu(chat: RoleChat) -> some View {
        modifier(ChatV1ThreadMenuModifier(chat: chat))
    }
}
