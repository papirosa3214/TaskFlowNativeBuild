import XCTest
#if !CHAT_COMPOSER_GESTURE_HOST_TEST
@testable import TaskFlow
#endif

final class ChatComposerGestureTests: XCTestCase {
    func testLeadingMicrophoneChoiceFitsAndUsesItsRenderedCoordinates() {
        let rect = ChatComposerGesture.choiceRect(call: true, buttonSize: 44, leading: true)
        XCTAssertGreaterThanOrEqual(rect.minX, 0)
        XCTAssertLessThanOrEqual(rect.maxX, ChatComposerGesture.choiceWidth)
        XCTAssertEqual(ChatComposerGesture.release(held: 0.8, location: CGPoint(x: rect.midX, y: rect.midY),
            choiceWasEnabled: true, choiceIsEnabled: true, buttonSize: 44, leading: true), .call)
        XCTAssertEqual(ChatComposerGesture.release(held: 0.1, location: CGPoint(x: 22, y: 22),
            choiceWasEnabled: true, choiceIsEnabled: true, buttonSize: 44, leading: true), .tap)
    }
    private func release(_ held: TimeInterval, _ x: CGFloat, _ y: CGFloat, was: Bool = true, now: Bool = true) -> ChatComposerGesture.Decision {
        ChatComposerGesture.release(held: held, location: CGPoint(x: x, y: y), choiceWasEnabled: was, choiceIsEnabled: now)
    }
    func testTapDictatesWithoutStartingCall() { XCTAssertEqual(release(0.1, 25, 25), .tap) }
    func testHoldOnButtonDoesNotAlsoFireTap() { XCTAssertEqual(release(0.8, 25, 25), .cancel) }
    func testCallOnlyInsideActualCallRow() {
        XCTAssertEqual(release(0.8, -30, -78), .call)
        XCTAssertEqual(release(0.8, -300, -78), .cancel)
        XCTAssertEqual(release(0.8, 25, -300), .cancel)
    }
    func testDictationCanBeChosenFromMenu() { XCTAssertEqual(release(0.8, -30, -34), .holdDictation) }
    func testGapBetweenMenuAndButtonCancels() { XCTAssertEqual(release(0.8, 25, -6), .cancel) }
    func testDraggingDownCancels() { XCTAssertEqual(release(0.8, 25, 80), .cancel) }
    func testKeyboardAppearingDuringChoiceCancelsRatherThanDictating() {
        XCTAssertEqual(release(0.8, 25, -78, now: false), .cancel)
        XCTAssertEqual(release(0.8, 25, 25, now: false), .cancel)
    }
    func testDictationOnlyReleaseMustRemainInsideButton() {
        XCTAssertEqual(release(0.1, 25, 25, was: false, now: false), .tap)
        XCTAssertEqual(release(0.8, 25, 25, was: false, now: false), .holdDictation)
        XCTAssertEqual(release(0.8, 100, 25, was: false, now: false), .cancel)
        XCTAssertEqual(release(0.8, 25, -78, was: false, now: false), .cancel)
    }
    func testInvalidCoordinatesNeverStartMicrophone() {
        XCTAssertEqual(release(.nan, 25, 25), .cancel)
        XCTAssertEqual(release(0.8, .infinity, -78), .cancel)
    }
    func testShortPlusPressIsTap() { XCTAssertEqual(ChatComposerPressGesture.decide(held: 0.2), .tap) }
    func testHeldPlusIsNotTap() {
        XCTAssertEqual(ChatComposerPressGesture.decide(held: 0.8), .hold)
        XCTAssertEqual(ChatComposerPressGesture.decide(held: ChatComposerPressGesture.holdThreshold), .hold)
    }
    func testPlusMovementCancelsBothTapAndHold() {
        XCTAssertEqual(ChatComposerPressGesture.decide(held: 0.2, movement: 40), .cancel)
        XCTAssertEqual(ChatComposerPressGesture.decide(held: 0.8, movement: 40), .cancel)
    }
}
