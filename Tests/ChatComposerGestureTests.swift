import XCTest
#if !CHAT_COMPOSER_GESTURE_HOST_TEST
@testable import TaskFlow
#endif

final class ChatComposerGestureTests: XCTestCase {
    func testShortTapIsDictation() {
        XCTAssertEqual(
            ChatComposerGesture.decide(held: 0.1, startY: 600, endY: 600, keyboardVisible: false, callAvailable: true),
            .tap
        )
    }

    func testHoldWithoutKeyboardKeepsDictationChoiceOpen() {
        XCTAssertEqual(
            ChatComposerGesture.decide(held: 0.6, startY: 600, endY: 595, keyboardVisible: false, callAvailable: true),
            .cancel
        )
        XCTAssertEqual(
            ChatComposerGesture.decide(held: 0.6, startY: 600, endY: 580, keyboardVisible: false, callAvailable: true),
            .cancel
        )
    }

    func testDragUpReleasesOnCall() {
        XCTAssertEqual(
            ChatComposerGesture.decide(held: 0.8, startY: 600, endY: 520, keyboardVisible: false, callAvailable: true),
            .call
        )
    }

    func testDragUpShortOfCallCancels() {
        XCTAssertEqual(
            ChatComposerGesture.decide(held: 0.8, startY: 600, endY: 570, keyboardVisible: false, callAvailable: true),
            .cancel
        )
    }

    func testDragDownCancels() {
        XCTAssertEqual(
            ChatComposerGesture.decide(held: 0.8, startY: 600, endY: 660, keyboardVisible: false, callAvailable: true),
            .cancel
        )
    }

    func testKeyboardHidesCallChoice() {
        XCTAssertEqual(
            ChatComposerGesture.decide(held: 0.9, startY: 600, endY: 500, keyboardVisible: true, callAvailable: true),
            .holdDictation
        )
    }

    func testCallUnavailableMeansDictationOnly() {
        XCTAssertEqual(
            ChatComposerGesture.decide(held: 0.9, startY: 600, endY: 500, keyboardVisible: false, callAvailable: false),
            .holdDictation
        )
    }

    func testLongHoldWithoutMovementDoesNotStartCall() {
        XCTAssertEqual(
            ChatComposerGesture.decide(held: 1.2, startY: 600, endY: 600, keyboardVisible: false, callAvailable: true),
            .cancel
        )
    }

    func testShortPressIsTap() {
        XCTAssertEqual(ChatComposerPressGesture.decide(held: 0.2), .tap)
    }

    func testHeldPlusIsNotTap() {
        XCTAssertEqual(ChatComposerPressGesture.decide(held: 0.5), .hold)
        XCTAssertEqual(ChatComposerPressGesture.decide(held: ChatComposerPressGesture.holdThreshold), .hold)
    }
}
