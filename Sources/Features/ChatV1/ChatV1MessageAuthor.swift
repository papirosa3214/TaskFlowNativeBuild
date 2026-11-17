import Foundation

/// Автор сохранённой строки чата v1 — метаданные ВИДА, а не сообщение.
///
/// Лента v1 рисует все реплики одинаково, а прежний чат показывал сообщение
/// владельца справа, с подписью и подложкой. Признак «своё» нельзя взять из
/// роли v1: `.user` в группе бывает и у другого человека. Авторство уже есть в
/// самой сохранённой строке сервера — `from_user_id` / `from_user_name`,
/// поэтому читается оттуда.
///
/// Здесь только чтение двух полей и сравнение с текущим пользователем: ни
/// запросов, ни хранилища, ни разбора `text`, `role` или `blocks`. Тело строки
/// по-прежнему переводит `ChatV1HistoryLoading`.
///
/// Формат читается типизированно (`ARCHITECTURE-v1.md` §4.3): поле неверного
/// типа — ошибка разбора, то есть автора нет; отсутствие поля автора не даёт.
struct ChatV1MessageAuthor: Decodable, Equatable, Sendable {
    /// `from_user_id` строки. `nil` — поля нет или строка без автора.
    let userID: String?
    /// `from_user_name` строки: имя для подписи. Для вида не обязательно.
    let name: String?

    enum CodingKeys: String, CodingKey {
        case userID = "from_user_id"
        case name = "from_user_name"
    }

    /// Автор из сырой сохранённой строки.
    ///
    /// `nil` — тело не объект строки или поле автора неверного типа: догадки
    /// о том, кто написал, не появляется.
    static func decode(from payload: Data) -> ChatV1MessageAuthor? {
        try? JSONDecoder().decode(ChatV1MessageAuthor.self, from: payload)
    }

    /// Своё ли это сообщение — для вида ленты.
    ///
    /// Сравнение то же, что у прежнего экрана роли (`fromUserID ==
    /// currentUser.id`), но без ловушки `nil == nil`: нет текущего
    /// пользователя или автора (в том числе пустые строки) — не своё. Чужое
    /// по умолчанию: переносить сообщение вправо без автора нельзя.
    func isOwn(currentUserID: String?) -> Bool {
        guard let currentUserID, !currentUserID.isEmpty,
              let userID, !userID.isEmpty else { return false }
        return userID == currentUserID
    }
}
