import Foundation

/// Полный вывод инструмента, сохранённый сервером артефактом (MAK-160).
///
/// Читается кусками: `offset` — с какого символа, `limit` — сколько отдать.
/// Предел одного куска — серверный (`32 000` символов), поэтому просим
/// заведомо меньший кусок: телефон не должен получать сотни килобайт одним
/// ответом. Маршрут владельческий: чужому он отвечает `403`, истёкшему
/// сроку хранения (`7` дней) — `404`, недоступной записи — `410`.
extension APIClient {
    /// Сколько символов просим за один раз. Меньше серверного предела —
    /// чтобы кусок успевал разбираться и показываться без заметной паузы.
    static let toolResultChunkLimit = 20_000

    /// Кусок полного вывода. `offset` — серверное смещение из `next_offset`
    /// предыдущего куска, а не пересчитанное по строке.
    func toolResult(
        id: String,
        offset: Int = 0,
        limit: Int = APIClient.toolResultChunkLimit
    ) async throws -> ToolResultChunk {
        try await request(.get, "/tool-results/\(id)", query: [
            URLQueryItem(name: "offset", value: String(max(offset, 0))),
            URLQueryItem(name: "limit", value: String(max(limit, 1))),
        ], caching: false)
    }
}
