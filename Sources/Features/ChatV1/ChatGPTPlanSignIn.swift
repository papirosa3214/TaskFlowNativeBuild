import AuthenticationServices
import Foundation
import Network
import UIKit

struct ChatGPTPlanCallback: Encodable {
    let state: String
    let code: String?
    let clientId: String?
    let error: String?

    static func validate(_ target: String, expectedState: String?) -> Self? {
        guard let expectedState, !expectedState.isEmpty, target.hasPrefix("/api/auth/callback?"),
              let components = URLComponents(string: target), components.path == "/api/auth/callback",
              components.scheme == nil, components.host == nil, components.fragment == nil else { return nil }
        let items = components.queryItems ?? []
        let fields = ["state", "code", "client_id", "error"]
        guard !fields.contains(where: { key in items.filter { $0.name == key }.count > 1 }) else { return nil }
        func value(_ name: String) -> String? { items.first(where: { $0.name == name })?.value }
        guard value("state") == expectedState else { return nil }
        let code = value("code"), error = value("error")
        guard (code?.isEmpty == false) != (error?.isEmpty == false) else { return nil }
        return Self(state: expectedState, code: code, clientId: value("client_id"), error: error)
    }
}

@MainActor
final class ChatGPTPlanSignIn: NSObject, ASWebAuthenticationPresentationContextProviding {
    private struct Start: Decodable { let url: URL; let state: String }
    struct Result: Decodable { let connected: Bool; let modelCount: Int? }
    private enum Failure: LocalizedError {
        case noGateway, noSession, refused, browser, invalidCallback
        var errorDescription: String? {
            switch self {
            case .noGateway: "Защищённое подключение TaskFlow к ChatGPT ещё не настроено."
            case .noSession: "Сначала войдите в TaskFlow."
            case .refused: "Не удалось подтвердить вход через ChatGPT."
            case .browser: "Не удалось открыть страницу входа OpenAI."
            case .invalidCallback: "Ответ OpenAI не соответствует этому запросу входа."
            }
        }
    }

    private var browser: ASWebAuthenticationSession?
    private var listener: NWListener?
    private var response: ChatGPTPlanCallback?
    private var expectedState: String?
    private var portWaiter: CheckedContinuation<UInt16, Error>?

    private var gateway: URL? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "TaskFlowChatGPTPlanOrigin") as? String,
              let url = URL(string: raw), url.scheme == "https",
              let host = url.host, host.hasSuffix(".ts.net"),
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              url.path.isEmpty || url.path == "/" else { return nil }
        return url
    }

    func status() async throws -> Result {
        try await request("status", method: "GET", data: nil)
    }

    func connect() async throws -> Result {
        guard gateway != nil else { throw Failure.noGateway }
        defer {
            listener?.cancel()
            listener = nil
            browser?.cancel()
            browser = nil
            expectedState = nil
            response = nil
        }
        let port = try await startListener()
        let start: Start = try await post("start", body: ["port": Int(port)])
        let query = URLComponents(url: start.url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard start.url.scheme == "https", start.url.host == "auth.openai.com", start.url.port == nil,
              start.url.user == nil, start.url.password == nil, start.url.path == "/api/accounts/authorize",
              query.filter({ $0.name == "state" }).map(\.value) == [start.state],
              query.filter({ $0.name == "redirect_uri" }).map(\.value) == ["http://127.0.0.1:\(port)/api/auth/callback"],
              !start.state.isEmpty else { throw Failure.invalidCallback }
        expectedState = start.state
        try await authorize(start.url)
        guard let response else { throw Failure.invalidCallback }
        return try await post("finish", body: response)
    }

    private func post<B: Encodable, R: Decodable>(_ path: String, body: B) async throws -> R {
        try await request(path, method: "POST", data: JSONEncoder().encode(body))
    }

    private func request<R: Decodable>(_ path: String, method: String, data: Data?) async throws -> R {
        guard let gateway else { throw Failure.noGateway }
        guard let token = KeychainService.shared.token else { throw Failure.noSession }
        let url = gateway.appendingPathComponent("api/runtime/chatgpt-plan/" + path)
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        req.httpMethod = method
        if data != nil { req.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        req.httpBody = data
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (data, reply) = try await session.data(for: req)
        guard let http = reply as? HTTPURLResponse else { throw Failure.refused }
        if http.statusCode == 404 { throw Failure.noGateway }
        guard (200...299).contains(http.statusCode) else { throw Failure.refused }
        return try JSONDecoder().decode(R.self, from: data)
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private func startListener() async throws -> UInt16 {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        let socket = try NWListener(using: parameters)
        listener = socket
        socket.newConnectionHandler = { [weak self] connection in
            Task { @MainActor in
                guard let self else { connection.cancel(); return }
                connection.start(queue: .main)
                self.receive(connection, Data())
            }
        }
        return try await withCheckedThrowingContinuation { (waiter: CheckedContinuation<UInt16, Error>) in
            portWaiter = waiter
            socket.stateUpdateHandler = { [weak self] state in
                Task { @MainActor in
                    guard let self, self.listener === socket, let pending = self.portWaiter else { return }
                    switch state {
                    case .ready:
                        self.portWaiter = nil
                        socket.stateUpdateHandler = nil
                        if let port = socket.port?.rawValue { pending.resume(returning: port) }
                        else { pending.resume(throwing: Failure.browser) }
                    case .failed, .cancelled:
                        self.portWaiter = nil
                        socket.stateUpdateHandler = nil
                        pending.resume(throwing: Failure.browser)
                    default: break
                    }
                }
            }
            socket.start(queue: .main)
        }
    }

    private func receive(_ cx: NWConnection, _ input: Data) {
        cx.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, complete, error in
            Task { @MainActor in
                guard let self, error == nil else { cx.cancel(); return }
                var bytes = input
                if let data { bytes.append(data) }
                guard bytes.count <= 8192 else { cx.cancel(); return }
                if let end = bytes.range(of: Data("\r\n\r\n".utf8)) {
                    self.respond(cx, to: String(decoding: bytes[..<end.lowerBound], as: UTF8.self))
                } else if complete { cx.cancel() }
                else { self.receive(cx, bytes) }
            }
        }
    }

    private func respond(_ cx: NWConnection, to headers: String) {
        let parts = headers.components(separatedBy: "\r\n").first?.split(separator: " ") ?? []
        let candidate = parts.count == 3 && parts[0] == "GET" ? String(parts[1]) : ""
        let callback = response == nil ? ChatGPTPlanCallback.validate(candidate, expectedState: expectedState) : nil
        let approved = callback != nil
        if let callback { response = callback }
        let line = approved
            ? "HTTP/1.1 303 See Other\r\nLocation: taskflow://chatgpt-plan/return\r\n"
            : "HTTP/1.1 400 Bad Request\r\n"
        let reply = line + "Content-Length: 0\r\nConnection: close\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\n\r\n"
        cx.send(content: Data(reply.utf8), completion: .contentProcessed { _ in cx.cancel() })
    }

    private func authorize(_ url: URL) async throws {
        try await withCheckedThrowingContinuation { (waiter: CheckedContinuation<Void, Error>) in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: "taskflow") { callback, error in
                if let error { waiter.resume(throwing: error) }
                else if callback?.scheme == "taskflow", callback?.host == "chatgpt-plan", callback?.path == "/return",
                        callback?.query == nil, callback?.fragment == nil { waiter.resume() }
                else { waiter.resume(throwing: Failure.invalidCallback) }
            }
            browser = session
            session.presentationContextProvider = self
            if !session.start() { waiter.resume(throwing: Failure.browser) }
        }
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }.first ?? ASPresentationAnchor()
    }
}
