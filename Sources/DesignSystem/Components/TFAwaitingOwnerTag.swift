import SwiftUI

/// Статус «ждёт ответа владельца» — один источник текста, значка и цвета для
/// шапки карточки и строк списка (владелец 19.11.2026).
///
/// Это не «заблокировано»: работа не сломалась, роль задала вопрос и стоит.
/// Поэтому не красный и не оранжевый, а свой цвет палитры (`tfTeal`, бирюзовый — владелец 20.11.2026) и
/// вопрос в значке. Сам выбор «показывать ли» живёт в
/// `TaskOwnerQuestion.showsStatus` — он же проверяется тестами.
public enum TFAwaitingOwnerTag {
    public static let text = TaskOwnerQuestion.statusText
    /// Вопрос в облачке — тот же смысл, что у значка обращения роли к роли.
    public static let icon = "questionmark.bubble"
    public static let color = Color.tfTeal
}

/// Статус слияния карточки — как у pull request на GitHub (владелец 20.11.2026):
/// зелёный «сливается», затем фиолетовый «влито» (работа в main на GitHub),
/// красный — слияние не прошло. Значения приходят с сервера в `merge_status`.
public enum TFMergeStatusTag {
    public struct Style: Equatable {
        public let text: String
        public let icon: String
        public let color: Color
    }

    public static func style(_ status: String?) -> Style? {
        guard let status = TaskMergeStatus(serverValue: status) else { return nil }
        let color: Color = switch status {
        case .merging: .tfGreen
        case .merged: .tfPurple
        case .problem: .tfRed
        }
        return Style(text: status.text, icon: status.icon, color: color)
    }
}
