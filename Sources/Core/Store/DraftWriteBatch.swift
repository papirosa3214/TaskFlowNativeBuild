import Foundation

/// Склейка записей черновика по ключу сообщения.
///
/// Живой ответ приходит десятками дельт, а тело черновика — сообщение целиком:
/// писать его на каждую дельту значит десятки транзакций в секунду и лишний
/// WAL-шум на весь ход. Здесь копится только ПОСЛЕДНЕЕ тело каждого сообщения:
/// сколько бы дельт ни пришло за окно, на диск уйдёт одно тело — и обязательно
/// последнее, а не первое (иначе хвост ответа пропадал бы при перезапуске).
///
/// Чистая структура без таймеров и базы: окно задаёт вызывающий
/// (`ChatV1LiveStore`), запись в базу — тоже он. Поэтому «последняя дельта не
/// теряется» проверяется без ожиданий и без базы.
struct DraftWriteBatch {
    /// Тело каждого ждущего сообщения: прошлое тело заменяется новым.
    private var payloads: [String: Data] = [:]

    /// Что ждёт записи: пусто — писать нечего.
    var isEmpty: Bool { payloads.isEmpty }

    /// Сообщения, которые ждут записи.
    var messageIDs: Set<String> { Set(payloads.keys) }

    /// Поставить тело в очередь. Тело того же сообщения заменяется: на диск
    /// пойдёт последнее.
    mutating func enqueue(messageID: String, payload: Data) {
        payloads[messageID] = payload
    }

    /// Убрать сообщение из очереди: его черновик больше не нужен (сохранённая
    /// строка уже записана). Иначе отложенная запись вернула бы удалённый
    /// черновик обратно в ленту.
    mutating func discard(messageID: String) {
        payloads[messageID] = nil
    }

    /// Забрать всё на запись. После вызова очередь пуста: незаписанного не
    /// остаётся.
    mutating func drain() -> [(messageID: String, payload: Data)] {
        let items = payloads.keys.sorted().compactMap { messageID in
            payloads[messageID].map { (messageID: messageID, payload: $0) }
        }
        payloads.removeAll(keepingCapacity: true)
        return items
    }
}
