import Foundation

/// Состояние панели над полем ввода (владелец 11.11.2026): отложенные
/// сообщения владельца и работающие роли-исполнители. Всё хранит сервер,
/// телефон только показывает (`GET /chats/{id}/composer-status`).
struct ChatComposerStatus: Decodable, Sendable, Equatable {
    struct Queued: Decodable, Sendable, Equatable, Identifiable {
        let messageID: String
        let text: String
        let createdAt: String?
        var id: String { messageID }

        enum CodingKeys: String, CodingKey {
            case messageID = "message_id"
            case text
            case createdAt = "created_at"
        }
    }

    struct Running: Decodable, Sendable, Equatable, Identifiable {
        enum State: String, Decodable, Sendable { case working, waiting, done }

        let chatID: String
        let roleID: String?
        let name: String
        let title: String?
        let state: State
        var id: String { chatID + ":" + (roleID ?? name) }

        enum CodingKeys: String, CodingKey {
            case chatID = "chat_id"
            case roleID = "role_id"
            case name, title, state
        }

        /// Свой список работающих — у сессий (роли-субагенты, 13.11.2026).
        init(chatID: String, roleID: String?, name: String, title: String?, state: State) {
            self.chatID = chatID
            self.roleID = roleID
            self.name = name
            self.title = title
            self.state = state
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            chatID = try c.decode(String.self, forKey: .chatID)
            roleID = try c.decodeIfPresent(String.self, forKey: .roleID)
            name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Роль"
            title = try c.decodeIfPresent(String.self, forKey: .title)
            // Неизвестное состояние — как «работает»: роль в списке, а не пропала.
            state = (try? c.decodeIfPresent(State.self, forKey: .state)) ?? .working
        }
    }

    struct BackgroundJob: Decodable, Sendable, Equatable, Identifiable {
        let id: String
        let command: String
        let state: String
        let role: String
        let startedAt: Double
        let durationMs: Double?
        let exitCode: Int?
        let description: String?
        let stage: String?
        let machineId: String?
        let cwd: String?
        let bytes: Int?
        let truncated: Bool?
        let tail: String?
        let lastLine: String?
        let lastActivityAt: Double?
        let progressPercent: Int?

        var title: String {
            switch state {
            case "running": "Работает"
            case "queued": "В очереди"
            case "done": "Завершено"
            case "failed": "Ошибка"
            case "timeout": "Время истекло"
            case "stopped": "Остановлено"
            default: "Связь потеряна"
            }
        }
    }
    struct BuzzWork: Decodable, Sendable, Equatable {
        let queued: Int
        let running: Bool
        let canStop: Bool

        enum CodingKeys: String, CodingKey {
            case queued, running
            case canStop = "can_stop"
        }
    }

    var buzzWork: BuzzWork?
    var questionState: ChatV1ComposerQuestion.Snapshot?
    var background: [BackgroundJob] = []
    var queued: [Queued] = []
    var running: [Running] = []

    static let empty = ChatComposerStatus()

    init(queued: [Queued] = [], running: [Running] = [], background: [BackgroundJob] = []) {
        self.buzzWork = nil
        self.questionState = nil
        self.background = background
        self.queued = queued
        self.running = running
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        buzzWork = try? c.decodeIfPresent(BuzzWork.self, forKey: .buzzWork)
        questionState = try? c.decodeIfPresent(ChatV1ComposerQuestion.Snapshot.self, forKey: .questionState)
        background = try c.decodeIfPresent([BackgroundJob].self, forKey: .background) ?? []
        queued = try c.decodeIfPresent([Queued].self, forKey: .queued) ?? []
        running = try c.decodeIfPresent([Running].self, forKey: .running) ?? []
    }

    enum CodingKeys: String, CodingKey {
        case queued, running, background
        case buzzWork = "buzz_work"
        case questionState = "question_state"
    }

    func canStopTurn(streaming: Bool) -> Bool { buzzWork?.canStop ?? streaming }

    /// Роли, у которых сейчас идёт работа или которые ждут (готовые не показываем).
    var activeRunning: [Running] { running.filter { $0.state != .done } }
}

extension APIClient {
    func chatComposerStatus(chatID: String) async throws -> ChatComposerStatus {
        try await request(.get, "/threads/\(chatID)/composer-status")
    }

    /// «Отправить сейчас»: сервер доставляет отложенное сообщение роли.
    func sendQueuedNow(chatID: String, messageID: String) async throws -> ChatComposerStatus {
        try await request(.post, "/threads/\(chatID)/queued/\(messageID)/send-now")
    }

    /// «Убрать»: отложенное сообщение удаляется, роли оно не уйдёт.
    func removeQueued(chatID: String, messageID: String) async throws -> ChatComposerStatus {
        try await request(.delete, "/threads/\(chatID)/queued/\(messageID)")
    }
}

/// The server, not the role or the device, owns the permission mode.
struct ChatOperationConfirmation: Decodable, Equatable {
    let confirmOperations: Bool
    let available: Bool

    enum CodingKeys: String, CodingKey {
        case confirmOperations = "confirm_operations"
        case available
    }
}

extension APIClient {
    func chatOperationConfirmation(chatID: String) async throws -> ChatOperationConfirmation {
        try await request(.get, "/threads/\(chatID)/operation-confirmation", caching: false)
    }

    func setChatOperationConfirmation(chatID: String, enabled: Bool) async throws -> ChatOperationConfirmation {
        struct Body: Encodable { let enabled: Bool }
        return try await request(.put, "/threads/\(chatID)/operation-confirmation", body: Body(enabled: enabled))
    }
}
