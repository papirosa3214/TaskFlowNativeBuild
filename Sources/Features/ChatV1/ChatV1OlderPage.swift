import Foundation

/// Страница истории, пришедшая с сервера курсом «старше» (`?before=`).
///
/// «Сеть только наполняет базу» (`ARCHITECTURE-v1.md` §4.1): страницу старше
/// экран не показывает напрямую, а пишет тем же путём, что и первую страницу
/// (`LocalStore.upsertMessages`), после чего расширенное окно приходит из
/// наблюдения базы. Здесь — то, что страница сообщает о себе: сколько строк
/// пришло, каким курсором продолжать и сказал ли сервер, что старше ещё есть.
///
/// Сам по себе пустой ответ сервера не значит «истории больше нет»: конец
/// истории — это `hasMore == false`, то есть сервер прямо сказал, что строк
/// старше окна нет.
enum ChatV1OlderPage {
    /// Факты страницы, нужные экрану. `oldestSequence` — курсор следующей
    /// страницы: `sequence` сервера и есть `rowid`, по которому сервер считает
    /// `before` (`server/src/routes/chats.ts:1096-1105`), а база кладёт его в
    /// колонку `sequence` как есть.
    struct Facts: Equatable {
        /// Сколько строк пришло в теле ответа.
        let rows: Int
        /// Самая старая `sequence` страницы; `nil` — строк без номера нет.
        let oldestSequence: Int?
        /// Сервер сказал, что старше этой страницы ещё есть. `nil` — старый
        /// сервер такого признака не отдаёт (весь чат пришёл целиком).
        let hasMore: Bool?

        /// Страница действительно уводит курсор назад. Если нет — повторять
        /// запрос тем же курсором бессмысленно: сервер вернёт то же самое.
        func advanced(before cursor: Int) -> Bool {
            guard let oldestSequence else { return false }
            return oldestSequence < cursor
        }
    }

    /// Записать страницу в базу и вернуть её факты.
    ///
    /// Пустое тело не пишется вовсе: `upsertMessages` на нём ничего не делает,
    /// а возвращать «страницу записали» было бы неправдой. Дубликатов не
    /// появляется: ключ строки — `id`, запись идёт тем же upsert'ом.
    static func save(
        page data: Data,
        hasMore: Bool?,
        chatID: String,
        store: LocalStore
    ) throws -> Facts {
        let rows = rows(in: data)
        guard !rows.isEmpty else {
            return Facts(rows: 0, oldestSequence: nil, hasMore: hasMore)
        }
        try store.upsertMessages(chatID: chatID, payload: data)
        return Facts(
            rows: rows.count,
            oldestSequence: rows.compactMap { sequence(of: $0) }.min(),
            hasMore: hasMore
        )
    }

    /// Строки тела `GET /chats/:id/messages` как есть. Разбор не переводит их
    /// в сообщения: страница идёт в базу телом сервера, а в ленту попадает
    /// уже оттуда.
    private static func rows(in data: Data) -> [[String: Any]] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = root["messages"] as? [Any]
        else { return [] }
        return rows.compactMap { $0 as? [String: Any] }
    }

    /// `sequence` строки: сервер отдаёт её числом, JSON-число приходит как
    /// `NSNumber`. Строка без номера — не курсор.
    private static func sequence(of row: [String: Any]) -> Int? {
        if let number = row["sequence"] as? NSNumber { return number.intValue }
        if let value = row["sequence"] as? Int { return value }
        return nil
    }
}
