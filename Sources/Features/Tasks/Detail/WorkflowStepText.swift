import Foundation

/// Тексты этапов рабочего процесса: подписи состояний, базовое состояние
/// шага и описание операции для подсказок и предложений ролей.
enum WorkflowStepText {
    /// Описание операции — по действию этапа, а не по роли-исполнителю.
    static func describe(_ op: ApiPlanOp, title: (String) -> String) -> String {
        switch op.op {
        case "add_step":
            let action = (op.expectedResult ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return action.isEmpty ? "Новый этап" : "Новый этап: \(action)"
        case "rework":
            let defects = (op.defects ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return defects.isEmpty ? "Доработка этапа" : "Доработка: \(defects)"
        case "skip_step": return "Пропустить этап: \(op.reason ?? "")"
        case "remove_step": return "Удалить этап"
        default: return "Изменить этап"
        }
    }

    static func baseState(for subtask: ApiSubtask?, planStatus: String) -> String {
        guard planStatus == "approved", let subtask else { return "waiting" }
        if subtask.done { return subtask.result?.hasPrefix("changes_requested:") == true ? "returned" : "accepted" }
        switch subtask.agentState {
        case .inProgress: return "active"
        case .blocked: return "blocked"
        case .review: return "review"
        case .todo, .none: return subtask.state == .running ? "active" : "waiting"
        }
    }

    static func stateLabel(_ state: String) -> String {
        switch state {
        case "returned": "Вернул на доработку"
        case "waiting": "Ждёт"
        case "ready": "Готов к старту"
        case "active": "В работе"
        case "blocked": "Заблокирован"
        case "review": "На проверке"
        case "accepted": "Принято"
        case "skipped": "Пропущен"
        default: state
        }
    }

    static func profileLabel(_ profile: String) -> String {
        switch profile {
        case "single_executor": "Один исполнитель"
        case "research": "Исследование"
        case "delivery": "Доставка"
        case "full_cycle": "Полный цикл"
        case "manual": "Вручную"
        case "product_feature": "Продуктовая фича"
        case "bug_regression": "Баг или регрессия"
        case "ux_concept": "UX-концепция"
        case "api_integration": "API-интеграция"
        case "audit": "Аудит"
        case "orchestrated": "Оркестратор"
        default: profile
        }
    }
}
