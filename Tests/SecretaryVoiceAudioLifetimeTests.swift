import XCTest
#if canImport(TaskFlow)
@testable import TaskFlow
#endif

@MainActor
final class SecretaryVoiceAudioLifetimeTests: XCTestCase {
    func testLeaseSurvivesPresentationAndLifecycleTransitions() throws {
        let audio = SecretaryVoiceAudioLifetime()
        let call = UUID()
        var prepared = 0, acquired = 0, released = 0
        try audio.begin(call, prepare: { prepared += 1 }, acquire: {
            acquired += 1
            return { released += 1 }
        })
        var presentation = SecretaryVoicePresentation()
        XCTAssertTrue(presentation.begin(chatID: "conversation"))
        presentation.minimize()
        presentation.expand()
        XCTAssertEqual(audio.callID, call)
        XCTAssertEqual(prepared, 1)
        XCTAssertEqual(acquired, 1)
        XCTAssertEqual(released, 0)
        XCTAssertTrue(audio.isOwned)
        audio.end(call)
        audio.end(call)
        XCTAssertEqual(released, 1)
        XCTAssertFalse(audio.isOwned)
    }

    func testActualPresentationTransitionsAreIdempotent() {
        var presentation = SecretaryVoicePresentation()
        XCTAssertFalse(presentation.minimize())
        XCTAssertFalse(presentation.expand())
        XCTAssertTrue(presentation.begin(chatID: "conversation"))
        XCTAssertFalse(presentation.expand())
        XCTAssertTrue(presentation.minimize())
        XCTAssertFalse(presentation.minimize())
        XCTAssertTrue(presentation.expand())
        XCTAssertFalse(presentation.expand())
        XCTAssertEqual(presentation.chatID, "conversation")
    }

    func testVisibleStatusDistinguishesConnectionAndRecovery() {
        XCTAssertEqual(SecretaryVoiceState.connecting.statusLabel, "Подключение")
        XCTAssertEqual(SecretaryVoiceState.reconnecting.statusLabel, "Переподключение")
        XCTAssertEqual(SecretaryVoiceState.listening.statusLabel, "Слушает")
        XCTAssertEqual(SecretaryVoiceState.speaking.statusLabel, "Говорит")
        XCTAssertEqual(SecretaryVoiceState.failed("private detail").statusLabel, "Соединение прервано")
        XCTAssertTrue(SecretaryVoiceState.reconnecting.isConnecting)
        XCTAssertFalse(SecretaryVoiceState.listening.isConnecting)
    }

    func testOtherCallCannotOvertakeCurrentLeaseOrReleaseIt() throws {
        let audio = SecretaryVoiceAudioLifetime()
        let current = UUID(), other = UUID()
        var released = 0
        try audio.begin(current, prepare: {}, acquire: { { released += 1 } })
        XCTAssertThrowsError(try audio.begin(other, prepare: { XCTFail("prepared competing call") }, acquire: { XCTFail("acquired competing call"); return {} }))
        audio.end(other)
        XCTAssertEqual(audio.callID, current)
        XCTAssertEqual(released, 0)
        audio.end(current)
        XCTAssertEqual(released, 1)
    }

    func testFailedAcquisitionDoesNotPoisonNextCall() throws {
        let audio = SecretaryVoiceAudioLifetime()
        let failed = UUID(), next = UUID()
        struct Denied: Error {}
        XCTAssertThrowsError(try audio.begin(failed, prepare: {}, acquire: { throw Denied() }))
        XCTAssertFalse(audio.isOwned)
        try audio.begin(next, prepare: {}, acquire: { {} })
        audio.end(failed)
        XCTAssertEqual(audio.callID, next)
        audio.end(next)
        XCTAssertFalse(audio.isOwned)
    }
}
