import Foundation

/// Фоновая синхронизация: сеть догоняет локальную базу, а не наоборот.
///
/// Порядок работы на старте приложения:
/// 1. Экран рисует то, что уже лежит в базе (мгновенно, без сети).
/// 2. Синхронизация в фоне догружает изменившееся и пишет в базу.
/// 3. Экран перечитывает из базы.
///
/// Что где хранится:
/// - **Отпечатки и курсоры** — в `sync_state` (таблица `LocalStore`).
///   Именно из-за этого повторный запуск не качает список заново: ETag
///   переживает перезапуск приложения, а не живёт в памяти до перезапуска.
/// - **Данные** — в таблицах `task`, `notification` (чаты читают `/api/threads`
///   напрямую, без фонового sync).
@MainActor
public final class SyncEngine {
    public static let shared = SyncEngine()

    /// Сеть недоступна — экраны показывают базу и плашку «нет связи».
    public private(set) var isOffline = false
    /// Последняя ошибка синхронизации (для плашки; детали — в логе).
    public private(set) var lastErrorMessage: String?

    private let store = LocalStore.shared
    private let api = APIClient()

    private init() {}

    // MARK: - Уведомления

    /// Лента уведомлений. На старте и при переподключении — только
    /// непрочитанные: полная лента весит ~463 КБ (61 КБ в gzip) ради
    /// числа на плашке.
    public func syncNotifications(unreadOnly: Bool = false) async {
        do {
            let data = try await attempt {
                try await self.api.rawNotifications(unreadOnly: unreadOnly)
            }
            try store.upsertNotifications(data)
            isOffline = false
        } catch is CancellationError {
            return
        } catch {
            fail(error)
        }
    }

    // MARK: - Реалтайм

    /// Событие сокета. Старый комнатный контур больше не синхронизируется:
    /// чистые треды читают сервер напрямую через `/api/threads`.
    public func ingest(_ event: RealtimeEvent) {
        switch event {
        case .notificationNew(_):
            Task { await syncNotifications(unreadOnly: true) }
        default:
            break
        }
    }

    // MARK: - Общее

    /// Полный проход по спискам. Вызывается после первой отрисовки.
    /// Чаты переехали на `/api/threads`, поэтому старый `/api/chats` здесь
    /// больше не запрашивается.
    public func syncAll(includeClosed: Bool = false) async {
        _ = includeClosed
        await syncNotifications(unreadOnly: true)
    }

    /// Повтор с задержкой: сеть моргнула — ждём и пробуем ещё раз.
    private func attempt<T>(_ operation: () async throws -> T, retries: Int = 1) async throws -> T {
        var lastError: Error?
        for attempt in 0...retries {
            do {
                return try await operation()
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastError = error
                if attempt < retries {
                    try? await Task.sleep(nanoseconds: 700_000_000)
                }
            }
        }
        guard let lastError else { throw CancellationError() }
        throw lastError
    }

    private func fail(_ error: Error) {
        lastErrorMessage = (error as? APIError)?.errorDescription ?? error.localizedDescription
        // Сеть недоступна — не «сломалось», а «связи нет». Различаем по
        // коду транспорта: остальное — реальная ошибка, её видно плашкой.
        if let apiError = error as? APIError, case .transport = apiError {
            isOffline = true
        }
    }
}
