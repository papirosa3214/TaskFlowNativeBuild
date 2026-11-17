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

    /// Строка сохранённой истории — в том виде, в каком её шлёт сервер
    /// (`formatChatHistory`, `server/src/lib/chatMessages.ts:226`). Фикстура
    /// беднее ответа сервера — это ошибка стенда, а не поведение продакшна:
    /// `RoleChatMessage` требует `is_session_marker`, и без него старый
    /// читатель молча падал на `try?` (`LocalStore.decode`).
    private func savedRow(_ id: String, sequence: Int, text: String = "") -> [String: Any] {
        [
            "id": id,
            "chat_id": chat,
            "from_user_id": roleID,
            "from_user_name": "Роль стенда",
            "kind": "reply",
            "text": text.isEmpty ? "Строка \(id)" : text,
            "is_session_marker": false,
            "sequence": sequence,
            "created_at": "2026-11-17T09:00:00.000Z",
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

    /// Оба читателя базы на настоящем теле сервера отдают одни и те же строки.
    ///
    /// Раньше здесь стоял «замок»: старый читатель на v1-строках якобы пуст.
    /// Это был артефакт бедной фикстуры — в ней не было `is_session_marker`,
    /// который `RoleChatMessage` требует и который сервер шлёт всегда. На
    /// строке с настоящим набором полей читатели совпадают, и держать
    /// «старый не читает» нечем.
    func testBothReadersReturnSameRowsOnRealServerBody() async throws {
        try writeSaved((1...3).map { savedRow("msg-\($0)", sequence: $0) })

        let legacy = try await LocalStore.shared.messages(
            chatID: chat,
            beforeSequence: 3,
            limit: LocalStore.v1MessageWindow
        )
        XCTAssertEqual(legacy.map(\.id), ["msg-1", "msg-2"], "старый читатель читает настоящее тело")

        let v1 = try await LocalStore.shared.v1OlderMessages(
            chatID: chat,
            beforeSequence: 3,
            limit: LocalStore.v1MessageWindow
        )
        XCTAssertEqual(v1.map(\.id), legacy.map(\.id), "оба читателя видят одни строки")
    }

    /// Пустая локальная страница при `has_more` сервера — не конец истории:
    /// страница `before:` пишется в базу и видна ростом окна.
    func testServerOlderPageLandsInWindow() async throws {
        // В базе — только первая страница (200 строк, как её кладёт
        // `ChatV1HistoryLoading.loadAndSave`).
        try writeSaved((251...450).map { savedRow("msg-\($0)", sequence: $0) })
        let cursor = 251
        let localBefore = try await LocalStore.shared.v1OlderMessages(
            chatID: chat,
            beforeSequence: cursor,
            limit: LocalStore.v1MessageWindow
        )
        XCTAssertTrue(localBefore.isEmpty, "старше первой страницы в базе пусто")
        XCTAssertTrue(ChatV1FeedWindow.shouldAskServer(serverHasOlder: true))

        let page = try JSONSerialization.data(
            withJSONObject: ["messages": (51...250).map { savedRow("msg-\($0)", sequence: $0) }]
        )
        let facts = try ChatV1OlderPage.save(
            page: page,
            hasMore: true,
            chatID: chat,
            store: LocalStore.shared
        )
        XCTAssertEqual(facts.rows, 200)
        XCTAssertEqual(facts.oldestSequence, 51)
        XCTAssertTrue(facts.advanced(before: cursor), "страница уводит курсор назад")

        let older = try await LocalStore.shared.v1OlderMessages(
            chatID: chat,
            beforeSequence: cursor,
            limit: LocalStore.v1MessageWindow
        )
        XCTAssertEqual(older.map(\.id), (51...250).map { "msg-\($0)" })

        let grown = ChatV1FeedWindow.grown(window: LocalStore.v1MessageWindow, by: older.count)
        let window = try LocalStore.shared.v1FeedNow(chatID: chat, limit: grown)
        XCTAssertEqual(window.map(\.id), (51...450).map { "msg-\($0)" })
    }

    /// Сервер сказал «старше нет» — запрос прекращается, а не повторяется по
    /// тому же курсору.
    func testServerSaysNoMoreStopsRequests() async throws {
        try writeSaved((1...50).map { savedRow("msg-\($0)", sequence: $0) })
        let page = try JSONSerialization.data(
            withJSONObject: ["messages": (1...50).map { savedRow("msg-\($0)", sequence: $0) }]
        )
        let facts = try ChatV1OlderPage.save(
            page: page,
            hasMore: false,
            chatID: chat,
            store: LocalStore.shared
        )
        XCTAssertEqual(facts.hasMore, false)
        XCTAssertFalse(ChatV1FeedWindow.shouldAskServer(serverHasOlder: facts.hasMore))
        // Строки уже есть (они те же): курсор не сдвинулся — догрузки нет.
        XCTAssertFalse(facts.advanced(before: 1))
    }

    /// Повторный запрос той же страницы строк не двоит: ключ строки — `id`.
    func testRepeatedServerPageDoesNotDuplicateRows() async throws {
        let page = try JSONSerialization.data(
            withJSONObject: ["messages": (51...80).map { savedRow("msg-\($0)", sequence: $0) }]
        )
        let first = try ChatV1OlderPage.save(
            page: page,
            hasMore: true,
            chatID: chat,
            store: LocalStore.shared
        )
        let second = try ChatV1OlderPage.save(
            page: page,
            hasMore: true,
            chatID: chat,
            store: LocalStore.shared
        )
        XCTAssertEqual(first.rows, second.rows)

        let feed = try LocalStore.shared.v1FeedNow(chatID: chat, limit: LocalStore.v1MessageWindow)
        XCTAssertEqual(feed.count, 30)
        XCTAssertEqual(Set(ids(feed)).count, feed.count)
    }

    /// Пустой ответ сервера в базу не пишется и считается пустой страницей.
    func testEmptyServerPageWritesNothing() throws {
        let page = try JSONSerialization.data(withJSONObject: ["messages": []])
        let facts = try ChatV1OlderPage.save(
            page: page,
            hasMore: false,
            chatID: chat,
            store: LocalStore.shared
        )
        XCTAssertEqual(facts.rows, 0)
        XCTAssertNil(facts.oldestSequence)
        XCTAssertTrue(try LocalStore.shared.v1FeedNow(chatID: chat).isEmpty)
    }

    // MARK: - Неразобранная страница

    /// Неразобранное тело — не «пустая страница»: фактов, по которым экран
    /// объявляет конец истории, не появляется.
    ///
    /// До правки разбор возвращал `[]` на любом сбое (`try?`), и экран
    /// получал факты «строк 0» при живом `has_more = true` — история молча
    /// обрывалась.
    func testUnreadableBodyIsNotAnEmptyPage() throws {
        let cases: [(String, Data)] = [
            ("оборванный JSON", Data("{\"messages\":".utf8)),
            ("не объект", Data("[1,2,3]".utf8)),
            ("нет ключа messages", Data("{\"rows\":[]}".utf8)),
            ("messages не массив", Data("{\"messages\":42}".utf8)),
            ("строка — не объект", Data("{\"messages\":[\"строка\"]}".utf8)),
        ]
        for (name, body) in cases {
            XCTAssertThrowsError(
                try ChatV1OlderPage.save(
                    page: body,
                    hasMore: true,
                    chatID: chat,
                    store: LocalStore.shared
                ),
                "\(name): страница не разобрана — это ошибка, а не пустота"
            ) { error in
                XCTAssertEqual(error as? ChatV1OlderPage.PageError, .unreadableBody, name)
            }
        }
        XCTAssertTrue(try LocalStore.shared.v1FeedNow(chatID: chat).isEmpty)
    }

    /// Настоящая пустая страница остаётся пустой страницей: `messages: []`
    /// — не ошибка разбора, её факты говорят «строк нет».
    func testReallyEmptyBodyIsAnEmptyPage() throws {
        let facts = try ChatV1OlderPage.save(
            page: Data("{\"messages\":[]}".utf8),
            hasMore: true,
            chatID: chat,
            store: LocalStore.shared
        )
        XCTAssertEqual(facts.rows, 0)
        XCTAssertNil(facts.oldestSequence)
        XCTAssertEqual(facts.hasMore, true)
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
        XCTAssertTrue(ChatV1FeedWindow.shouldAskServer(serverHasOlder: true))
        XCTAssertFalse(ChatV1FeedWindow.shouldAskServer(serverHasOlder: false))
        XCTAssertFalse(
            ChatV1FeedWindow.shouldAskServer(serverHasOlder: nil),
            "старый сервер отдал чат целиком — догружать нечего"
        )
    }

    /// Конец истории объявляется только по прямому слову сервера: «старше
    /// нет» (`false`) или «признака нет, чат пришёл целиком» (`nil`). Пока
    /// сервер говорит `has_more = true`, пустая или неразобранная страница
    /// концом истории не является.
    func testHistoryEndsOnlyWhenServerSaysNoMore() {
        XCTAssertTrue(ChatV1FeedWindow.olderEndsHistory(serverHasOlder: false))
        XCTAssertTrue(ChatV1FeedWindow.olderEndsHistory(serverHasOlder: nil))
        XCTAssertFalse(
            ChatV1FeedWindow.olderEndsHistory(serverHasOlder: true),
            "сервер сказал «старше есть» — историю не закрываем"
        )
    }

    /// Решение экрана после страницы старше — чистой функцией, чтобы оно было
    /// проверяемым: у экрана `body` и `@State`, стенд его не собирает.
    func testOlderOutcome() {
        XCTAssertEqual(
            ChatV1FeedWindow.olderOutcome(
                readFailed: true, locallyEmpty: true, serverAnswerKnown: true, serverHasOlder: true
            ),
            .unknown,
            "не прочитали — не знаем ничего: ни окна, ни конца истории, ни стоп-курсора"
        )
        XCTAssertEqual(
            ChatV1FeedWindow.olderOutcome(
                readFailed: false, locallyEmpty: false, serverAnswerKnown: false, serverHasOlder: nil
            ),
            .extend
        )
        XCTAssertEqual(
            ChatV1FeedWindow.olderOutcome(
                readFailed: false, locallyEmpty: true, serverAnswerKnown: true, serverHasOlder: true
            ),
            .stalled,
            "сервер говорит «старше есть», а показать нечего — историю не закрываем"
        )
        XCTAssertEqual(
            ChatV1FeedWindow.olderOutcome(
                readFailed: false, locallyEmpty: true, serverAnswerKnown: true, serverHasOlder: false
            ),
            .ended
        )
        XCTAssertEqual(
            ChatV1FeedWindow.olderOutcome(
                readFailed: false, locallyEmpty: true, serverAnswerKnown: true, serverHasOlder: nil
            ),
            .ended,
            "сервер ответил и признака не отдал — чат пришёл целиком, истории больше нет"
        )
        XCTAssertEqual(
            ChatV1FeedWindow.olderOutcome(
                readFailed: false, locallyEmpty: true, serverAnswerKnown: false, serverHasOlder: nil
            ),
            .unknown,
            "первая страница ещё не ответила — «не спрашивали» не значит «старше нет»"
        )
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
