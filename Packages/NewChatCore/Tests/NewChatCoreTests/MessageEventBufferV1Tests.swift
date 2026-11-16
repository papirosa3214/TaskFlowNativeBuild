import XCTest
@testable import NewChatCore

/// Контракт буфера уже декодированных событий v1 одного сообщения.
/// Только хранение до закрытия seq-дыры: ни редукции, ни таймеров, ни сети.
final class MessageEventBufferV1Tests: XCTestCase {
    private static let maxSafeSeq = 9_007_199_254_740_991

    private func event(
        seq: Int,
        eventID: String? = nil,
        schemaVersion: Int = 1,
        appendText: String = "x"
    ) -> MessageEventV1 {
        MessageEventV1(
            schemaVersion: schemaVersion,
            eventID: eventID ?? "evt-\(seq)",
            conversationID: "conv-1",
            messageID: "msg-1",
            seq: seq,
            messageRevision: 1,
            type: .blockDelta,
            payload: .blockDelta(
                MessageBlockDeltaV1(blockID: "msg-1:text:0", revision: 1, appendText: appendText)
            )
        )
    }

    private func appendedText(_ event: MessageEventV1) -> String? {
        guard case let .blockDelta(delta) = event.payload else { return nil }
        return delta.appendText
    }

    // MARK: - Порядок и извлечение

    func testOutOfOrderInsertSortsAndPopsExactSequence() {
        var buffer = MessageEventBufferV1()
        XCTAssertEqual(buffer.insert(event(seq: 3)), .inserted)
        XCTAssertEqual(buffer.insert(event(seq: 1)), .inserted)
        XCTAssertEqual(buffer.insert(event(seq: 2)), .inserted)

        XCTAssertEqual(buffer.count, 3)
        XCTAssertEqual(buffer.sequences, [1, 2, 3])

        let popped = buffer.pop(sequence: 2)
        XCTAssertEqual(popped?.seq, 2)
        XCTAssertEqual(buffer.count, 2)
        XCTAssertEqual(buffer.sequences, [1, 3])
        XCTAssertNil(buffer.pop(sequence: 2))
        // Соседи не применяются и не извлекаются.
        XCTAssertEqual(buffer.pop(sequence: 1)?.seq, 1)
        XCTAssertEqual(buffer.sequences, [3])
    }

    // MARK: - Дубликаты и конфликты

    func testDuplicateSameSeqAndIDKeepsFirstPayload() {
        var buffer = MessageEventBufferV1()
        XCTAssertEqual(buffer.insert(event(seq: 5, eventID: "evt-a", appendText: "first")), .inserted)
        XCTAssertEqual(buffer.insert(event(seq: 5, eventID: "evt-a", appendText: "second")), .duplicate)

        XCTAssertEqual(buffer.count, 1)
        XCTAssertEqual(appendedText(buffer.pop(sequence: 5) ?? event(seq: 5)), "first")
    }

    func testSameSeqDifferentIDIsConflictWithoutMutation() {
        var buffer = MessageEventBufferV1()
        XCTAssertEqual(buffer.insert(event(seq: 4, eventID: "evt-a")), .inserted)
        XCTAssertEqual(buffer.insert(event(seq: 4, eventID: "evt-b")), .conflict)
        XCTAssertEqual(buffer.count, 1)
        XCTAssertEqual(buffer.pop(sequence: 4)?.eventID, "evt-a")
    }

    func testSameIDDifferentSeqIsConflictWithoutMutation() {
        var buffer = MessageEventBufferV1()
        XCTAssertEqual(buffer.insert(event(seq: 4, eventID: "evt-a")), .inserted)
        XCTAssertEqual(buffer.insert(event(seq: 6, eventID: "evt-a")), .conflict)
        XCTAssertEqual(buffer.count, 1)
        XCTAssertEqual(buffer.sequences, [4])
    }

    // MARK: - Ёмкость

    func testDefaultCapacityIs32AndOverflowDoesNotMutate() {
        var buffer = MessageEventBufferV1()
        XCTAssertEqual(buffer.capacity, 32)

        for seq in 1...32 {
            XCTAssertEqual(buffer.insert(event(seq: seq)), .inserted)
        }
        XCTAssertEqual(buffer.count, 32)
        XCTAssertEqual(buffer.insert(event(seq: 33)), .overflow)
        XCTAssertEqual(buffer.count, 32)
        XCTAssertEqual(buffer.sequences, Array(1...32))
    }

    func testCustomCapacityTwoOverflowsOnThird() {
        var buffer = MessageEventBufferV1(capacity: 2)
        XCTAssertEqual(buffer.capacity, 2)
        XCTAssertEqual(buffer.insert(event(seq: 1)), .inserted)
        XCTAssertEqual(buffer.insert(event(seq: 2)), .inserted)
        XCTAssertEqual(buffer.insert(event(seq: 3)), .overflow)
        XCTAssertEqual(buffer.sequences, [1, 2])
    }

    func testCapacityIsClampedToOneThroughThirtyTwo() {
        XCTAssertEqual(MessageEventBufferV1(capacity: 0).capacity, 1)
        XCTAssertEqual(MessageEventBufferV1(capacity: -10).capacity, 1)
        XCTAssertEqual(MessageEventBufferV1(capacity: 100).capacity, 32)
        XCTAssertEqual(MessageEventBufferV1(capacity: 1).capacity, 1)
        XCTAssertEqual(MessageEventBufferV1(capacity: 33).capacity, 32)

        var tiny = MessageEventBufferV1(capacity: 0)
        XCTAssertEqual(tiny.insert(event(seq: 1)), .inserted)
        XCTAssertEqual(tiny.insert(event(seq: 2)), .overflow)
        XCTAssertEqual(tiny.count, 1)
    }

    func testDuplicateAndConflictDetectedOnFullBufferBeforeOverflow() {
        var buffer = MessageEventBufferV1(capacity: 2)
        XCTAssertEqual(buffer.insert(event(seq: 1, eventID: "evt-a")), .inserted)
        XCTAssertEqual(buffer.insert(event(seq: 2, eventID: "evt-b")), .inserted)
        XCTAssertEqual(buffer.count, 2)

        XCTAssertEqual(buffer.insert(event(seq: 1, eventID: "evt-a")), .duplicate)
        XCTAssertEqual(buffer.insert(event(seq: 1, eventID: "evt-other")), .conflict)
        XCTAssertEqual(buffer.insert(event(seq: 2, eventID: "evt-a")), .conflict)
        XCTAssertEqual(buffer.insert(event(seq: 3, eventID: "evt-c")), .overflow)
        XCTAssertEqual(buffer.sequences, [1, 2])
    }

    // MARK: - Границы seq и schema

    func testMaxSafeSequenceNeedsNoHugeAllocation() {
        var buffer = MessageEventBufferV1()
        XCTAssertEqual(buffer.insert(event(seq: Self.maxSafeSeq)), .inserted)
        XCTAssertEqual(buffer.count, 1)
        XCTAssertEqual(buffer.sequences, [Self.maxSafeSeq])
        XCTAssertEqual(buffer.pop(sequence: Self.maxSafeSeq)?.seq, Self.maxSafeSeq)
        XCTAssertTrue(buffer.sequences.isEmpty)
    }

    func testInvalidEventsAreRejectedWithoutMutation() {
        var buffer = MessageEventBufferV1()

        XCTAssertEqual(buffer.insert(event(seq: 0)), .invalid)
        XCTAssertEqual(buffer.insert(event(seq: -1)), .invalid)
        XCTAssertEqual(buffer.insert(event(seq: Self.maxSafeSeq + 1)), .invalid)
        XCTAssertEqual(buffer.insert(event(seq: 1, schemaVersion: 0)), .invalid)
        XCTAssertEqual(buffer.insert(event(seq: 1, schemaVersion: 2)), .invalid)
        XCTAssertEqual(buffer.insert(event(seq: 1, eventID: "")), .invalid)
        XCTAssertEqual(buffer.insert(event(seq: 1, eventID: "   ")), .invalid)
        XCTAssertEqual(buffer.insert(event(seq: 1, eventID: "\n\t")), .invalid)

        XCTAssertEqual(buffer.count, 0)
        XCTAssertTrue(buffer.sequences.isEmpty)
    }

    // MARK: - Копия, очистка, повторное использование

    func testCopyHasIndependentStorage() {
        var original = MessageEventBufferV1()
        XCTAssertEqual(original.insert(event(seq: 1)), .inserted)

        var copy = original
        XCTAssertEqual(copy.insert(event(seq: 2)), .inserted)
        XCTAssertEqual(copy.count, 2)
        XCTAssertEqual(original.count, 1)
        XCTAssertEqual(original.sequences, [1])

        XCTAssertEqual(original.insert(event(seq: 2)), .inserted)
        XCTAssertEqual(original.sequences, [1, 2])
    }

    func testRemoveAllResetsBufferAndAllowsReuse() {
        var buffer = MessageEventBufferV1()
        XCTAssertEqual(buffer.insert(event(seq: 1, eventID: "evt-a")), .inserted)
        XCTAssertEqual(buffer.insert(event(seq: 2, eventID: "evt-b")), .inserted)

        buffer.removeAll()
        XCTAssertEqual(buffer.count, 0)
        XCTAssertTrue(buffer.sequences.isEmpty)
        XCTAssertNil(buffer.pop(sequence: 1))

        // После сброса тот же seq и event_id снова принимаются как новые.
        XCTAssertEqual(buffer.insert(event(seq: 1, eventID: "evt-a")), .inserted)
        XCTAssertEqual(buffer.insert(event(seq: 2, eventID: "evt-b")), .inserted)
        XCTAssertEqual(buffer.sequences, [1, 2])
    }
}
