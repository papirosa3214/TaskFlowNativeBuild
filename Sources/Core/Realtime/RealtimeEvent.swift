import Foundation
import NewChatCore

public struct ChatQuickRepliesNotice: Decodable, Sendable {
    public let chatID: String
    public let messageID: String
    public let after: Int

    private enum CodingKeys: String, CodingKey {
        case chatID = "chat_id", messageID = "message_id", sequence
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        chatID = try c.decode(String.self, forKey: .chatID)
        messageID = try c.decode(String.self, forKey: .messageID)
        let sequence = try c.decode(Int.self, forKey: .sequence)
        guard !chatID.isEmpty, !messageID.isEmpty, sequence > 0 else {
            throw DecodingError.dataCorruptedError(forKey: .sequence, in: c,
                                                    debugDescription: "Invalid quick reply address")
        }
        after = sequence - 1
    }
}

/// Событие реалтайм-канала — spec/API.md §4/§4.1. Хендшейк `{"type":"connected"}`
/// подтверждён живым подключением к `ws://192.168.1.110:3001/ws` 31.08.2026
/// (Node-скрипт поверх `ws`, свой агентский токен) — сервер шлёт его сразу
/// после апгрейда, без обёртки, ровно как в документе.
///
/// Часть форм (`task:activity`, `chat:typing`, `error`) спека прямо помечает
/// как «не проверено исчерпывающе» (§10) — разбор здесь нарочно ЗАЩИТНЫЙ:
/// одно неожиданное поле не должно ронять весь WS-пайплайн, непонятное
/// событие уходит в `.unknown`, а не кидает ошибку декодера наружу.
public enum RealtimeEvent: Sendable {
    case connected
    case ping
    case pong
    case taskCreated(ApiTask)
    case taskUpdated(ApiTask)
    case taskCompleted(ApiTask)
    /// Спека не расписывает `task:deleted` отдельно от общего «сама сущность
    /// целиком» — разбираем оба варианта: полный `ApiTask` ИЛИ голый `{ id }`.
    case taskDeleted(id: String)
    case taskState(ApiTask)
    case taskChanged(taskID: String)
    case rolesChanged
    case roleJobsChanged
    case taskActivity(taskId: String?, raw: JSONValue)
    case taskLive(TaskLiveTurn)
    case notificationNew(ApiNotification)
    case chatNew(ApiChatMessage)
    case chatCatalogChanged
    case chatSectionsChanged
    case chatSecretInputsChanged(chatId: String)
    case chatQuickReplies(ChatQuickRepliesNotice)
    case chatTyping(raw: JSONValue)
    /// Новое сообщение в чате с ролями (`chat:new` с `chat_id`). `message` —
    /// готовое сообщение в формате истории (сервер с 01.10.2026 шлёт его
    /// целиком): комната вставляет его сразу, без перечитывания ленты.
    /// `nil` — старый сервер или неполная строка; тогда экран перечитывает.
    case roleChatMessage(chatId: String, message: RoleChatMessage?)
    /// Роль готовит ответ в чате (`chats:typing`): `active` — начала/закончила.
    /// Сигнал даёт сервер ровно на время ответа роли (22.09.2026).
    case roleChatTyping(chatId: String, userId: String, name: String, active: Bool, tool: String?)
    /// Живой ход роли в чате (`chats:live`, 27.09.2026): снимок целиком —
    /// текст по словам и шаги. `turn == nil` — ход закончился; `messageID` —
    /// сообщение, которым лёг ответ (сервер шлёт его после `chat:new`, так
    /// что готовый пузырь к этому моменту уже в ленте).
    case roleChatLive(chatId: String, userId: String, turn: RoleChatLiveTurn?, messageID: String?)
    /// Живой ход дельтами (`chats:live:start/patch/end`, 27.10.2026).
    case roleChatLiveDelta(RoleChatLiveDelta)
    /// Пауза хода на вопрос владельцу (`chats:live:interrupt/resume`).
    case roleChatLiveInterrupt(RoleChatLiveInterrupt)
    /// Событие нового контракта чата v1 (`chats:v1:event`, 17.11.2026).
    /// `event` — готовое событие ядра `NewChatCore`: экран отдаёт его
    /// редуктору как есть и ничего в нём не разбирает. `messageID` конверта
    /// равен идентификатору сохранённой строки, поэтому ответ из потока и
    /// запись истории — одно и то же сообщение.
    case roleChatV1Event(chatId: String, messageID: String, event: MessageEventV1)
    /// Ход шага карточки дельтами (`tasks:live:start/patch/end`). Клиент
    /// сокета собирает из них `.taskLive`, экраны его не видят.
    case taskLiveDelta(RoleChatLiveDelta)
    /// Команда сервера телефону (`device_op`) — ответ на неё ждёт сервер
    /// по `opId` (контракт ffaf800d-19ad-40e7-8616-9482019f432e).
    case deviceOp(DeviceOpRequest)
    /// Событие сущности вне задачи (проект, метка, заметка, рутина,
    /// вложение). Сервер шлёт их владельцу при любой правке (01.11.2026):
    /// раньше такие правки не порождали ни события, ни журнала, и телефон
    /// видел их только после перезагрузки экрана.
    case entityChanged(EntityKind, id: String)
    /// Вид сущности в `entityChanged`.
    public enum EntityKind: String, Sendable {
        case project, label, note, schedule, attachment
    }
    case serverError(message: String?)
    case unknown(type: String, raw: JSONValue)

    private struct Envelope: Decodable { let type: String }
    private struct BareID: Decodable { let id: String }
    private struct EntityEnvelope: Decodable { let id: String? }
    private struct TaskIdField: Decodable { let task_id: String? }
    private struct ErrorPayload: Decodable { let message: String?; let error: String? }
    private struct ChatIDEnvelope: Decodable {
        struct Message: Decodable { let chat_id: String? }
        let message: Message?
    }
    private struct RoleMessageEnvelope: Decodable { let message: RoleChatMessage }
    private struct RoleTypingPayload: Decodable {
        let chat_id: String
        let user_id: String
        let name: String?
        let active: Bool
        let tool: String?
    }
    private struct RoleLivePayload: Decodable {
        let chat_id: String
        let user_id: String
        let turn: RoleChatLiveTurn?
        let message_id: String?
    }
    /// Конверт нового контракта чата v1: `{type, chat_id, message_id, event}`.
    /// `event` — дерево модели приложения; в ядро его переводит `coreJSONValue`.
    private struct RoleChatV1Envelope: Decodable {
        let chat_id: String
        let message_id: String
        let event: JSONValue
    }

    /// Дерево модели приложения → дерево `NewChatCore.JSONValue`.
    /// Ветви у них одинаковые, модули — разные; ядро принимает только своё.
    private static func coreJSONValue(_ value: JSONValue) -> NewChatCore.JSONValue {
        switch value {
        case .string(let text): return .string(text)
        case .number(let number): return .number(number)
        case .bool(let flag): return .bool(flag)
        case .object(let object): return .object(object.mapValues(coreJSONValue))
        case .array(let array): return .array(array.map(coreJSONValue))
        case .null: return .null
        }
    }

    /// Дешёвое чтение одного поля `type` — без разбора тела события. Нужно,
    /// чтобы в фоне отбросить тяжёлые события ДО полного разбора.
    public static func typeName(of data: Data) -> String? {
        struct TypeOnly: Decodable { let type: String }
        return (try? JSONDecoder().decode(TypeOnly.self, from: data))?.type
    }

    /// Живой ход чата и задачи: в этих событиях весь текст и разметка шагов,
    /// то есть самый тяжёлый разбор. В фоне их никто не видит — сокет там
    /// держится только ради карточки Live Activity (она живёт на `task:*`).
    private static let backgroundIrrelevant: Set<String> = [
        "chats:live", "chats:live:start", "chats:live:patch", "chats:live:end",
        "chats:live:interrupt", "chats:live:resume", "chats:v1:event",
        "tasks:live", "tasks:live:start", "tasks:live:patch", "tasks:live:end",
    ]

    public static func isBackgroundIrrelevant(_ type: String) -> Bool {
        backgroundIrrelevant.contains(type)
    }

    public static func parse(_ data: Data) -> RealtimeEvent? {
        let decoder = JSONDecoder()
        guard let envelope = try? decoder.decode(Envelope.self, from: data) else { return nil }
        // `raw` нужен только трём редким событиям (`task:activity`, `chat:typing`,
        // `unknown`). Раньше он разбирался ВСЕГДА — вторым полным проходом по
        // тому же JSON на каждое сообщение сокета, и именно этот проход висел в
        // профиле CPU (29.10.2026). Теперь разбор отложен и происходит один раз
        // и только если он действительно понадобился.
        var cachedRaw: JSONValue?
        func rawValue() -> JSONValue {
            if let cachedRaw { return cachedRaw }
            let value = (try? decoder.decode(JSONValue.self, from: data)) ?? .null
            cachedRaw = value
            return value
        }

        func decodeTask() -> ApiTask? {
            struct Wrapped: Decodable { let task: ApiTask }
            return (try? decoder.decode(Wrapped.self, from: data).task)
                ?? (try? decoder.decode(ApiTask.self, from: data))
        }

        switch envelope.type {
        case "connected": return .connected
        case "ping": return .ping
        case "pong": return .pong
        case "task:changed":
            guard let id = (try? decoder.decode(TaskIdField.self, from: data))?.task_id else {
                return .unknown(type: envelope.type, raw: rawValue())
            }
            return .taskChanged(taskID: id)
        case "roles:changed": return .rolesChanged
        case "role-jobs:changed": return .roleJobsChanged
        case "task:created":
            return decodeTask().map(RealtimeEvent.taskCreated) ?? .unknown(type: envelope.type, raw: rawValue())
        case "task:updated":
            return decodeTask().map(RealtimeEvent.taskUpdated) ?? .unknown(type: envelope.type, raw: rawValue())
        case "task:archived", "task:restored":
            struct ArchiveEnvelope: Decodable { let task: ApiTask }
            return (try? decoder.decode(ArchiveEnvelope.self, from: data)).map { .taskUpdated($0.task) }
                ?? decodeTask().map(RealtimeEvent.taskUpdated) ?? .unknown(type: envelope.type, raw: rawValue())
        case "task:completed":
            return decodeTask().map(RealtimeEvent.taskCompleted) ?? .unknown(type: envelope.type, raw: rawValue())
        case "task:deleted":
            if let task = decodeTask() { return .taskDeleted(id: task.id) }
            if let bare = try? decoder.decode(BareID.self, from: data) { return .taskDeleted(id: bare.id) }
            return .unknown(type: envelope.type, raw: rawValue())
        case "task:state":
            return decodeTask().map(RealtimeEvent.taskState) ?? .unknown(type: envelope.type, raw: rawValue())
        case "task:activity":
            let taskId = (try? decoder.decode(TaskIdField.self, from: data))?.task_id
            return .taskActivity(taskId: taskId, raw: rawValue())
        case "notification:new":
            guard let n = try? decoder.decode(ApiNotification.self, from: data) else {
                return .unknown(type: envelope.type, raw: rawValue())
            }
            return .notificationNew(n)
        case "chat:catalog_changed": return .chatCatalogChanged
        case "chat:sections_changed": return .chatSectionsChanged
        case "chat:secret_inputs_changed":
            struct SecretInputChange: Decodable { let chat_id: String }
            guard let change = try? decoder.decode(SecretInputChange.self, from: data),
                  !change.chat_id.isEmpty else { return nil }
            return .chatSecretInputsChanged(chatId: change.chat_id)
        case "chat:quick_replies":
            return (try? decoder.decode(ChatQuickRepliesNotice.self, from: data))
                .map(RealtimeEvent.chatQuickReplies)
        case "chat:new":
            // Сообщение чата с ролями — отдельное событие. Раньше оно
            // разбиралось как сообщение канала (у него тоже channel = chat)
            // и могло попасть в открытую ленту канала координации.
            if let envelope = try? decoder.decode(ChatIDEnvelope.self, from: data),
               let chatId = envelope.message?.chat_id, !chatId.isEmpty {
                let full = try? decoder.decode(RoleMessageEnvelope.self, from: data).message
                return .roleChatMessage(chatId: chatId, message: full)
            }
            guard let m = try? decoder.decode(ApiChatMessage.self, from: data) else {
                return .unknown(type: envelope.type, raw: rawValue())
            }
            return .chatNew(m)
        case "chat:typing":
            return .chatTyping(raw: rawValue())
        case "chats:typing":
            guard let p = try? decoder.decode(RoleTypingPayload.self, from: data) else {
                return .unknown(type: envelope.type, raw: rawValue())
            }
            return .roleChatTyping(chatId: p.chat_id, userId: p.user_id, name: p.name ?? "", active: p.active, tool: p.tool)
        case "tasks:live":
            guard let turn = try? decoder.decode(TaskLiveTurn.self, from: data) else { return .unknown(type: envelope.type, raw: rawValue()) }
            return .taskLive(turn)
        case "chats:live":
            guard let p = try? decoder.decode(RoleLivePayload.self, from: data) else {
                return .unknown(type: envelope.type, raw: rawValue())
            }
            return .roleChatLive(chatId: p.chat_id, userId: p.user_id, turn: p.turn, messageID: p.message_id)
        case "chats:live:start", "chats:live:patch", "chats:live:end":
            guard let delta = try? decoder.decode(RoleChatLiveDelta.self, from: data) else {
                return .unknown(type: envelope.type, raw: rawValue())
            }
            return .roleChatLiveDelta(delta)
        case "chats:v1:event":
            // Конверт нового контракта: `{type, chat_id, message_id, event}`.
            // Внутренние поля `event` разбирает ядро; здесь только конверт.
            guard let payload = try? decoder.decode(RoleChatV1Envelope.self, from: data),
                  !payload.chat_id.isEmpty,
                  !payload.message_id.isEmpty,
                  let event = MessageEventV1(json: coreJSONValue(payload.event))
            else {
                return .unknown(type: envelope.type, raw: rawValue())
            }
            return .roleChatV1Event(chatId: payload.chat_id, messageID: payload.message_id, event: event)
        case "chats:live:interrupt", "chats:live:resume":
            guard let event = try? decoder.decode(RoleChatLiveInterrupt.self, from: data) else {
                return .unknown(type: envelope.type, raw: rawValue())
            }
            return .roleChatLiveInterrupt(event)
        case "tasks:live:start", "tasks:live:patch", "tasks:live:end":
            guard let delta = try? decoder.decode(RoleChatLiveDelta.self, from: data) else {
                return .unknown(type: envelope.type, raw: rawValue())
            }
            return .taskLiveDelta(delta)
        case "device_op":
            guard let request = try? decoder.decode(DeviceOpRequest.self, from: data) else {
                return .unknown(type: envelope.type, raw: rawValue())
            }
            return .deviceOp(request)
        case "project:changed", "label:changed", "note:changed", "schedule:changed", "attachment:changed":
            guard let kind = RealtimeEvent.EntityKind(rawValue: String(envelope.type.dropLast(":changed".count))) else {
                return .unknown(type: envelope.type, raw: rawValue())
            }
            let id = (try? decoder.decode(EntityEnvelope.self, from: data))?.id ?? ""
            return .entityChanged(kind, id: id)
        case "error":
            let payload = try? decoder.decode(ErrorPayload.self, from: data)
            return .serverError(message: payload?.message ?? payload?.error)
        default:
            return .unknown(type: envelope.type, raw: rawValue())
        }
    }
}
