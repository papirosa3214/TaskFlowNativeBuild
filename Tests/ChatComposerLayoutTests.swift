import XCTest
@testable import TaskFlow

final class ChatComposerLayoutTests: XCTestCase {
    func testHiddenResearchRestoresToWork() {
        XCTAssertEqual(ChatSessionWorkModePolicy.visibleSelection(.deepResearch), .work)
        XCTAssertEqual(ChatSessionWorkModePolicy.visibleSelection(.work), .work)
        XCTAssertEqual(ChatSessionWorkModePolicy.visibleSelection(.plan), .plan)
        XCTAssertEqual(ChatSessionWorkModePolicy.visibleSelection(.goal), .goal)
    }

    func testThreeWorkModesInSessionWindow() {
        XCTAssertEqual(ChatSessionWorkModePolicy.allModes.count, 3)
        XCTAssertEqual(ChatSessionWorkModePolicy.allModes.map(\.title),
                       ["Работа", "Планирование", "Цель"])
    }

    func testResearchModeAllowedOnlyForResearcherAndSecretary() {
        XCTAssertTrue(ChatSessionWorkModePolicy.allowsResearch(roles: ["researcher"]))
        XCTAssertTrue(ChatSessionWorkModePolicy.allowsResearch(roles: ["secretary"]))
        XCTAssertFalse(ChatSessionWorkModePolicy.allowsResearch(roles: ["builder"]))
        XCTAssertFalse(ChatSessionWorkModePolicy.allowsResearch(roles: []))
    }

    func testThreeAttachmentBlocks() {
        XCTAssertEqual(ChatSessionAttachment.allCases.map(\.title), ["Фото", "Файл", "Камера"])
    }
}
