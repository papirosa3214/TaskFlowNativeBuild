import Foundation
import XCTest
@testable import TaskFlow

/// Локальная база: запись, чтение и правила слияния (LOCK-LOCAL-DB-SYNC-20261031).
///
/// Проверяется ровно то, что ломается тихо: забытый upsert, потерянный
/// курсор, молчаливое удаление истории.
///
/// Фикстуры — по реальному контракту моделей: `ApiTask` требует
/// `title` и `status`. База хранит сырой JSON сервера и читает его
/// настоящей моделью, поэтому запись без обязательного поля отбрасывается.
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

    // MARK: - Сообщения

    func testMessagesAreOrderedBySequence() throws {
        let payload = Data(#"{"messages":[{"id":"m2","text":"Второе","sequence":2,"is_session_marker":false},{"id":"m1","text":"Первое","sequence":1,"is_session_marker":false}]}"#.utf8)
        try store.commitSaved(chatID: "c1", payload: payload)

        let messages = try store.messages(chatID: "c1")
        XCTAssertEqual(messages.map(\.id), ["m1", "m2"])
    }

    func testCursorIsTheNewestMessageNumber() throws {
        try store.commitSaved(chatID: "c1", payload: Data(#"{"messages":[{"id":"m1","text":"Первое","sequence":7,"is_session_marker":false},{"id":"m2","text":"Второе","sequence":9,"is_session_marker":false}]}"#.utf8))

        XCTAssertEqual(try store.maxSequence(chatID: "c1"), 9)
        XCTAssertEqual(try store.minSequence(chatID: "c1"), 7)
        XCTAssertNil(try store.maxSequence(chatID: "другой"), "в чужом чате курсора нет")
    }

    func testMessageOfOneChatDoesNotLeakIntoAnother() throws {
        try store.commitSaved(chatID: "c1", payload: Data(#"{"messages":[{"id":"m1","text":"Первое","sequence":1,"is_session_marker":false}]}"#.utf8))
        XCTAssertEqual(try store.messages(chatID: "c2").count, 0)
    }

    /// Тело v1 в общей таблице `message` не ломает старую ленту RoleChatMessage.
    func testV1BodyThroughUpsertDoesNotBreakTheOldFeed() throws {
        let v1Body = Data(#"{"messages":[{"schema_version":1,"id":"v1-1","conversation_id":"c1","message_id":"v1-1","revision":1,"event_seq":3,"role":"assistant","status":"complete","origin":{"kind":"assistant","run_id":null,"input_message_id":null},"blocks":[{"block_id":"b1","revision":1,"status":"complete","kind":"text","text":"Новый формат"}],"sequence":2}]}"#.utf8)
        let oldBody = Data(#"{"messages":[{"id":"m1","text":"Старое","sequence":1,"is_session_marker":false}]}"#.utf8)

        try store.commitSaved(chatID: "c1", payload: oldBody)
        try store.commitSaved(chatID: "c1", payload: v1Body)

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
        try store.upsertTasks(Data(#"[{"id":"t1","title":"Задача","status":"active"}]"#.utf8))
        store.setSyncState(SyncStateKeys.tasksETag, "etag")

        try store.clearAll()
        XCTAssertEqual(try store.tasks().count, 0)
        XCTAssertNil(store.syncState(SyncStateKeys.tasksETag))
    }
}
