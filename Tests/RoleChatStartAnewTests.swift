import XCTest

/// «Начать заново» (владелец 15.11.2026): состав участников свежей комнаты.
/// Проверяем чистую функцию — без сети и без симулятора.
final class RoleChatStartAnewTests: XCTestCase {
    /// Личка с ролью: в свежую комнату идёт роль, владелец не идёт.
    func testDirectRoomInvitesRoleWithoutOwner() {
        let members: [(id: String, roleKey: String?)] = [("u1", nil), ("r1", "analyst")]
        XCTAssertEqual(RoleChatStartAnew.memberIDs(members: members, excluding: "u1"), ["r1"])
    }

    /// Группа: все роли сохраняются по порядку, владелец отброшен.
    func testGroupKeepsEveryRole() {
        let members: [(id: String, roleKey: String?)] = [("r1", "analyst"), ("u1", nil), ("r2", "builder")]
        XCTAssertEqual(RoleChatStartAnew.memberIDs(members: members, excluding: "u1"), ["r1", "r2"])
    }

    /// Только владелец — создавать нечего, пункт меню не показывается.
    func testOwnerAloneGivesEmptyList() {
        let members: [(id: String, roleKey: String?)] = [("u1", nil)]
        XCTAssertTrue(RoleChatStartAnew.memberIDs(members: members, excluding: "u1").isEmpty)
    }
}
