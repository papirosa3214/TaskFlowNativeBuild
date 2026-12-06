import XCTest
@testable import TaskFlow

/// Строка «Чаты» в «Обзоре» (владелец 06.12.2026): маршруты чата должны
/// уходить в стек чата, а не в стек «Обзора», иначе выход из комнаты ведёт
/// обратно в обзор.
final class OverviewChatEntryTests: XCTestCase {
    func testChatRoomsBelongToChatRoot() {
        XCTAssertTrue(AppRoute.chat.belongsToChatRoot)
        XCTAssertTrue(AppRoute.roleChat(id: "c1").belongsToChatRoot)
        XCTAssertTrue(AppRoute.chatRole(id: "r1").belongsToChatRoot)
        XCTAssertTrue(AppRoute.chatArchive.belongsToChatRoot)
    }

    func testOtherSectionsStayInOverviewStack() {
        XCTAssertFalse(AppRoute.knowledge.belongsToChatRoot)
        XCTAssertFalse(AppRoute.taskDetail(taskID: "t1").belongsToChatRoot)
        XCTAssertFalse(AppRoute.upcoming.belongsToChatRoot)
        XCTAssertFalse(AppRoute.settings.belongsToChatRoot)
    }
}
