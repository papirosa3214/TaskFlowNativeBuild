import XCTest
@testable import TaskFlow

/// Ответ, поднятый служебной подсказкой сторожа (16.11.2026): сервер отдаёт
/// метку `service_turn`, клиент по ней рисует служебную строку вместо реплики.
final class ServiceTurnMessageTests: XCTestCase {

    func testDecodesServiceTurnMarker() throws {
        let json = #"{"id":"m1","text":"Напиши статус","is_session_marker":false,"service_turn":"watchdog"}"#
        let message = try JSONDecoder().decode(RoleChatMessage.self, from: Data(json.utf8))
        XCTAssertEqual(message.serviceTurn, "watchdog")
    }

    func testNormalReplyHasNoMarker() throws {
        let json = #"{"id":"m1","text":"Готово","is_session_marker":false}"#
        let message = try JSONDecoder().decode(RoleChatMessage.self, from: Data(json.utf8))
        XCTAssertNil(message.serviceTurn)
    }

    func testNullMarkerIsNil() throws {
        let json = #"{"id":"m1","text":"Готово","is_session_marker":false,"service_turn":null}"#
        let message = try JSONDecoder().decode(RoleChatMessage.self, from: Data(json.utf8))
        XCTAssertNil(message.serviceTurn)
    }
}
