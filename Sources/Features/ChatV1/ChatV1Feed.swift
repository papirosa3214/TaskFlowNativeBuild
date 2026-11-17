import Foundation
import NewChatCore

/// Строки базы → сообщения ленты v1.
///
/// Лента читается только из базы (17.11.2026, `ARCHITECTURE-v1.md` §4.1), а в
/// базе лежат тела двух форматов: черновик живого ответа (`ChatMessageV1`) и
/// сохранённая строка сервера (прежний формат). Здесь единственное место, где
/// второе становится первым — и то чужим разбором: сохранённую строку
/// переводит `ChatV1HistoryLoading`, своего чтения формата не появляется.
///
/// Порядок строк не пересчитывается: его задала база (сохранённые по
/// `sequence`, черновики в конце). Своей сортировки на телефоне нет.
enum ChatV1Feed {
    /// Сообщения ленты в порядке строк базы.
    ///
    /// Строка, которую не удалось разобрать, в ленту не идёт: показать вместо
    /// неё догадку значило бы иметь второй путь отрисовки (`§5` того же
    /// документа). Пустой сохранённый текст тоже не пузырь — так же считает
    /// `ChatV1HistoryLoading.blocks(of:)`.
    static func messages(
        from rows: [LocalStore.FeedRow],
        chatID: String,
        roleMemberIDs: Set<String>
    ) -> [ChatMessageV1] {
        rows.compactMap { row in
            if row.isDraft {
                // Разбор — `JSONValue` пакета: в приложении есть свой тип с
                // тем же именем, поэтому имя уточнено.
                return (try? NewChatCore.JSONValue.parse(row.payload))
                    .flatMap(ChatMessageV1.init(json:))
            }
            return ChatV1HistoryLoading.message(
                fromStoredPayload: row.payload,
                chatID: chatID,
                roleMemberIDs: roleMemberIDs
            )
        }
    }
}
