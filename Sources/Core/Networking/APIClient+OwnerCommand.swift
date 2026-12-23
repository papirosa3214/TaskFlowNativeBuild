import Foundation

/// Native provenance, never accepted from the HTML/JavaScript command payload.
struct OwnerCommandSource: Encodable, Equatable, Sendable {
    let chatID: String
    let messageID: String
    enum CodingKeys: String, CodingKey {
        case chatID = "chat_id"
        case messageID = "message_id"
    }
}

struct OwnerCommandResult: Codable, Sendable {
    let outcome: String
    let exitCode: Int?
    let stdout: String
    let stderr: String
    let durationMs: Double
    let requestId: String
    let error: String?
}
extension APIClient {
    /// Где выполнять команду из блока `command`: сервер .110 или мак владельца.
    ///
    /// Тонкий клиент: выбора не делает, только передаёт серверу то, что
    /// написал блок. Не указано — .110 (прежнее поведение).
    enum OwnerCommandMachine: String, Sendable {
        case server
        case mac

        /// Подпись для кнопки и подтверждения — владелец видит, куда уйдёт команда.
        var title: String {
            switch self {
            case .server: return "сервере .110"
            case .mac: return "маке"
            }
        }
    }

    func runOwnerCommand(_ command: String, machine: OwnerCommandMachine? = nil, source: OwnerCommandSource? = nil) async throws -> OwnerCommandResult {
        struct Body: Encodable { let action = "chat.bash"; let command: String; let confirm = true; let target: String?; let source: OwnerCommandSource? }
        return try await request(.post, "/owner-command/run", body: Body(command: command, target: machine?.rawValue, source: source), timeout: 45,
                                 acceptedErrorStatuses: [500, 504])
    }
}
