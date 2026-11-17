import Foundation

/// Правила ввода экрана v1 (`ChatV1ChatScreen`), которые экран решает сам.
///
/// Композер у нового экрана не свой: `ChatVoiceComposer` переиспользуется
/// целиком, а здесь лежит только то, что прежний экран держал у себя в виде
/// (`RoleChatRoomScreen.swift:257-258`, `:400-402`, `:2953-2999`) — ключ
/// сохранения режима работы, восстановление режима из `UserDefaults`,
/// годен ли ввод к отправке и когда личная переписка ролей только на чтение.
/// Второго ключа, второго правила и второй отправки быть не должно
/// (`ARCHITECTURE-v1.md` §4.2).
enum ChatV1ComposerPolicy {
    /// Ключ режима работы в `UserDefaults` — тот же, что у прежнего экрана:
    /// переключение на v1 не должно стирать выбранный режим.
    static func modeStorageKey(createdBy: String, chatID: String) -> String {
        "roleChat.mode." + createdBy + "." + chatID
    }

    /// Режим на открытии чата. Чат с собственными настройками показывает выбор
    /// окна сессии (исследование скрыто — `ChatSessionWorkModePolicy`), группа
    /// и задача — только режимы, доступные её ролям (`RoleChatWorkMode.available(in:)`).
    /// Сохранённого режима нет, он не разобрался или его больше нет в этом
    /// чате — работа.
    static func initialMode(
        savedRawValue: String?,
        hasOwnSettings: Bool,
        available: [RoleChatWorkMode]
    ) -> RoleChatWorkMode {
        let saved = savedRawValue.flatMap(RoleChatWorkMode.init(rawValue:)) ?? .work
        return clampedMode(saved, hasOwnSettings: hasOwnSettings, available: available)
    }

    /// Тот же выбор, но для уже идущего экрана: состав чата сменился
    /// (`RoleChatRoomScreen.swift:1063-1066`), и режима, которого в чате больше
    /// нет, показывать нельзя.
    static func clampedMode(
        _ mode: RoleChatWorkMode,
        hasOwnSettings: Bool,
        available: [RoleChatWorkMode]
    ) -> RoleChatWorkMode {
        if hasOwnSettings { return ChatSessionWorkModePolicy.visibleSelection(mode) }
        return available.contains(mode) ? mode : .work
    }

    /// Годен ли ввод к отправке: есть текст или вложение, отправка не идёт и
    /// ни один файл не догружается (иначе сообщение ушло бы без него).
    static func canSend(text: String, attachmentCount: Int, isSending: Bool, isUploading: Bool) -> Bool {
        guard !isSending, !isUploading else { return false }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty || attachmentCount > 0
    }

    /// Личная переписка ролей, в которой нет владельца, — только чтение
    /// (`RoleChatRoomScreen.swift:400-402`). Без известного пользователя состав
    /// не подтверждён, поэтому тоже только чтение. `roomKind` у чата
    /// необязательный: у настоящей комнаты он не пустой, и `nil` личкой не
    /// считается.
    static func isReadOnly(roomKind: String?, memberIDs: [String], currentUserID: String?) -> Bool {
        guard roomKind == "dm" else { return false }
        guard let currentUserID else { return true }
        return !memberIDs.contains(currentUserID)
    }
}
