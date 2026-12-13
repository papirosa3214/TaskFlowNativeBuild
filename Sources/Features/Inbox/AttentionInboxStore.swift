import Foundation
import Observation

/// Общий стор «Входящих»: один запрос на всё приложение, одна правда о том,
/// что новое. Живёт в корне рядом с остальными сторами, чтобы красное число на
/// вкладке было видно, даже когда «Входящие» не открыты (владелец 15.11.2026:
/// «чтобы красненький кружочек с цифркой был — сигнал, что-то новенькое пришло»).
@MainActor
@Observable
final class AttentionInboxStore {
    private(set) var data: ApiAttention?
    private(set) var isLoading = false
    private(set) var errorMessage: String?

    /// Нажатые обращения. Пока владелец не нажал — обращение считается новым:
    /// жирный текст и точка, как непрочитанное письмо.
    private(set) var seen: Set<String>

    /// Сколько последних нажатых храним. Старое не нужно: сервер и так отдаёт
    /// только живые обращения, а хранилище не должно расти бесконечно.
    private static let seenLimit = 400
    private static let seenKey = "taskflow_inbox_seen_ids"

    private let api: APIClient
    private let defaults: UserDefaults
    @ObservationIgnored private var refreshPending = false

    init(api: APIClient = APIClient(), defaults: UserDefaults = .standard) {
        self.api = api
        self.defaults = defaults
        let stored = defaults.array(forKey: Self.seenKey) as? [String] ?? []
        seen = Set(stored)
    }

    /// Живые обращения: истёкшие вопросы убраны — час прошёл, ответа не будет.
    var tickets: [ApiAttentionTicket] {
        let now = Date()
        return (data?.tickets ?? []).filter {
            !AttentionInboxPolicy.isExpired(kind: $0.kind, createdAt: $0.createdDate, now: now)
        }
    }

    var unreadCount: Int { AttentionInboxPolicy.unreadCount(tickets, seen: seen) }

    func tickets(in section: [ApiAttentionTicket]) -> [ApiAttentionTicket] {
        let alive = Set(tickets.map(\.id))
        return section.filter { alive.contains($0.id) }
    }

    static func refreshes(for event: RealtimeEvent) -> Bool {
        switch event {
        case .connected, .roleChatLiveInterrupt: true
        default: false
        }
    }

    func apply(_ event: RealtimeEvent) async {
        guard Self.refreshes(for: event) else { return }
        if isLoading {
            refreshPending = true
        } else {
            await load()
        }
    }

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        repeat {
            refreshPending = false
            errorMessage = nil
            do {
                data = try await api.request(.get, APIEndpoint.attention.list)
            } catch is CancellationError {
                // Уход с экрана не превращается в ошибку запроса.
            } catch {
                errorMessage = error.localizedDescription
            }
        } while refreshPending && !Task.isCancelled
    }

    /// Владелец открыл «Входящие» и ушёл с экрана: показанное перестаёт быть
    /// новым, красное число на вкладке гаснет (владелец 20.11.2026).
    func markAllSeen() {
        let updated = AttentionInboxPolicy.seenAfterViewing(tickets, seen: seen, limit: Self.seenLimit)
        guard updated != seen else { return }
        seen = updated
        defaults.set(Array(seen), forKey: Self.seenKey)
    }

    /// Владелец нажал обращение — оно больше не новое.
    func markSeen(_ id: String) {
        guard !seen.contains(id) else { return }
        seen.insert(id)
        if seen.count > Self.seenLimit {
            seen = Set(Array(seen).suffix(Self.seenLimit))
        }
        defaults.set(Array(seen), forKey: Self.seenKey)
    }
}
