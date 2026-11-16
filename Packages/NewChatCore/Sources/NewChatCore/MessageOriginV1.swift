import Foundation

/// Происхождение сообщения v1. ID выдаёт сервер/адаптер; декодер ничего
/// не выводит из текста и не нормализует непустые значения.
public enum MessageOriginKindV1: String, Equatable, Sendable {
    case owner
    case assistant
    case `internal`
    case tool
    case legacy
}

public struct MessageOriginV1: Equatable, Sendable, JSONValueDecodable {
    public let kind: MessageOriginKindV1
    /// Обязательное поле wire: строка или null. `nil` здесь — null, не отсутствие.
    public let runID: String?
    /// Обязательное поле wire: строка или null. `nil` здесь — null, не отсутствие.
    public let inputMessageID: String?

    public init(kind: MessageOriginKindV1, runID: String?, inputMessageID: String?) {
        self.kind = kind
        self.runID = runID
        self.inputMessageID = inputMessageID
    }

    public init?(json: JSONValue) {
        guard case let .object(object) = json,
              let kindText = object["kind"]?.stringValue,
              let kind = MessageOriginKindV1(rawValue: kindText)
        else { return nil }

        let runID = MessageV1Validation.identifier(object["run_id"])
        guard runID.valid else { return nil }
        let inputMessageID = MessageV1Validation.identifier(object["input_message_id"])
        guard inputMessageID.valid else { return nil }

        self.init(kind: kind, runID: runID.value, inputMessageID: inputMessageID.value)
    }
}
