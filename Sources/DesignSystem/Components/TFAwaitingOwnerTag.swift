import SwiftUI

/// Статус «ждёт ответа владельца» — один источник текста, значка и цвета для
/// шапки карточки и строк списка (владелец 19.11.2026).
///
/// Это не «заблокировано»: работа не сломалась, роль задала вопрос и стоит.
/// Поэтому не красный и не оранжевый, а свой цвет палитры (`tfPurple`) и
/// вопрос в значке. Сам выбор «показывать ли» живёт в
/// `TaskOwnerQuestion.showsStatus` — он же проверяется тестами.
public enum TFAwaitingOwnerTag {
    public static let text = TaskOwnerQuestion.statusText
    /// Вопрос в облачке — тот же смысл, что у значка обращения роли к роли.
    public static let icon = "questionmark.bubble"
    public static let color = Color.tfPurple
}
