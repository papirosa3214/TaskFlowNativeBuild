import XCTest
#if !CHAT_THREAD_ACTIONS_HOST_TEST
@testable import TaskFlow
#endif

final class ChatV1ThreadActionsTests: XCTestCase {
    func testRepeatedForkDoesNotReplacePendingRequest() {
        var actions = ChatV1ThreadActions()
        XCTAssertTrue(actions.begin(.fork(messageID: "saved-1")))
        XCTAssertFalse(actions.begin(.fork(messageID: "saved-1")))
        XCTAssertFalse(actions.begin(.fork(messageID: "saved-2")))
        XCTAssertEqual(actions.pending, .fork(messageID: "saved-1"))
    }

    func testNewThreadAndForkAreSeparateOperations() {
        var actions = ChatV1ThreadActions()
        XCTAssertTrue(actions.begin(.newThread(memberIDs: ["role_developer"])))
        XCTAssertEqual(actions.pending, .newThread(memberIDs: ["role_developer"]))
        XCTAssertFalse(actions.begin(.fork(messageID: "saved")))
        actions.finish()
        XCTAssertNil(actions.pending)
        XCTAssertTrue(actions.begin(.fork(messageID: "saved")))
    }

    func testFinishingFailedMutationAllowsRetry() {
        var actions = ChatV1ThreadActions()
        XCTAssertTrue(actions.begin(.rename(title: "Новый заголовок")))
        XCTAssertFalse(actions.begin(.archive))
        actions.finish()
        XCTAssertTrue(actions.begin(.rename(title: "Новый заголовок")))
    }
    func testNavigationIsConsumedOnlyOnceAfterSheetDismissal() {
        var actions = ChatV1ThreadActions()
        XCTAssertTrue(actions.prepareNavigation(.chat("child")))
        XCTAssertFalse(actions.prepareNavigation(.note("document")))
        XCTAssertEqual(actions.takeNavigationAfterDismiss(), .chat("child"))
        XCTAssertNil(actions.takeNavigationAfterDismiss())
        XCTAssertTrue(actions.prepareNavigation(.note("document")))
    }

    func testPurgeCannotRaceOtherThreadMutations() {
        var actions = ChatV1ThreadActions()
        XCTAssertTrue(actions.begin(.purge))
        XCTAssertFalse(actions.begin(.archive))
        XCTAssertFalse(actions.begin(.purge))
        actions.finish()
        XCTAssertTrue(actions.begin(.archive))
    }

}
