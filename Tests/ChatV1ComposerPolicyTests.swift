import Foundation
import XCTest
@testable import TaskFlow

/// Правила ввода нового экрана чата v1
/// (LOCK-CHATV1-COMPOSER-20261117).
///
/// Здесь только то, что экран решает сам: годен ли ввод к отправке, какой
/// режим работы показать из сохранённого, по какому ключу его кладут в
/// `UserDefaults` и когда личная переписка ролей доступна только на чтение.
/// Ключ режима и правило доступности задаёт `ChatV1ComposerPolicy`.
final class ChatV1ComposerPolicyTests: XCTestCase {
    // MARK: - Ключ режима работы

    func testStopUsesBuzzWorkWithoutAStreamingRow() throws {
        func status(_ json: String) throws -> ChatComposerStatus {
            try JSONDecoder().decode(ChatComposerStatus.self, from: Data(json.utf8))
        }
        XCTAssertTrue(try status(#"{"buzz_work":{"queued":0,"running":true,"can_stop":true}}"#)
            .canStopTurn(streaming: false))
        XCTAssertTrue(try status(#"{"buzz_work":{"queued":1,"running":false,"can_stop":true}}"#)
            .canStopTurn(streaming: false))
        XCTAssertFalse(try status(#"{"buzz_work":{"queued":0,"running":true,"can_stop":false}}"#)
            .canStopTurn(streaming: true))
        XCTAssertTrue(try status("{}").canStopTurn(streaming: true))
    }

    func testModeStorageKeyIsTheSameAsOldScreen() {
        XCTAssertEqual(
            ChatV1ComposerPolicy.modeStorageKey(createdBy: "u-owner", chatID: "chat-42"),
            "roleChat.mode.u-owner.chat-42"
        )
    }

    // MARK: - Начальный режим

    func testSavedPlanSurvivesForChatWithOwnSettings() {
        XCTAssertEqual(
            ChatV1ComposerPolicy.initialMode(savedRawValue: "plan", hasOwnSettings: true, available: [.work, .plan, .goal]),
            .plan
        )
    }

    /// Исследование владелец видит только у ролей-исследователей: сохранённый
    /// режим, которого в этом чате нет, показывает работу.
    func testResearchIsHiddenForChatWithOwnSettings() {
        XCTAssertEqual(
            ChatV1ComposerPolicy.initialMode(savedRawValue: "deep_research", hasOwnSettings: true, available: [.work, .plan, .goal]),
            .work
        )
    }

    func testSavedGoalStaysForGroupChatThatHasGoal() {
        XCTAssertEqual(
            ChatV1ComposerPolicy.initialMode(savedRawValue: "goal", hasOwnSettings: false, available: [.work, .plan, .goal]),
            .goal
        )
    }

    func testSavedModeOutsideChatFallsBackToWork() {
        XCTAssertEqual(
            ChatV1ComposerPolicy.initialMode(savedRawValue: "deep_research", hasOwnSettings: false, available: [.work, .plan]),
            .work
        )
    }

    func testNothingSavedStartsFromWork() {
        XCTAssertEqual(
            ChatV1ComposerPolicy.initialMode(savedRawValue: nil, hasOwnSettings: true, available: [.work, .plan]),
            .work
        )
    }

    func testUnknownSavedValueStartsFromWork() {
        XCTAssertEqual(
            ChatV1ComposerPolicy.initialMode(savedRawValue: "мусор", hasOwnSettings: false, available: [.work, .plan]),
            .work
        )
    }

    // MARK: - Режим после смены состава чата

    func testModeThatDisappearedFromChatSnapshotFallsBackToWork() {
        XCTAssertEqual(
            ChatV1ComposerPolicy.clampedMode(.goal, hasOwnSettings: false, available: [.work, .plan]),
            .work
        )
        XCTAssertEqual(
            ChatV1ComposerPolicy.clampedMode(.goal, hasOwnSettings: false, available: [.work, .plan, .goal]),
            .goal
        )
    }

    // MARK: - Годен ли ввод к отправке

    func testEmptyDraftWithoutAttachmentsIsNotSendable() {
        XCTAssertFalse(ChatV1ComposerPolicy.canSend(text: "", attachmentCount: 0, isSending: false, isUploading: false))
        XCTAssertFalse(ChatV1ComposerPolicy.canSend(text: "   \n", attachmentCount: 0, isSending: false, isUploading: false))
    }

    func testTextIsSendable() {
        XCTAssertTrue(ChatV1ComposerPolicy.canSend(text: "привет", attachmentCount: 0, isSending: false, isUploading: false))
    }

    /// Вложение без текста — полноценное сообщение (как у прежнего экрана).
    func testAttachmentWithoutTextIsSendable() {
        XCTAssertTrue(ChatV1ComposerPolicy.canSend(text: "", attachmentCount: 1, isSending: false, isUploading: false))
    }

    func testSendingBlocksSecondSend() {
        XCTAssertFalse(ChatV1ComposerPolicy.canSend(text: "привет", attachmentCount: 1, isSending: true, isUploading: false))
    }

    /// Пока файл не догрузился, отправки нет: иначе сообщение ушло бы без него.
    func testUploadBlocksSend() {
        XCTAssertFalse(ChatV1ComposerPolicy.canSend(text: "привет", attachmentCount: 0, isSending: false, isUploading: true))
    }

    // MARK: - Личная переписка ролей только на чтение

    func testDirectRoomWithMeIsWritable() {
        XCTAssertFalse(
            ChatV1ComposerPolicy.isReadOnly(roomKind: "dm", memberIDs: ["u-owner", "role-1"], currentUserID: "u-owner")
        )
    }

    func testForeignDirectRoomIsReadOnly() {
        XCTAssertTrue(
            ChatV1ComposerPolicy.isReadOnly(roomKind: "dm", memberIDs: ["role-1", "role-2"], currentUserID: "u-owner")
        )
    }

    /// Без известного пользователя состав не подтверждён — писать нельзя,
    /// как и у прежнего экрана.
    func testDirectRoomWithoutCurrentUserIsReadOnly() {
        XCTAssertTrue(
            ChatV1ComposerPolicy.isReadOnly(roomKind: "dm", memberIDs: ["u-owner", "role-1"], currentUserID: nil)
        )
    }

    func testGroupAndTaskRoomsAreWritable() {
        XCTAssertFalse(
            ChatV1ComposerPolicy.isReadOnly(roomKind: "group", memberIDs: ["role-1"], currentUserID: "u-owner")
        )
        XCTAssertFalse(
            ChatV1ComposerPolicy.isReadOnly(roomKind: "", memberIDs: [], currentUserID: "u-owner")
        )
    }

    // MARK: - Пилюля над полем

    func testComposerStatusEventReloadsOnlyThisChat() {
        XCTAssertEqual(
            ChatV1ComposerPolicy.chromeSignal(eventType: "chat.composer_status", payloadChatID: "chat-1", chatID: "chat-1"),
            .reloadStatus
        )
        XCTAssertNil(
            ChatV1ComposerPolicy.chromeSignal(eventType: "chat.composer_status", payloadChatID: "chat-2", chatID: "chat-1")
        )
        XCTAssertNil(
            ChatV1ComposerPolicy.chromeSignal(eventType: "chat.composer_status", payloadChatID: nil, chatID: "chat-1")
        )
    }

    func testWorkPlanEventIsForTheStrip() {
        XCTAssertEqual(
            ChatV1ComposerPolicy.chromeSignal(eventType: "chat:work_plan", payloadChatID: "chat-9", chatID: "chat-1"),
            .workPlan
        )
    }

    func testOtherEventsDoNotTouchThePill() {
        XCTAssertNil(
            ChatV1ComposerPolicy.chromeSignal(eventType: "chats:v1:event", payloadChatID: "chat-1", chatID: "chat-1")
        )
    }

    func testQueuedSendStaysOutOfTheFeed() {
        XCTAssertTrue(ChatV1ComposerPolicy.acceptedSendIsQueued(true))
        XCTAssertFalse(ChatV1ComposerPolicy.acceptedSendIsQueued(false))
        XCTAssertFalse(ChatV1ComposerPolicy.acceptedSendIsQueued(nil))
    }

    func testTurnChromeIsSentUntilServerStarts() {
        XCTAssertEqual(
            ChatV1ComposerPolicy.turnChrome(isWorking: false, queued: false, awaitingServerStart: true),
            .sent
        )
        XCTAssertEqual(
            ChatV1ComposerPolicy.turnChrome(isWorking: false, queued: true, awaitingServerStart: true),
            .queued
        )
        XCTAssertEqual(
            ChatV1ComposerPolicy.turnChrome(isWorking: true, queued: false, awaitingServerStart: true),
            .working
        )
        XCTAssertEqual(
            ChatV1ComposerPolicy.turnChrome(isWorking: false, queued: false, awaitingServerStart: false),
            .none
        )
    }
}
