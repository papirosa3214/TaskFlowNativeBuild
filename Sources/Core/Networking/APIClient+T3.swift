import Foundation

private struct T3HostsEnvelope: Decodable { let hosts: [T3Host] }
private struct T3ProvidersEnvelope: Decodable { let providers: [T3Provider] }
private struct T3CommandReceipt: Decodable {
    // Successful JSON response is the canonical T3 command receipt.
    init(from decoder: Decoder) throws { _ = try decoder.container(keyedBy: Key.self) }
    private enum Key: CodingKey { case status }
}

extension APIClient {
    private func t3Path(_ segments: [String]) throws -> String {
        guard let path = T3Route.path(segments) else { throw APIError.invalidResponse }
        return path
    }

    private func t3ThreadPath(_ key: T3ThreadKey, tail: [String] = []) throws -> String {
        try t3Path(["hosts", key.hostID, "threads", key.threadID] + tail)
    }

    func t3Hosts() async throws -> [T3Host] {
        let response: T3HostsEnvelope = try await request(.get, "/t3/hosts", caching: false)
        return response.hosts
    }

    func t3Providers(_ host: T3Host) async throws -> [T3Provider] {
        let response: T3ProvidersEnvelope = try await request(.get, t3Path(["hosts", host.id, "providers"]),
                                                             caching: false, encodedPath: true)
        return response.providers
    }

    func t3Shell(_ host: T3Host) async throws -> T3Shell {
        try await request(.get, t3Path(["hosts", host.id, "shell"]), caching: false, encodedPath: true)
    }

    func t3Snapshot(_ key: T3ThreadKey) async throws -> T3ThreadSnapshot {
        try await request(.get, t3ThreadPath(key), caching: false, encodedPath: true)
    }

    func t3History(_ key: T3ThreadKey, cursor: String) async throws -> T3HistoryPage {
        try await request(.get, t3ThreadPath(key, tail: ["history"]),
                          query: [URLQueryItem(name: "cursor", value: cursor)], caching: false, encodedPath: true)
    }

    func t3ShellEvents(_ host: T3Host, afterSequence: Int?,
                       consume: @escaping @Sendable (T3ShellStreamRecord) async throws -> Void) async throws {
        try await t3NDJSON(t3Path(["hosts", host.id, "events"]), query: T3Route.resume(afterSequence), consume: consume)
    }

    func t3ThreadEvents(_ key: T3ThreadKey, afterSequence: Int?,
                         consume: @escaping @Sendable (T3ThreadStreamRecord) async throws -> Void) async throws {
        try await t3NDJSON(t3ThreadPath(key, tail: ["events"]), query: T3Route.resume(afterSequence), consume: consume)
    }

    /// Запуск треда возвращает проекцию с первым сообщением — она нужна,
    /// чтобы первый ход был виден сразу, а не после следующего снимка.
    func t3Launch(_ host: T3Host, input: T3LaunchInput) async throws -> T3LaunchResult {
        let receipt: T3LaunchReceipt = try await request(.post, t3Path(["hosts", host.id, "threads"]),
                                                         body: input, caching: false, encodedPath: true)
        guard receipt.hostId == host.id, !receipt.threadId.isEmpty else { throw APIError.invalidResponse }
        return T3LaunchResult(key: T3ThreadKey(hostID: receipt.hostId, threadID: receipt.threadId),
                               projection: receipt.projection)
    }

    func t3Send(_ key: T3ThreadKey, requestID: String, text: String) async throws {
        let _: T3CommandReceipt = try await request(.post, t3ThreadPath(key, tail: ["messages"]),
                                                    body: ["requestId": requestID, "text": text], caching: false, encodedPath: true)
    }

    func t3Configure(_ key: T3ThreadKey, input: T3ConfigureInput) async throws -> T3ConfigureReceipt {
        let receipt: T3ConfigureReceipt = try await request(.post, t3ThreadPath(key, tail: ["configure"]),
                                                           body: input, caching: false, encodedPath: true)
        guard receipt.matches(key: key, input: input) else { throw APIError.invalidResponse }
        return receipt
    }

    func t3Stop(_ key: T3ThreadKey, runID: String) async throws {
        let _: T3CommandReceipt = try await request(.post, t3ThreadPath(key, tail: ["stop"]),
                                                    body: ["runId": runID], caching: false, encodedPath: true)
    }

    func t3CommandOutput(_ key: T3ThreadKey, itemID: String,
                         consume: @escaping @Sendable (T3CommandOutputFrame) async throws -> Void) async throws {
        try await t3NDJSON(t3ThreadPath(key, tail: ["items", itemID, "output"]), consume: consume)
    }

    func t3Approvals() async throws -> T3ApprovalsEnvelope {
        try await request(.get, "/t3/approvals", caching: false)
    }

    func t3Respond(_ approval: T3PendingApproval, decision: String) async throws {
        guard let fingerprint = approval.fingerprint, approval.choices.contains(where: { $0.decision == decision }) else { throw APIError.invalidResponse }
        let _: T3CommandReceipt = try await request(.post, t3ThreadPath(approval.key, tail: ["approvals", approval.requestId]),
                                                    body: ["decision": decision, "fingerprint": fingerprint], caching: false, encodedPath: true)
    }
}
