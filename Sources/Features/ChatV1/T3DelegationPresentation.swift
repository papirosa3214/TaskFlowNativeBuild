import NewChatCore

/// Только серверные типизированные связи, без разбора результата инструмента.
enum T3DelegationPresentation {
    static func isActive(_ status: String) -> Bool {
        ["preparing", "queued", "starting", "running", "waiting", "awaiting_approval", "waiting_approval", "blocked", "observing"].contains(status)
    }

    /// Последний статус связи побеждает, включая завершение. История не
    /// питает пилюлю: связь принадлежит только живому ходу помощника.
    static func activeLinks(in messages: [ChatMessageV1]) -> [T3StepLink] {
        let live = messages.filter { $0.role == .assistant && $0.status == .streaming }
        guard let latest = live.last else { return [] }
        let current = live.filter {
            $0.messageID == latest.messageID ||
            (latest.origin.runID != nil && $0.origin.runID == latest.origin.runID)
        }
        var seen = Set<String>()
        let links = current.flatMap { message in
            message.blocks.compactMap { block -> T3StepLink? in
                guard case let .step(step) = block.kind else { return nil }
                return step.t3Link
            }
        }
        return Array(links.reversed().filter {
            seen.insert($0.delegationId).inserted && isActive($0.status)
        }.reversed())
    }

    /// Раскрытая карточка показывает только действия точного поручения.
    /// Унаследованные строки треда, чужой ход и ответ агента не входят.
    static func isVisibleAction(thread: String, run: String?, type: String, link: T3StepLink) -> Bool {
        guard let origin = link.runId, !origin.isEmpty, thread == link.threadId, run == origin else { return false }
        return ["command_execution", "file_change", "file_search", "web_search",
                "dynamic_tool", "subagent", "error", "checkpoint"].contains(type)
    }

    static func statusTitle(_ status: String) -> String {
        switch status {
        case "observing": "Отслеживается"
        case "unknown": "Статус неизвестен"
        case "not_approved": "Отклонено"
        default: status
        }
    }
}
