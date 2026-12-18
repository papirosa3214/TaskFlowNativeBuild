import Foundation

/// Ручки синхронизации для локальной базы (задачи и уведомления).
///
/// Список/история чатов больше не синхронизируются через `/api/chats`:
/// чистые треды читают `/api/threads` напрямую с экрана.
public extension APIClient {
    /// Таймаут запросов синхронизации — 10 секунд. Дольше ждать нечего:
    /// локальная база уже показана, а зависший запрос только держит
    /// соединение.
    static let localSyncTimeout: TimeInterval = 10

    /// Ответ списка задач вместе с отпечатком и курсором дельты.
    public struct TaskListRawResult {
        /// Сырое тело ответа. При 304 — пустое.
        public let data: Data
        /// Сервер ответил «не менялось» (304) — тело не присылали.
        public let notModified: Bool
        /// Отпечаток тела: присылаем обратно — сервер ответит 304, пока
        /// список не менялся.
        public let etag: String?
        /// Курсор дельты (`X-TaskFlow-Sync-Cursor`): по нему потом
        /// спрашиваем «что изменилось», вместо полной перечитки.
        public let cursor: String?
    }

    /// `GET /api/tasks` — сырое тело плюс отпечаток и курсор.
    ///
    /// Список задач с ETag и курсором синхронизации (вариант B трафика
    /// iOS-клиента, владелец 25.10.2026).
    ///
    /// Если список не менялся, сервер отвечает 304 без тела — клиент не качает
    /// 402 КБ gzip впустую. Единственный путь списка: в базу нужно класть
    /// ответ сервера как есть, а декодированная модель теряет тело и 304.
    func taskListRaw(
        includeChildren: Bool = false,
        archived: Bool = false,
        etag: String? = nil,
        projection: TaskListProjection = .list
    ) async throws -> TaskListRawResult {
        var query: [URLQueryItem] = []
        if includeChildren { query.append(URLQueryItem(name: "include_children", value: "true")) }
        if archived { query.append(URLQueryItem(name: "archived", value: "true")) }
        if projection == .list { query.append(URLQueryItem(name: "projection", value: "list")) }
        var headers: [String: String] = [:]
        if let etag { headers["If-None-Match"] = etag }
        let (data, http) = try await requestRaw(
            .get, "/tasks",
            query: query,
            timeout: Self.localSyncTimeout,
            acceptedErrorStatuses: [304],
            headers: headers
        )
        let cursor = http.value(forHTTPHeaderField: "X-TaskFlow-Sync-Cursor")
        let newEtag = http.value(forHTTPHeaderField: "ETag")
        if http.statusCode == 304 {
            // При 304 курсор берём только из заголовка: ETag — это отпечаток
            // тела, а не метка времени, и подставлять его в курсор нельзя
            // (сервер поймёт его как мусор и попросит полную перечитку).
            return TaskListRawResult(data: Data(), notModified: true, etag: newEtag ?? etag, cursor: cursor)
        }
        return TaskListRawResult(data: data, notModified: false, etag: newEtag, cursor: cursor)
    }

    /// `GET /api/notifications` — сырое тело (в базу кладём как есть).
    /// Сервер отдаёт ленту простым массивом, без конверта.
    func rawNotifications(unreadOnly: Bool = false) async throws -> Data {
        var query: [URLQueryItem] = []
        if unreadOnly { query.append(URLQueryItem(name: "unread", value: "true")) }
        let (data, _) = try await requestRaw(
            .get, "/notifications",
            query: query,
            timeout: Self.localSyncTimeout
        )
        return data
    }
}
