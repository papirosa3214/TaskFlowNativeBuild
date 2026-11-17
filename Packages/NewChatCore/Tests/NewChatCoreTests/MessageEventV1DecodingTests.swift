import XCTest
@testable import NewChatCore

/// Контракт конверта событий v1: только данные и проверка wire.
/// Ни редуктора, ни порядка, ни сети, ни таймеров здесь нет.
final class MessageEventV1DecodingTests: XCTestCase {
    private func decode(_ text: String, file: StaticString = #filePath, line: UInt = #line) throws -> MessageEventV1 {
        let json = try JSONValue.parse(text)
        return try XCTUnwrap(MessageEventV1(json: json), "ожидалось валидное событие", file: file, line: line)
    }

    private func decodeNil(_ text: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let json = try JSONValue.parse(text)
        XCTAssertNil(MessageEventV1(json: json), "событие должно быть отвергнуто", file: file, line: line)
    }

    // MARK: - Шесть типов

    func testDecodesAllSixEventTypes() throws {
        let start = try decode(Self.event(
            seq: "1",
            messageRevision: "1",
            type: "\"message.start\"",
            payload: "{\"message\": \(Self.message(revision: "1", eventSeq: "1", status: "streaming"))}"
        ))
        XCTAssertEqual(start.type, .messageStart)
        XCTAssertEqual(start.type.rawValue, "message.start")
        XCTAssertEqual(start.schemaVersion, 1)
        XCTAssertEqual(start.eventID, "evt-1")
        XCTAssertEqual(start.conversationID, "conv-1")
        XCTAssertEqual(start.messageID, "msg-1")
        XCTAssertEqual(start.seq, 1)
        XCTAssertEqual(start.messageRevision, 1)
        guard case let .messageStart(message) = start.payload else {
            return XCTFail("ожидался message.start")
        }
        XCTAssertEqual(message.status, .streaming)
        XCTAssertEqual(message.eventSeq, 1)

        let blockStart = try decode(Self.event(
            type: "\"block.start\"",
            payload: "{\"block\": \(Self.textBlock(status: "streaming"))}"
        ))
        XCTAssertEqual(blockStart.type, .blockStart)
        guard case let .blockStart(block) = blockStart.payload else {
            return XCTFail("ожидался block.start")
        }
        XCTAssertEqual(block.status, .streaming)
        XCTAssertEqual(block.blockID, "msg-1:text:0")

        let delta = try decode(Self.event(
            type: "\"block.delta\"",
            payload: """
            {"block_id": "msg-1:text:0", "revision": 3, "append_text": " раз",
             "render_blocks": [{"type": "doc", "chars": 3}]}
            """
        ))
        XCTAssertEqual(delta.type, .blockDelta)
        guard case let .blockDelta(deltaPayload) = delta.payload else {
            return XCTFail("ожидался block.delta")
        }
        XCTAssertEqual(deltaPayload.blockID, "msg-1:text:0")
        XCTAssertEqual(deltaPayload.revision, 3)
        XCTAssertEqual(deltaPayload.appendText, " раз")

        let blockComplete = try decode(Self.event(
            type: "\"block.complete\"",
            payload: "{\"block\": \(Self.textBlock(status: "complete"))}"
        ))
        XCTAssertEqual(blockComplete.type, .blockComplete)
        guard case let .blockComplete(completeBlock) = blockComplete.payload else {
            return XCTFail("ожидался block.complete")
        }
        XCTAssertEqual(completeBlock.status, .complete)

        let messageComplete = try decode(Self.event(
            type: "\"message.complete\"",
            payload: "{\"message\": \(Self.message(status: "complete"))}"
        ))
        XCTAssertEqual(messageComplete.type, .messageComplete)
        guard case let .messageComplete(completeMessage) = messageComplete.payload else {
            return XCTFail("ожидался message.complete")
        }
        XCTAssertEqual(completeMessage.status, .complete)

        let error = try decode(Self.event(
            type: "\"message.error\"",
            payload: """
            {"message": \(Self.message(status: "error")), "code": "provider_timeout", "retryable": true}
            """
        ))
        XCTAssertEqual(error.type, .messageError)
        guard case let .messageError(message, code, retryable) = error.payload else {
            return XCTFail("ожидался message.error")
        }
        XCTAssertEqual(message.status, .error)
        XCTAssertEqual(code, "provider_timeout")
        XCTAssertTrue(retryable)
    }

    func testEventTypeRawValuesAreDottedAndStrict() throws {
        XCTAssertEqual(MessageEventTypeV1(rawValue: "message.start"), .messageStart)
        XCTAssertEqual(MessageEventTypeV1(rawValue: "block.start"), .blockStart)
        XCTAssertEqual(MessageEventTypeV1(rawValue: "block.delta"), .blockDelta)
        XCTAssertEqual(MessageEventTypeV1(rawValue: "block.complete"), .blockComplete)
        XCTAssertEqual(MessageEventTypeV1(rawValue: "message.complete"), .messageComplete)
        XCTAssertEqual(MessageEventTypeV1(rawValue: "message.error"), .messageError)
        XCTAssertNil(MessageEventTypeV1(rawValue: "messageStart"))
        XCTAssertNil(MessageEventTypeV1(rawValue: "block_delta"))
        XCTAssertNil(MessageEventTypeV1(rawValue: "message.started"))
        XCTAssertNil(MessageEventTypeV1(rawValue: " block.delta"))
    }

    func testMessageErrorCancelledWithNonRetryableCode() throws {
        let cancelled = try decode(Self.event(
            type: "\"message.error\"",
            payload: """
            {"message": \(Self.message(status: "cancelled")), "code": "owner_cancelled", "retryable": false}
            """
        ))
        guard case let .messageError(message, code, retryable) = cancelled.payload else {
            return XCTFail("ожидался message.error")
        }
        XCTAssertEqual(message.status, .cancelled)
        XCTAssertEqual(code, "owner_cancelled")
        XCTAssertFalse(retryable)
    }

    // MARK: - block.delta

    func testBlockDeltaIgnoresRemovedRenderKey() throws {
        // Снятый `render_blocks` больше не часть block.delta: любое значение
        // лишнего ключа принимается и отбрасывается, дельта остаётся
        // приращением текста.
        let omitted = try decode(Self.event(payload: """
        {"block_id": "b-1", "revision": 1, "append_text": "x"}
        """))
        guard case let .blockDelta(withoutRender) = omitted.payload else {
            return XCTFail("ожидался block.delta")
        }
        XCTAssertEqual(withoutRender.appendText, "x")

        for render in ["[]", "null", "{}", "\"doc\"", "[1]", "[\"doc\"]", "[null]", "[true]",
                       "[{\"bad\": 1e400}]", "[{\"nested\": [{\"bad\": -1e400}]}]"] {
            let event = try decode(Self.event(payload: """
            {"block_id": "b-1", "revision": 1, "append_text": "x", "render_blocks": \(render)}
            """))
            guard case let .blockDelta(delta) = event.payload else {
                return XCTFail("ожидался block.delta: \(render)")
            }
            XCTAssertEqual(delta.appendText, "x")
            XCTAssertEqual(delta.revision, 1)
        }
    }

    func testBlockDeltaUnicodeAndEmptyAppend() throws {
        let unicode = try decode(Self.event(payload: """
        {"block_id": "b-1", "revision": 1, "append_text": "Ёж 👩‍👩‍👧 \\u0000 таб\\tи\\nстрока"}
        """))
        guard case let .blockDelta(text) = unicode.payload else {
            return XCTFail("ожидался block.delta")
        }
        XCTAssertEqual(text.appendText, "Ёж 👩‍👩‍👧 \u{0} таб\tи\nстрока")

        let empty = try decode(Self.event(payload: #"{"block_id": "b-1", "revision": 1, "append_text": ""}"#))
        guard case let .blockDelta(emptyText) = empty.payload else {
            return XCTFail("ожидался block.delta")
        }
        XCTAssertEqual(emptyText.appendText, "")
    }

    func testBlockDeltaAcceptsDuplicateAndUnknownRenderKeys() throws {
        // Даже дубли и незнакомые элементы снятого ключа больше не влияют
        // на дельту: клиент хранит только приращение текста.
        let wire = """
        {"block_id": "b-1", "revision": 2, "append_text": "x", "render_blocks": [
          {"type": "doc", "chars": 1},
          {"type": "doc", "chars": 1},
          {"type": "future_v9", "payload": {"list": [1, {"y": null}, true]}}
        ]}
        """
        let event = try decode(Self.event(payload: wire))
        guard case let .blockDelta(delta) = event.payload else {
            return XCTFail("ожидался block.delta")
        }
        XCTAssertEqual(delta, MessageBlockDeltaV1(blockID: "b-1", revision: 2, appendText: "x"))

        // Неизвестные поля самого block.delta не ломают разбор.
        let extra = try decode(Self.event(payload: """
        {"block_id": "b-1", "revision": 1, "append_text": "x", "future": {"ignored": true}}
        """))
        guard case let .blockDelta(withExtra) = extra.payload else {
            return XCTFail("ожидался block.delta")
        }
        XCTAssertEqual(withExtra.appendText, "x")
    }

    // MARK: - Единственная форма дельты

    func testBlockDeltaCarriesOnlyTextIncrement() throws {
        let payload = #"{"block_id": "b-1", "revision": 4, "append_text": "хвост", "render_blocks": [{"type": "doc"}]}"#
        let event = try decode(Self.event(payload: payload))
        guard case let .blockDelta(delta) = event.payload else {
            return XCTFail("ожидался block.delta")
        }
        // Равенство значению из ровно своих полей: готовой раскладки в
        // модели дельты нет, лишний ключ отброшен.
        XCTAssertEqual(delta, MessageBlockDeltaV1(blockID: "b-1", revision: 4, appendText: "хвост"))
    }

    // MARK: - Сверка полного payload.message с конвертом

    func testRejectsMessageIdentityAndWatermarkMismatch() throws {
        // Другой conversation_id.
        try decodeNil(Self.event(
            seq: "1", messageRevision: "1", type: "\"message.start\"",
            payload: "{\"message\": \(Self.message(conversationID: "\"conv-2\"", status: "streaming"))}"
        ))
        // Другой message_id.
        try decodeNil(Self.event(
            seq: "1", messageRevision: "1", type: "\"message.start\"",
            payload: "{\"message\": \(Self.message(messageID: "\"msg-2\"", status: "streaming"))}"
        ))
        // revision не равен message_revision.
        try decodeNil(Self.event(
            type: "\"message.complete\"",
            payload: "{\"message\": \(Self.message(revision: "3", status: "complete"))}"
        ))
        // event_seq не равен seq.
        try decodeNil(Self.event(
            type: "\"message.complete\"",
            payload: "{\"message\": \(Self.message(eventSeq: "7", status: "complete"))}"
        ))
        try decodeNil(Self.event(
            type: "\"message.error\"",
            payload: """
            {"message": \(Self.message(eventSeq: "9", status: "error")), "code": "boom", "retryable": true}
            """
        ))
        // У block-событий тех же сверок по message нет: block_id не равен ID сообщения.
        let block = try decode(Self.event(
            type: "\"block.complete\"",
            payload: "{\"block\": \(Self.textBlock(status: "complete"))}"
        ))
        guard case let .blockComplete(payloadBlock) = block.payload else {
            return XCTFail("ожидался block.complete")
        }
        XCTAssertNotEqual(payloadBlock.blockID, block.messageID)
    }

    func testIdentifiersStayUnnormalized() throws {
        let event = try decode(Self.event(
            eventID: "\" evt-1 \"",
            conversationID: "\"  conv-1  \"",
            messageID: "\"msg 1\"",
            seq: "1", messageRevision: "1",
            type: "\"message.start\"",
            payload: "{\"message\": \(Self.message(conversationID: "\"  conv-1  \"", messageID: "\"msg 1\"", revision: "1", eventSeq: "1", status: "streaming"))}"
        ))
        XCTAssertEqual(event.eventID, " evt-1 ")
        XCTAssertEqual(event.conversationID, "  conv-1  ")
        XCTAssertEqual(event.messageID, "msg 1")
    }

    // MARK: - Версия и тип

    func testRejectsUnknownSchemaVersionAndType() throws {
        try decodeNil(Self.event(schemaVersion: "2", payload: Self.validDeltaPayload))
        try decodeNil(Self.event(schemaVersion: "0", payload: Self.validDeltaPayload))
        try decodeNil(Self.event(schemaVersion: "\"1\"", payload: Self.validDeltaPayload))
        try decodeNil(Self.event(schemaVersion: "1.5", payload: Self.validDeltaPayload))
        try decodeNil(Self.event(schemaVersion: "null", payload: Self.validDeltaPayload))
        try decodeNil(Self.event(payload: Self.validDeltaPayload)
            .replacingOccurrences(of: "\"schema_version\": 1,", with: ""))

        try decodeNil(Self.event(type: "\"message.started\"", payload: Self.validDeltaPayload))
        try decodeNil(Self.event(type: "\"block.delta \"", payload: Self.validDeltaPayload))
        try decodeNil(Self.event(type: "\"Block.Delta\"", payload: Self.validDeltaPayload))
        try decodeNil(Self.event(type: "\"block-delta\"", payload: Self.validDeltaPayload))
        try decodeNil(Self.event(type: "7", payload: Self.validDeltaPayload))
        try decodeNil(Self.event(type: "null", payload: Self.validDeltaPayload))
        try decodeNil(Self.event(payload: Self.validDeltaPayload)
            .replacingOccurrences(of: "\"type\": \"block.delta\",", with: ""))
    }

    // MARK: - Статусы

    func testRejectsWrongStatuses() throws {
        // message.start требует streaming и seq=1.
        try decodeNil(Self.event(
            seq: "1", messageRevision: "1", type: "\"message.start\"",
            payload: "{\"message\": \(Self.message(status: "complete"))}"
        ))
        try decodeNil(Self.event(
            seq: "1", messageRevision: "1", type: "\"message.start\"",
            payload: "{\"message\": \(Self.message(status: "error"))}"
        ))
        // block.start/block.complete ограничены своим статусом.
        try decodeNil(Self.event(
            type: "\"block.start\"",
            payload: "{\"block\": \(Self.textBlock(status: "complete"))}"
        ))
        try decodeNil(Self.event(
            type: "\"block.complete\"",
            payload: "{\"block\": \(Self.textBlock(status: "streaming"))}"
        ))
        // message.complete требует complete.
        try decodeNil(Self.event(
            type: "\"message.complete\"",
            payload: "{\"message\": \(Self.message(status: "streaming"))}"
        ))
        // message.error требует error или cancelled.
        for status in ["complete", "streaming"] {
            try decodeNil(Self.event(
                type: "\"message.error\"",
                payload: "{\"message\": \(Self.message(status: status)), \"code\": \"boom\", \"retryable\": true}"
            ))
        }
    }

    func testRejectsMessageStartWithoutSeqOne() throws {
        // seq=2 и согласованный с ним снимок: сам тип требует seq=1.
        try decodeNil(Self.event(
            seq: "2", messageRevision: "2", type: "\"message.start\"",
            payload: "{\"message\": \(Self.message(revision: "2", eventSeq: "2", status: "streaming"))}"
        ))
    }

    // MARK: - Обязательные поля и типы

    func testRejectsMissingAndInvalidEnvelopeScalars() throws {
        let payload = Self.validDeltaPayload
        try decodeNil(Self.event(eventID: "\"\"", payload: payload))
        try decodeNil(Self.event(eventID: "\"  \"", payload: payload))
        try decodeNil(Self.event(eventID: "null", payload: payload))
        try decodeNil(Self.event(eventID: "17", payload: payload))
        try decodeNil(Self.event(eventID: "true", payload: payload))
        try decodeNil(Self.event(conversationID: "\"\\t\"", payload: payload))
        try decodeNil(Self.event(messageID: "null", payload: payload))
        try decodeNil(Self.event(messageID: "[]", payload: payload))
        try decodeNil(Self.event(seq: "0", payload: payload))
        try decodeNil(Self.event(seq: "-1", payload: payload))
        try decodeNil(Self.event(seq: "1.5", payload: payload))
        try decodeNil(Self.event(seq: "1e400", payload: payload))
        try decodeNil(Self.event(seq: "\"1\"", payload: payload))
        try decodeNil(Self.event(seq: "9007199254740992", payload: payload))
        try decodeNil(Self.event(messageRevision: "0", payload: payload))
        try decodeNil(Self.event(messageRevision: "2.5", payload: payload))
        try decodeNil(Self.event(messageRevision: "null", payload: payload))
        try decodeNil(Self.event(messageRevision: "9007199254740992", payload: payload))

        // Отсутствие любого поля конверта — отказ, а не подстановка.
        let base = Self.event(payload: payload)
        for field in ["\"event_id\"", "\"conversation_id\"", "\"message_id\"", "\"seq\"", "\"message_revision\""] {
            let stripped = base.replacingOccurrences(
                of: "\(field): \(Self.envelopeValue(for: field)),",
                with: ""
            )
            try decodeNil(stripped)
        }
        try decodeNil(Self.event(payload: payload)
            .replacingOccurrences(of: "\"payload\":", with: "\"payload_extra\":"))
    }

    func testAcceptsMaxJSSafeSeqAndRevision() throws {
        let max = "9007199254740991"
        let event = try decode(Self.event(
            seq: max,
            messageRevision: max,
            type: "\"block.delta\"",
            payload: "{\"block_id\": \"b-1\", \"revision\": 1, \"append_text\": \"x\"}"
        ))
        XCTAssertEqual(event.seq, 9_007_199_254_740_991)
        XCTAssertEqual(event.messageRevision, 9_007_199_254_740_991)

        let delta = try decode(Self.event(payload: #"{"block_id": "b-1", "revision": 9007199254740991, "append_text": "x"}"#))
        guard case let .blockDelta(payloadDelta) = delta.payload else {
            return XCTFail("ожидался block.delta")
        }
        XCTAssertEqual(payloadDelta.revision, 9_007_199_254_740_991)
    }

    func testRejectsMissingAndInvalidPayloadFields() throws {
        // Пустой/чужой payload для каждого типа.
        for type in ["\"message.start\"", "\"block.start\"", "\"block.delta\"", "\"block.complete\"", "\"message.complete\"", "\"message.error\""] {
            try decodeNil(Self.event(type: type, payload: "{}"))
        }
        try decodeNil(Self.event(payload: "null"))
        try decodeNil(Self.event(payload: "[]"))
        try decodeNil(Self.event(payload: "\"payload\""))

        // block.delta: block_id, revision, append_text обязательны.
        try decodeNil(Self.event(payload: #"{"revision": 1, "append_text": "x"}"#))
        try decodeNil(Self.event(payload: #"{"block_id": "", "revision": 1, "append_text": "x"}"#))
        try decodeNil(Self.event(payload: #"{"block_id": "  ", "revision": 1, "append_text": "x"}"#))
        try decodeNil(Self.event(payload: #"{"block_id": 7, "revision": 1, "append_text": "x"}"#))
        try decodeNil(Self.event(payload: #"{"block_id": "b-1", "revision": 0, "append_text": "x"}"#))
        try decodeNil(Self.event(payload: #"{"block_id": "b-1", "revision": 1.5, "append_text": "x"}"#))
        try decodeNil(Self.event(payload: #"{"block_id": "b-1", "revision": 1e400, "append_text": "x"}"#))
        try decodeNil(Self.event(payload: #"{"block_id": "b-1", "revision": 1}"#))
        try decodeNil(Self.event(payload: #"{"block_id": "b-1", "revision": 1, "append_text": null}"#))
        try decodeNil(Self.event(payload: #"{"block_id": "b-1", "revision": 1, "append_text": 5}"#))

        // block.* требует объект блока.
        try decodeNil(Self.event(type: "\"block.start\"", payload: #"{"block": null}"#))
        try decodeNil(Self.event(type: "\"block.start\"", payload: #"{"block": "text"}"#))
        try decodeNil(Self.event(type: "\"block.complete\"", payload: #"{"block": []}"#))

        // message.error: code непробельный, retryable — bool.
        let errorMessage = Self.message(status: "error")
        try decodeNil(Self.event(type: "\"message.error\"", payload: #"{"message": \#(errorMessage), "retryable": true}"#))
        try decodeNil(Self.event(type: "\"message.error\"", payload: "{\"message\": \(errorMessage), \"code\": \"  \", \"retryable\": true}"))
        try decodeNil(Self.event(type: "\"message.error\"", payload: "{\"message\": \(errorMessage), \"code\": 17, \"retryable\": true}"))
        try decodeNil(Self.event(type: "\"message.error\"", payload: "{\"message\": \(errorMessage), \"code\": \"boom\"}"))
        try decodeNil(Self.event(type: "\"message.error\"", payload: "{\"message\": \(errorMessage), \"code\": \"boom\", \"retryable\": \"true\"}"))
        try decodeNil(Self.event(type: "\"message.error\"", payload: "{\"message\": \(errorMessage), \"code\": \"boom\", \"retryable\": 1}"))
    }

    func testIgnoresExtraFieldsEverywhere() throws {
        let event = try decode("""
        {
          "schema_version": 1,
          "event_id": "evt-9",
          "conversation_id": "conv-1",
          "message_id": "msg-1",
          "seq": 2,
          "message_revision": 2,
          "type": "block.delta",
          "payload": {
            "block_id": "b-1",
            "revision": 2,
            "append_text": "x",
            "future_delta_field": {"ignored": [1, 2]}
          },
          "future_envelope_field": "ignored"
        }
        """)
        XCTAssertEqual(event.eventID, "evt-9")
        guard case let .blockDelta(delta) = event.payload else {
            return XCTFail("ожидался block.delta")
        }
        XCTAssertEqual(delta.appendText, "x")

        let complete = try decode(Self.event(
            type: "\"message.complete\"",
            payload: "{\"message\": \(Self.message(status: "complete")), \"future\": true}"
        ))
        guard case let .messageComplete(message) = complete.payload else {
            return XCTFail("ожидался message.complete")
        }
        XCTAssertEqual(message.status, .complete)
    }

    func testPayloadsAreEquatableAndSendable() throws {
        let first = try decode(Self.event(payload: Self.validDeltaPayload))
        let second = try decode(Self.event(payload: Self.validDeltaPayload))
        XCTAssertEqual(first, second)
        XCTAssertEqual(first.payload, second.payload)

        let different = try decode(Self.event(payload: #"{"block_id": "b-1", "revision": 1, "append_text": "y"}"#))
        XCTAssertNotEqual(first, different)

        func requireSendable<T: Sendable>(_ value: T) -> T { value }
        XCTAssertEqual(requireSendable(first.type), .blockDelta)
        let _: any Sendable = first.payload
    }

    // MARK: - Создание типизированных данных

    func testDesignatedInitBuildsTypedEvent() throws {
        let message = try XCTUnwrap(ChatMessageV1(json: try JSONValue.parse(Self.message(status: "streaming"))))
        let event = MessageEventV1(
            eventID: "evt-1",
            conversationID: "conv-1",
            messageID: "msg-1",
            seq: 1,
            messageRevision: 1,
            type: .messageStart,
            payload: .messageStart(message)
        )
        XCTAssertEqual(event.schemaVersion, 1)
        XCTAssertEqual(event.seq, 1)
        XCTAssertEqual(event.messageRevision, 1)
        XCTAssertEqual(event.payload, .messageStart(message))
    }

    // MARK: - Фикстуры

    private static let validDeltaPayload = #"{"block_id": "b-1", "revision": 1, "append_text": "x"}"#

    private static func envelopeValue(for field: String) -> String {
        switch field {
        case "\"event_id\"": "\"evt-1\""
        case "\"conversation_id\"": "\"conv-1\""
        case "\"message_id\"": "\"msg-1\""
        case "\"seq\"": "2"
        default: "2"
        }
    }

    private static func event(
        schemaVersion: String = "1",
        eventID: String = "\"evt-1\"",
        conversationID: String = "\"conv-1\"",
        messageID: String = "\"msg-1\"",
        seq: String = "2",
        messageRevision: String = "2",
        type: String = "\"block.delta\"",
        payload: String
    ) -> String {
        """
        {
          "schema_version": \(schemaVersion),
          "event_id": \(eventID),
          "conversation_id": \(conversationID),
          "message_id": \(messageID),
          "seq": \(seq),
          "message_revision": \(messageRevision),
          "type": \(type),
          "payload": \(payload)
        }
        """
    }

    private static func message(
        conversationID: String = "\"conv-1\"",
        messageID: String = "\"msg-1\"",
        revision: String = "2",
        eventSeq: String = "2",
        role: String = "assistant",
        status: String = "streaming",
        originKind: String = "assistant",
        blocks: String? = nil
    ) -> String {
        let blockJSON = blocks ?? "[\(textBlock(status: status == "complete" ? "complete" : "streaming"))]"
        return """
        {
          "schema_version": 1,
          "conversation_id": \(conversationID),
          "message_id": \(messageID),
          "revision": \(revision),
          "event_seq": \(eventSeq),
          "role": "\(role)",
          "status": "\(status)",
          "origin": {"kind": "\(originKind)", "run_id": null, "input_message_id": null},
          "blocks": \(blockJSON)
        }
        """
    }

    private static func textBlock(
        status: String,
        content: String = "\"Привет\"",
        renderBlocks: String? = nil
    ) -> String {
        let render = renderBlocks.map { ", \"render_blocks\": \($0)" } ?? ""
        return """
        {"block_id": "msg-1:text:0", "type": "text", "revision": 1, "status": "\(status)",
         "format": "markdown", "content": \(content)\(render)}
        """
    }
    func testEventSupportsExistingJSONValueDecodableContract() throws {
        func decode<T: JSONValueDecodable>(_ type: T.Type, from json: JSONValue) -> T? {
            T(json: json)
        }
        let json = try JSONValue.parse(Self.event(type: "\"block.delta\"", payload: "{\"block_id\":\"b\",\"revision\":1,\"append_text\":\"hi\"}"))
        XCTAssertNotNil(decode(MessageEventV1.self, from: json))
    }

    /// Generated by the real server makeMessageEvent at 32ba5ff5; same bytes, no Swift-side replica.
    func testDecodesCurrentServerProducedEvents() throws {
        let wire = #"""
        [
          {
            "schema_version": 1,
            "event_id": "fixture-server-fixture-1",
            "conversation_id": "fixture-conversation",
            "message_id": "server-fixture",
            "seq": 1,
            "message_revision": 1,
            "type": "message.start",
            "payload": {
              "message": {
                "schema_version": 1,
                "conversation_id": "fixture-conversation",
                "message_id": "server-fixture",
                "revision": 1,
                "event_seq": 1,
                "role": "assistant",
                "status": "streaming",
                "origin": {
                  "kind": "assistant",
                  "run_id": "fixture-run",
                  "input_message_id": "fixture-input"
                },
                "blocks": []
              }
            }
          },
          {
            "schema_version": 1,
            "event_id": "fixture-server-fixture-2",
            "conversation_id": "fixture-conversation",
            "message_id": "server-fixture",
            "seq": 2,
            "message_revision": 2,
            "type": "block.start",
            "payload": {
              "block": {
                "block_id": "block-1",
                "revision": 2,
                "status": "streaming",
                "type": "text",
                "format": "markdown",
                "content": "",
                "render_blocks": []
              }
            }
          },
          {
            "schema_version": 1,
            "event_id": "fixture-server-fixture-3",
            "conversation_id": "fixture-conversation",
            "message_id": "server-fixture",
            "seq": 3,
            "message_revision": 3,
            "type": "block.delta",
            "payload": {
              "block_id": "block-1",
              "revision": 2,
              "append_text": "## Заголовок\n\nПроверка 👋",
              "render_blocks": [
                {
                  "type": "doc",
                  "doc": {
                    "type": "doc",
                    "content": [
                      {
                        "type": "heading",
                        "attrs": {
                          "level": 2
                        },
                        "content": [
                          {
                            "type": "text",
                            "text": "Заголовок"
                          }
                        ]
                      },
                      {
                        "type": "paragraph",
                        "content": [
                          {
                            "type": "text",
                            "text": "Проверка 👋"
                          }
                        ]
                      }
                    ]
                  },
                  "chars": 26
                }
              ]
            }
          },
          {
            "schema_version": 1,
            "event_id": "fixture-server-fixture-4",
            "conversation_id": "fixture-conversation",
            "message_id": "server-fixture",
            "seq": 4,
            "message_revision": 4,
            "type": "block.delta",
            "payload": {
              "block_id": "block-1",
              "revision": 2,
              "append_text": "!"
            }
          },
          {
            "schema_version": 1,
            "event_id": "fixture-server-fixture-5",
            "conversation_id": "fixture-conversation",
            "message_id": "server-fixture",
            "seq": 5,
            "message_revision": 5,
            "type": "block.complete",
            "payload": {
              "block": {
                "block_id": "block-1",
                "revision": 2,
                "status": "complete",
                "type": "text",
                "format": "markdown",
                "content": "## Заголовок\n\nПроверка 👋!",
                "render_blocks": [
                  {
                    "type": "doc",
                    "doc": {
                      "type": "doc",
                      "content": [
                        {
                          "type": "heading",
                          "attrs": {
                            "level": 2
                          },
                          "content": [
                            {
                              "type": "text",
                              "text": "Заголовок"
                            }
                          ]
                        },
                        {
                          "type": "paragraph",
                          "content": [
                            {
                              "type": "text",
                              "text": "Проверка 👋!"
                            }
                          ]
                        }
                      ]
                    },
                    "chars": 27
                  }
                ]
              }
            }
          },
          {
            "schema_version": 1,
            "event_id": "fixture-server-fixture-6",
            "conversation_id": "fixture-conversation",
            "message_id": "server-fixture",
            "seq": 6,
            "message_revision": 6,
            "type": "message.complete",
            "payload": {
              "message": {
                "schema_version": 1,
                "conversation_id": "fixture-conversation",
                "message_id": "server-fixture",
                "revision": 6,
                "event_seq": 6,
                "role": "assistant",
                "status": "complete",
                "origin": {
                  "kind": "assistant",
                  "run_id": "fixture-run",
                  "input_message_id": "fixture-input"
                },
                "blocks": [
                  {
                    "block_id": "block-1",
                    "revision": 2,
                    "status": "complete",
                    "type": "text",
                    "format": "markdown",
                    "content": "## Заголовок\n\nПроверка 👋!",
                    "render_blocks": [
                      {
                        "type": "doc",
                        "doc": {
                          "type": "doc",
                          "content": [
                            {
                              "type": "heading",
                              "attrs": {
                                "level": 2
                              },
                              "content": [
                                {
                                  "type": "text",
                                  "text": "Заголовок"
                                }
                              ]
                            },
                            {
                              "type": "paragraph",
                              "content": [
                                {
                                  "type": "text",
                                  "text": "Проверка 👋!"
                                }
                              ]
                            }
                          ]
                        },
                        "chars": 27
                      }
                    ]
                  }
                ]
              }
            }
          },
          {
            "schema_version": 1,
            "event_id": "fixture-error-fixture-7",
            "conversation_id": "fixture-conversation",
            "message_id": "error-fixture",
            "seq": 7,
            "message_revision": 7,
            "type": "message.error",
            "payload": {
              "message": {
                "schema_version": 1,
                "conversation_id": "fixture-conversation",
                "message_id": "error-fixture",
                "revision": 7,
                "event_seq": 7,
                "role": "assistant",
                "status": "error",
                "origin": {
                  "kind": "assistant",
                  "run_id": "fixture-run",
                  "input_message_id": "fixture-input"
                },
                "blocks": []
              },
              "code": "provider_error",
              "retryable": true
            }
          },
          {
            "schema_version": 1,
            "event_id": "fixture-cancel-fixture-8",
            "conversation_id": "fixture-conversation",
            "message_id": "cancel-fixture",
            "seq": 8,
            "message_revision": 8,
            "type": "message.error",
            "payload": {
              "message": {
                "schema_version": 1,
                "conversation_id": "fixture-conversation",
                "message_id": "cancel-fixture",
                "revision": 8,
                "event_seq": 8,
                "role": "assistant",
                "status": "cancelled",
                "origin": {
                  "kind": "assistant",
                  "run_id": "fixture-run",
                  "input_message_id": "fixture-input"
                },
                "blocks": []
              },
              "code": "owner_stopped",
              "retryable": false
            }
          },
          {
            "schema_version": 1,
            "event_id": "fixture-typed-fixture-9",
            "conversation_id": "fixture-conversation",
            "message_id": "typed-fixture",
            "seq": 9,
            "message_revision": 9,
            "type": "block.start",
            "payload": {
              "block": {
                "block_id": "typed",
                "revision": 1,
                "status": "streaming",
                "type": "future-chart",
                "data": {
                  "series": [
                    1,
                    2,
                    3
                  ],
                  "meta": {
                    "keep": true
                  }
                }
              }
            }
          },
          {
            "schema_version": 1,
            "event_id": "fixture-typed-fixture-10",
            "conversation_id": "fixture-conversation",
            "message_id": "typed-fixture",
            "seq": 10,
            "message_revision": 10,
            "type": "block.complete",
            "payload": {
              "block": {
                "block_id": "typed",
                "revision": 1,
                "status": "complete",
                "type": "future-chart",
                "data": {
                  "series": [
                    1,
                    2,
                    3
                  ],
                  "meta": {
                    "keep": true
                  }
                }
              }
            }
          }
        ]
        """#
        let values = try XCTUnwrap(JSONValue.parse(wire).arrayValue)
        let decoded = try values.map { try XCTUnwrap(MessageEventV1(json: $0)) }
        XCTAssertEqual(decoded.map(\.type), [.messageStart, .blockStart, .blockDelta, .blockDelta,
            .blockComplete, .messageComplete, .messageError, .messageError, .blockStart, .blockComplete])
        XCTAssertEqual(decoded.map(\.seq), Array(1...10))
        XCTAssertEqual(decoded.map(\.messageRevision), Array(1...10))
        guard case .blockDelta(let withRender) = decoded[2].payload,
              case .blockDelta(let withoutRender) = decoded[3].payload,
              case .messageComplete(let final) = decoded[5].payload,
              case .messageError(let cancelled, _, let retryable) = decoded[7].payload,
              case .blockComplete(let unknown) = decoded[9].payload else {
            return XCTFail("typed server payloads must retain their kinds")
        }
        // Дельты с серверной разметкой и без неё читаются одинаково:
        // хранится только приращение текста.
        XCTAssertEqual(withRender.blockID, withoutRender.blockID)
        XCTAssertEqual(withoutRender.appendText, "!")
        XCTAssertEqual(final.blocks[0].content, "## Заголовок\n\nПроверка 👋!")
        XCTAssertEqual(cancelled.status, .cancelled)
        XCTAssertFalse(retryable)
        XCTAssertEqual(unknown.type, "future-chart")
        XCTAssertEqual(unknown.data?["series"]?.arrayValue?.count, 3)
    }

}
