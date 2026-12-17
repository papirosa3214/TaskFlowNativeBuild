import Foundation

/// The configured origin comes from the owner's trusted server settings,
/// not the open chat, a server message, or a redirect.
struct BuzzPrivateOrigin: Equatable {
    let url: URL

    init(_ url: URL) throws {
        guard let c = URLComponents(url: url, resolvingAgainstBaseURL: false),
              c.scheme == "https", c.host?.isEmpty == false,
              c.user == nil, c.password == nil, c.query == nil, c.fragment == nil,
              c.path.isEmpty || c.path == "/" else { throw BuzzPrivateError.invalidOrigin }
        self.url = url
    }

    func openEndpoint(create: Bool) -> URL {
        url.appendingPathComponent("api").appendingPathComponent("chats")
            .appendingPathComponent(create ? "buzz-create" : "buzz-unlock")
    }

    func endpoint(chatID: String, action: String) throws -> URL {
        guard chatID.range(of: #"^[A-Za-z0-9_-]{1,128}$"#, options: .regularExpression) != nil,
              ["messages", "buzz-unlock", "composer-status", "stop", "buzz-changes"].contains(action) else { throw BuzzPrivateError.invalidChat }
        return url.appendingPathComponent("api").appendingPathComponent("chats")
            .appendingPathComponent(chatID).appendingPathComponent(action)
    }
}

enum BuzzPrivateError: Error, Equatable {
    case invalidOrigin
    case invalidChat
    case invalidDraftID
    case invalidCursor
    case unlockRequired
    case invalidResponse
    case refused(Int)
}

private final class BuzzRejectRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

actor BuzzPrivateChatClient {
    private struct UnlockBody: Encodable { let password: String }
    private struct UnlockResult: Decodable { let session: String; let expires_in: Int }
    private struct DiscoveryResult: Decodable {
        struct ChatReference: Decodable { let id: String }
        let chat: ChatReference
        let session: String
        let expires_in: Int
    }
    private struct MessageBody: Encodable { let text: String }
    private struct Active {
        let chatID: String
        let authorization: String
        let token: String
        let expires: ContinuousClock.Instant
    }

    private let origin: BuzzPrivateOrigin
    private let session: URLSession
    private var active: Active?
    private var generation = UUID()

    init(origin: BuzzPrivateOrigin) {
        self.origin = origin
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 15
        session = URLSession(configuration: config, delegate: BuzzRejectRedirects(), delegateQueue: nil)
    }

    /// A password supplied to a native secure field is used once and is not
    /// retained; the short-lived reply stays in memory for this exact room.
    @discardableResult
    func unlock(chatID: String, bearer: String, password: String) async throws -> ContinuousClock.Instant {
        active = nil
        let attempt = UUID()
        generation = attempt
        let url = try origin.endpoint(chatID: chatID, action: "buzz-unlock")
        let authorization = "Bearer " + bearer
        let request = try Self.post(url: url, authorization: authorization, body: UnlockBody(password: password))
        let data = try await response(to: request)
        let result = try JSONDecoder().decode(UnlockResult.self, from: data)
        guard result.session.range(of: #"^[a-f0-9]{64}$"#, options: .regularExpression) != nil,
              (1...600).contains(result.expires_in) else { throw BuzzPrivateError.invalidResponse }
        guard generation == attempt else { throw BuzzPrivateError.unlockRequired }
        let expires = ContinuousClock.now.advanced(by: .seconds(result.expires_in))
        active = Active(chatID: chatID, authorization: authorization, token: result.session, expires: expires)
        return expires
    }

    func discoverAndUnlock(bearer: String, password: String, create: Bool = false) async throws
        -> (data: Data, expires: ContinuousClock.Instant) {
        active = nil
        let attempt = UUID()
        generation = attempt
        let authorization = "Bearer " + bearer
        let request = try Self.post(url: origin.openEndpoint(create: create), authorization: authorization,
                                    body: UnlockBody(password: password))
        let data = try await response(to: request)
        let result = try JSONDecoder().decode(DiscoveryResult.self, from: data)
        _ = try origin.endpoint(chatID: result.chat.id, action: "messages")
        guard result.session.range(of: #"^[a-f0-9]{64}$"#, options: .regularExpression) != nil,
              (1...600).contains(result.expires_in) else { throw BuzzPrivateError.invalidResponse }
        try Task.checkCancellation()
        guard generation == attempt else { throw BuzzPrivateError.unlockRequired }
        let expires = ContinuousClock.now.advanced(by: .seconds(result.expires_in))
        active = Active(chatID: result.chat.id, authorization: authorization, token: result.session, expires: expires)
        return (data, expires)
    }

    func lock() { active = nil; generation = UUID() }

    struct MemberRights: Codable, Sendable {
        var read: Bool
        var write: Bool
    }

    func rights(chatID: String, bearer: String, memberID: String, password: String,
                update: MemberRights? = nil) async throws -> MemberRights {
        struct Update: Encodable { let password: String; let read: Bool; let write: Bool }
        guard let active, active.expires > .now, active.chatID == chatID,
              active.authorization == "Bearer " + bearer,
              memberID.range(of: #"^[A-Za-z0-9_-]{1,128}$"#, options: .regularExpression) != nil
        else { throw BuzzPrivateError.unlockRequired }
        let attempt = generation
        let members = try origin.endpoint(chatID: chatID, action: "messages")
            .deletingLastPathComponent().appendingPathComponent("members")
        let endpoint = members.appendingPathComponent(memberID).appendingPathComponent("buzz-rights")
        var request: URLRequest
        if let update {
            request = try Self.post(url: endpoint, authorization: active.authorization,
                                    body: Update(password: password, read: update.read, write: update.write))
            request.httpMethod = "PUT"
        } else {
            request = try Self.post(url: endpoint.appendingPathComponent("status"),
                                    authorization: active.authorization, body: UnlockBody(password: password))
        }
        let data = try await response(to: request)
        try confirmStillOpen(attempt)
        return try JSONDecoder().decode(MemberRights.self, from: data)
    }


    /// Returns the original envelope, preserving blocks and the stable
    /// draft ID when the caller needs to retry. Never falls back to HTTP.
    func send(chatID: String, bearer: String, text: String, draftID: String) async throws -> Data {
        guard let active, active.expires > .now, active.chatID == chatID,
              active.authorization == "Bearer " + bearer else { throw BuzzPrivateError.unlockRequired }
        let attempt = generation
        do {
            let data = try await response(to: Self.makeSend(origin: origin, chatID: chatID, authorization: active.authorization,
                                                           sessionToken: active.token, text: text, draftID: draftID))
            try confirmStillOpen(attempt)
            return data
        } catch BuzzPrivateError.unlockRequired {
            if generation == attempt { lock() }
            throw BuzzPrivateError.unlockRequired
        }
    }

    func history(chatID: String, bearer: String, after: Int? = nil, before: Int? = nil, limit: Int = 50) async throws -> Data {
        guard (1...200).contains(limit), after == nil || before == nil,
              (after ?? 0) >= 0, (before ?? 0) >= 0 else { throw BuzzPrivateError.invalidCursor }
        let query = [
            after.map { URLQueryItem(name: "after", value: String($0)) },
            before.map { URLQueryItem(name: "before", value: String($0)) },
            URLQueryItem(name: "limit", value: String(limit))
        ].compactMap { $0 }
        return try await control(chatID: chatID, bearer: bearer, action: "messages", query: query)
    }

    func changes(chatID: String, bearer: String, after: String?) async throws -> (cursor: String, changed: Bool) {
        struct Change: Decodable { let cursor: String; let changed: Bool }
        let pattern = #"^[0-9a-f-]{36}:[0-9]{1,16}$"#
        if let after, after.range(of: pattern, options: .regularExpression) == nil { throw BuzzPrivateError.invalidCursor }
        let query = after.map { [URLQueryItem(name: "after", value: $0)] } ?? []
        let data = try await control(chatID: chatID, bearer: bearer, action: "buzz-changes", query: query)
        let update = try JSONDecoder().decode(Change.self, from: data)
        guard update.cursor.range(of: pattern, options: .regularExpression) != nil else { throw BuzzPrivateError.invalidResponse }
        return (update.cursor, update.changed)
    }

    func composerStatus(chatID: String, bearer: String) async throws -> Data {
        try await control(chatID: chatID, bearer: bearer, action: "composer-status")
    }

    func stop(chatID: String, bearer: String) async throws -> Data {
        try await control(chatID: chatID, bearer: bearer, action: "stop")
    }

    private func control(chatID: String, bearer: String, action: String, query: [URLQueryItem] = []) async throws -> Data {
        guard let active, active.expires > .now, active.chatID == chatID,
              active.authorization == "Bearer " + bearer else { throw BuzzPrivateError.unlockRequired }
        let endpoint = try origin.endpoint(chatID: chatID, action: action)
        guard var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) else { throw BuzzPrivateError.invalidOrigin }
        if !query.isEmpty { components.queryItems = query }
        guard let url = components.url else { throw BuzzPrivateError.invalidOrigin }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpMethod = action == "stop" ? "POST" : "GET"
        if action == "buzz-changes" { request.timeoutInterval = 27 }
        request.setValue(active.authorization, forHTTPHeaderField: "Authorization")
        request.setValue(active.token, forHTTPHeaderField: "X-TaskFlow-Buzz-Session")
        let attempt = generation
        do {
            let data = try await response(to: request)
            try confirmStillOpen(attempt)
            return data
        } catch BuzzPrivateError.unlockRequired {
            if generation == attempt { lock() }
            throw BuzzPrivateError.unlockRequired
        }
    }

    /// Actor может принять lock, пока URLSession ждёт ответ. Данные старой
    /// сессии не должны попадать в новый экран даже при HTTP 200.
    private func confirmStillOpen(_ attempt: UUID) throws {
        try Task.checkCancellation()
        guard generation == attempt, let active, active.expires > .now else {
            throw BuzzPrivateError.unlockRequired
        }
    }

    static func makeSend(origin: BuzzPrivateOrigin, chatID: String, authorization: String,
                         sessionToken: String, text: String, draftID: String) throws -> URLRequest {
        guard draftID.range(of: #"^[-A-Za-z0-9_.:]{1,100}$"#, options: .regularExpression) != nil else {
            throw BuzzPrivateError.invalidDraftID
        }
        let url = try origin.endpoint(chatID: chatID, action: "messages")
        var request = try post(url: url, authorization: authorization, body: MessageBody(text: text))
        request.setValue(draftID, forHTTPHeaderField: "Idempotency-Key")
        request.setValue(sessionToken, forHTTPHeaderField: "X-TaskFlow-Buzz-Session")
        return request
    }

    private static func post(url: URL, authorization: String, body: some Encodable) throws -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(authorization, forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(body)
        return request
    }

    private func response(to request: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.url == request.url else { throw BuzzPrivateError.invalidResponse }
        if http.statusCode == 403 {
            struct ErrorCode: Decodable { let code: String? }
            if (try? JSONDecoder().decode(ErrorCode.self, from: data))?.code == "buzz_owner_session_required" {
                throw BuzzPrivateError.unlockRequired
            }
        }
        guard (200..<300).contains(http.statusCode) else { throw BuzzPrivateError.refused(http.statusCode) }
        return data
    }
}
