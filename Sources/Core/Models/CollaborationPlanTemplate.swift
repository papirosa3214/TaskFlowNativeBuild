import Foundation

/// Общий каталог явного выбора в карточке и рутине; профиль — контракт сервера.
enum CollaborationPlanTemplate {
    static let all: [(profile: String, title: String, icon: String)] = [
        ("research", "Исследование", "magnifyingglass"),
        ("delivery", "Доставка", "shippingbox"),
        ("full_cycle", "Полный цикл", "person.3.fill"),
        ("orchestrated", "Оркестратор", "point.3.filled.connected.trianglepath.dotted"),
        ("product_feature", "Продуктовая фича", "sparkles"),
        ("bug_regression", "Баг или регрессия", "ladybug"),
        ("ux_concept", "UX-концепция", "pencil.and.outline"),
        ("api_integration", "API-интеграция", "arrow.left.arrow.right"),
        ("audit", "Аудит", "checkmark.shield"),
    ]

    static func title(for profile: String) -> String {
        all.first { $0.profile == profile }?.title ?? profile
    }

    /// Маршрут шаблона: этапы сверху вниз; несколько ролей в одном этапе —
    /// параллельная ветка. Состав сверен с
    /// `docs/2026-10-16-team-plan-template-catalog.md`.
    static func stages(for profile: String) -> [[String]] {
        switch profile {
        case "research": return [["Исследование"], ["Анализ и требования"]]
        case "delivery": return [["Техническое решение"], ["Реализация"], ["Проверка"], ["Критическая оценка"]]
        case "full_cycle": return [["Исследование"], ["Анализ и требования"],
                                   ["Техническое решение", "UX-решение"],
                                   ["Реализация"], ["Проверка"], ["Критическая оценка"]]
        case "orchestrated": return [["Планирование работ"], ["Исполнение по плану"], ["Проверка"], ["Сборка итога"]]
        case "product_feature": return [["Спецификация фичи"], ["Архитектурное решение", "UX-спецификация"],
                                        ["Реализация фичи"], ["Приёмка фичи"]]
        case "bug_regression": return [["Диагностика бага"], ["Причина"], ["Исправление"], ["Проверка регрессии"]]
        case "ux_concept": return [["UX-концепция"], ["Критика концепции"]]
        case "api_integration": return [["Исследование API"], ["Контракт интеграции"],
                                        ["Реализация интеграции", "Подготовка проверки"], ["Проверка интеграции"]]
        case "audit": return [["Рамки аудита"], ["Проверка"], ["Проверка выводов"]]
        default: return []
        }
    }
}
