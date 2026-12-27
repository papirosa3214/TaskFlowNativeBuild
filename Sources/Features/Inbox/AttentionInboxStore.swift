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
    private(set) var t3Approvals: [T3PendingApproval] = []
    private(set) var t3UnavailableHosts: [String] = []
    private(set) var t3Error: String?
    private(set) var t3Sending: T3PendingApproval.Identity?
    private var t3Loading = false
    private var t3RefreshPending = false
    private var t3Submitted: Set<T3PendingApproval.Identity> = []
    private var t3Generation = 0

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

    var unreadCount: Int {
        AttentionInboxPolicy.unreadCount(tickets, seen: seen)
            + t3Approvals.filter { !seen.contains("t3:" + $0.id.string) }.count
    }

    func loadT3Approvals() async {
        if t3Loading { t3RefreshPending = true; return }
        let generation = t3Generation
        t3Loading = true
        defer { if generation == t3Generation { t3Loading = false } }
        repeat {
            t3RefreshPending = false
            do {
                let response = try await api.t3Approvals()
                guard generation == t3Generation, !Task.isCancelled else { return }
                let pending = Set(response.approvals.map(\.id))
                t3Submitted.formIntersection(pending)
                t3Approvals = response.approvals.filter { !t3Submitted.contains($0.id) }
                t3UnavailableHosts = response.unavailableHosts
                t3Error = nil
            } catch is CancellationError { return }
            catch APIError.routeMissing { clearT3(); return }
            catch APIError.forbidden { clearT3(); return }
            catch {
                guard generation == t3Generation, !Task.isCancelled else { return }
                // Connection loss must never turn a stale approval into an enabled card.
                t3Approvals = []
                t3Error = error.localizedDescription
            }
        } while t3RefreshPending && !Task.isCancelled && generation == t3Generation
    }

    func clearT3() {
        t3Generation += 1
        t3Approvals = []
        t3UnavailableHosts = []
        t3Error = nil
        t3Loading = false
        t3RefreshPending = false
        t3Submitted = []
        t3Sending = nil
    }

    func respondT3(_ target: T3PendingApproval, decision: String) async throws {
        guard t3Sending == nil, t3Approvals.contains(target) else {
            throw APIError.conflict(message: "Запрос T3 уже изменился или закрыт")
        }
        t3Sending = target.id
        defer { t3Sending = nil }
        do {
            try await api.t3Respond(target, decision: decision)
            t3Submitted.insert(target.id)
            t3Approvals.removeAll { $0.id == target.id }
            await loadT3Approvals()
        } catch APIError.conflict {
            await loadT3Approvals()
            throw APIError.conflict(message: "Запрос T3 уже изменился или закрыт")
        }
    }

    func markT3Seen(_ target: T3PendingApproval) { markSeen("t3:" + target.id.string) }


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
        var updated = AttentionInboxPolicy.seenAfterViewing(tickets, seen: seen, limit: Self.seenLimit)
        updated.formUnion(t3Approvals.map { "t3:" + $0.id.string })
        if updated.count > Self.seenLimit { updated = Set(Array(updated).suffix(Self.seenLimit)) }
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
