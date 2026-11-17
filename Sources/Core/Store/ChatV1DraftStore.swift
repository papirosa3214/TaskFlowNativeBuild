import Foundation

/// Что хранилище живого хода ждёт от базы: **только запись**.
///
/// Чтение ленты — отдельное наблюдение базы (`LocalStore.v1FeedUpdates`), у него
/// свой потребитель: экран. Разделение не для красоты: пока у записи есть
/// узкий протокол, `ChatV1LiveStore` проверяется на маке настоящими тестами без
/// GRDB и без симулятора (`Tools/test_chat_v1_live_store.py`), а не только «в
/// приложении на телефоне». Что база делает по-настоящему — upsert по `id`,
/// удаление черновика при сохранении — проверяют `Tests/ChatV1LocalFeedTests`
/// и статический стенд `Tools/test_chatv1_local_db.py`.
protocol ChatV1DraftStore: AnyObject {
    /// Записать тело черновика живого ответа. Ключ — `messageID`: он же станет
    /// `id` сохранённой строки.
    func upsertV1Draft(chatID: String, messageID: String, payload: Data) throws

    /// Убрать черновик: сообщение отозвано или ход закрыт сохранённой строкой.
    func deleteV1Draft(messageID: String) throws

    /// Записать сохранённую строку сервера и убрать черновик с тем же `id` —
    /// одной транзакцией (`LocalStore.commitSaved`).
    func commitSaved(chatID: String, payload: Data) throws
}
