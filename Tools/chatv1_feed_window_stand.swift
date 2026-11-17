import XCTest
import GRDB

/// Стенд слоя базы нового чата: поведение, а не текст исходника.
///
/// Файл собирается `Tools/test_chatv1_feed_window.py` вместе с настоящими
/// `Sources/Core/Store/LocalDatabase.swift` и `LocalStore.swift` и настоящим
/// GRDB, на временной базе (`HOME` подменяется до первого обращения к
/// `LocalStore.shared`, поэтому файл базы ложится в каталог стенда).
///
/// Проверяется то, чего не видел ни один тест до 17.11.2026: SQL окна
/// (`ORDER BY sequence DESC LIMIT ?`), фильтр дубля «черновик против
/// сохранённой строки», удаление черновика в одной транзакции с записью
/// сохранённой строки, наблюдение ленты и пейджинг по курсору.
final class ChatV1FeedWindowStandTests: XCTestCase {
    private let chat = "chat-stand"
    private let roleID = "role-stand"
    private let draftID = "msg-live"

    override func setUp() {
        super.setUp()
        try? LocalStore.shared.clearAll()
    }

    override func tearDown() {
        try? LocalStore.shared.clearAll()
        super.tearDown()
    }

    // MARK: - Вспомогательное

    private func savedRow(_ id: String, sequence: Int, text: String = "") -> [String: Any] {
        [
            "id": id,
            "chat_id": chat,
            "from_user_id": roleID,
            "text": text.isEmpty ? "Строка \(id)" : text,
            "kind": "reply",
            "event_seq": 0,
            "sequence": sequence,
        ]
    }

    private func writeSaved(_ rows: [[String: Any]]) throws {
        let payload = try JSONSerialization.data(withJSONObject: ["messages": rows])
        try LocalStore.shared.upsertMessages(chatID: chat, payload: payload)
    }

    private func draftPayload(_ text: String) -> Data {
        let json: [String: Any] = [
            "schema_version": 1,
            "conversation_id": chat,
            "message_id": draftID,
            "revision": 1,
            "event_seq": 1,
            "role": "assistant",
            "status": "streaming",
            "origin": ["kind": "assistant"],
            "blocks": [[
                "block_id": "blk-1",
                "kind": "text",
                "revision": 1,
                "status": "streaming",
                "content": text,
            ]],
        ]
        return try! JSONSerialization.data(withJSONObject: json)
    }

    private func ids(_ rows: [LocalStore.FeedRow]) -> [String] {
        rows.map(\.id)
    }

    /// Снять первые `count` значений наблюдения ленты.
    private func collectFeed(
        limit: Int,
        count: Int,
        during body: () throws -> Void
    ) async throws -> [[String]] {
        let recorder = FeedRecorder()
        let observation = LocalStore.shared.v1FeedUpdates(chatID: chat, limit: limit)
        let task = Task {
            do {
                for try await rows in observation {
                    await recorder.append(rows.map(\.id))
                    if await recorder.count >= count { break }
                }
            } catch {
                // Падение наблюдения — это отказ, а не пустой список: тест
                // увидит число записей меньше ожидаемого.
            }
        }
        try? await Task.sleep(nanoseconds: 250_000_000)
        try body()
        try? await Task.sleep(nanoseconds: 500_000_000)
        task.cancel()
        return await recorder.pages
    }

    // MARK: - Окно и черновик

    /// Окно ленты — страница истории: 200 строк из базы, черновик в конце.
    func testWindowIsHistoryPageAndDraftStaysAtTheEnd() throws {
        XCTAssertEqual(LocalStore.v1MessageWindow, 200)
        let rows = (1...250).map { savedRow("msg-\($0)", sequence: $0) }
        try writeSaved(rows)
        try LocalStore.shared.upsertV1Draft(
            chatID: chat,
            messageID: draftID,
            payload: draftPayload("Хвост")
        )

        let window = try LocalStore.shared.v1FeedNow(chatID: chat)
        XCTAssertEqual(window.filter { !$0.isDraft }.count, 200)
        XCTAssertEqual(window.filter { !$0.isDraft }.first?.id, "msg-51")
        XCTAssertEqual(window.last?.id, draftID)
        XCTAssertEqual(window.last?.isDraft, true)
    }

    /// `commitSaved` пишет сохранённую строку и убирает черновик с тем же `id`
    /// одной транзакцией: наблюдение ленты не видит состояния, где оба стоят
    /// в ленте, а после записи остаётся ровно одна строка.
    func testCommitSavedReplacesDraftInOneTransaction() async throws {
        try LocalStore.shared.upsertV1Draft(
            chatID: chat,
            messageID: draftID,
            payload: draftPayload("Половина отве")
        )

        let pages = try await collectFeed(limit: LocalStore.v1MessageWindow, count: 2) {
            let payload = try JSONSerialization.data(
                withJSONObject: self.savedRow(self.draftID, sequence: 7, text: "Ответ целиком")
            )
            try LocalStore.shared.commitSaved(chatID: self.chat, payload: payload)
        }

        XCTAssertEqual(pages.count, 2, "одна запись — одно уведомление наблюдения")
        // Наблюдение не показало промежуточного состояния: черновик и
        // сохранённая строка ни в одном кадре не стоят вместе.
        for page in pages {
            XCTAssertEqual(page, [draftID], "лента без дубля: \(page)")
        }
        XCTAssertEqual(try LocalStore.shared.v1Drafts(chatID: chat).count, 0)
        XCTAssertEqual(try LocalStore.shared.v1FeedNow(chatID: chat).first?.isDraft, false)
    }

    /// Страница истории закрывает черновик с тем же `id` — тем же путём, что и
    /// синхронизация (общий upsert, а не второй).
    func testHistoryPageClosesDraft() throws {
        try LocalStore.shared.upsertV1Draft(
            chatID: chat,
            messageID: draftID,
            payload: draftPayload("Живой")
        )
        let page = try JSONSerialization.data(
            withJSONObject: ["messages": [
                savedRow("msg-q1", sequence: 1, text: "Вопрос"),
                savedRow(draftID, sequence: 2, text: "Ответ"),
            ]]
        )
        try LocalStore.shared.upsertMessages(chatID: chat, payload: page)

        let feed = try LocalStore.shared.v1FeedNow(chatID: chat)
        XCTAssertEqual(ids(feed), ["msg-q1", draftID])
        XCTAssertEqual(feed.filter(\.isDraft).count, 0)
    }

    /// Черновик, вернувшийся после сохранения (гонка записи дельты), в ленту
    /// не попадает: фильтр дубля в SQL-сборке ленты.
    func testDraftReturningAfterSaveDoesNotDuplicateRow() throws {
        try LocalStore.shared.upsertV1Draft(
            chatID: chat,
            messageID: draftID,
            payload: draftPayload("Живой")
        )
        let payload = try JSONSerialization.data(
            withJSONObject: savedRow(draftID, sequence: 2, text: "Ответ")
        )
        try LocalStore.shared.commitSaved(chatID: chat, payload: payload)
        try LocalStore.shared.upsertV1Draft(
            chatID: chat,
            messageID: draftID,
            payload: draftPayload("Живой хвост")
        )

        let feed = try LocalStore.shared.v1FeedNow(chatID: chat)
        XCTAssertEqual(ids(feed), [draftID])
        XCTAssertEqual(feed.first?.isDraft, false)
    }

    /// Старый читатель страницы (`messages(beforeSequence:)`) на строках v1
    /// отдаёт пусто: он декодирует `RoleChatMessage`, а в базе лежит
    /// `ChatMessageV1`. Поэтому у ленты свой читатель — иначе догрузка вверх
    /// молча не работала бы при полной базе (нашёл этот стенд 17.11.2026).
    func testLegacyReaderIsEmptyOnV1Rows() async throws {
        try writeSaved((1...3).map { savedRow("msg-\($0)", sequence: $0) })
        let legacy = try await LocalStore.shared.messages(
            chatID: chat,
            beforeSequence: 3,
            limit: LocalStore.v1MessageWindow
        )
        XCTAssertTrue(legacy.isEmpty, "старый декодер v1-строк не читает")
        let v1 = try await LocalStore.shared.v1OlderMessages(
            chatID: chat,
            beforeSequence: 3,
            limit: LocalStore.v1MessageWindow
        )
        XCTAssertEqual(v1.map(\.id), ["msg-1", "msg-2"])
    }

    // MARK: - Пейджинг

    /// Страницы вверх стыкуются без пропусков и повторов; черновик остаётся в
    /// конце и на стыке страниц не двоится.
    func testPagingUpJoinsPagesWithoutGapsOrDuplicates() async throws {
        let rows = (1...450).map { savedRow("msg-\($0)", sequence: $0) }
        try writeSaved(rows)
        try LocalStore.shared.upsertV1Draft(
            chatID: chat,
            messageID: draftID,
            payload: draftPayload("Хвост")
        )

        let first = try LocalStore.shared.v1FeedNow(chatID: chat).filter { !$0.isDraft }
        XCTAssertEqual(first.map(\.id), (251...450).map { "msg-\($0)" })

        let cursor = try XCTUnwrap(first.first?.sequence)
        let second = try await LocalStore.shared.v1OlderMessages(
            chatID: chat,
            beforeSequence: cursor,
            limit: LocalStore.v1MessageWindow
        )
        XCTAssertEqual(second.map(\.id), (51...250).map { "msg-\($0)" })

        let oldest = try XCTUnwrap(second.first?.id)
        let third = try await LocalStore.shared.v1OlderMessages(
            chatID: chat,
            beforeMessageID: oldest,
            limit: LocalStore.v1MessageWindow
        )
        XCTAssertEqual(third.map(\.id), (1...50).map { "msg-\($0)" })

        let beyond = try await LocalStore.shared.v1OlderMessages(
            chatID: chat,
            beforeSequence: 1,
            limit: LocalStore.v1MessageWindow
        )
        XCTAssertTrue(beyond.isEmpty, "дальше истории нет — догрузка останавливается")

        // Окно, выросшее на прочитанную страницу, показывает обе страницы без
        // повторов, а черновик остаётся последним.
        let grown = ChatV1FeedWindow.grown(window: LocalStore.v1MessageWindow, by: second.count)
        XCTAssertEqual(grown, 400)
        let window = try LocalStore.shared.v1FeedNow(chatID: chat, limit: grown)
        XCTAssertEqual(window.filter { !$0.isDraft }.map(\.id), (51...450).map { "msg-\($0)" })
        XCTAssertEqual(window.last?.id, draftID)
        XCTAssertEqual(window.last?.isDraft, true)
        XCTAssertEqual(Set(ids(window)).count, window.count)
    }

    /// `sequence = -1` (сообщение без номера от старого сервера) не ломает
    /// порядок: такие строки стоят первыми, дальше нумерация по возрастанию.
    func testNegativeSequenceKeepsOrder() async throws {
        try writeSaved([
            savedRow("msg-a", sequence: 1),
            savedRow("msg-old", sequence: -1),
            savedRow("msg-b", sequence: 2),
        ])
        let feed = try LocalStore.shared.v1FeedNow(chatID: chat)
        XCTAssertEqual(ids(feed), ["msg-old", "msg-a", "msg-b"])

        // Курсор по самой старой строке (-1) отдаёт пустую страницу, а не
        // строки с номером больше нуля.
        let older = try await LocalStore.shared.v1OlderMessages(
            chatID: chat,
            beforeSequence: -1,
            limit: LocalStore.v1MessageWindow
        )
        XCTAssertTrue(older.isEmpty)
    }

    // MARK: - Правило окна

    /// Решение о догрузке и шаг роста окна — чистые правила экрана.
    func testFeedWindowRule() {
        XCTAssertFalse(ChatV1FeedWindow.shouldRequestOlder(hasOlder: false, isLoading: false))
        XCTAssertFalse(ChatV1FeedWindow.shouldRequestOlder(hasOlder: true, isLoading: true))
        XCTAssertTrue(ChatV1FeedWindow.shouldRequestOlder(hasOlder: true, isLoading: false))
        XCTAssertEqual(ChatV1FeedWindow.grown(window: 200, by: 200), 400)
        XCTAssertEqual(ChatV1FeedWindow.grown(window: 400, by: 37), 437)
    }
}

/// Сбор страниц наблюдения из фоновой задачи без гонки на массиве.
private actor FeedRecorder {
    private(set) var pages: [[String]] = []

    var count: Int { pages.count }

    func append(_ page: [String]) {
        pages.append(page)
    }
}
