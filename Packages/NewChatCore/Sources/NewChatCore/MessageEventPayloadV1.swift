import Foundation

/// Payload одного события v1. Форму задаёт тип события: чужой объект
/// отклоняется, дополнительные поля игнорируются. Здесь только проверка
/// wire-условий payload; сверка с конвертом и порядком — в `MessageEventV1`
/// и в будущем редукторе.
public enum MessageEventPayloadV1: Equatable, Sendable {
    case messageStart(ChatMessageV1)
    case blockStart(MessageBlockV1)
    case blockUpdate(MessageBlockV1)
    case blockDelta(MessageBlockDeltaV1)
    case blockComplete(MessageBlockV1)
    case messageComplete(ChatMessageV1)
    case messageError(message: ChatMessageV1, code: String, retryable: Bool)

    public init?(json: JSONValue, type: MessageEventTypeV1) {
        switch type {
        case .messageStart:
            guard let message = Self.message(in: json),
                  message.status == .streaming
            else { return nil }
            self = .messageStart(message)

        case .blockStart:
            guard let block = Self.block(in: json),
                  block.status == .streaming
            else { return nil }
            self = .blockStart(block)

        case .blockUpdate:
            guard let block = Self.block(in: json),
                  block.status == .streaming,
                  case let .step(step) = block.kind,
                  step.state == "running", step.t3Link != nil, step.output == nil
            else { return nil }
            self = .blockUpdate(block)

        case .blockDelta:
            guard let delta = MessageBlockDeltaV1(json: json) else { return nil }
            self = .blockDelta(delta)

        case .blockComplete:
            guard let block = Self.block(in: json),
                  block.status == .complete
            else { return nil }
            self = .blockComplete(block)

        case .messageComplete:
            guard let message = Self.message(in: json),
                  message.status == .complete
            else { return nil }
            self = .messageComplete(message)

        case .messageError:
            guard let message = Self.message(in: json),
                  message.status == .error || message.status == .cancelled,
                  let code = MessageV1Validation.nonBlankString(json["code"]),
                  let retryable = json["retryable"]?.boolValue
            else { return nil }
            self = .messageError(message: message, code: code, retryable: retryable)
        }
    }

    private static func message(in json: JSONValue) -> ChatMessageV1? {
        guard let value = json["message"] else { return nil }
        return ChatMessageV1(json: value)
    }

    private static func block(in json: JSONValue) -> MessageBlockV1? {
        guard let value = json["block"] else { return nil }
        return MessageBlockV1(json: value)
    }
}
