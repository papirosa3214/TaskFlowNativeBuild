import SwiftUI

/// Окно сессии на v1: собственное краткоживущее состояние и композиция
/// прежних готовых видов (`ARCHITECTURE-v1.md` §4.2).
///
/// Своего вида, своих правил и своей сети у окна нет. Модель, папка и контекст
/// — прежние `ChatModelChoice`, `ChatWorkspaceChoice`, `ChatComposerControlStore`,
/// вид окна — прежний `ChatSessionPanel`. Здесь только то, что живёт вместе с
/// открытым экраном: загруженное с сервера, открытость окна и вложение,
/// выбранное в окне и ждущее его закрытия (владелец 29.10.2026: вложение
/// открывается после закрытия окна, а не поверх него).
@MainActor
@Observable
final class ChatV1ComposerSession {
    /// Выбор модели и уровня размышлений — прежний вид и прежняя загрузка.
    let modelChoice = ChatModelChoice()
    /// Рабочая папка личного чата — прежний вид и прежняя загрузка.
    let workspaceChoice = ChatWorkspaceChoice()
    /// Кольца контекста и навыки — прежнее хранилище.
    let controls = ChatComposerControlStore()
    /// Замер контекста и операции сессии для шторки из удержания «+»
    /// (Task 3 плана композера): данные только из thread-resources.
    let threadContext = ChatV1ThreadContextStore()

    /// Окно сессии открыто. Прежний экран держал это рядом с `ChatVoiceComposer`
    /// (`RoleChatRoomScreen.swift:185`).
    var showsPanel = false

    /// Вложение, выбранное в окне: открывается после его закрытия.
    private var pendingAttachment: ChatAttachmentSource?

    /// Загрузка окна: модель, папка, контекст — те же три вызова, что у прежнего
    /// экрана (`RoleChatRoomScreen.swift:439-442`). Выбор пользователя не
    /// меняется: экран только читает то, что выбрал сервер.
    func load(chat: RoleChat) async {
        await modelChoice.load(chat: chat)
        await workspaceChoice.load(chat: chat)
        await controls.load(chat: chat)
    }

    /// Вложение из окна: окно закрывается, выбор открывается после закрытия.
    func requestAttachment(_ source: ChatAttachmentSource) {
        guard showsPanel else { return }
        pendingAttachment = source
        showsPanel = false
    }

    /// Окно закрылось: отдать вложение, выбранное в нём. Один раз.
    func takePendingAttachment() -> ChatAttachmentSource? {
        defer { pendingAttachment = nil }
        return pendingAttachment
    }

    /// Учётка роли, чей контекст показывает окно. Настройки есть только у
    /// личного чата с одной ролью (`chat.hasOwnSettings`), поэтому роль одна;
    /// без неё — прежний запасной `u-secretary`.
    func contextRoleID(for chat: RoleChat) -> String {
        chat.members.first { member in
            member.roleKey != nil || member.id == "u-secretary" || member.id.hasPrefix("role_")
        }?.id ?? "u-secretary"
    }

    /// Годен ли ввод к отправке по готовности модели: у Помощника — только
    /// после готового выбора и не во время сохранения. Прежнее правило
    /// (`RoleChatRoomScreen.swift:690`), не новое.
    func modelIsReadyToSend(in chat: RoleChat) -> Bool {
        !chat.isAssistantOnly || (modelChoice.isReady && !modelChoice.isSaving)
    }

    /// Вид окна: прежний `ChatSessionPanel` с прежними готовыми видами.
    func panel(
        chat: RoleChat,
        workMode: Binding<RoleChatWorkMode>,
        isWorking: Bool,
        onRefresh: @escaping () async -> Void
    ) -> ChatSessionPanel {
        ChatSessionPanel(
            chat: chat,
            choice: modelChoice,
            workspace: workspaceChoice,
            context: controls.contexts[contextRoleID(for: chat)],
            controls: controls,
            isWorking: isWorking,
            onRefresh: onRefresh,
            onAttachmentSource: { [weak self] source in self?.requestAttachment(source) },
            workMode: workMode,
            chatRoles: chat.composerRoleKeys)
    }
}
