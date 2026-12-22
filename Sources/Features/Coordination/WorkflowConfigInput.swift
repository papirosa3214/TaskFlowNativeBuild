import Foundation

enum WorkflowConfigInput {
    // MARK: Запуск триггера

    /// Один вариант запуска: Human-подпись, источник реализации и точка
    /// доступности (зелёная — доступно, красная — только когда что-то отвалилось).
    struct TriggerChoice: Equatable, Sendable {
        let raw: String
        let label: String
        let source: String
        let available: Bool
    }

    /// Поле, которое появляется только для выбранного запуска.
    /// `fixedOptions` — общие варианты; `resource` — реальный список с сервера.
    struct TriggerField: Equatable, Sendable {
        let key: String
        let label: String
        let fixedOptions: [String]
        let resource: String?
    }

    static let triggerChoices: [TriggerChoice] = [
        TriggerChoice(raw: "manual", label: "Ручной запуск", source: "TaskFlow", available: true),
        TriggerChoice(raw: "schedule", label: "По расписанию", source: "n8n", available: true),
        TriggerChoice(raw: "webhook", label: "Webhook", source: "n8n", available: true),
        TriggerChoice(raw: "telegram", label: "Telegram", source: "n8n", available: true),
        TriggerChoice(raw: "chat.message", label: "Сообщение в чате TaskFlow", source: "TaskFlow", available: true),
        TriggerChoice(raw: "email.received", label: "Email получен", source: "n8n", available: true),
        TriggerChoice(raw: "gmail", label: "Gmail", source: "n8n", available: true),
        TriggerChoice(raw: "apple_calendar", label: "Apple Календарь", source: "n8n", available: true),
        TriggerChoice(raw: "apple_reminders", label: "Apple Напоминания", source: "n8n", available: true),
        TriggerChoice(raw: "todoist", label: "Todoist", source: "n8n", available: true),
        TriggerChoice(raw: "google_calendar", label: "Google Календарь", source: "n8n", available: true),
        TriggerChoice(raw: "github", label: "GitHub", source: "n8n", available: true),
        TriggerChoice(raw: "linear", label: "Linear", source: "n8n", available: true),
    ]

    static func triggerChoice(_ raw: String?) -> TriggerChoice {
        guard let raw, let found = triggerChoices.first(where: { $0.raw == raw }) else {
            return triggerChoices[0]
        }
        return found
    }

    private static let schedulePresets = [
        "Каждые 5 минут", "Каждые 15 минут", "Каждый час",
        "Каждый день в 09:00", "По будням в 09:00", "Каждую неделю (понедельник 09:00)",
    ]
    private static let timezones = ["Europe/Moscow", "UTC", "Asia/Yekaterinburg"]

    /// Дополнительные поля строго выбранного запуска; для ручного запуска их нет.
    static func triggerFields(for raw: String) -> [TriggerField] {
        switch raw {
        case "schedule":
            return [
                TriggerField(key: "schedule", label: "Расписание", fixedOptions: schedulePresets, resource: nil),
                TriggerField(key: "timezone", label: "Часовой пояс", fixedOptions: timezones, resource: nil),
            ]
        case "webhook":
            return [
                TriggerField(key: "webhook", label: "Webhook", fixedOptions: ["Любой входящий webhook"], resource: "webhooks"),
                TriggerField(key: "method", label: "Метод", fixedOptions: ["POST", "GET", "PUT"], resource: nil),
            ]
        case "telegram":
            return [
                TriggerField(key: "connection", label: "Подключение", fixedOptions: ["Любой бот TaskFlow"], resource: "composio:telegram"),
                TriggerField(key: "trigger_event", label: "Событие", fixedOptions: ["Новое сообщение", "Команда", "Нажатие кнопки"], resource: nil),
                TriggerField(key: "chat", label: "Чат / канал", fixedOptions: ["Любой чат", "Личные сообщения", "Выбранный чат"], resource: nil),
            ]
        case "chat.message":
            return [
                TriggerField(key: "space", label: "Где", fixedOptions: ["Любой чат TaskFlow", "Выбранный чат"], resource: nil),
                TriggerField(key: "trigger_event", label: "Событие", fixedOptions: ["Новое сообщение", "Сообщение от владельца", "Сообщение с упоминанием"], resource: nil),
            ]
        case "email.received":
            return [
                TriggerField(key: "connection", label: "Подключение", fixedOptions: [], resource: "mail_accounts"),
                TriggerField(key: "folder", label: "Папка", fixedOptions: ["Входящие", "Все письма", "Выбранная папка"], resource: nil),
            ]
        case "gmail":
            return [
                TriggerField(key: "account", label: "Аккаунт", fixedOptions: [], resource: "composio:gmail"),
                TriggerField(key: "trigger_event", label: "Событие", fixedOptions: ["Новое письмо", "Письмо с меткой", "Новое вложение"], resource: nil),
                TriggerField(key: "label", label: "Метка", fixedOptions: ["Любая", "INBOX", "Важно", "Выбранная метка"], resource: nil),
            ]
        case "apple_calendar":
            return [
                TriggerField(key: "calendar", label: "Календарь", fixedOptions: ["Все календари", "Выбранный календарь"], resource: nil),
                TriggerField(key: "trigger_event", label: "Событие", fixedOptions: ["Событие создано", "Событие изменено", "Событие начинается", "Событие закончено"], resource: nil),
            ]
        case "apple_reminders":
            return [
                TriggerField(key: "list", label: "Список напоминаний", fixedOptions: ["Все списки", "Выбранный список"], resource: nil),
                TriggerField(key: "trigger_event", label: "Событие", fixedOptions: ["Напоминание создано", "Напоминание выполнено", "Срок наступил"], resource: nil),
            ]
        case "todoist":
            return [
                TriggerField(key: "connection", label: "Подключение", fixedOptions: [], resource: "composio:todoist"),
                TriggerField(key: "project", label: "Проект", fixedOptions: ["Все проекты", "Выбранный проект"], resource: nil),
                TriggerField(key: "trigger_event", label: "Событие", fixedOptions: ["Задача создана", "Задача завершена", "Задача изменена"], resource: nil),
            ]
        case "google_calendar":
            return [
                TriggerField(key: "account", label: "Аккаунт", fixedOptions: [], resource: "google_account"),
                TriggerField(key: "calendar", label: "Календарь", fixedOptions: ["Все календари", "Основной"], resource: "google_calendars"),
                TriggerField(key: "trigger_event", label: "Событие", fixedOptions: ["Событие создано", "Событие изменено", "Событие начинается", "Событие отменено"], resource: nil),
            ]
        case "github":
            return [
                TriggerField(key: "connection", label: "Подключение", fixedOptions: [], resource: "composio:github"),
                TriggerField(key: "repo", label: "Репозиторий", fixedOptions: ["Все репозитории", "Выбранный репозиторий"], resource: nil),
                TriggerField(key: "trigger_event", label: "Событие", fixedOptions: ["Push", "Pull request", "Issue", "Issue comment", "Release"], resource: nil),
            ]
        case "linear":
            return [
                TriggerField(key: "connection", label: "Подключение", fixedOptions: [], resource: "composio:linear"),
                TriggerField(key: "team", label: "Команда", fixedOptions: ["Все команды", "Выбранная команда"], resource: nil),
                TriggerField(key: "trigger_event", label: "Событие", fixedOptions: ["Issue создана", "Issue обновлена", "Комментарий добавлен", "Статус изменён"], resource: nil),
            ]
        default:
            return []
        }
    }

    /// Все ключи доп. полей всех запусков: при смене запуска убираются только
    /// чужие ключи, произвольные поля конфига не затрагиваются.
    private static let allTriggerFieldKeys: Set<String> = Set(
        triggerChoices.flatMap { triggerFields(for: $0.raw).map(\.key) }
    )

    static func settingTrigger(_ raw: String, in config: [String: JSONValue]) -> [String: JSONValue] {
        var next = config.filter { !allTriggerFieldKeys.contains($0.key) }
        next["event"] = .string(raw)
        return next
    }

    static func conditionOperator(_ value: String?, isLoop: Bool) -> String {
        guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return isLoop ? "" : "exists"
        }
        return value
    }

    static func includeTaskAttachments(_ value: Bool?) -> Bool {
        value ?? true
    }

    static let defaultContextSources = ["task", "artifacts"]

    static func contextSources(_ config: [String: JSONValue]) -> [String] {
        guard case .array(let values) = config["sources"] else { return defaultContextSources }
        let sources = values.compactMap { item -> String? in
            guard case .string(let value) = item else { return nil }
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        return sources.isEmpty ? defaultContextSources : sources
    }

    static func skillSettingsForSave(_ config: [String: JSONValue]) -> [String: JSONValue] {
        var next = config
        if next["instruction"] == nil, case .string(let prompt) = next["prompt"], let instruction = text(prompt) {
            next["instruction"] = .string(instruction)
        }
        next["prompt"] = nil
        return next
    }

    static func workerModel(_ config: [String: JSONValue]) -> String? {
        guard case .object(let policy) = config["model_policy"],
              case .string(let model) = policy["model"] else { return nil }
        return text(model)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func settingWorkerModel(_ model: String?, in config: [String: JSONValue]) -> [String: JSONValue] {
        var next = config
        var policy: [String: JSONValue] = [:]
        if case .object(let saved) = config["model_policy"] { policy = saved }
        policy["model"] = model.map { .string($0) }
        next["model_policy"] = policy.isEmpty ? nil : .object(policy)
        return next
    }

    static func settingWorkerRole(
        key: String?, title: String?, in config: [String: JSONValue]
    ) -> [String: JSONValue] {
        var next = config
        next["role_key"] = key.map { .string($0) }
        next["role_title"] = key == nil ? nil : title.map { .string($0) }
        return next
    }

    static func text(_ input: String) -> String? {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : input
    }

    /// Текущий выбранный вариант из фиксированного списка: label по raw-значению
    /// в конфиге, или «Не выбрано», если ничего не задано или значение не в списке.
    static func selectedConfigLabel(
        key: String, options: [(raw: String, label: String)], config: [String: JSONValue]
    ) -> String {
        let current: String?
        if case .string(let value) = config[key] { current = value } else { current = nil }
        guard let current, !current.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return "Не выбрано"
        }
        return options.first { $0.raw == current }?.label ?? current
    }
}

enum FactoryConditionPresentation {
    enum Branch: String {
        case yes = "Да"
        case no = "Нет"
        case either = "При любом ответе"
        case other = "Другие переходы"
    }

    struct Link {
        let title: String
        let when: String
        let artifactKey: String?
    }

    private static func text(_ value: JSONValue?) -> String? {
        guard case .string(let raw) = value else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func branch(when: String, artifactKey: String?, config: [String: JSONValue]) -> Branch {
        if when == "on_success" || when == "always" { return .either }
        guard when == "on_artifact", let artifactKey, !artifactKey.isEmpty else { return .other }
        let yes = artifactKey == (text(config["true_key"]) ?? "true")
        let no = artifactKey == (text(config["false_key"]) ?? "false")
        switch (yes, no) {
        case (true, true): return .either
        case (true, false): return .yes
        case (false, true): return .no
        case (false, false): return .other
        }
    }

    static func question(_ config: [String: JSONValue]) -> String {
        let op = WorkflowConfigInput.conditionOperator(text(config["op"]), isLoop: false)
        let path = text(config["path"])
        if path == "attachments.0", op == "exists" { return "Есть хотя бы один файл?" }
        let field = path.map { "«\($0)»" } ?? "входные данные"
        let expected = displayValue(config["expected"] ?? config["value"])
        switch op {
        case "exists": return path == nil ? "Доступен источник?" : "Есть значение в поле \(field)?"
        case "not_exists": return path == nil ? "Источник недоступен?" : "В поле \(field) нет значения?"
        case "empty": return path == nil ? "Источник пуст?" : "В поле \(field) пусто?"
        case "non_empty": return path == nil ? "Источник не пуст?" : "В поле \(field) не пусто?"
        case "equals": return "\(field) = \(expected)?"
        case "not_equals": return "\(field) ≠ \(expected)?"
        case "contains": return "В \(field) есть \(expected)?"
        case "gt": return "\(field) > \(expected)?"
        case "gte": return "\(field) ≥ \(expected)?"
        case "lt": return "\(field) < \(expected)?"
        case "lte": return "\(field) ≤ \(expected)?"
        case "matches": return "\(field) подходит под шаблон \(expected)?"
        default: return "Проверка поля \(field)"
        }
    }

    private static func displayValue(_ value: JSONValue?) -> String {
        switch value {
        case .string(let text): return "«\(text)»"
        case .bool(let value): return value ? "Да" : "Нет"
        case .number(let value): return value.formatted(.number.grouping(.never))
        case .null: return "пустое значение"
        case .array: return "список"
        case .object: return "объект"
        case nil: return "не указано"
        }
    }

    static func outcome(_ output: JSONValue) -> String? {
        let result: Bool
        switch output {
        case .object(let data):
            if case .bool(let value) = data["result"] { result = value }
            else if case .string(let summary) = data["summary"] { return outcome(.string(summary)) }
            else { return nil }
        case .string(let summary):
            guard summary.hasPrefix("Условие "), let separator = summary.range(of: ": ") else { return nil }
            let answer = summary[separator.upperBound...]
            if answer.hasPrefix("да (ветка ") { result = true }
            else if answer.hasPrefix("нет (ветка ") { result = false }
            else { return nil }
        default: return nil
        }
        return result ? "Условие выполнено: ответ «Да»." : "Условие не выполнено: ответ «Нет»."
    }
}

/// Readable text for the node sheet. Backend payload and settings stay intact.
enum FactoryNodeCardText {
    static func purpose(kind: FactoryNodeKind, config: [String: JSONValue]) -> String {
        switch kind {
        case .condition:
            let source = text(config["source"])
            let label: String
            if source == "artifacts" || source?.hasPrefix("artifacts.") == true {
                label = "Проверяет результаты предыдущих этапов."
            } else if source == nil || source == "input" || source?.hasPrefix("input.") == true {
                label = "Проверяет входные данные."
            } else {
                label = "Проверяет данные из настроенного источника."
            }
            return label + " Результат выбирает ветку «Да» или «Нет»."
        case .worker:
            return text(config["instruction"]) ?? text(config["prompt"]) ?? kind.nodeDescription
        case .skill:
            return text(config["prompt"]) ?? kind.nodeDescription
        case .text:
            return text(config["text"]) ?? kind.nodeDescription
        case .attachment:
            if case .bool(false) = config["include_task_attachments"] {
                return "Передаёт только отдельно указанные файлы и вложения. Вложения задачи не используются."
            }
            return "Передаёт вложения задачи следующим шагам."
        case .loop:
            if case .number(let count) = config["max_iterations"],
               count.isFinite, count >= 1, count <= 10_000 {
                return "Повторяет скрипт до \(Int(count)) раз. Условие может завершить повторы раньше."
            }
            return kind.nodeDescription
        default:
            return kind.nodeDescription
        }
    }

    static func result(kind: FactoryNodeKind, output: JSONValue) -> String? {
        if kind == .condition { return FactoryConditionPresentation.outcome(output) }
        if case .object(let data) = output {
            for key in ["summary", "message", "text"] {
                if let value = text(data[key]) { return String(value.prefix(280)) }
            }
            return nil
        }
        return text(output).map { String($0.prefix(280)) }
    }

    private static func text(_ value: JSONValue?) -> String? {
        guard case .string(let value) = value else { return nil }
        return WorkflowConfigInput.text(value)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
