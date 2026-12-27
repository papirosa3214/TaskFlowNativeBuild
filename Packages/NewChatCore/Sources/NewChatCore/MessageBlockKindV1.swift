import Foundation

/// Вид блока и его полезная нагрузка — по одному случаю на тип из
/// `ARCHITECTURE-v1.md` §3. Нагрузка у блока ровно одна: таблица не может
/// одновременно нести `data`, а текстовый блок не может остаться без
/// содержимого — запасной путь «если `content` пусто, возьмём что-то другое»
/// здесь невозможен по форме типа.
public enum MessageBlockKindV1: Equatable, Sendable {
    /// Текст: канонический Markdown сервера — единственная форма текста.
    case text(format: String, content: String)
    /// Таблица инструмента.
    case table(MessageTableV1)
    /// Готовая HTML-страница: показывается в песочнице, а не разбирается.
    case html(MessageHtmlV1)
    /// Виджет: что поднять и с какими свойствами.
    case widget(MessageWidgetV1)
    /// Интерактивный блок: разрешённые действия и подпись.
    case interactive(MessageInteractiveV1)
    /// Вложение: изображение, файл, аудио.
    case attachment(MessageAttachmentV1)
    /// Строка хода инструмента.
    case step(MessageStepV1)
    /// Свёрнутый блок размышления.
    case thinking(MessageThinkingV1)
    /// Незнакомый тип: нагрузка сохраняется целиком и не рисуется.
    case unknown(JSONValue)
}

/// Таблица: `header[]`, `align[]`, `rows[][]`.
public struct MessageTableV1: Equatable, Sendable {
    public let header: [String]
    public let align: [String]?
    public let rows: [[String]]

    public init(header: [String], align: [String]? = nil, rows: [[String]]) {
        self.header = header
        self.align = align
        self.rows = rows
    }
}

/// HTML-артефакт: готовая страница строкой. Разметку и скрипты телефон не
/// разбирает и не переписывает — их исполняет `WKWebView` в песочнице.
public struct MessageHtmlV1: Equatable, Sendable {
    public let html: String

    public init(html: String) {
        self.html = html
    }
}

/// Виджет: `component`, `props` и серверный `widget_index` (0-based номер
/// ограды ```widget). Номер необязателен: старые тела и фикстуры его не несут,
/// а выбор ключа чек-листа — отдельный шаг. Белый список компонентов — на
/// стороне отрисовки, разбор его не знает.
public struct MessageWidgetV1: Equatable, Sendable {
    public let component: String
    public let props: JSONValue
    public let widgetIndex: Int?

    public init(component: String, props: JSONValue, widgetIndex: Int? = nil) {
        self.component = component
        self.props = props
        self.widgetIndex = widgetIndex
    }
}

/// Интерактивный блок: `allowed_actions[]` (JSON) и подпись.
public struct MessageInteractiveV1: Equatable, Sendable {
    public let allowedActions: JSONValue
    public let caption: String?

    public init(allowedActions: JSONValue, caption: String? = nil) {
        self.allowedActions = allowedActions
        self.caption = caption
    }
}

/// Вложение: `kind`, `url`, `mime`, `size`, подпись.
public struct MessageAttachmentV1: Equatable, Sendable {
    public let kind: String
    public let url: String
    public let mime: String?
    public let size: Int?
    public let caption: String?

    public init(kind: String, url: String, mime: String? = nil, size: Int? = nil, caption: String? = nil) {
        self.kind = kind
        self.url = url
        self.mime = mime
        self.size = size
        self.caption = caption
    }
}

/// A trusted, typed server-issued pointer to a delegated T3 task.
/// It is never inferred from tool output or Markdown.
public struct T3StepLink: Codable, Equatable, Sendable {
    public let hostId: String
    public let threadId: String
    public let runId: String?
    public let providerInstanceId: String
    public let model: String
    public let status: String
    public let delegationId: String

    private init?(hostId: String?, threadId: String?, runId: String?, providerInstanceId: String?,
                  model: String?, status: String?, delegationId: String?) {
        guard let hostId, let threadId, let providerInstanceId, let model, let status, let delegationId,
              [hostId, threadId, providerInstanceId, model, status, delegationId].allSatisfy({
                  !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
              }), ![".", ".."].contains(hostId), ![".", ".."].contains(threadId) else { return nil }
        self.hostId = hostId
        self.threadId = threadId
        self.runId = runId
        self.providerInstanceId = providerInstanceId
        self.model = model
        self.status = status
        self.delegationId = delegationId
    }

    init?(json: JSONValue) {
        guard case let .object(value) = json else { return nil }
        self.init(hostId: value["hostId"]?.stringValue, threadId: value["threadId"]?.stringValue,
                  runId: value["runId"]?.stringValue, providerInstanceId: value["providerInstanceId"]?.stringValue,
                  model: value["model"]?.stringValue, status: value["status"]?.stringValue,
                  delegationId: value["delegationId"]?.stringValue)
    }

    private enum CodingKeys: String, CodingKey {
        case hostId, threadId, runId, providerInstanceId, model, status, delegationId
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let link = Self(hostId: try c.decodeIfPresent(String.self, forKey: .hostId),
                              threadId: try c.decodeIfPresent(String.self, forKey: .threadId),
                              runId: try c.decodeIfPresent(String.self, forKey: .runId),
                              providerInstanceId: try c.decodeIfPresent(String.self, forKey: .providerInstanceId),
                              model: try c.decodeIfPresent(String.self, forKey: .model),
                              status: try c.decodeIfPresent(String.self, forKey: .status),
                              delegationId: try c.decodeIfPresent(String.self, forKey: .delegationId))
        else {
            throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "Invalid T3 step link"))
        }
        self = link
    }

    var jsonValue: JSONValue {
        var value: [String: JSONValue] = [
            "hostId": .string(hostId), "threadId": .string(threadId),
            "providerInstanceId": .string(providerInstanceId), "model": .string(model),
            "status": .string(status), "delegationId": .string(delegationId)
        ]
        if let runId { value["runId"] = .string(runId) }
        return .object(value)
    }
}

/// Строка хода инструмента: `title`, `state`, `detail`, `output`.
public struct MessageStepV1: Equatable, Sendable {
    public let title: String
    public let state: String
    public let detail: String?
    /// Ответ инструмента, когда шаг завершён (сервер отдаёт первые символы
    /// вывода). У идущего шага и у старых сохранённых сообщений поля нет.
    public let output: String?
    public let t3Link: T3StepLink?

    public init(title: String, state: String, detail: String? = nil, output: String? = nil, t3Link: T3StepLink? = nil) {
        self.title = title
        self.state = state
        self.detail = detail
        self.output = output
        self.t3Link = t3Link
    }
}

/// Размышление: `content` (Markdown) и `collapsed`.
public struct MessageThinkingV1: Equatable, Sendable {
    public let content: String
    public let collapsed: Bool

    public init(content: String, collapsed: Bool) {
        self.content = content
        self.collapsed = collapsed
    }
}

extension MessageBlockKindV1 {
    /// Разбор нагрузки по `type`. Обязательные ключи обязательны: блок без них
    /// не принимается. `data` читается только у незнакомого типа и у
    /// известного не влияет на допуск — как `content` у незнакомого.
    init?(type: String, json: JSONValue) {
        guard case let .object(object) = json else { return nil }

        switch type {
        case "text":
            guard object["format"]?.stringValue == "markdown",
                  let content = object["content"]?.stringValue
            else { return nil }
            self = .text(format: "markdown", content: content)

        case "table":
            guard let header = MessageBlockKindV1.strings(object["header"]), !header.isEmpty,
                  let rows = MessageBlockKindV1.stringRows(object["rows"])
            else { return nil }
            var align: [String]?
            if let rawAlign = object["align"] {
                guard let parsed = MessageBlockKindV1.strings(rawAlign) else { return nil }
                align = parsed
            }
            self = .table(MessageTableV1(header: header, align: align, rows: rows))

        case "html":
            // Пустой HTML блоком не становится: страница без содержимого
            // ничего не показывает (§3 документа).
            guard let html = MessageV1Validation.nonBlankString(object["html"]) else { return nil }
            self = .html(MessageHtmlV1(html: html))

        case "widget":
            guard let component = MessageV1Validation.nonBlankString(object["component"]),
                  let props = object["props"], props.objectValue != nil,
                  MessageV1JSONPayload.isValid(props)
            else { return nil }
            // Присутствующий номер обязан быть целым ≥ 0: `null`, строка, дробь
            // или отрицательное делают блок невалидным, а не «номера нет».
            // Отсутствие ключа допускается — старые тела читаются как раньше.
            var widgetIndex: Int?
            if let rawIndex = object["widget_index"] {
                guard let parsed = MessageV1Validation.safeInteger(rawIndex, minimum: 0) else { return nil }
                widgetIndex = parsed
            }
            self = .widget(
                MessageWidgetV1(component: component, props: props, widgetIndex: widgetIndex)
            )

        case "interactive":
            guard let actions = object["allowed_actions"], actions.arrayValue != nil,
                  MessageV1JSONPayload.isValid(actions)
            else { return nil }
            var caption: String?
            if let rawCaption = object["caption"] {
                guard let parsed = rawCaption.stringValue else { return nil }
                caption = parsed
            }
            self = .interactive(MessageInteractiveV1(allowedActions: actions, caption: caption))

        case "attachment":
            guard let kind = MessageV1Validation.nonBlankString(object["kind"]),
                  let url = MessageV1Validation.nonBlankString(object["url"])
            else { return nil }
            var mime: String?
            if let rawMime = object["mime"] {
                guard let parsed = rawMime.stringValue else { return nil }
                mime = parsed
            }
            var size: Int?
            if let rawSize = object["size"] {
                guard let parsed = MessageV1Validation.safeInteger(rawSize, minimum: 0) else { return nil }
                size = parsed
            }
            var caption: String?
            if let rawCaption = object["caption"] {
                guard let parsed = rawCaption.stringValue else { return nil }
                caption = parsed
            }
            self = .attachment(
                MessageAttachmentV1(kind: kind, url: url, mime: mime, size: size, caption: caption)
            )

        case "step":
            guard let title = MessageV1Validation.nonBlankString(object["title"]),
                  let stepState = MessageV1Validation.nonBlankString(object["state"])
            else { return nil }
            var detail: String?
            if let rawDetail = object["detail"] {
                guard let parsed = rawDetail.stringValue else { return nil }
                detail = parsed
            }
            // `output` необязателен: у идущего шага его нет. Пришедшее не
            // строкой (`null`, число) — это «вывода нет», а не повод выбросить
            // шаг из ленты целиком: сам шаг от него не зависит.
            self = .step(MessageStepV1(title: title, state: stepState, detail: detail,
                                       output: object["output"]?.stringValue,
                                       t3Link: object["t3_link"].flatMap(T3StepLink.init(json:))))

        case "thinking":
            guard let content = object["content"]?.stringValue,
                  let collapsed = object["collapsed"]?.boolValue
            else { return nil }
            self = .thinking(MessageThinkingV1(content: content, collapsed: collapsed))

        default:
            guard let data = object["data"], data.objectValue != nil,
                  MessageV1JSONPayload.isValid(data)
            else { return nil }
            self = .unknown(data)
        }
    }

    /// Массив строк; `nil`, если это не массив или в нём не только строки.
    private static func strings(_ value: JSONValue?) -> [String]? {
        guard let items = value?.arrayValue else { return nil }
        var parsed: [String] = []
        parsed.reserveCapacity(items.count)
        for item in items {
            guard let text = item.stringValue else { return nil }
            parsed.append(text)
        }
        return parsed
    }

    /// Массив массивов строк — строки таблицы.
    private static func stringRows(_ value: JSONValue?) -> [[String]]? {
        guard let rows = value?.arrayValue else { return nil }
        var parsed: [[String]] = []
        parsed.reserveCapacity(rows.count)
        for row in rows {
            guard let cells = strings(row) else { return nil }
            parsed.append(cells)
        }
        return parsed
    }
}
