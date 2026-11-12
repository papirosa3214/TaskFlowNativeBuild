import Foundation
import Observation

/// Раздел «Чат» открыт не на главном экране (внутри роли, групповых чатов
/// или поиска). Нижняя панель — только на главных экранах приложения,
/// поэтому внутри раздела её нет (владелец 08.11.2026: «панелька… находятся
/// только на главных экранах; а у меня она до сих пор висит на оркестраторе,
/// поэтому и свайп не работает»).
///
/// Отдельно — `chatScreensOpen`: сколько экранов с панелью ввода (комната
/// роли, сессия владельца, чат задачи) сейчас открыто. Такой экран живёт
/// поверх любого состояния раздела, и панель вкладок под ним перекрывала бы
/// поле ввода: её мало спрятать по глубине пути, её надо убрать совсем
/// (владелец 12.11.2026: «налезает на панель ввода текста»).
@Observable
final class ChatSectionState {
    static let shared = ChatSectionState()

    private(set) var isNested = false
    private(set) var chatScreensOpen = 0

    /// Панель вкладок не показывать: раздел открыт внутри или на экране идёт
    /// переписка с панелью ввода.
    var hidesTabBar: Bool { isNested || chatScreensOpen > 0 }

    func setNested(_ value: Bool) {
        guard isNested != value else { return }
        isNested = value
    }

    /// Экран чата открылся (`true`) или закрылся (`false`). Счётчик, а не
    /// флаг: комната может открыть ветку, сессию — окно чата задачи.
    func setChatScreenOpen(_ open: Bool) {
        let next = open ? chatScreensOpen + 1 : max(0, chatScreensOpen - 1)
        guard chatScreensOpen != next else { return }
        chatScreensOpen = next
    }
}
