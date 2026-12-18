import Foundation

/// Правила ввода экрана v1 (`ChatV1ChatScreen`), которые экран решает сам.
///
/// Композер у нового экрана не свой: `ChatVoiceComposer` переиспользуется
/// целиком, а здесь лежит только то, что нужно для управления вводом:
/// ключ сохранения режима работы, восстановление режима из `UserDefaults`,
/// годен ли ввод к отправке и когда личная переписка ролей только на чтение.
/// Пилюля над полем — тот же вид, что у прежней комнаты; здесь только какое
/// событие её обновляет и когда принятое сообщение остаётся отложенным.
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

    /// Тот же выбор, но для уже идущего экрана: состав чата сменился,
    /// и режима, которого в чате больше нет, показывать нельзя.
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

    /// Личная переписка ролей, в которой нет владельца, — только чтение.
    /// Без известного пользователя состав
    /// не подтверждён, поэтому тоже только чтение. `roomKind` у чата
    /// необязательный: у настоящей комнаты он не пустой, и `nil` личкой не
    /// считается.
    static func isReadOnly(roomKind: String?, memberIDs: [String], currentUserID: String?) -> Bool {
        guard roomKind == "dm" else { return false }
        guard let currentUserID else { return true }
        return !memberIDs.contains(currentUserID)
    }

    /// Что сделать пилюле над полем по событию сокета. Имена те же.
    enum ChromeSignal: Equatable {
        /// Перечитать `GET /chats/{id}/composer-status`.
        case reloadStatus
        /// Отдать тело полосе плана (`ChatWorkPlan.applyingEvent`).
        case workPlan
        case reloadGoal
    }

    /// `chat.composer_status` чужого чата пилюлю не трогает. `chat:work_plan`
    /// отдаётся полосе: чужой чат она отбрасывает сама. Остальные события
    /// пилюле не принадлежат.
    static func chromeSignal(eventType: String, payloadChatID: String?, chatID: String) -> ChromeSignal? {
        switch eventType {
        case "chat.composer_status":
            guard payloadChatID == chatID else { return nil }
            return .reloadStatus
        case "chat:goal":
            guard payloadChatID == chatID else { return nil }
            return .reloadGoal
        case "chat:work_plan":
            return .workPlan
        default:
            return nil
        }
    }

    /// Сервер принял сообщение, но держит его, пока роль отвечает: в ленте
    /// его нет, оно в пилюле. `nil` и `false` — обычная отправка.
    static func acceptedSendIsQueued(_ queued: Bool?) -> Bool {
        queued == true
    }

    /// Что показать в пилюле, пока сервер ещё не прислал начало хода.
    /// «Работает» — только живой ход; до него — «Отправлено» или очередь.
    enum TurnChrome: Equatable {
        case none
        case sent
        case queued
        case working
    }

    static func turnChrome(isWorking: Bool, queued: Bool, awaitingServerStart: Bool) -> TurnChrome {
        if isWorking { return .working }
        if queued { return .queued }
        if awaitingServerStart { return .sent }
        return .none
    }
    /// Прежнее правило mentionQuery: @ в начале или после пробела,
    /// затем только непробельный хвост (адрес почты не упоминание).
    static func mentionQuery(in draft: String) -> String? {
        guard let at = draft.lastIndex(of: "@") else { return nil }
        if at > draft.startIndex {
            guard draft[draft.index(before: at)].isWhitespace else { return nil }
        }
        let query = draft[draft.index(after: at)...]
        guard !query.contains(where: { $0.isWhitespace }) else { return nil }
        return String(query)
    }

    static func insertingMention(_ name: String, into draft: String) -> String {
        guard mentionQuery(in: draft) != nil, let at = draft.lastIndex(of: "@") else { return draft }
        return String(draft[..<at]) + "@\(name) "
    }
}
