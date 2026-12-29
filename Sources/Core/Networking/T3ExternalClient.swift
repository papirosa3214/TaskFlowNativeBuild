import Foundation
import Observation

private struct T3StreamReset: Error {}
private struct T3Unavailable: Error, LocalizedError {
    var errorDescription: String? { "T3 Code сейчас недоступен. Повторите после восстановления связи." }
}

/// Only the catalog's transient display data. T3 remains authoritative and
/// every host is independently refreshed; a failed host cannot mask the rest.
@MainActor
@Observable
final class T3ExternalCatalogStore {
    private(set) var hosts: [T3HostCatalog] = []
    private(set) var isLoading = false
    private(set) var error: String?
    private let api: APIClient
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var ownerID: String?

    init(api: APIClient = APIClient()) { self.api = api }

    var groups: [T3DriverGroup] { T3Catalog.groups(hosts) }

    struct ApprovalHint: Hashable {
        let hostID: String
        let threadID: String?
        let requestID: String?
        let version: String?
        let unavailable: Bool
    }

    var approvalHints: Set<ApprovalHint> {
        Set(hosts.flatMap { host in
            let connection = ApprovalHint(hostID: host.host.id, threadID: nil, requestID: nil,
                                          version: nil, unavailable: host.error != nil || host.shell == nil)
            let pending = (host.shell?.threads ?? []).compactMap { thread -> ApprovalHint? in
                guard let request = thread.pendingRuntimeRequest else { return nil }
                return ApprovalHint(hostID: host.host.id, threadID: thread.id, requestID: request.id,
                                    version: thread.updatedAt, unavailable: host.error != nil)
            }
            return [connection] + pending
        })
    }

    func clear() {
        generation += 1
        ownerID = nil
        hosts = []
        error = nil
        isLoading = false
    }

    func follow(accountID: String) async {
        if ownerID != accountID { clear(); ownerID = accountID }
        generation += 1
        let cycle = generation
        isLoading = true
        do {
            let configured = try await api.t3Hosts()
            try Task.checkCancellation()
            guard cycle == generation else { return }
            hosts = configured.map { host in
                hosts.first(where: { $0.host.id == host.id }) ?? T3HostCatalog(host: host, providers: [], shell: nil)
            }
            error = nil
        } catch is CancellationError {
            if cycle == generation { isLoading = false }
            return
        } catch APIError.routeMissing {
            // Old server has no opt-in T3 integration.
            guard cycle == generation else { return }
            hosts = []
            error = nil
            isLoading = false
            return
        } catch {
            guard cycle == generation else { return }
            self.error = error.localizedDescription
            isLoading = false
            return
        }

        let configured = hosts.map(\.host)
        await withTaskGroup(of: Void.self) { group in
            for host in configured {
                group.addTask { await self.load(host, cycle: cycle) }
            }
        }
        guard cycle == generation else { return }
        isLoading = false
        guard !Task.isCancelled else { return }
        await withTaskGroup(of: Void.self) { group in
            for host in configured {
                group.addTask { await self.observe(host, cycle: cycle) }
            }
        }
    }

    /// Список должен восстанавливаться из актуального T3 shell даже при пропуске события.
    /// Не создаём локальные треды и не перезапускаем подписку.
    func refreshShells(hostID: String? = nil) async {
        let cycle = generation
        let configured = hosts.filter { hostID == nil || $0.host.id == hostID }.map(\.host)
        await withTaskGroup(of: Void.self) { group in
            for host in configured {
                group.addTask { await self.refreshShell(host, cycle: cycle) }
            }
        }
    }

    private func refreshShell(_ host: T3Host, cycle: Int) async {
        guard let fresh = try? await api.t3Shell(host), cycle == generation, !Task.isCancelled,
              let index = hosts.firstIndex(where: { $0.host.id == host.id }) else { return }
        hosts[index].replaceShellIfCurrent(fresh)
    }

    private func load(_ host: T3Host, cycle: Int) async {
        let requestedCursor = hosts.first(where: { $0.host.id == host.id })?.cursor
        async let providers: [T3Provider]? = try? api.t3Providers(host)
        async let shell: T3Shell? = try? api.t3Shell(host)
        let (p, s) = await (providers, shell)
        guard cycle == generation, !Task.isCancelled, let index = hosts.firstIndex(where: { $0.host.id == host.id }) else { return }
        if let p { hosts[index].providers = p }
        if let s {
            // При явно запрошенной переподписке допускаем сброс курсора T3,
            // но не стираем снимок/событие, полученные за время запроса.
            if hosts[index].cursor == requestedCursor { hosts[index].shell = s }
            else { hosts[index].replaceShellIfCurrent(s) }
        }
        hosts[index].error = p == nil || s == nil ? "Данные T3 Code на машине недоступны" : nil
    }

    private func observe(_ host: T3Host, cycle: Int) async {
        var delay = 1
        while cycle == generation && !Task.isCancelled {
            guard let index = hosts.firstIndex(where: { $0.host.id == host.id }) else { return }
            if hosts[index].shell == nil { await load(host, cycle: cycle) }
            let cursor = hosts.first(where: { $0.host.id == host.id })?.shell?.snapshotSequence
            do {
                try await api.t3ShellEvents(host, afterSequence: cursor) { record in
                    try await self.receive(record, host: host, cycle: cycle)
                }
                try Task.checkCancellation()
                throw T3Unavailable()
            } catch is CancellationError { return }
            catch is T3StreamReset {
                guard cycle == generation, !Task.isCancelled else { return }
                await load(host, cycle: cycle)
                delay = 1
            } catch {
                guard cycle == generation, !Task.isCancelled else { return }
                if let index = hosts.firstIndex(where: { $0.host.id == host.id }) {
                    hosts[index].error = "Связь с T3 Code потеряна"
                }
                try? await Task.sleep(for: .seconds(delay))
                delay = min(delay * 2, 15)
                // Refresh provider availability as well as native shell after connection failure.
                if !Task.isCancelled { await load(host, cycle: cycle) }
            }
        }
    }

    private func receive(_ record: T3ShellStreamRecord, host: T3Host, cycle: Int) throws {
        try Task.checkCancellation()
        guard cycle == generation else { throw CancellationError() }
        guard let index = hosts.firstIndex(where: { $0.host.id == host.id }) else { throw CancellationError() }
        if record.kind == "disconnected" { throw T3Unavailable() }
        guard hosts[index].apply(record) else { throw T3StreamReset() }
        // Shell updates do not prove fresh provider metadata. Preserve any
        // provider load error until an authoritative host refresh succeeds.
    }
}

/// Ephemeral direct T3 thread display. No TaskFlow conversation is allocated,
/// no local storage and no TaskFlow runtime tools are invoked.
@MainActor
@Observable
final class T3ExternalThreadStore {
    private(set) var projection: T3ThreadState
    // One invalidation signal for the native presentation, including replays at the same cursor.
    private(set) var presentationRevision = 0
    private(set) var hostLabel: String?
    private(set) var providers: [T3Provider] = []
    private(set) var projects: [T3Project] = []
    private(set) var isConnected = false
    private(set) var isLoading = false
    private(set) var isLoadingHistory = false
    private(set) var streamError: String?
    private(set) var historyError: String?
    private(set) var submittedApprovals: Set<T3PendingApproval.Identity> = []
    private(set) var sendingApproval: T3PendingApproval.Identity?
    private(set) var stoppingRun: String?
    private(set) var configuringSelection = false
    private(set) var configurationUncertain = false
    private let api: APIClient
    @ObservationIgnored private var followEpoch = 0

    /// `seed` — проекция из ответа запуска: первый ход виден сразу,
    /// курсор остаётся пустым, поэтому живой поток всё равно заберёт
    /// authoritative снимок.
    init(key: T3ThreadKey, seed: T3LaunchProjection? = nil, api: APIClient = APIClient()) {
        projection = T3ThreadState(key: key)
        self.api = api
        if let seed { projection.seed(seed) }
    }

    var key: T3ThreadKey { projection.key }
    var approvals: [T3PendingApproval] {
        projection.approvals.filter { !submittedApprovals.contains($0.id) }
    }

    var canSend: Bool {
        isConnected && !configuringSelection && !configurationUncertain && projection.thread != nil && projection.thread?.deletedAt == nil && projection.thread?.archivedAt == nil
    }

    var canConfigureSelection: Bool {
        isConnected && !configuringSelection && !configurationUncertain && projection.canConfigureSelection
    }

    /// No local reparenting or fake selection. The T3 stream or one fresh
    /// bounded snapshot confirms the same host/thread's actual model.
    func configure(_ input: T3ConfigureInput) async throws {
        guard canConfigureSelection,
              projection.configureInput(providerInstanceId: input.providerInstanceId, model: input.model,
                                        requestId: input.requestId) == input,
              providers.contains(where: { $0.instanceId == input.providerInstanceId && $0.acceptsLaunch && $0.models.contains(where: { $0.slug == input.model }) })
        else { throw APIError.conflict(message: "Тред или модель T3 изменились. Обновите состояние.") }
        configuringSelection = true
        defer { configuringSelection = false }
        do {
            let receipt = try await api.t3Configure(key, input: input)
            if projection.thread?.modelSelection != receipt.modelSelection { try await refresh() }
            guard projection.thread?.modelSelection == receipt.modelSelection else {
                throw APIError.conflict(message: "T3 Code изменил выбор. Проверьте текущую модель.")
            }
        } catch {
            // A lost response must not allow sending to an unknown provider.
            // Never resend an ambiguous switch automatically.
            do { try await refresh() }
            catch { configurationUncertain = true }
            throw error
        }
    }

    var directory: String? {
        projection.thread?.worktreePath
            ?? projects.first(where: { $0.id == projection.thread?.projectId })?.workspaceRoot
    }

    func loadMetadata() async {
        guard let hosts = try? await api.t3Hosts(),
              let host = hosts.first(where: { $0.id == key.hostID }), !Task.isCancelled else { return }
        hostLabel = host.label
        async let providers: [T3Provider]? = try? api.t3Providers(host)
        async let shell: T3Shell? = try? api.t3Shell(host)
        let (p, s) = await (providers, shell)
        guard !Task.isCancelled else { return }
        if let p, p != self.providers { self.providers = p; presentationRevision &+= 1 }
        if let s { projects = s.projects }
    }

    func follow() async {
        followEpoch += 1
        let epoch = followEpoch
        var delay = 1
        while epoch == followEpoch && !Task.isCancelled {
            do {
                if projection.cursor == nil { try await refresh() }
                try Task.checkCancellation()
                try await api.t3ThreadEvents(key, afterSequence: projection.cursor) { event in
                    try await self.receive(event, epoch: epoch)
                }
                try Task.checkCancellation()
                throw T3Unavailable()
            } catch is CancellationError {
                if epoch == followEpoch { isConnected = false }
                return
            } catch {
                guard epoch == followEpoch else { return }
                isConnected = false
                guard !Task.isCancelled else { return }
                streamError = error.localizedDescription
                // A malformed event must not trap reconnect at the same cursor.
                // Recover a fresh canonical bounded snapshot before retrying.
                if error is DecodingError { try? await refresh() }
                else if case APIError.invalidResponse = error { try? await refresh() }
                try? await Task.sleep(for: .seconds(delay))
                delay = min(delay * 2, 15)
            }
        }
        if epoch == followEpoch { isConnected = false }
    }

    func refresh() async throws {
        isLoading = projection.thread == nil
        defer { isLoading = false }
        let snapshot = try await api.t3Snapshot(key)
        try Task.checkCancellation()
        let replaced = projection.replace(snapshot)
        guard replaced || projection.cursor.map({ $0 > snapshot.snapshotSequence }) == true else {
            throw APIError.invalidResponse
        }
        if replaced { presentationRevision &+= 1 }
        configurationUncertain = false
        updateSubmitted()
    }

    private func receive(_ event: T3ThreadStreamRecord, epoch: Int) async throws {
        try Task.checkCancellation()
        guard epoch == followEpoch else { throw CancellationError() }
        if event.kind == "disconnected" { throw T3Unavailable() }
        if event.kind == "event" && event.event?.threadId != key.threadID {
            throw APIError.invalidResponse
        }
        if let snapshot = event.snapshot {
            guard projection.replace(snapshot) else { throw T3Unavailable() }
            presentationRevision &+= 1
            configurationUncertain = false
            streamError = nil
        } else {
            let previous = projection.cursor
            projection.apply(event)
            if projection.cursor != previous, let change = event.event,
               change.message != nil || change.item != nil || change.run != nil || change.thread != nil {
                presentationRevision &+= 1
                if change.thread != nil { configurationUncertain = false }
            }
        }
        // A live request or item update invalidates its snapshot-bound fingerprint.
        // Never attach a fresh fingerprint to an old prompt. Reload one bounded
        // authoritative snapshot before the changed request is actionable.
        let approvalEvent = event.event?.request != nil || event.event?.item?.type == "approval_request"
        if event.kind == "synchronized" || (isConnected && approvalEvent) {
            if projection.approvals.contains(where: { $0.fingerprint == nil }) {
                try await refresh()
                guard epoch == followEpoch else { throw CancellationError() }
            }
        }
        if event.kind == "synchronized" {
            isConnected = true
            streamError = nil
        }
        updateSubmitted()
    }

    private func updateSubmitted() {
        submittedApprovals.formIntersection(Set(projection.approvals.map(\.id)))
        if let stoppingRun, projection.activeRun?.id != stoppingRun { self.stoppingRun = nil }
    }

    func loadEarlier() async {
        guard !isLoadingHistory, let cursor = projection.historyCursor else { return }
        isLoadingHistory = true
        historyError = nil
        defer { isLoadingHistory = false }
        do {
            let page = try await api.t3History(key, cursor: cursor)
            try Task.checkCancellation()
            projection.prepend(page, requestedCursor: cursor)
            presentationRevision &+= 1
        } catch is CancellationError {} catch {
            historyError = error.localizedDescription
        }
    }

    func send(requestID: String, text: String) async throws {
        guard canSend else { throw T3Unavailable() }
        try await api.t3Send(key, requestID: requestID, text: text)
        // The stream owns all rows; no optimistic task/assistant message is created.
    }

    func stop(runID: String) async throws {
        guard isConnected, stoppingRun == nil, projection.activeRun?.id == runID else { throw T3Unavailable() }
        stoppingRun = runID
        do { try await api.t3Stop(key, runID: runID) }
        catch { stoppingRun = nil; throw error }
    }

    func respond(_ approval: T3PendingApproval, decision: String) async throws {
        guard isConnected, sendingApproval == nil, approval.key == key,
              approvals.contains(where: { $0 == approval }) else { throw T3Unavailable() }
        sendingApproval = approval.id
        defer { sendingApproval = nil }
        do {
            try await api.t3Respond(approval, decision: decision)
            // Disable this exact request on acknowledgement; a subsequent
            // authoritative record removes it. No fabricated approval event.
            if projection.approvals.contains(where: { $0.id == approval.id }) { submittedApprovals.insert(approval.id) }
        } catch APIError.conflict {
            try? await refresh()
            throw APIError.conflict(message: "Запрос T3 уже изменился или закрыт")
        }
    }

    func providerName(for item: T3TurnItem) -> String {
        if let sender = item.linkedSender?.title { return sender }
        if let id = item.messageId, let sender = projection.messages[id]?.linkedSender?.title { return sender }
        let id = item.runId.flatMap { projection.runs[$0]?.providerInstanceId } ?? projection.thread?.providerInstanceId
        guard let id else { return "T3 Code" }
        return providers.first(where: { $0.instanceId == id })?.displayName ?? id
    }
}
