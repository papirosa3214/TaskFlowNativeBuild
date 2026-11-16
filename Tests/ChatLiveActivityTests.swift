import XCTest

@MainActor
final class ChatLiveActivityTests: XCTestCase {
    func testServerSnapshotAndFontSettingsSurviveActivityKitPayload() throws {
        let json = #"{"title":"Длинное название сессии","working":true,"turnID":"epoch:1","startedAt":1794821940,"actionTitle":"Команда","actionSymbol":"terminal","explanation":"Проверю проблему.","avatarSlug":"builder","planDone":2,"planTotal":5,"agents":2,"queued":1}"#.data(using: .utf8)!
        let snapshot = try JSONDecoder().decode(ChatActivitySnapshot.self, from: json)
        let fonts = ChatActivityTypography(heading: .init(regular: "Onest-Regular", bold: "Onest-Bold", size: 19), body: .init(regular: "Lora-Regular", bold: "Lora-Bold", size: 16), meta: .init(regular: "Nunito-Regular", bold: "Nunito-Bold", size: 13))
        let state = ChatActivityAttributes.ContentState(snapshot: snapshot, typography: fonts, endedAt: nil)
        let data = try JSONEncoder().encode(state)
        let decoded = try JSONDecoder().decode(ChatActivityAttributes.ContentState.self, from: data)
        XCTAssertEqual(decoded.typography, fonts)
        XCTAssertEqual(decoded.snapshot.actionSymbol, "terminal")
        XCTAssertEqual(decoded.snapshot.planDone, 2)
        XCTAssertLessThan(data.count, 4096)
    }
    func testChatLiveActivityHintTargetsChatAndFinishes() {
        let defaults = UserDefaults(suiteName: "test-chat-live-activity-hint")!
        defaults.removePersistentDomain(forName: "test-chat-live-activity-hint")
        let center = HintCenter(defaults: defaults)
        center.start(HintScenarios.chatLiveActivity.id)
        XCTAssertEqual(center.currentStep?.anchor, HintAnchorID.chatLiveActivity)
        center.next()
        XCTAssertNil(center.currentStep)
        defaults.removePersistentDomain(forName: "test-chat-live-activity-hint")
    }
    func testOnlyVisibleWorkingChatStartsOnBackground() {
        let lifecycle = ChatLiveActivityLifecycle()
        XCTAssertEqual(lifecycle.action(key: "session:s", turnID: "t", working: true, visible: true, background: true), .start)
        XCTAssertEqual(lifecycle.action(key: "session:s", turnID: "t", working: false, visible: true, background: true), .none)
        XCTAssertEqual(lifecycle.action(key: "session:s", turnID: "t", working: true, visible: false, background: true), .none)
        XCTAssertEqual(lifecycle.action(key: "session:s", turnID: "t", working: true, visible: true, background: false), .none)
    }
    func testCompletionSurvivesClosedChatScreen() {
        var lifecycle = ChatLiveActivityLifecycle()
        lifecycle.started("role:c")
        XCTAssertEqual(lifecycle.action(key: "role:c", turnID: "t", working: true, visible: false, background: true), .update)
        XCTAssertEqual(lifecycle.action(key: "role:c", turnID: "t", working: false, visible: false, background: true), .finish)
        lifecycle.ended("role:c")
        XCTAssertTrue(lifecycle.active.isEmpty)
    }
    func testDismissedTurnDoesNotRestartButNextTurnCan() {
        var lifecycle = ChatLiveActivityLifecycle()
        lifecycle.started("session:s")
        lifecycle.dismissed("session:s", turnID: "t1")
        XCTAssertEqual(lifecycle.action(key: "session:s", turnID: "t1", working: true, visible: true, background: true), .none)
        XCTAssertEqual(lifecycle.action(key: "session:s", turnID: "t2", working: true, visible: true, background: true), .start)
    }
    func testSessionAndRoomWithSameIDAreIndependent() {
        var lifecycle = ChatLiveActivityLifecycle()
        lifecycle.started("session:x")
        XCTAssertEqual(lifecycle.action(key: "role:x", turnID: "t", working: true, visible: true, background: true), .start)
        lifecycle.ended("role:x")
        XCTAssertTrue(lifecycle.active.contains("session:x"))
    }
    func testTaskAndChatsKeepIndependentBackgroundLeases() {
        var leases = BackgroundKeepAliveOwners()
        XCTAssertTrue(leases.acquire("tasks"))
        XCTAssertFalse(leases.acquire("chat:a"))
        XCTAssertFalse(leases.acquire("chat:a"))
        XCTAssertFalse(leases.release("tasks"))
        XCTAssertFalse(leases.release("unknown"))
        XCTAssertTrue(leases.release("chat:a"))
    }
}
