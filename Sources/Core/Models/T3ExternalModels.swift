import Foundation

// T3 v0.1.16 contracts, served by TaskFlow /api/t3 (server PR #20).
// This is an in-memory display projection, not a local execution or session store.
struct T3Host: Decodable, Hashable, Identifiable, Sendable {
    let id: String
    let label: String
}

struct T3Provider: Decodable, Identifiable, Equatable, Sendable {
    struct Model: Decodable, Identifiable, Equatable, Sendable {
        let slug: String
        let name: String
        let isDefault: Bool?
        var id: String { slug }
    }
    let instanceId: String
    let driver: String
    let displayName: String
    let enabled: Bool?
    let installed: Bool?
    let status: String?
    let availability: String?
    let models: [Model]
    var id: String { instanceId }
    var acceptsLaunch: Bool {
        guard enabled == true, installed == true, !models.isEmpty,
              availability != "unavailable" else { return false }
        // Historical threads still render for unavailable providers.
        return !["error", "disabled", "missing"].contains(status ?? "")
    }
}

struct T3Project: Decodable, Identifiable, Equatable, Sendable {
    struct Folder: Decodable, Identifiable, Equatable, Sendable {
        let path: String
        let name: String
        var id: String { path }
    }
    let id: String
    let title: String
    let workspaceRoot: String
    let trackedFolders: [Folder]?
    let archivedAt: String?
}

struct T3ModelSelection: Decodable, Equatable, Sendable {
    let instanceId: String
    let model: String
}

/// Owner-selected change to one native T3 thread. No permission-mode input.
struct T3ConfigureInput: Encodable, Equatable, Sendable {
    let requestId: String
    let expectedProviderInstanceId: String
    let expectedModel: String
    let providerInstanceId: String
    let model: String
    var crossesProvider: Bool { expectedProviderInstanceId != providerInstanceId }
}

struct T3ConfigureReceipt: Decodable, Sendable {
    let hostId: String
    let threadId: String
    let status: String
    let modelSelection: T3ModelSelection
    func matches(key: T3ThreadKey, input: T3ConfigureInput) -> Bool {
        hostId == key.hostID && threadId == key.threadID && ["confirmed", "unchanged"].contains(status)
            && modelSelection.instanceId == input.providerInstanceId && modelSelection.model == input.model
    }
}

struct T3ThreadKey: Hashable, Sendable {
    let hostID: String
    let threadID: String
}

struct T3ThreadSummary: Decodable, Identifiable, Equatable, Sendable {
    struct Preview: Decodable, Equatable, Sendable {
        let role: String
        let text: String
        let updatedAt: String
    }
    struct Pending: Decodable, Equatable, Sendable {
        let id: String
        let kind: String
    }
    let id: String
    let projectId: String
    let title: String
    let providerInstanceId: String
    let status: String
    let updatedAt: String
    let modelSelection: T3ModelSelection?
    let worktreePath: String?
    let activeRunId: String?
    let latestVisibleMessage: Preview?
    let pendingRuntimeRequest: Pending?
    let archivedAt: String?
    let deletedAt: String?
    var running: Bool { T3Run.isActive(status) }
}

struct T3Shell: Decodable, Equatable, Sendable {
    let snapshotSequence: Int
    var threads: [T3ThreadSummary]
    var projects: [T3Project]
    var archivedThreads: [T3ThreadSummary]
}

struct T3HostCatalog: Sendable, Equatable {
    let host: T3Host
    var providers: [T3Provider]
    var shell: T3Shell?
    var error: String? = nil
    var cursor: Int { shell?.snapshotSequence ?? 0 }
}

struct T3ListedThread: Identifiable, Equatable, Sendable {
    let host: T3Host
    let thread: T3ThreadSummary
    let providerName: String
    let driver: String
    var key: T3ThreadKey { T3ThreadKey(hostID: host.id, threadID: thread.id) }
    var id: T3ThreadKey { key }
}

struct T3DriverGroup: Identifiable, Equatable, Sendable {
    let driver: String
    let title: String
    let threads: [T3ListedThread]
    var id: String { driver }
    var working: Bool { threads.contains { $0.thread.archivedAt == nil && $0.thread.running } }
}

enum T3HostAvailability: Equatable {
    case ready, unavailable, offline, loading
    var description: String {
        switch self {
        case .ready: "На связи"
        case .unavailable: "Агент или модели недоступны"
        case .offline: "T3 Code не отвечает"
        case .loading: "Проверка соединения"
        }
    }
}

enum T3Catalog {
    // T3 driver identity, never an instance ID or a display-name guess.
    static func canonicalDriver(_ driver: String) -> String {
        switch driver.lowercased().filter({ $0.isLetter || $0.isNumber }) {
        case "claudeagent", "claudecode", "claude": return "claudeAgent"
        case "picode", "piacp", "pi": return "pi"
        case "codex": return "codex"
        case "opencode": return "opencode"
        case "antigravity": return "antigravity"
        case "cursor": return "cursor"
        case "fx": return "fx"
        case "acpregistry": return "acpRegistry"
        case "gemini": return "gemini"
        case "kiro": return "kiro"
        case "grok", "grokbuild": return "grok"
        case "muse": return "muse"
        default: return driver
        }
    }

    static func driverName(_ driver: String, fallback: String) -> String {
        switch canonicalDriver(driver) {
        case "pi": return "Pi"
        case "claudeAgent": return "Claude Code"
        case "codex": return "Codex"
        case "opencode": return "OpenCode"
        case "gemini": return "Gemini"
        case "antigravity": return "Antigravity"
        case "kiro": return "Kiro"
        default: return fallback
        }
    }

    // Brand assets are the light/dark artwork from installed T3 Code 0.1.16's
    // ProviderIcon/driver registry. Unknown driver kinds never borrow another logo.
    static func driverIconAsset(_ driver: String) -> String? {
        switch canonicalDriver(driver) {
        case "codex": return "T3DriverCodex"
        case "claudeAgent": return "T3DriverClaude"
        case "pi": return "T3DriverPi"
        case "opencode": return "T3DriverOpenCode"
        case "antigravity": return "T3DriverAntigravity"
        case "cursor", "grok": return "T3DriverCursor"
        case "fx": return "T3DriverFx"
        case "acpRegistry": return "T3DriverACP"
        case "kiro": return "T3DriverKiro"
        case "muse": return "T3DriverMuse"
        default: return nil
        }
    }

    static func sameDriver(_ lhs: String, _ rhs: String) -> Bool {
        !lhs.isEmpty && !rhs.isEmpty && canonicalDriver(lhs) == canonicalDriver(rhs)
    }

    static func launchProviders(_ host: T3HostCatalog?, driver: String) -> [T3Provider] {
        host?.providers.filter { sameDriver($0.driver, driver) && $0.acceptsLaunch } ?? []
    }

    static func hostStatus(_ host: T3HostCatalog, driver: String) -> T3HostAvailability {
        if host.error != nil { return .offline }
        if host.shell == nil { return .loading }
        return launchProviders(host, driver: driver).isEmpty ? .unavailable : .ready
    }

    static func groups(_ hosts: [T3HostCatalog]) -> [T3DriverGroup] {
        var names: [String: String] = [:]
        var grouped: [String: [T3ListedThread]] = [:]
        for host in hosts {
            // A disabled provider with existing threads is still readable.
            for provider in host.providers where provider.enabled == true && provider.installed == true {
                let driver = canonicalDriver(provider.driver)
                names[driver] = driverName(driver, fallback: provider.displayName)
            }
            guard let shell = host.shell else { continue }
            var seen = Set<String>()
            for thread in shell.threads + shell.archivedThreads
            where thread.deletedAt == nil && seen.insert(thread.id).inserted {
                let provider = host.providers.first { $0.instanceId == thread.providerInstanceId }
                // Provider catalog can be unavailable independently of the shell;
                // do not guess a driver from an instance ID. Keep the known thread accessible.
                let driver = provider.map { canonicalDriver($0.driver) } ?? ("unresolved:" + thread.providerInstanceId)
                let name = provider?.displayName ?? thread.providerInstanceId
                names[driver] = driverName(driver, fallback: name)
                grouped[driver, default: []].append(T3ListedThread(host: host.host, thread: thread, providerName: name, driver: driver))
            }
        }
        return names.keys.sorted().map { driver in
            T3DriverGroup(driver: driver, title: names[driver] ?? driver,
                          threads: (grouped[driver] ?? []).sorted {
                if $0.thread.updatedAt != $1.thread.updatedAt { return $0.thread.updatedAt > $1.thread.updatedAt }
                if $0.key.hostID != $1.key.hostID { return $0.key.hostID < $1.key.hostID }
                return $0.key.threadID < $1.key.threadID
            })
        }
    }
}

struct T3ShellStreamRecord: Decodable, Sendable {
    let kind: String
    let sequence: Int?
    let snapshot: T3Shell?
    // T3 marks partial project repository-identity snapshots with this field.
    let resolvedRepositoryIdentityRoots: [String]?
    let thread: T3ThreadSummary?
    let location: String?
    let threadId: String?
    let project: T3Project?
    let projectId: String?
    let status: Int?
}

extension T3HostCatalog {
    /// Явное чтение может завершиться после более свежего события потока.
    mutating func replaceShellIfCurrent(_ fresh: T3Shell) {
        if fresh.snapshotSequence >= cursor { shell = fresh }
    }

    // Returns false when T3 tells the consumer to get the full shell or an
    // unaccepted patch appears. Never fabricate fields missing from the wire.
    mutating func apply(_ record: T3ShellStreamRecord) -> Bool {
        if record.kind == "snapshot-required" || record.kind == "disconnected" { return false }
        if record.kind == "snapshot", let fresh = record.snapshot {
            // Enrichment contains only project repository identities, not the
            // thread collection. It may precede older replay events. Our project
            // model does not use repositoryIdentity; preserve shell and cursor.
            if record.resolvedRepositoryIdentityRoots != nil { return true }
            replaceShellIfCurrent(fresh)
            return true
        }
        guard let sequence = record.sequence, var current = shell else { return false }
        if sequence <= cursor { return true }
        switch record.kind {
        case "cursor": break
        case "thread.updated":
            guard let thread = record.thread, let location = record.location else { return false }
            current.threads.removeAll { $0.id == thread.id }
            current.archivedThreads.removeAll { $0.id == thread.id }
            if location == "active" { current.threads.append(thread) }
            else if location == "archive" { current.archivedThreads.append(thread) }
            else { return false }
        case "thread.removed":
            guard let id = record.threadId else { return false }
            current.threads.removeAll { $0.id == id }
            current.archivedThreads.removeAll { $0.id == id }
        case "project.updated":
            guard let project = record.project else { return false }
            current.projects.removeAll { $0.id == project.id }
            current.projects.append(project)
        case "project.removed":
            guard let id = record.projectId else { return false }
            current.projects.removeAll { $0.id == id }
        default: return false
        }
        shell = T3Shell(snapshotSequence: sequence, threads: current.threads, projects: current.projects, archivedThreads: current.archivedThreads)
        return true
    }
}

struct T3Run: Decodable, Identifiable, Equatable, Sendable {
    let id: String
    let status: String
    let ordinal: Int
    let providerInstanceId: String?
    let modelSelection: T3ModelSelection?
    static func isActive(_ status: String) -> Bool {
        ["preparing", "queued", "starting", "running", "waiting"].contains(status)
    }
}

struct T3ThreadDetail: Decodable, Equatable, Sendable {
    let id: String
    let title: String
    let providerInstanceId: String
    let worktreePath: String?
    let modelSelection: T3ModelSelection?
    let projectId: String?
    let runtimeMode: String?
    let interactionMode: String?
    let deletedAt: String?
    let archivedAt: String?
}

struct T3Message: Decodable, Identifiable, Equatable, Sendable {
    struct Sender: Decodable, Equatable, Sendable {
        let title: String?
        let providerInstanceId: String?
    }
    let id: String
    let role: String
    let text: String
    let streaming: Bool
    let updatedAt: String
    let createdBy: String?
    let runId: String?
    let linkedSender: Sender?
}

struct T3ApprovalOption: Decodable, Equatable, Identifiable, Sendable {
    let decision: String
    let label: String
    let warning: String?
    var id: String { decision }
    static let nativeDefaults = [
        T3ApprovalOption(decision: "accept", label: "Разрешить", warning: nil),
        T3ApprovalOption(decision: "decline", label: "Отклонить", warning: nil),
        T3ApprovalOption(decision: "cancel", label: "Отмена", warning: nil)
    ]
}

struct T3RuntimeRequest: Decodable, Identifiable, Equatable, Sendable {
    struct Capability: Decodable, Equatable, Sendable { let type: String }
    let id: String
    let kind: String
    let status: String
    let responseCapability: Capability
    let createdAt: String
    var isActionable: Bool {
        status == "pending" && responseCapability.type == "live"
            && ["command", "file-read", "file-change", "mcp-elicitation", "permission"].contains(kind)
    }
}

struct T3TurnItem: Decodable, Identifiable, Equatable, Sendable {
    let id: String
    let threadId: String
    let type: String
    let title: String?
    let ordinal: Int?
    let status: String?
    let runId: String?
    let messageId: String?
    let text: String?
    let streaming: Bool?
    let updatedAt: String?
    let createdBy: String?
    let requestId: String?
    let prompt: String?
    let reason: String?
    let options: [T3ApprovalOption]?
    let input: String?
    let output: String?
    let outputOmitted: Bool?
    let exitCode: Int?
    let fileName: String?
    let toolName: String?
    let message: String?
    let markdown: String?
    let linkedSender: T3Message.Sender?
    struct Failure: Decodable, Equatable, Sendable { let message: String }
    let failure: Failure?
    private enum CodingKeys: String, CodingKey {
        case id, threadId, type, title, ordinal, status, runId, messageId, text, streaming, updatedAt,
             createdBy, requestId, prompt, reason, options, input, output, outputOmitted, exitCode,
             fileName, toolName, message, markdown, linkedSender, failure
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        threadId = try c.decode(String.self, forKey: .threadId)
        type = try c.decode(String.self, forKey: .type)
        title = try c.decodeIfPresent(String.self, forKey: .title)
        ordinal = try c.decodeIfPresent(Int.self, forKey: .ordinal)
        status = try c.decodeIfPresent(String.self, forKey: .status)
        runId = try c.decodeIfPresent(String.self, forKey: .runId)
        messageId = try c.decodeIfPresent(String.self, forKey: .messageId)
        text = try c.decodeIfPresent(String.self, forKey: .text)
        streaming = try c.decodeIfPresent(Bool.self, forKey: .streaming)
        updatedAt = try c.decodeIfPresent(String.self, forKey: .updatedAt)
        createdBy = try c.decodeIfPresent(String.self, forKey: .createdBy)
        requestId = try c.decodeIfPresent(String.self, forKey: .requestId)
        prompt = try c.decodeIfPresent(String.self, forKey: .prompt)
        reason = try c.decodeIfPresent(String.self, forKey: .reason)
        options = try c.decodeIfPresent([T3ApprovalOption].self, forKey: .options)
        // dynamic_tool uses arbitrary JSON inputs and outputs, unlike command_execution.
        input = try? c.decodeIfPresent(String.self, forKey: .input)
        output = try? c.decodeIfPresent(String.self, forKey: .output)
        outputOmitted = try c.decodeIfPresent(Bool.self, forKey: .outputOmitted)
        exitCode = try c.decodeIfPresent(Int.self, forKey: .exitCode)
        fileName = try c.decodeIfPresent(String.self, forKey: .fileName)
        toolName = try c.decodeIfPresent(String.self, forKey: .toolName)
        message = try c.decodeIfPresent(String.self, forKey: .message)
        markdown = try c.decodeIfPresent(String.self, forKey: .markdown)
        linkedSender = try c.decodeIfPresent(T3Message.Sender.self, forKey: .linkedSender)
        failure = try c.decodeIfPresent(Failure.self, forKey: .failure)
    }

    var isMessage: Bool { ["user_message", "assistant_message", "system_message"].contains(type) }
}

struct T3ProjectedItem: Decodable, Identifiable, Equatable, Sendable {
    struct Key: Hashable, Sendable {
        let thread: String
        let item: String
    }
    let position: Int
    let visibility: String
    let sourceThreadId: String
    let sourceItemId: String
    var item: T3TurnItem
    var id: Key { Key(thread: sourceThreadId, item: sourceItemId) }
}

struct T3ThreadProjection: Decodable, Equatable, Sendable {
    let thread: T3ThreadDetail
    let runs: [T3Run]
    let runtimeRequests: [T3RuntimeRequest]
    let messages: [T3Message]
    let turnItems: [T3TurnItem]
    let visibleTurnItems: [T3ProjectedItem]
}

struct T3ThreadSnapshot: Decodable, Sendable {
    let snapshotSequence: Int
    let projection: T3ThreadProjection
    let historyCursor: String?
    let hasMoreHistory: Bool?
    let approvalFingerprints: [String: String]?
}

/// Проекция из ответа запуска треда: сервер отдаёт её сразу после создания
/// треда, поэтому первое сообщение видно без ожидания следующего снимка.
/// Поля необязательны — неполный ответ T3 не должен ломать запуск.
struct T3LaunchProjection: Decodable, Sendable {
    let thread: T3ThreadDetail?
    let runs: [T3Run]
    let runtimeRequests: [T3RuntimeRequest]
    let messages: [T3Message]
    let turnItems: [T3TurnItem]
    let visibleTurnItems: [T3ProjectedItem]

    private enum CodingKeys: String, CodingKey {
        case thread, runs, runtimeRequests, messages, turnItems, visibleTurnItems
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        thread = try? c.decodeIfPresent(T3ThreadDetail.self, forKey: .thread)
        runs = (try? c.decodeIfPresent([T3Run].self, forKey: .runs)) ?? []
        runtimeRequests = (try? c.decodeIfPresent([T3RuntimeRequest].self, forKey: .runtimeRequests)) ?? []
        messages = (try? c.decodeIfPresent([T3Message].self, forKey: .messages)) ?? []
        turnItems = (try? c.decodeIfPresent([T3TurnItem].self, forKey: .turnItems)) ?? []
        visibleTurnItems = (try? c.decodeIfPresent([T3ProjectedItem].self, forKey: .visibleTurnItems)) ?? []
    }
}

/// Ответ запуска треда. `projection` может отсутствовать — тогда первый экран
/// ждёт authoritative снимок, как раньше.
struct T3LaunchReceipt: Decodable, Sendable {
    let hostId: String
    let threadId: String
    let projection: T3LaunchProjection?

    private enum CodingKeys: String, CodingKey { case hostId, threadId, projection }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hostId = try c.decode(String.self, forKey: .hostId)
        threadId = try c.decode(String.self, forKey: .threadId)
        projection = try? c.decodeIfPresent(T3LaunchProjection.self, forKey: .projection)
    }
}

/// Результат запуска: тред и проекция, с которой он уже создан.
struct T3LaunchResult: Sendable {
    let key: T3ThreadKey
    let projection: T3LaunchProjection?
}

struct T3HistoryPage: Decodable, Sendable {
    let snapshotSequence: Int
    let items: [T3ProjectedItem]
    let messages: [T3Message]?
    let nextCursor: String?
    let hasMoreHistory: Bool
}

struct T3ThreadStreamRecord: Decodable, Sendable {
    struct Event: Decodable, Sendable {
        let type: String
        let threadId: String
        let message: T3Message?
        let item: T3TurnItem?
        let run: T3Run?
        let request: T3RuntimeRequest?
        let thread: T3ThreadDetail?
        private enum CodingKeys: String, CodingKey { case type, threadId, payload }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            type = try c.decode(String.self, forKey: .type)
            threadId = try c.decode(String.self, forKey: .threadId)
            message = type == "message.updated" ? try c.decode(T3Message.self, forKey: .payload) : nil
            item = type == "turn-item.updated" ? try c.decode(T3TurnItem.self, forKey: .payload) : nil
            run = ["run.created", "run.updated"].contains(type) ? try c.decode(T3Run.self, forKey: .payload) : nil
            request = type == "runtime-request.updated" ? try c.decode(T3RuntimeRequest.self, forKey: .payload) : nil
            thread = ["thread.created", "thread.archived", "thread.unarchived", "thread.deleted",
                      "thread.metadata-updated", "thread.runtime-mode-updated", "thread.interaction-mode-updated", "thread.model-selection-updated",
                      "thread.provider-switched"].contains(type)
                ? try c.decode(T3ThreadDetail.self, forKey: .payload) : nil
        }
    }
    let kind: String
    let sequence: Int?
    let snapshotSequence: Int?
    let projection: T3ThreadProjection?
    let historyCursor: String?
    let hasMoreHistory: Bool?
    let event: Event?
    let approvalFingerprints: [String: String]?
    let status: Int?
    var snapshot: T3ThreadSnapshot? {
        guard kind == "snapshot", let snapshotSequence, let projection else { return nil }
        return T3ThreadSnapshot(snapshotSequence: snapshotSequence, projection: projection,
                                historyCursor: historyCursor, hasMoreHistory: hasMoreHistory,
                                approvalFingerprints: approvalFingerprints)
    }
}

struct T3PendingApproval: Decodable, Identifiable, Equatable, Sendable {
    struct Identity: Hashable, Sendable {
        let thread: T3ThreadKey
        let request: String
        // Length-prefix preserves unambiguous identity for view/draft keys.
        var string: String {
            [thread.hostID, thread.threadID, request].map { "\($0.utf8.count):\($0)" }.joined()
        }
    }
    let hostId: String
    let hostLabel: String?
    let threadId: String
    let threadTitle: String?
    let requestId: String
    let request: T3RuntimeRequest
    let item: T3TurnItem?
    let fingerprint: String?
    let decisions: [String]?
    var key: T3ThreadKey { T3ThreadKey(hostID: hostId, threadID: threadId) }
    var id: Identity { Identity(thread: key, request: requestId) }
    var matchingItem: T3TurnItem? {
        guard item?.type == "approval_request", item?.requestId == requestId, item?.threadId == threadId,
              request.id == requestId else { return nil }
        return item
    }
    var choices: [T3ApprovalOption] {
        guard let fingerprint, fingerprint.count == 64, fingerprint.unicodeScalars.allSatisfy({
            (48...57).contains($0.value) || (97...102).contains($0.value)
        }), request.id == requestId, request.isActionable else { return [] }
        let supported = Set(["accept", "decline", "cancel"])
        let details = !(matchingItem?.prompt ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        // Never allow an unseen command, or manufacture a provider decision.
        var seen = Set<String>()
        return (matchingItem?.options ?? T3ApprovalOption.nativeDefaults)
            .filter { option in
                supported.contains(option.decision)
                    && (decisions?.contains(option.decision) ?? true)
                    && (option.decision != "accept" || details)
                    && seen.insert(option.decision).inserted
            }
    }
}

struct T3ApprovalsEnvelope: Decodable, Sendable {
    let approvals: [T3PendingApproval]
    let unavailableHosts: [String]
}

struct T3ThreadState: Sendable {
    let key: T3ThreadKey
    private(set) var cursor: Int?
    private(set) var thread: T3ThreadDetail?
    private(set) var rows: [T3ProjectedItem] = []
    private(set) var messages: [String: T3Message] = [:]
    private(set) var runs: [String: T3Run] = [:]
    private(set) var requests: [String: T3RuntimeRequest] = [:]
    private(set) var requestItems: [String: T3TurnItem] = [:]
    private(set) var historyCursor: String?
    private(set) var approvalFingerprints: [String: String] = [:]

    var activeRun: T3Run? {
        let active = runs.values.filter { T3Run.isActive($0.status) }
        return active.filter { $0.status != "queued" }.max { $0.ordinal < $1.ordinal }
            ?? active.max { $0.ordinal < $1.ordinal }
    }

    /// Native projection is the only selection state. The server independently
    /// validates pending/background work and the expected selection before dispatch.
    var canConfigureSelection: Bool {
        guard let thread, thread.id == key.threadID, thread.deletedAt == nil, thread.archivedAt == nil,
              let selection = thread.modelSelection, selection.instanceId == thread.providerInstanceId,
              !selection.model.isEmpty else { return false }
        return activeRun == nil && !requests.values.contains { $0.status == "pending" }
    }

    func configureInput(providerInstanceId: String, model: String, requestId: String) -> T3ConfigureInput? {
        guard canConfigureSelection, let current = thread?.modelSelection,
              !providerInstanceId.isEmpty, !model.isEmpty, !requestId.isEmpty,
              current.instanceId != providerInstanceId || current.model != model else { return nil }
        return T3ConfigureInput(requestId: requestId, expectedProviderInstanceId: current.instanceId,
                                expectedModel: current.model, providerInstanceId: providerInstanceId, model: model)
    }

    var approvals: [T3PendingApproval] {
        requests.values.filter(\.isActionable).sorted { $0.createdAt < $1.createdAt }.map { request in
            T3PendingApproval(hostId: key.hostID, hostLabel: nil, threadId: key.threadID,
                              threadTitle: thread?.title, requestId: request.id, request: request, item: requestItems[request.id],
                              fingerprint: approvalFingerprints[request.id], decisions: nil)
        }
    }

    @discardableResult
    mutating func replace(_ snapshot: T3ThreadSnapshot) -> Bool {
        guard snapshot.projection.thread.id == key.threadID,
              cursor.map({ snapshot.snapshotSequence >= $0 }) ?? true else { return false }
        let p = snapshot.projection
        thread = p.thread
        cursor = snapshot.snapshotSequence
        // Snapshots are authoritative replacements, including bounded window.
        // Old pages can be fetched again through the new opaque cursor.
        rows = unique(p.visibleTurnItems)
        messages = Dictionary(p.messages.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        runs = Dictionary(p.runs.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        requests = Dictionary(p.runtimeRequests.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        requestItems = Dictionary((p.turnItems + p.visibleTurnItems.map(\.item)).compactMap { item in
            guard item.type == "approval_request", item.threadId == key.threadID, let id = item.requestId else { return nil }
            return (id, item)
        }, uniquingKeysWith: { _, latest in latest })
        approvalFingerprints = snapshot.approvalFingerprints ?? [:]
        historyCursor = snapshot.hasMoreHistory == true ? snapshot.historyCursor : nil
        return true
    }

    /// Показать первый ход сразу после запуска, не дожидаясь следующего
    /// снимка. Курсор остаётся пустым: живой поток всё равно заберёт
    /// authoritative снимок и подтвердит содержимое.
    mutating func seed(_ projection: T3LaunchProjection) {
        guard let thread = projection.thread, thread.id == key.threadID else { return }
        self.thread = thread
        rows = unique(projection.visibleTurnItems)
        messages = Dictionary(projection.messages.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        runs = Dictionary(projection.runs.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        requests = Dictionary(projection.runtimeRequests.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        requestItems = Dictionary((projection.turnItems + projection.visibleTurnItems.map(\.item)).compactMap { item in
            guard item.type == "approval_request", item.threadId == key.threadID, let id = item.requestId else { return nil }
            return (id, item)
        }, uniquingKeysWith: { _, latest in latest })
    }

    mutating func prepend(_ page: T3HistoryPage, requestedCursor: String) {
        guard historyCursor == requestedCursor else { return }
        let current = Set(rows.map(\.id))
        rows = unique(page.items.filter { !current.contains($0.id) } + rows)
        for message in page.messages ?? [] where messages[message.id] == nil { messages[message.id] = message }
        historyCursor = page.hasMoreHistory ? page.nextCursor : nil
    }

    mutating func apply(_ record: T3ThreadStreamRecord) {
        if let snapshot = record.snapshot { replace(snapshot); return }
        guard let sequence = record.sequence, cursor.map({ sequence > $0 }) ?? false else { return }
        if let event = record.event {
            guard event.threadId == key.threadID else { return }
            if let message = event.message { messages[message.id] = message }
            if let run = event.run { runs[run.id] = run }
            if let request = event.request {
                if requests[request.id] != request { approvalFingerprints.removeValue(forKey: request.id) }
                requests[request.id] = request
            }
            if let thread = event.thread, thread.id == key.threadID { self.thread = thread }
            if let item = event.item, item.threadId == key.threadID, item.type != "reasoning" {
                if item.type == "approval_request", let requestID = item.requestId {
                    if requestItems[requestID] != item { approvalFingerprints.removeValue(forKey: requestID) }
                    requestItems[requestID] = item
                }
                if let index = rows.firstIndex(where: { $0.sourceItemId == item.id && $0.sourceThreadId == item.threadId }) {
                    rows[index].item = item
                } else {
                    rows.append(T3ProjectedItem(position: (rows.last?.position ?? -1) + 1,
                                                visibility: "local", sourceThreadId: item.threadId, sourceItemId: item.id, item: item))
                }
            }
        }
        cursor = sequence
    }

    func text(for item: T3TurnItem) -> String {
        guard let id = item.messageId, let message = messages[id] else { return item.text ?? "" }
        if let updatedAt = item.updatedAt, updatedAt > message.updatedAt { return item.text ?? message.text }
        return message.text
    }

    private func unique(_ projected: [T3ProjectedItem]) -> [T3ProjectedItem] {
        var seen = Set<T3ProjectedItem.Key>()
        // Do not display hidden reasoning or duplicate records when history overlaps.
        return projected.filter { $0.item.type != "reasoning" && seen.insert($0.id).inserted }
    }
}

struct T3LaunchInput: Encodable, Equatable, Sendable {
    let requestId: String
    let projectId: String
    let worktreePath: String?
    let title: String
    let providerInstanceId: String
    let model: String
    let text: String
}

enum T3Route {
    static func path(_ segments: [String]) -> String? {
        // RFC3986 unreserved only. Encode every opaque identifier as one path
        // segment, including '/' and '%'; reject path traversal segments.
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let encoded = segments.compactMap { segment -> String? in
            guard !segment.isEmpty, segment != ".", segment != ".." else { return nil }
            return segment.addingPercentEncoding(withAllowedCharacters: allowed)
        }
        guard encoded.count == segments.count else { return nil }
        return "/t3/" + encoded.joined(separator: "/")
    }

    static func resume(_ cursor: Int?) -> [URLQueryItem] {
        guard let cursor, cursor >= 0 else { return [] }
        return [URLQueryItem(name: "afterSequence", value: String(cursor))]
    }
}

struct T3CommandOutputFrame: Decodable, Sendable {
    let kind: String
    let text: String?
    let truncated: Bool?
    let running: Bool?
    let status: Int?
}

/// A bounded display of expanded terminal output. The server supplies
/// replace/append records; this value is discarded on leaving the detail view.
struct T3CommandOutput: Sendable {
    private(set) var text = ""
    private(set) var truncated = false
    mutating func apply(_ frame: T3CommandOutputFrame) -> Bool {
        guard let content = frame.text, let truncated = frame.truncated, let running = frame.running else { return false }
        switch frame.kind {
        case "replace": text = content; self.truncated = truncated
        case "append": text += content; self.truncated = self.truncated || truncated
        default: return false
        }
        return !running
    }
}
