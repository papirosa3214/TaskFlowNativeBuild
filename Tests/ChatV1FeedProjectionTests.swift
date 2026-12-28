import Foundation
import NewChatCore
import Observation
import XCTest
#if canImport(TaskFlow)
@testable import TaskFlow
#endif

/// Дельта одной строки ленты v1 не пересобирает окно и не будит соседей.
///
/// Проверяется настоящий `ChatV1FeedProjection` на реальном Observation:
/// три строки, меняется payload одной — decoder только для неё, объекты
/// `===`, членство родителя не стреляет, изменённая строка стреляет, сосед
/// нет. Добавление/удаление меняет членство. Черновик → сохранённая строка
/// с тем же `messageID` обновляет существующий объект.
///
/// Запуск — стендом `Tools/test_chatv1_feed_projection.py` на маке: без
/// симулятора и Xcode, production-хелпер, без копии алгоритма в стенде.
@MainActor
final class ChatV1FeedProjectionTests: XCTestCase {
    private let chatID = "chat-iso"
    private let roleID = "role-1"

    private final class Probe: @unchecked Sendable {
        var decodedIDs: [String] = []
        var checklistIDs: [String] = []
        var parent = false
        var changed = false
        var neighbor = false
        var working = false
        var quickReplyBuilds = 0
    }

    private func decoding(_ probe: Probe) -> ChatV1FeedDecoding {
        ChatV1FeedDecoding(
            messages: { rows, chatID, roles in
                probe.decodedIDs.append(contentsOf: rows.map(\.id))
                return ChatV1Feed.messages(from: rows, chatID: chatID, roleMemberIDs: roles)
            },
            author: ChatV1MessageAuthor.decode(from:),
            checklistState: ChatV1HistoryLoading.checklistState(fromStoredPayload:),
            quickReplies: { messages, ownerID in
                probe.quickReplyBuilds += 1
                return ChatQuickReplyPolicy.repliesByMessage(in: messages, ownerID: ownerID)
            }
        )
    }

    private func feed(_ probe: Probe) -> ChatV1FeedProjection {
        ChatV1FeedProjection(decoding: decoding(probe))
    }

    private func apply(
        _ feed: ChatV1FeedProjection,
        _ snapshot: [LocalStore.FeedRow],
        probe: Probe
    ) {
        feed.apply(snapshot, chatID: chatID, roleMemberIDs: [roleID]) { id, _ in
            probe.checklistIDs.append(id)
        }
    }

    private func saved(
        id: String,
        text: String,
        sequence: Int,
        from: String = "owner-1",
        name: String = "Максим",
        checklist: String = "[]",
        attachments: String? = nil,
        blocks: String? = nil,
        question: String? = nil,
        quickReplies: String? = nil
    ) -> LocalStore.FeedRow {
        let escaped = text
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let block = "{\"block_id\":\"\(id):text:0\",\"type\":\"text\",\"format\":\"markdown\","
            + "\"revision\":1,\"status\":\"complete\",\"content\":\"\(escaped)\"}"
        let blocksJSON = blocks ?? "[\(block)]"
        let attachmentsJSON = attachments.map { ",\"attachments\":\($0)" } ?? ""
        let questionJSON = question.map { ",\"question\":\($0)" } ?? ""
        let repliesJSON = quickReplies.map { ",\"quick_replies\":\($0)" } ?? ""
        let json = "{\"id\":\"\(id)\",\"chat_id\":\"\(chatID)\",\"from_user_id\":\"\(from)\","
            + "\"from_user_name\":\"\(name)\",\"kind\":\"assistant\",\"text\":\"\(escaped)\","
            + "\"is_session_marker\":false,\"sequence\":\(sequence)\(questionJSON)\(repliesJSON)\(attachmentsJSON),"
            + "\"blocks_v1\":\(blocksJSON),\"checklist_state\":\(checklist)}"
        return LocalStore.FeedRow(id: id, sequence: sequence, payload: Data(json.utf8), isDraft: false)
    }

    private func draft(
        id: String,
        text: String,
        status: MessageStatusV1 = .streaming
    ) -> LocalStore.FeedRow {
        let message = ChatMessageV1(
            conversationID: chatID,
            messageID: id,
            revision: 1,
            eventSeq: 1,
            role: .assistant,
            status: status,
            origin: MessageOriginV1(kind: .assistant, runID: nil, inputMessageID: nil),
            blocks: [
                MessageBlockV1(
                    blockID: "blk-1",
                    revision: 1,
                    status: status == .streaming ? .streaming : .complete,
                    text: text
                )
            ]
        )
        return LocalStore.FeedRow(
            id: id,
            sequence: Int.max,
            payload: message.jsonData,
            isDraft: true
        )
    }

    private func ids(_ feed: ChatV1FeedProjection) -> [String] {
        feed.rows.map(\.messageID)
    }

    private func objectIDs(_ feed: ChatV1FeedProjection) -> [ObjectIdentifier] {
        feed.rows.map { ObjectIdentifier($0) }
    }

    /// Три строки, меняется payload средней: decoder только для неё,
    /// объекты и членство ForEach те же, Observation родителя и соседа молчат,
    /// изменённая строка стреляет. Чек-лист — только эта сохранённая строка.
    func testPayloadChangeIsolatesOneRowFromFeedAndScreen() {
        let probe = Probe()
        let feed = feed(probe)
        let first = saved(id: "m-1", text: "Раз", sequence: 1)
        let second = saved(id: "m-2", text: "Два", sequence: 2)
        let third = saved(id: "m-3", text: "Три", sequence: 3)
        apply(feed, [first, second, third], probe: probe)

        XCTAssertEqual(ids(feed), ["m-1", "m-2", "m-3"])
        XCTAssertEqual(Set(probe.decodedIDs), ["m-1", "m-2", "m-3"])
        XCTAssertEqual(probe.checklistIDs, ["m-1", "m-2", "m-3"])
        let beforeObjects = objectIDs(feed)
        XCTAssertEqual(feed.rows[1].message.blocks.first?.content, "Два")

        probe.decodedIDs = []
        probe.checklistIDs = []
        let changedRow = feed.rows[1]
        let neighborRow = feed.rows[0]
        withObservationTracking {
            _ = feed.rows.map { ObjectIdentifier($0) }
        } onChange: {
            probe.parent = true
        }
        withObservationTracking {
            _ = changedRow.message
            _ = changedRow.author
        } onChange: {
            probe.changed = true
        }
        withObservationTracking {
            _ = neighborRow.message
            _ = neighborRow.author
        } onChange: {
            probe.neighbor = true
        }

        let secondChanged = saved(id: "m-2", text: "Два!", sequence: 2)
        apply(feed, [first, secondChanged, third], probe: probe)

        XCTAssertEqual(probe.decodedIDs, ["m-2"], "неизменные строки повторно не декодируются")
        XCTAssertEqual(probe.checklistIDs, ["m-2"], "чеклист только у изменившейся сохранённой строки")
        XCTAssertEqual(ids(feed), ["m-1", "m-2", "m-3"], "членство ForEach не меняется")
        XCTAssertEqual(objectIDs(feed), beforeObjects, "объекты строк остаются ===")
        XCTAssertTrue(feed.rows[1] === changedRow)
        XCTAssertTrue(feed.rows[0] === neighborRow)
        XCTAssertEqual(feed.rows[1].message.blocks.first?.content, "Два!")
        XCTAssertFalse(probe.parent, "родитель не подписан на содержимое строки")
        XCTAssertTrue(probe.changed, "изменённая строка видит свой message")
        XCTAssertFalse(probe.neighbor, "соседнюю строку дельта не будит")
    }

    /// Добавление и удаление меняют членство списка; объекты оставшихся
    /// строк те же.
    func testAddAndRemoveChangeMembershipOnly() {
        let probe = Probe()
        let feed = feed(probe)
        let first = saved(id: "m-1", text: "Раз", sequence: 1)
        let second = saved(id: "m-2", text: "Два", sequence: 2)
        apply(feed, [first, second], probe: probe)
        let kept = feed.rows[0]
        probe.decodedIDs = []
        withObservationTracking {
            _ = feed.rows.map(\.messageID)
        } onChange: {
            probe.parent = true
        }

        let third = saved(id: "m-3", text: "Три", sequence: 3)
        apply(feed, [first, second, third], probe: probe)
        XCTAssertTrue(probe.parent, "добавление меняет членство")
        XCTAssertEqual(ids(feed), ["m-1", "m-2", "m-3"])
        XCTAssertTrue(feed.rows[0] === kept)
        XCTAssertEqual(probe.decodedIDs, ["m-3"])

        probe.parent = false
        probe.decodedIDs = []
        withObservationTracking {
            _ = feed.rows.map(\.messageID)
        } onChange: {
            probe.parent = true
        }
        apply(feed, [second, third], probe: probe)
        XCTAssertTrue(probe.parent, "удаление меняет членство")
        XCTAssertEqual(ids(feed), ["m-2", "m-3"])
        XCTAssertEqual(probe.decodedIDs, [])
        XCTAssertTrue(feed.rows.contains { $0 === kept } == false)
    }

    /// Черновик и сохранённая строка с одним `messageID` — тот же объект:
    /// переход обновляет `message`/`author`, членство не меняется.
    func testDraftBecomingSavedUpdatesExistingRow() {
        let probe = Probe()
        let feed = feed(probe)
        let question = saved(id: "m-q", text: "Вопрос", sequence: 1)
        let live = draft(id: "m-a", text: "Жив")
        apply(feed, [question, live], probe: probe)
        XCTAssertEqual(ids(feed), ["m-q", "m-a"])
        XCTAssertNil(feed.rows[1].author)
        XCTAssertTrue(feed.isWorking)
        let liveObject = feed.rows[1]
        let before = objectIDs(feed)
        probe.decodedIDs = []
        probe.checklistIDs = []
        probe.parent = false
        withObservationTracking {
            _ = feed.rows.map { ObjectIdentifier($0) }
        } onChange: {
            probe.parent = true
        }
        withObservationTracking {
            _ = liveObject.message
            _ = liveObject.author
        } onChange: {
            probe.changed = true
        }

        let savedAnswer = saved(id: "m-a", text: "Ответ целиком", sequence: 2)
        apply(feed, [question, savedAnswer], probe: probe)

        XCTAssertEqual(ids(feed), ["m-q", "m-a"])
        XCTAssertEqual(objectIDs(feed), before)
        XCTAssertTrue(feed.rows[1] === liveObject)
        XCTAssertEqual(feed.rows[1].message.blocks.first?.content, "Ответ целиком")
        XCTAssertEqual(feed.rows[1].author?.userID, "owner-1")
        XCTAssertEqual(probe.decodedIDs, ["m-a"])
        XCTAssertEqual(probe.checklistIDs, ["m-a"])
        XCTAssertFalse(probe.parent)
        XCTAssertTrue(probe.changed)
        XCTAssertFalse(feed.isWorking)
    }

    /// Текстовый chunk живого хода не трогает `isWorking`; закрытие хода —
    /// трогает. Членство списка при chunk не меняется.
    func testWorkingFlagIgnoresTextChunk() {
        let probe = Probe()
        let feed = feed(probe)
        let question = saved(id: "m-q", text: "Вопрос", sequence: 1)
        apply(feed, [question, draft(id: "m-a", text: "Ж")], probe: probe)
        XCTAssertTrue(feed.isWorking)
        let liveObject = feed.rows[1]
        withObservationTracking {
            _ = feed.isWorking
        } onChange: {
            probe.working = true
        }
        withObservationTracking {
            _ = feed.rows.map { ObjectIdentifier($0) }
        } onChange: {
            probe.parent = true
        }

        apply(feed, [question, draft(id: "m-a", text: "Живой текст")], probe: probe)
        XCTAssertTrue(feed.isWorking)
        XCTAssertFalse(probe.working, "chunk не меняет isWorking")
        XCTAssertFalse(probe.parent)
        XCTAssertTrue(feed.rows[1] === liveObject)
        XCTAssertEqual(feed.rows[1].message.blocks.first?.content, "Живой текст")

        withObservationTracking {
            _ = feed.isWorking
        } onChange: {
            probe.changed = true
        }
        apply(feed, [question, draft(id: "m-a", text: "Живой текст.", status: .complete)], probe: probe)
        XCTAssertFalse(feed.isWorking)
        XCTAssertTrue(probe.changed, "streaming→terminal обновляет isWorking")
        XCTAssertTrue(feed.rows[1] === liveObject)
    }

    // MARK: - Вложения сохранённой строки

    private let twoAttachments = "[{\"id\":\"a-2\",\"file_name\":\"doc.pdf\",\"mime\":\"application/pdf\",\"size\":42},"
        + "{\"id\":\"a-1\",\"file_name\":\"photo.jpg\",\"mime\":\"image/jpeg\"}]"

    /// Строка только из вложений (`blocks_v1: []`) остаётся строкой, поля и
    /// порядок серверного массива сохраняются как есть.
    func testSavedAttachmentsOnlyRowShowsOrderAndFields() {
        let probe = Probe()
        let feed = feed(probe)
        let row = saved(id: "m-a", text: "", sequence: 1,
                        attachments: twoAttachments, blocks: "[]")
        apply(feed, [row], probe: probe)

        XCTAssertEqual(ids(feed), ["m-a"], "строка без блоков, но с вложениями — строка")
        XCTAssertEqual(feed.rows[0].message.blocks.count, 0)
        XCTAssertEqual(feed.rows[0].attachments.map(\.id), ["a-2", "a-1"],
                       "порядок серверного массива не пересортировывается")
        XCTAssertEqual(feed.rows[0].attachments.map(\.fileName), ["doc.pdf", "photo.jpg"])
        XCTAssertEqual(feed.rows[0].attachments.map(\.mime), ["application/pdf", "image/jpeg"])
        XCTAssertEqual(feed.rows[0].attachments.first?.size, 42)
    }

    /// Отсутствие ключа, `null` и `[]` — одинаково пустой список; неверное
    /// поле тоже не отбрасывает строку.
    func testAttachmentMetadataAbsentNullAndEmptyAreEmpty() {
        let absent = Data("{\"id\":\"m-1\"}".utf8)
        let null = Data("{\"id\":\"m-1\",\"attachments\":null}".utf8)
        let empty = Data("{\"id\":\"m-1\",\"attachments\":[]}".utf8)
        let wrong = Data("{\"id\":\"m-1\",\"attachments\":\"нет\"}".utf8)
        XCTAssertTrue(ChatV1MessageAttachmentMetadata.decode(from: absent).isEmpty)
        XCTAssertTrue(ChatV1MessageAttachmentMetadata.decode(from: null).isEmpty)
        XCTAssertTrue(ChatV1MessageAttachmentMetadata.decode(from: empty).isEmpty)
        XCTAssertTrue(ChatV1MessageAttachmentMetadata.decode(from: wrong).isEmpty)
        let decoded = ChatV1MessageAttachmentMetadata.decode(
            from: Data("{\"attachments\":\(twoAttachments)}".utf8)
        )
        XCTAssertEqual(decoded.attachments.map(\.id), ["a-2", "a-1"])
    }

    /// Меняются только вложения: тот же объект строки, членство и сосед не
    /// будятся, `message` не меняется.
    func testAttachmentsOnlyChangeUpdatesSameRowWithoutMembershipOrNeighbors() {
        let probe = Probe()
        let feed = feed(probe)
        let first = saved(id: "m-1", text: "Раз", sequence: 1)
        let second = saved(id: "m-2", text: "Два", sequence: 2)
        let third = saved(id: "m-3", text: "Три", sequence: 3)
        apply(feed, [first, second, third], probe: probe)

        let beforeObjects = objectIDs(feed)
        let changedRow = feed.rows[1]
        let neighborRow = feed.rows[0]
        let beforeMessage = changedRow.message
        let beforeAttachments = changedRow.attachments
        XCTAssertEqual(beforeAttachments, [], "у прежней строки вложений нет")
        probe.decodedIDs = []
        probe.parent = false
        probe.changed = false
        probe.neighbor = false
        withObservationTracking {
            _ = feed.rows.map { ObjectIdentifier($0) }
        } onChange: {
            probe.parent = true
        }
        withObservationTracking {
            _ = changedRow.message
            _ = changedRow.attachments
        } onChange: {
            probe.changed = true
        }
        withObservationTracking {
            _ = neighborRow.message
            _ = neighborRow.attachments
        } onChange: {
            probe.neighbor = true
        }

        let secondWithFile = saved(id: "m-2", text: "Два", sequence: 2,
                                   attachments: twoAttachments)
        apply(feed, [first, secondWithFile, third], probe: probe)

        XCTAssertEqual(probe.decodedIDs, ["m-2"], "неизменные строки не декодируются")
        XCTAssertTrue(feed.rows[1] === changedRow, "объект строки остаётся тем же")
        XCTAssertEqual(objectIDs(feed), beforeObjects, "членство ForEach не меняется")
        XCTAssertEqual(feed.rows[1].message, beforeMessage, "текст строки не изменился")
        XCTAssertEqual(feed.rows[1].attachments.map(\.id), ["a-2", "a-1"])
        XCTAssertFalse(probe.parent, "родитель не подписан на вложения строки")
        XCTAssertTrue(probe.changed, "изменённая строка видит свои вложения")
        XCTAssertFalse(probe.neighbor, "соседнюю строку вложения не будят")
    }

    /// Голосовое вложение читается как голосовое: декодер не переписывает
    /// имя и MIME в обычный файл — маскировки нет, отбор делает вид.
    func testVoiceAttachmentIsPreservedAsVoiceMetadata() {
        let probe = Probe()
        let feed = feed(probe)
        let voice = "[{\"id\":\"v-1\",\"file_name\":\"voice.m4a\",\"mime\":\"audio/mp4\"},"
            + "{\"id\":\"v-2\",\"file_name\":\"voice2.m4a\",\"mime\":\"application/octet-stream\"}]"
        apply(feed, [saved(id: "m-v", text: "", sequence: 1, attachments: voice, blocks: "[]")],
              probe: probe)

        XCTAssertEqual(feed.rows[0].attachments.map(\.id), ["v-1", "v-2"])
        XCTAssertEqual(feed.rows[0].attachments.map(\.fileName), ["voice.m4a", "voice2.m4a"])
        XCTAssertEqual(feed.rows[0].attachments.map(\.mime), ["audio/mp4", "application/octet-stream"])
    }

    // MARK: - Вопрос роли из сохранённой строки

    private let openQuestion = "{\"id\":\"q-1\",\"status\":\"open\",\"questions\":["
        + "{\"question\":\"Какой вариант?\",\"header\":\"Выбор\",\"options\":"
        + "[{\"label\":\"Первый\",\"description\":\"Так\"},{\"label\":\"Второй\"}],"
        + "\"multi_select\":false}],\"created_at\":\"2026-11-18T10:00:00Z\"}"

    private let answeredQuestion = "{\"id\":\"q-2\",\"status\":\"answered\",\"questions\":["
        + "{\"question\":\"Какой вариант?\",\"options\":[{\"label\":\"Первый\"}]}],"
        + "\"answer\":[{\"question_index\":0,\"selected\":[\"Первый\"]}]}"

    /// Открытый вопрос — данные карточки на строке: id, статус, вопросы,
    /// варианты с поясненими. Строка без блоков остаётся строкой.
    func testQuestionOpenRowCarriesQuestionCardFields() {
        let probe = Probe()
        let feed = feed(probe)
        apply(feed, [saved(id: "m-q", text: "Какой вариант?", sequence: 1,
                            blocks: "[]", question: openQuestion)],
              probe: probe)

        XCTAssertEqual(ids(feed), ["m-q"], "строка с вопросом — строка")
        let question = feed.rows[0].question
        XCTAssertEqual(question?.id, "q-1")
        XCTAssertEqual(question?.status, "open")
        XCTAssertFalse(question?.isAnswered ?? true)
        XCTAssertEqual(question?.questions.map(\.question), ["Какой вариант?"])
        XCTAssertEqual(question?.questions.first?.header, "Выбор")
        XCTAssertEqual(question?.questions.first?.options.map(\.label), ["Первый", "Второй"])
        XCTAssertEqual(question?.questions.first?.options.first?.description, "Так")
        XCTAssertFalse(question?.questions.first?.multiSelect ?? true)
        XCTAssertEqual(question?.createdAt, "2026-11-18T10:00:00Z")
        XCTAssertEqual(feed.rows[0].message.blocks.count, 0)
        let metadata = ChatV1MessageQuestionMetadata(question: question)
        XCTAssertTrue(metadata.isAnswerable, "есть id и вопросы — карточка возможна")
        XCTAssertTrue(metadata.isOpenAnswerable, "open и не answered — карточку показываем")
    }

    /// Ответенный вопрос хранит ответ владельца и карточкой больше не
    /// показывается: текст строки остаётся как встаром.
    func testQuestionAnsweredRowKeepsAnswerAndIsNotOpen() {
        let probe = Probe()
        let feed = feed(probe)
        apply(feed, [saved(id: "m-a", text: "Первый", sequence: 1,
                            question: answeredQuestion)],
              probe: probe)

        XCTAssertEqual(ids(feed), ["m-a"])
        let question = feed.rows[0].question
        XCTAssertEqual(question?.id, "q-2")
        XCTAssertEqual(question?.status, "answered")
        XCTAssertTrue(question?.isAnswered ?? false)
        XCTAssertEqual(question?.answer,
                       [ChatQuestionAnswerEntry(questionIndex: 0, selected: ["Первый"])])
        XCTAssertFalse(ChatV1MessageQuestionMetadata(question: question).isOpenAnswerable,
                       "ответенный вопрос карточкой не висит")
    }

    /// Нет ключа, `null`, поле другого типа и пустой `{}` — строку не теряют.
    /// Пустой объект даёт `id ""` и пустой список вопросов: карточка
    /// невозможна, но и текст строки никто не скрывает.
    func testQuestionAbsentNullWrongTypeAndEmptyAreSafe() {
        let probe = Probe()
        let feed = feed(probe)
        let absent = saved(id: "m-1", text: "Раз", sequence: 1)
        let null = saved(id: "m-2", text: "Два", sequence: 2, question: "null")
        let wrong = saved(id: "m-3", text: "Три", sequence: 3, question: "\"нет\"")
        let empty = saved(id: "m-4", text: "Четыре", sequence: 4, question: "{}")
        apply(feed, [absent, null, wrong, empty], probe: probe)

        XCTAssertEqual(ids(feed), ["m-1", "m-2", "m-3", "m-4"], "строка не отбрасывается")
        XCTAssertEqual(feed.rows.map(\.message.blocks.count), [1, 1, 1, 1])
        XCTAssertNil(feed.rows[0].question, "ключа нет — вопроса нет")
        XCTAssertNil(feed.rows[1].question, "null — вопроса нет")
        XCTAssertNil(feed.rows[2].question, "поле другого типа — вопроса нет")
        XCTAssertEqual(feed.rows[3].question?.id, "")
        XCTAssertEqual(feed.rows[3].question?.questions, [])
        XCTAssertFalse(ChatV1MessageQuestionMetadata(question: feed.rows[3].question).isAnswerable,
                       "пустой объект карточку не даёт")
        XCTAssertFalse(ChatV1MessageQuestionMetadata(question: feed.rows[3].question).isOpenAnswerable)

        XCTAssertTrue(ChatV1MessageQuestionMetadata.decode(from: Data("{\"id\":\"m-1\"}".utf8)).isEmpty)
        XCTAssertTrue(ChatV1MessageQuestionMetadata.decode(
            from: Data("{\"question\":null}".utf8)).isEmpty)
        XCTAssertTrue(ChatV1MessageQuestionMetadata.decode(
            from: Data("{\"question\":\"нет\"}".utf8)).isEmpty)
        XCTAssertEqual(ChatV1MessageQuestionMetadata.decode(
            from: Data("{\"question\":\(openQuestion)}".utf8)).question?.id, "q-1")
    }

    /// Меняется только вопрос (open → answered): тот же объект строки, членство
    /// и сосед не будятся, `message` не меняется.
    func testQuestionChangeUpdatesSameRowWithoutMembershipOrNeighbors() {
        let probe = Probe()
        let feed = feed(probe)
        let first = saved(id: "m-1", text: "Раз", sequence: 1)
        let second = saved(id: "m-2", text: "Два", sequence: 2)
        let third = saved(id: "m-3", text: "Три", sequence: 3)
        apply(feed, [first, second, third], probe: probe)

        let beforeObjects = objectIDs(feed)
        let changedRow = feed.rows[1]
        let neighborRow = feed.rows[0]
        var beforeMessage = changedRow.message
        probe.changed = false
        probe.neighbor = false
        probe.parent = false
        withObservationTracking {
            _ = changedRow.message
            _ = changedRow.question
        } onChange: {
            probe.changed = true
        }
        withObservationTracking {
            _ = neighborRow.message
            _ = neighborRow.question
        } onChange: {
            probe.neighbor = true
        }
        withObservationTracking {
            _ = feed.rows.map { ObjectIdentifier($0) }
        } onChange: {
            probe.parent = true
        }

        let secondWithQuestion = saved(id: "m-2", text: "Два", sequence: 2,
                                       question: openQuestion)
        apply(feed, [first, secondWithQuestion, third], probe: probe)

        XCTAssertTrue(feed.rows[1] === changedRow, "объект строки остаётся тем же")
        XCTAssertEqual(objectIDs(feed), beforeObjects, "членство ForEach не меняется")
        XCTAssertEqual(feed.rows[1].message, beforeMessage, "текст строки не изменился")
        XCTAssertEqual(feed.rows[1].question?.id, "q-1")
        XCTAssertFalse(probe.parent, "родитель не подписан на вопрос строки")
        XCTAssertTrue(probe.changed, "изменённая строка видит свой вопрос")
        XCTAssertFalse(probe.neighbor, "соседнюю строку вопрос не будит")

        // open → answered: тот же объект, ответ на месте, соседи молчат.
        probe.changed = false
        probe.neighbor = false
        probe.parent = false
        withObservationTracking {
            _ = changedRow.question
        } onChange: {
            probe.changed = true
        }
        withObservationTracking {
            _ = feed.rows.map { ObjectIdentifier($0) }
        } onChange: {
            probe.parent = true
        }
        beforeMessage = changedRow.message
        apply(feed, [first,
                     saved(id: "m-2", text: "Два", sequence: 2, question: answeredQuestion),
                     third], probe: probe)

        XCTAssertTrue(feed.rows[1] === changedRow)
        XCTAssertEqual(feed.rows[1].message, beforeMessage)
        XCTAssertEqual(feed.rows[1].question?.status, "answered")
        XCTAssertEqual(feed.rows[1].question?.answer?.first?.selected, ["Первый"])
        XCTAssertFalse(probe.parent)
        XCTAssertTrue(probe.changed, "смена статуса обновляет ту же строку")
        XCTAssertFalse(probe.neighbor)
    }

    /// Быстрые варианты ответа считаются один раз на снимок, а не в каждой
    /// строке ленты (аудит 19.11.2026: было O(n²) на проход).
    func testQuickRepliesAreBuiltOncePerSnapshot() {
        let probe = Probe()
        let feed = feed(probe)
        let question = saved(id: "q-1", text: "Вопрос", sequence: 1, from: roleID,
                             quickReplies: "[\"Да\",\"Нет\"]")
        let second = saved(id: "q-2", text: "Второй", sequence: 2, from: roleID,
                           quickReplies: "[\"1\",\"2\",\"3\",\"4\"]")
        apply(feed, [question, second], probe: probe)

        XCTAssertEqual(feed.quickReplies(for: "q-1", ownerID: "owner-1"), ["Да", "Нет"])
        XCTAssertEqual(feed.quickReplies(for: "q-2", ownerID: "owner-1"), ["1", "2", "3"],
                       "не больше трёх вариантов")
        XCTAssertNil(feed.quickReplies(for: "нет-такой", ownerID: "owner-1"))
        XCTAssertEqual(probe.quickReplyBuilds, 1, "набор на снимок считается один раз")

        // Повторное чтение того же снимка не пересчитывает набор.
        _ = feed.quickReplies(for: "q-1", ownerID: "owner-1")
        _ = feed.quickReplies(for: "q-2", ownerID: "owner-1")
        XCTAssertEqual(probe.quickReplyBuilds, 1)

        // Новый снимок — новый набор.
        apply(feed, [question, second], probe: probe)
        _ = feed.quickReplies(for: "q-1", ownerID: "owner-1")
        XCTAssertEqual(probe.quickReplyBuilds, 2)

        // Свой ответ владельца снимает варианты у прежних сообщений.
        apply(feed, [question, second, saved(id: "o-1", text: "Ответ", sequence: 3)], probe: probe)
        XCTAssertNil(feed.quickReplies(for: "q-1", ownerID: "owner-1"))
        XCTAssertNil(feed.quickReplies(for: "q-2", ownerID: "owner-1"))
    }
    func testT3ExternalProjectionHasStableRowsAndSourceScopedIDs() throws {
        func snapshot(_ answer: String) throws -> T3LaunchProjection {
            let json = #"""
            {"thread":{"id":"root","title":"T3","providerInstanceId":"pi"},"runs":[],"runtimeRequests":[],"messages":[],
             "turnItems":[],"visibleTurnItems":[
             {"position":0,"visibility":"local","sourceThreadId":"root","sourceItemId":"same","item":{"id":"same","threadId":"root","type":"user_message","text":"question","createdBy":"user","streaming":false,"ordinal":1}},
             {"position":1,"visibility":"child","sourceThreadId":"child","sourceItemId":"same","item":{"id":"same","threadId":"child","type":"assistant_message","text":"ANSWER","streaming":false,"ordinal":2}},
             {"position":2,"visibility":"local","sourceThreadId":"root","sourceItemId":"cmd-1","item":{"id":"cmd-1","threadId":"root","type":"command_execution","status":"running","ordinal":3}},
             {"position":3,"visibility":"local","sourceThreadId":"root","sourceItemId":"cmd-2","item":{"id":"cmd-2","threadId":"root","type":"file_change","status":"completed","ordinal":4}}]}
            """#.replacingOccurrences(of: "ANSWER", with: answer)
            return try JSONDecoder().decode(T3LaunchProjection.self, from: Data(json.utf8))
        }
        var state = T3ThreadState(key: T3ThreadKey(hostID: "host", threadID: "root"))
        state.seed(try snapshot("first"))
        let feed = ChatV1FeedProjection()
        feed.applyExternal(T3ChatPresentation.project(state, providers: [], ownerName: "Owner"))
        XCTAssertEqual(feed.rows.count, 3)
        XCTAssertNotEqual(feed.rows[0].messageID, feed.rows[1].messageID)
        XCTAssertTrue(feed.rows[0].author?.isOwn(currentUserID: T3ChatPresentation.ownerID) == true)
        XCTAssertNil(feed.rows[0].saved)
        XCTAssertEqual(feed.rows[1].composerMessage?.text, "first")
        XCTAssertEqual(feed.rows[2].message.blocks.count, 2)
        XCTAssertTrue(feed.isWorking)
        let own = feed.rows[0], reply = feed.rows[1], actions = feed.rows[2]
        let probe = Probe()
        withObservationTracking { _ = feed.rows } onChange: { probe.parent = true }
        withObservationTracking { _ = own.message } onChange: { probe.neighbor = true }
        state.seed(try snapshot("second"))
        feed.applyExternal(T3ChatPresentation.project(state, providers: [], ownerName: "Owner"))
        XCTAssertTrue(feed.rows[0] === own)
        XCTAssertTrue(feed.rows[1] === reply)
        XCTAssertTrue(feed.rows[2] === actions)
        XCTAssertFalse(probe.parent)
        XCTAssertFalse(probe.neighbor)
        XCTAssertEqual(reply.composerMessage?.text, "second")
    }

}
