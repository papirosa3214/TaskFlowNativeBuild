import XCTest
@testable import NewChatCore

/// Чистое решение «допустить / проигнорировать / запросить снимок» для
/// одного события v1. Никакого состояния, буферов, сети и собственного кэша.
final class MessageEventGateV1Tests: XCTestCase {
    private let maxSafe = 9_007_199_254_740_991

    private func event(
        seq: Int = 2,
        revision: Int = 1,
        schemaVersion: Int = 1,
        eventID: String = "evt-2",
        conversationID: String = "conv-1",
        messageID: String = "msg-1"
    ) -> MessageEventV1 {
        MessageEventV1(
            schemaVersion: schemaVersion,
            eventID: eventID,
            conversationID: conversationID,
            messageID: messageID,
            seq: seq,
            messageRevision: revision,
            type: .blockDelta,
            payload: .blockDelta(MessageBlockDeltaV1(
                blockID: "msg-1:text:0",
                revision: revision,
                appendText: "x"
            ))
        )
    }

    private func decide(
        _ event: MessageEventV1,
        conversationID: String = "conv-1",
        messageID: String = "msg-1",
        lastSequence: Int = 1,
        seenEventSequences: [String: Int] = [:],
        isTerminal: Bool = false,
        requiresSnapshot: Bool = false
    ) -> MessageEventGateDecisionV1 {
        MessageEventGateV1.evaluate(
            event,
            conversationID: conversationID,
            messageID: messageID,
            lastSequence: lastSequence,
            seenEventSequences: seenEventSequences,
            isTerminal: isTerminal,
            requiresSnapshot: requiresSnapshot
        )
    }

    // MARK: - Правило 1: чужой разговор/сообщение

    func testForeignScopeIsIgnored() {
        XCTAssertEqual(decide(event(), conversationID: "conv-2"), .ignore)
        XCTAssertEqual(decide(event(), messageID: "msg-2"), .ignore)
    }

    func testForeignScopeWinsOverInvalidSchema() {
        XCTAssertEqual(
            decide(event(seq: 0, schemaVersion: 2, eventID: ""), conversationID: "conv-2"),
            .ignore
        )
    }

    // MARK: - Правило 2: терминальность и требование снимка

    func testTerminalFreezeIsIgnored() {
        XCTAssertEqual(decide(event(seq: 2), isTerminal: true), .ignore)
    }

    func testResyncFreezeIsIgnored() {
        XCTAssertEqual(decide(event(seq: 2), requiresSnapshot: true), .ignore)
    }

    // MARK: - Правило 3: невалидный конверт

    func testSchemaVersionTwoRequestsSnapshot() {
        XCTAssertEqual(decide(event(schemaVersion: 2), lastSequence: 0), .requestSnapshot)
        XCTAssertEqual(decide(event(schemaVersion: 0), lastSequence: 0), .requestSnapshot)
    }

    func testBlankEventIDRequestsSnapshot() {
        XCTAssertEqual(decide(event(eventID: ""), lastSequence: 0), .requestSnapshot)
        XCTAssertEqual(decide(event(eventID: "   "), lastSequence: 0), .requestSnapshot)
    }

    func testUnsafeLastSequenceRequestsSnapshot() {
        XCTAssertEqual(decide(event(), lastSequence: -1), .requestSnapshot)
        XCTAssertEqual(decide(event(), lastSequence: maxSafe + 1), .requestSnapshot)
        XCTAssertEqual(decide(event(), lastSequence: Int.max), .requestSnapshot)
    }

    func testUnsafeEventSeqRequestsSnapshot() {
        XCTAssertEqual(decide(event(seq: 0), lastSequence: 0), .requestSnapshot)
        XCTAssertEqual(decide(event(seq: -1), lastSequence: 0), .requestSnapshot)
        XCTAssertEqual(decide(event(seq: maxSafe + 1), lastSequence: 0), .requestSnapshot)
        XCTAssertEqual(decide(event(seq: Int.max), lastSequence: 0), .requestSnapshot)
    }

    func testUnsafeMessageRevisionRequestsSnapshot() {
        XCTAssertEqual(decide(event(revision: 0), lastSequence: 0), .requestSnapshot)
        XCTAssertEqual(decide(event(revision: -1), lastSequence: 0), .requestSnapshot)
        XCTAssertEqual(decide(event(revision: maxSafe + 1), lastSequence: 0), .requestSnapshot)
    }

    // MARK: - Правило 4: окно event_id

    func testSeenEventWithSameSeqIsIgnored() {
        XCTAssertEqual(
            decide(event(seq: 2), seenEventSequences: ["evt-2": 2]),
            .ignore
        )
    }

    func testSeenEventWithDifferentSeqRequestsSnapshot() {
        XCTAssertEqual(
            decide(event(seq: 3), seenEventSequences: ["evt-2": 2]),
            .requestSnapshot
        )
        // Даже если позиция уже позади — коллизия ID важнее правила 5.
        XCTAssertEqual(
            decide(event(seq: 2), lastSequence: 5, seenEventSequences: ["evt-2": 1]),
            .requestSnapshot
        )
    }

    // MARK: - Правило 5: уже применённая позиция

    func testReplayedPastSeqIsIgnored() {
        XCTAssertEqual(decide(event(seq: 1), lastSequence: 4), .ignore)
        XCTAssertEqual(decide(event(seq: 4), lastSequence: 4), .ignore)
    }

    func testNewEventIDForAlreadyAppliedSeqIsIgnored() {
        XCTAssertEqual(
            decide(event(seq: 2, eventID: "evt-other"), lastSequence: 2,
                   seenEventSequences: ["evt-2": 2]),
            .ignore
        )
    }

    // MARK: - Правила 6 и 7: точный следующий шаг и дыра

    func testExactNextSequenceApplies() {
        XCTAssertEqual(decide(event(seq: 2), lastSequence: 1), .apply)
        XCTAssertEqual(decide(event(seq: 1), lastSequence: 0), .apply)
    }

    func testGapBuffers() {
        XCTAssertEqual(decide(event(seq: 4), lastSequence: 1), .buffer)
        XCTAssertEqual(decide(event(seq: 3), lastSequence: 0), .buffer)
    }

    func testSafeIntegerBoundary() {
        XCTAssertEqual(decide(event(seq: maxSafe), lastSequence: maxSafe - 1), .apply)
        XCTAssertEqual(decide(event(seq: maxSafe), lastSequence: 1), .buffer)
    }

    // MARK: - Вход не меняется, решение детерминировано

    func testInputsUnchangedAndDecisionDeterministic() {
        let input = event(seq: 4)
        let snapshot = input
        let seen = ["evt-1": 1]
        let first = decide(input, lastSequence: 1, seenEventSequences: seen)
        let second = decide(input, lastSequence: 1, seenEventSequences: seen)
        XCTAssertEqual(first, .buffer)
        XCTAssertEqual(first, second)
        XCTAssertEqual(input, snapshot)
        XCTAssertEqual(seen, ["evt-1": 1])
    }
}
