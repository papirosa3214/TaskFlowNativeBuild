import Foundation
import XCTest
@testable import TaskFlow

/// Локальная база: запись, чтение и правила слияния (LOCK-LOCAL-DB-SYNC-20261031).
///
/// Проверяется ровно то, что ломается тихо: забытый upsert, потерянный
/// курсор, молчаливое удаление истории.
///
/// Фикстуры — по реальному контракту моделей: `RoleChat` требует
/// `created_by`, `ApiTask` — `title` и `status`. База хранит сырой JSON
/// сервера и читает его настоящей моделью, поэтому запись без обязательного
/// поля отбрасывается при чтении.
final class LocalDbSyncTests: XCTestCase {
    private let store = LocalStore.shared

    /// База в тестах — общая на приложение, поэтому каждый тест чистит её
    /// перед собой и после: иначе тесты влияют друг на друга.
    override func setUp() {
        super.setUp()
        try? store.clearAll()
    }

    override func tearDown() {
        try? store.clearAll()
        super.tearDown()
    }

    // MARK: - Чаты

    func testChatsSurviveRoundTripThroughTheDatabase() throws {
        let payload = Data(#"{"chats":[{"id":"c1","title":"Комната","kind":"group","created_by":"u","members":[],"unread_count":2,"room_kind":"dm","updated_at":"2026-10-31 10:00:00"}]}"#.utf8)
        try store.upsertChats(payload)

        let chats = try store.chats()
        XCTAssertEqual(chats.count, 1)
        XCTAssertEqual(chats.first?.id, "c1")
        XCTAssertEqual(chats.first?.title, "Комната")
        XCTAssertEqual(chats.first?.unreadCount, 2)
        XCTAssertEqual(chats.first?.roomKind, "dm")
    }

    func testChatUpsertReplacesTheSameIdWithoutDeletingOthers() throws {
        try store.upsertChats(Data(#"{"chats":[{"id":"c1","title":"Старое","kind":"group","created_by":"u","members":[]},{"id":"c2","title":"Второе","kind":"group","created_by":"u","members":[]}]}"#.utf8))
        try store.upsertChats(Data(#"{"chats":[{"id":"c1","title":"Новое","kind":"group","created_by":"u","members":[]}]}"#.utf8))

        let chats = try store.chats()
        XCTAssertEqual(chats.count, 2, "второй чат не должен исчезнуть при обновлении первого")
        XCTAssertEqual(chats.first(where: { $0.id == "c1" })?.title, "Новое")
    }

    func testClosedChatIsHiddenUnlessExplicitlyAsked() throws {
        try store.upsertChats(Data(#"{"chats":[{"id":"open","title":"Открытая","kind":"group","created_by":"u","members":[]},{"id":"closed","title":"Закрытая","kind":"group","created_by":"u","members":[],"closed_at":"2026-10-31 11:00:00"}]}"#.utf8))

        XCTAssertEqual(try store.chats().map(\.id).sorted(), ["open"])
        XCTAssertEqual(try store.chats(includeClosed: true).count, 2)
    }

    /// Возврат из архива кладёт в кеш ответ сервера целиком.
    ///
    /// Одного `archived_at` мало: экран читает `payload_json` — модель чата, —
    /// и признаки архива живут в нём же. Пока столбец чистился, а тело
    /// оставалось, восстановленный чат считался закрытым (`RoleChat.isArchived`)
    /// и рисовался приглушённым до полной синхронизации (аудит 14.11.2026).
    func testRestoredChatIsVisibleAndNoLongerClosed() throws {
        try store.upsertChats(Data(#"{"chats":[{"id":"closed","title":"Архивная","kind":"group","created_by":"u","members":[],"archived_at":"2026-10-31 11:00:00","closed_at":"2026-10-31 11:00:00"}]}"#.utf8))

        XCTAssertTrue(try store.chats().isEmpty)

        let answer = Data(#"{"chat":{"id":"closed","title":"Архивная","kind":"group","created_by":"u","members":[],"archived_at":null,"closed_at":null}}"#.utf8)
        try store.restoreChat(id: "closed", serverBody: answer)

        let restored = try XCTUnwrap(try store.chats().first)
        XCTAssertEqual(restored.id, "closed")
        XCTAssertNil(restored.closedAt, "модель в кеше не должна быть закрытой")
        XCTAssertFalse(restored.isArchived, "чат не должен считаться архивным")
        XCTAssertEqual(try store.chats(includeClosed: true).count, 1)
    }

    /// Старый сервер тела ответа не прислал — признаки архива снимаются с того,
    /// что уже лежит в кеше, иначе чат остаётся закрытым.
    func testRestoreWithoutServerBodyStillDropsArchiveFlags() throws {
        try store.upsertChats(Data(#"{"chats":[{"id":"closed","title":"Архивная","kind":"group","created_by":"u","members":[],"archived_at":"2026-10-31 11:00:00","closed_at":"2026-10-31 11:00:00"}]}"#.utf8))

        try store.restoreChat(id: "closed")

        let restored = try XCTUnwrap(try store.chats().first)
        XCTAssertNil(restored.closedAt)
        XCTAssertFalse(restored.isArchived)
    }

    // MARK: - Сообщения

    func testMessagesAreOrderedBySequence() throws {
        let payload = Data(#"{"messages":[{"id":"m2","text":"Второе","sequence":2,"is_session_marker":false},{"id":"m1","text":"Первое","sequence":1,"is_session_marker":false}]}"#.utf8)
        try store.upsertMessages(chatID: "c1", payload: payload)

        let messages = try store.messages(chatID: "c1")
        XCTAssertEqual(messages.map(\.id), ["m1", "m2"])
    }

    func testCursorIsTheNewestMessageNumber() throws {
        try store.upsertMessages(chatID: "c1", payload: Data(#"{"messages":[{"id":"m1","text":"Первое","sequence":7,"is_session_marker":false},{"id":"m2","text":"Второе","sequence":9,"is_session_marker":false}]}"#.utf8))

        XCTAssertEqual(try store.maxSequence(chatID: "c1"), 9)
        XCTAssertEqual(try store.minSequence(chatID: "c1"), 7)
        XCTAssertNil(try store.maxSequence(chatID: "другой"), "в чужом чате курсора нет")
    }

    func testMessageOfOneChatDoesNotLeakIntoAnother() throws {
        try store.upsertMessages(chatID: "c1", payload: Data(#"{"messages":[{"id":"m1","text":"Первое","sequence":1,"is_session_marker":false}]}"#.utf8))
        XCTAssertEqual(try store.messages(chatID: "c2").count, 0)
    }

    /// Тело v1 в общей таблице `message` не ломает старую ленту.
    ///
    /// Базу читают и новый экран, и старый. Строка v1 приходит через тот же
    /// `upsertMessages` (страница истории v1 — это страница, а не второй
    /// путь), поэтому старая лента обязана её молча пропустить, а не упасть
    /// и не потерять свои строки.
    func testV1BodyThroughUpsertDoesNotBreakTheOldFeed() throws {
        let v1Body = Data(#"{"messages":[{"schema_version":1,"id":"v1-1","conversation_id":"c1","message_id":"v1-1","revision":1,"event_seq":3,"role":"assistant","status":"complete","origin":{"kind":"assistant","run_id":null,"input_message_id":null},"blocks":[{"block_id":"b1","revision":1,"status":"complete","kind":"text","text":"Новый формат"}],"sequence":2}]}"#.utf8)
        let oldBody = Data(#"{"messages":[{"id":"m1","text":"Старое","sequence":1,"is_session_marker":false}]}"#.utf8)

        try store.upsertMessages(chatID: "c1", payload: oldBody)
        try store.upsertMessages(chatID: "c1", payload: v1Body)

        let messages = try store.messages(chatID: "c1")
        XCTAssertEqual(messages.map(\.id), ["m1"], "старая лента не должна получить строку v1")
        XCTAssertEqual(try store.maxSequence(chatID: "c1"), 2, "курсор видит и новую строку")
        // Черновика с таким id нет, поэтому лента v1 показывает строку как сохранённую.
        let feed = try store.v1FeedNow(chatID: "c1")
        XCTAssertEqual(feed.map(\.id), ["m1", "v1-1"])
        XCTAssertEqual(feed.filter(\.isDraft).count, 0)
    }

    // MARK: - Задачи и уведомления

    func testTasksAreReadInTheServerOrder() throws {
        let payload = Data(#"[{"id":"t2","title":"Новее","status":"active","created_at":"2026-10-31 12:00:00"},{"id":"t1","title":"Старее","status":"active","created_at":"2026-10-30 12:00:00"}]"#.utf8)
        try store.upsertTasks(payload)

        let tasks = try store.tasks()
        XCTAssertEqual(tasks.map(\.id), ["t2", "t1"], "порядок — как на сервере: created_at DESC")
    }

    func testRemovedTaskIsDeletedOnlyWhenTheServerSaidSo() throws {
        try store.upsertTasks(Data(#"[{"id":"t1","title":"Живая","status":"active","created_at":"2026-10-31 12:00:00"},{"id":"t2","title":"Удалённая","status":"active","created_at":"2026-10-31 11:00:00"}]"#.utf8))

        try store.removeTasks(ids: ["t2"])
        XCTAssertEqual(try store.tasks().map(\.id), ["t1"])
    }

    func testNotificationsRoundTrip() throws {
        let payload = Data(#"[{"id":"n1","type":"assigned","read":false,"created_at":"2026-10-31 12:00:00"}]"#.utf8)
        try store.upsertNotifications(payload)

        let notifications = try store.notifications()
        XCTAssertEqual(notifications.map(\.id), ["n1"])
        XCTAssertEqual(notifications.first?.read, false)
    }

    // MARK: - Курсоры

    func testSyncStateSurvivesWriteAndRead() {
        store.setSyncState(SyncStateKeys.tasksETag, "W/\"abc-1\"")
        XCTAssertEqual(store.syncState(SyncStateKeys.tasksETag), "W/\"abc-1\"")
    }

    func testSyncStateOfOneKeyDoesNotAffectAnother() {
        store.setSyncState(SyncStateKeys.tasksETag, "etag")
        store.setSyncState(SyncStateKeys.tasksCursor, "cursor")
        XCTAssertEqual(store.syncState(SyncStateKeys.tasksETag), "etag")
        XCTAssertEqual(store.syncState(SyncStateKeys.tasksCursor), "cursor")
    }

    func testClearingTheDatabaseRemovesDataAndCursors() throws {
        try store.upsertChats(Data(#"{"chats":[{"id":"c1","title":"Комната","kind":"group","created_by":"u","members":[]}]}"#.utf8))
        store.setSyncState(SyncStateKeys.tasksETag, "etag")

        try store.clearAll()
        XCTAssertEqual(try store.chats(includeClosed: true).count, 0)
        XCTAssertNil(store.syncState(SyncStateKeys.tasksETag))
    }
}
