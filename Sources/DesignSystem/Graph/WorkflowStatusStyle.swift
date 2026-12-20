import SwiftUI

/// Единая палитра состояний этапа рабочего процесса для всех поверхностей
/// графа: полотна запуска, редактора схемы и превью в карточке. Раньше цвет
/// статуса считался тремя разными switch'ами в трёх файлах и расходился.
///
/// Разделение важное: `blocked` (ждёт ответа человека) — оранжевый,
/// `failed` (сломалось) — красный. На полотне сразу видно, что делать:
/// ответить или идти чинить.
struct WorkflowStatusStyle: Equatable {
    enum Dot: Equatable {
        case filled
        case empty
    }

    let status: String
    let label: String
    let tint: Color
    let dot: Dot
    let opacity: Double
    /// Значок поверх глифа узла: галка у готового, «!» у блокировки,
    /// треугольник у ошибки. Смысл состояния не держится только на цвете.
    let badge: String?

    init(_ status: String) {
        self.status = status
        switch status {
        case "pending":
            label = "Не начат"
            tint = .tfDim
            dot = .filled
            opacity = 1
            badge = nil
        case "queued":
            label = "В очереди"
            tint = .tfDim
            dot = .filled
            opacity = 1
            badge = nil
        case "running":
            label = "В работе"
            tint = .tfBlue
            dot = .filled
            opacity = 1
            badge = nil
        case "waiting":
            label = "Ждёт"
            tint = .tfSub
            dot = .filled
            opacity = 1
            badge = nil
        case "blocked":
            label = "Заблокирован"
            tint = .tfOrange
            dot = .filled
            opacity = 1
            badge = "exclamationmark.circle.fill"
        case "waiting_owner":
            // Статус запуска, а не этапа: владелец должен решить, продолжать
            // или нет. Тот же оранжевый, что у blocked, и с тем же «!».
            label = "Ждёт одобрения"
            tint = .tfOrange
            dot = .filled
            opacity = 1
            badge = "exclamationmark.circle.fill"
        case "failed":
            label = "Ошибка"
            tint = .tfRed
            dot = .filled
            opacity = 1
            badge = "exclamationmark.triangle.fill"
        case "succeeded":
            label = "Готово"
            tint = .tfGreen
            dot = .filled
            opacity = 1
            badge = "checkmark"
        case "skipped":
            label = "Пропущен"
            tint = .tfDim
            dot = .empty
            opacity = 0.45
            badge = nil
        case "cancelled":
            label = "Отменён"
            tint = .tfDim
            dot = .empty
            opacity = 0.45
            badge = nil
        default:
            label = status
            tint = .tfSub
            dot = .filled
            opacity = 1
            badge = nil
        }
    }

    var isRunning: Bool { status == "running" }
    var isFailed: Bool { status == "failed" }
    var needsOwner: Bool { status == "blocked" }
    /// Узел ещё не стартовал: перед ним можно вставлять этапы.
    var isPending: Bool { status == "pending" || status == "queued" }

    /// Акцент вида узла — чтобы вид читался даже на «по размеру», где текст
    /// уже не разобрать. Это опознание вида, а не состояние: состояние
    /// остаётся за точкой, кольцом, подписью и значком.
    ///
    /// Второй палитры нет: берутся только существующие акценты приложения из
    /// `Color+Palette`, те же, что у статусов и меток, поэтому они одинаково
    /// ведут себя в тёмной и светлой теме.
    static func kindAccent(_ kind: FactoryNodeKind?) -> Color {
        guard let kind else { return .tfSub }
        switch kind {
        case .trigger: return .tfYellow
        case .context: return .tfBlue
        case .script: return .tfGreen
        case .skill: return .tfPurple
        case .worker: return .tfTeal
        case .condition: return .tfOrange
        case .text: return .tfDim
        case .attachment: return .tfPink
        case .wait: return .tfSub
        case .merge: return .tfCoral
        case .loop: return .tfRed
        }
    }

    /// Русское склонение по числу: 1 узел, 2 узла, 5 узлов, 11 узлов, 21 узел.
    static func plural(_ count: Int, one: String, few: String, many: String) -> String {
        let mod100 = abs(count) % 100
        let mod10 = mod100 % 10
        if mod100 >= 11 && mod100 <= 14 { return "\(count) \(many)" }
        if mod10 == 1 { return "\(count) \(one)" }
        if (2...4).contains(mod10) { return "\(count) \(few)" }
        return "\(count) \(many)"
    }

    static func nodesText(_ count: Int) -> String {
        plural(count, one: "узел", few: "узла", many: "узлов")
    }

    static func edgesText(_ count: Int) -> String {
        plural(count, one: "связь", few: "связи", many: "связей")
    }

    /// VoiceOver: «Этап, <название>, <вид>, <статус>».
    func accessibilityLabel(title: String, kind: FactoryNodeKind?) -> String {
        var parts = ["Этап", title]
        if let kind { parts.append(kind.title) }
        parts.append(label)
        return parts.joined(separator: ", ")
    }
}
