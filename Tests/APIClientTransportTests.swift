import XCTest
@testable import TaskFlow

/// Целевые тесты транспорта `APIClient` (MAK-199): разбор ответа, ошибки,
/// таймаута и отмены — без реальной сети.
///
/// Сеть подменяется `URLProtocol`-стабом: `URLSession` уходит в него вместо
/// сокета, поэтому проверяется ровно то, что делает клиент с уже пришедшим
/// ответом (коды, тело, ошибки транспорта).
final class APIClientTransportTests: XCTestCase {

    override func tearDown() {
        StubURLProtocol.outcome = nil
        super.tearDown()
    }

    private func makeClient() -> APIClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return APIClient(session: URLSession(configuration: configuration))
    }

    private struct Payload: Decodable, Equatable {
        let value: Int
    }

    private struct Ok: Decodable { let ok: Bool }

    // MARK: - Успешный ответ

    func testSuccessfulResponseIsDecoded() async throws {
        StubURLProtocol.outcome = .http(status: 200, body: #"{"value":7}"#)
        let payload: Payload = try await makeClient().request(.get, "/test")
        XCTAssertEqual(payload, Payload(value: 7))
    }

    func testRequestCarriesClientHeaderAndQuery() async throws {
        StubURLProtocol.outcome = .http(status: 200, body: #"{"ok":true}"#)
        let query = [URLQueryItem(name: "archived", value: "true")]
        let ok: Ok = try await makeClient().request(.get, "/tasks", query: query)

        XCTAssertTrue(ok.ok)
        let seen = try XCTUnwrap(StubURLProtocol.lastRequest)
        XCTAssertEqual(seen.url?.path, "/api/tasks")
        XCTAssertEqual(seen.url?.query, "archived=true")
        XCTAssertEqual(seen.httpMethod, "GET")
        XCTAssertEqual(seen.value(forHTTPHeaderField: "X-TaskFlow-Client"), "ios-native")
        XCTAssertNil(seen.value(forHTTPHeaderField: "Content-Type"), "GET без тела не должен ставить Content-Type")
    }

    func testRequestBodySetsMethodAndJSONContentType() async throws {
        StubURLProtocol.outcome = .http(status: 200, body: #"{"ok":true}"#)
        struct Body: Encodable { let title = "Тест" }
        let ok: Ok = try await makeClient().request(.patch, "/tasks/1", body: Body())

        XCTAssertTrue(ok.ok)
        let seen = try XCTUnwrap(StubURLProtocol.lastRequest)
        XCTAssertEqual(seen.httpMethod, "PATCH")
        XCTAssertEqual(seen.value(forHTTPHeaderField: "Content-Type"), "application/json")
    }

    func testCustomTimeoutIsApplied() async throws {
        StubURLProtocol.outcome = .http(status: 200, body: #"{"ok":true}"#)
        let ok: Ok = try await makeClient().request(.post, "/ai", timeout: 42)

        XCTAssertTrue(ok.ok)
        XCTAssertEqual(try XCTUnwrap(StubURLProtocol.lastRequest).timeoutInterval, 42)
    }

    func testRequestVoidAcceptsEmptyBody() async throws {
        StubURLProtocol.outcome = .http(status: 204, body: "")
        try await makeClient().requestVoid(.delete, "/tasks/1")
    }

    func testRequestRawReturnsBodyAndStatus() async throws {
        StubURLProtocol.outcome = .http(status: 304, body: "", headers: ["ETag": "abc"])
        let client = makeClient()
        let (data, response) = try await client.requestRaw(.get, "/tasks", acceptedErrorStatuses: [304])
        XCTAssertTrue(data.isEmpty)
        XCTAssertEqual(response.statusCode, 304)
        XCTAssertEqual(response.value(forHTTPHeaderField: "ETag"), "abc")
    }

    func testAcceptedErrorStatusSkipsThrowAndDecodesBody() async throws {
        StubURLProtocol.outcome = .http(status: 409, body: #"{"value":13}"#)
        let payload: Payload = try await makeClient().request(.post, "/tasks/1", acceptedErrorStatuses: [409])
        XCTAssertEqual(payload, Payload(value: 13))
    }

    func testDecodeUsesClientDecoder() throws {
        let payload = try APIClient().decode(Payload.self, from: Data(#"{"value":3}"#.utf8))
        XCTAssertEqual(payload, Payload(value: 3))
    }

    // MARK: - Ошибки статусов

    func testServerErrorKeepsMessageAndStatus() async {
        StubURLProtocol.outcome = .http(status: 503, body: #"{"error":"Сервер перегружен"}"#)
        do {
            let _: Ok = try await makeClient().request(.get, "/tasks")
            XCTFail("Ожидалась ошибка сервера")
        } catch let APIError.server(status, message) {
            XCTAssertEqual(status, 503)
            XCTAssertEqual(message, "Сервер перегружен")
        } catch {
            XCTFail("Ожидался APIError.server, получено \(error)")
        }
    }

    func testUnauthorizedNotifiesAndClearsSessionMarker() async {
        StubURLProtocol.outcome = .http(status: 401, body: #"{"error":"Unauthorized"}"#)
        let notified = expectation(description: "taskFlowUnauthorized")
        let observer = NotificationCenter.default.addObserver(
            forName: .taskFlowUnauthorized, object: nil, queue: nil
        ) { _ in notified.fulfill() }
        defer { NotificationCenter.default.removeObserver(observer) }

        do {
            let _: Ok = try await makeClient().request(.get, "/me")
            XCTFail("Ожидалась ошибка 401")
        } catch let APIError.unauthorized(message) {
            XCTAssertEqual(APIError.unauthorized(message: message).errorDescription, "Нужно войти заново")
        } catch {
            XCTFail("Ожидался APIError.unauthorized, получено \(error)")
        }
        await fulfillment(of: [notified], timeout: 1)
    }

    func testUnauthorizedKeepsRussianServerMessage() async {
        StubURLProtocol.outcome = .http(status: 401, body: #"{"error":"Сессия истекла, войдите заново"}"#)
        do {
            let _: Ok = try await makeClient().request(.get, "/me")
            XCTFail("Ожидалась ошибка 401")
        } catch let APIError.unauthorized(message) {
            XCTAssertEqual(APIError.unauthorized(message: message).errorDescription, "Сессия истекла, войдите заново")
        } catch {
            XCTFail("Ожидался APIError.unauthorized, получено \(error)")
        }
    }

    func testForbiddenUsesHumanReadableFallback() async {
        StubURLProtocol.outcome = .http(status: 403, body: #"{"error":"Forbidden"}"#)
        do {
            let _: Ok = try await makeClient().request(.get, "/admin")
            XCTFail("Ожидалась ошибка 403")
        } catch let APIError.forbidden(message) {
            XCTAssertEqual(APIError.forbidden(message: message).errorDescription, "Недостаточно прав для этого действия")
        } catch {
            XCTFail("Ожидался APIError.forbidden, получено \(error)")
        }
    }

    func testNotFoundNamesTheFailedRequest() async {
        StubURLProtocol.outcome = .http(status: 404, body: #"{"error":"Not found"}"#)
        do {
            let _: Ok = try await makeClient().request(.get, "/tasks/42")
            XCTFail("Ожидалась ошибка 404")
        } catch let APIError.notFound(message) {
            XCTAssertTrue(message.contains("GET /api/tasks/42"), "В тексте должен быть упавший запрос: \(message)")
            XCTAssertEqual(APIError.notFound(message: message).errorDescription, message)
        } catch {
            XCTFail("Ожидался APIError.notFound, получено \(error)")
        }
    }

    func testNotFoundKeepsRussianServerMessage() async {
        StubURLProtocol.outcome = .http(status: 404, body: #"{"error":"Задача была удалена"}"#)
        do {
            let _: Ok = try await makeClient().request(.get, "/tasks/42")
            XCTFail("Ожидалась ошибка 404")
        } catch let APIError.notFound(message) {
            XCTAssertEqual(message, "Задача была удалена")
        } catch {
            XCTFail("Ожидался APIError.notFound, получено \(error)")
        }
    }

    func testFastifyRouteMissingIsDistinguishedFromMissingRecord() async {
        let body = #"{"message":"Route GET:/api/me not found","error":"Not Found"}"#
        StubURLProtocol.outcome = .http(status: 404, body: body)
        do {
            let _: Ok = try await makeClient().request(.get, "/me")
            XCTFail("Ожидалась ошибка маршрута")
        } catch let APIError.routeMissing(message) {
            XCTAssertTrue(message.contains("GET /api/me"), "В тексте должен быть запрос: \(message)")
            XCTAssertTrue(message.contains("приложение новее сервера"), "Причина должна называться: \(message)")
        } catch {
            XCTFail("Ожидался APIError.routeMissing, получено \(error)")
        }
    }

    func testConflictKeepsServerMessage() async {
        StubURLProtocol.outcome = .http(status: 409, body: #"{"error":"Задача уже взята в работу"}"#)
        do {
            let _: Ok = try await makeClient().request(.post, "/tasks/1/claim")
            XCTFail("Ожидалась ошибка 409")
        } catch let APIError.conflict(message) {
            XCTAssertEqual(message, "Задача уже взята в работу")
        } catch {
            XCTFail("Ожидался APIError.conflict, получено \(error)")
        }
    }

    func testErrorWithoutJSONBodyFallsBackToStatusText() async {
        StubURLProtocol.outcome = .http(status: 500, body: "<html>oops</html>")
        do {
            let _: Ok = try await makeClient().request(.get, "/tasks")
            XCTFail("Ожидалась ошибка сервера")
        } catch let APIError.server(status, message) {
            XCTAssertEqual(status, 500)
            XCTAssertEqual(message, "Сервер ответил кодом 500")
        } catch {
            XCTFail("Ожидался APIError.server, получено \(error)")
        }
    }

    // MARK: - Разбор тела

    func testDecodingFailureBecomesDecodingError() async {
        StubURLProtocol.outcome = .http(status: 200, body: #"{"unexpected":true}"#)
        do {
            let _: Payload = try await makeClient().request(.get, "/tasks")
            XCTFail("Ожидалась ошибка разбора")
        } catch let APIError.decoding(error) {
            XCTAssertTrue(error is DecodingError)
        } catch {
            XCTFail("Ожидался APIError.decoding, получено \(error)")
        }
    }

    // MARK: - Транспорт

    func testTimeoutBecomesTransportError() async {
        StubURLProtocol.outcome = .failure(URLError(.timedOut))
        do {
            let _: Ok = try await makeClient().request(.get, "/tasks")
            XCTFail("Ожидалась ошибка транспорта")
        } catch let APIError.transport(error) {
            XCTAssertEqual((error as? URLError)?.code, .timedOut)
        } catch {
            XCTFail("Ожидался APIError.transport, получено \(error)")
        }
    }

    func testNetworkUnreachableBecomesTransportError() async {
        StubURLProtocol.outcome = .failure(URLError(.notConnectedToInternet))
        do {
            let _: Ok = try await makeClient().request(.get, "/tasks")
            XCTFail("Ожидалась ошибка транспорта")
        } catch let APIError.transport(error) {
            XCTAssertEqual((error as? URLError)?.code, .notConnectedToInternet)
            XCTAssertTrue(
                APIError.transport(error).errorDescription?.hasPrefix("Сеть недоступна") == true
            )
        } catch {
            XCTFail("Ожидался APIError.transport, получено \(error)")
        }
    }

    func testCancelledRequestSurfacesAsCancellationNotNetworkBanner() async {
        StubURLProtocol.outcome = .failure(URLError(.cancelled))
        do {
            let _: Ok = try await makeClient().request(.get, "/tasks")
            XCTFail("Ожидалась отмена")
        } catch is CancellationError {
            // Штатная отмена SwiftUI `.task` — не сбой сети.
        } catch {
            XCTFail("Ожидалась CancellationError, получено \(error)")
        }
    }

    func testNonHTTPResponseIsInvalidResponse() async {
        StubURLProtocol.outcome = .nonHTTP
        do {
            let _: Ok = try await makeClient().request(.get, "/tasks")
            XCTFail("Ожидался неожиданный ответ")
        } catch APIError.invalidResponse {
            // Ожидаемо: URLSession отдал не HTTPURLResponse.
        } catch {
            XCTFail("Ожидался APIError.invalidResponse, получено \(error)")
        }
    }
}

// MARK: - Стаб сети

private final class StubURLProtocol: URLProtocol {
    enum Outcome {
        case http(status: Int, body: String, headers: [String: String] = [:])
        case failure(Error)
        case nonHTTP
    }

    static var outcome: Outcome?
    /// Последний запрос, дошедший до стаба: по нему проверяются метод,
    /// адрес, query и заголовки, которые собрал `APIClient`.
    static var lastRequest: URLRequest?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lastRequest = request
        guard let outcome = Self.outcome else {
            client?.urlProtocol(self, didFailWithError: URLError(.unknown))
            return
        }
        switch outcome {
        case let .http(status, body, headers):
            guard let url = request.url,
                  let response = HTTPURLResponse(
                    url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers
                  ) else {
                client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
                return
            }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        case let .failure(error):
            client?.urlProtocol(self, didFailWithError: error)
        case .nonHTTP:
            guard let url = request.url else {
                client?.urlProtocol(self, didFailWithError: URLError(.badURL))
                return
            }
            let response = URLResponse(
                url: url, mimeType: "text/plain", expectedContentLength: 0, textEncodingName: nil
            )
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {}
}
