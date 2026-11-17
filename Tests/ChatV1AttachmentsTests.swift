import Foundation
import XCTest
@testable import TaskFlow

/// Вложения композера чата v1 (`LOCK-CHATV1-COMPOSER-REVIEW-20261117`).
///
/// Ревью `da2685a1` нашло две гонки, и обе проверяются поведением, а не
/// текстом исходника:
///
/// * **отправка ждёт все загрузки.** Фото из галереи, файл из «Файлов» и
///   снимок камеры догружаются одновременно. Общий `Bool` отпускал отправку,
///   как только заканчивалась первая загрузка, и сообщение уходило без
///   второго файла;
/// * **успешная отправка снимает только отправленное.** `send()` запоминает
///   `id` на момент нажатия, поэтому вложение, догруженное за время запроса,
///   остаётся в ожидании, а не стирается вместе с отправленным.
///
/// Сети и SwiftUI здесь нет: проверяется состояние экрана, которое видит
/// композер (`isUploading` держит `ChatV1ComposerPolicy.canSend` закрытым).
@MainActor
final class ChatV1AttachmentsTests: XCTestCase {
    private func attachment(_ id: String) -> ApiChatAttachment {
        ApiChatAttachment(id: id, fileName: id + ".jpg", mime: "image/jpeg", size: 1)
    }

    // MARK: - Счётчик загрузок

    /// Две загрузки сразу: конец первой отправку не открывает.
    func testSendStaysClosedUntilEveryUploadFinishes() {
        let attachments = ChatV1Attachments()
        attachments.beginUpload()
        attachments.beginUpload()
        XCTAssertTrue(attachments.isUploading)

        attachments.endUpload()
        XCTAssertTrue(
            attachments.isUploading,
            "конец первой из двух загрузок открыл отправку: сообщение уйдёт без второго файла"
        )

        attachments.endUpload()
        XCTAssertFalse(attachments.isUploading)
    }

    func testSendIsOpenWhenNothingUploads() {
        XCTAssertFalse(ChatV1Attachments().isUploading)
    }

    /// Загрузок может быть больше двух, и счёт ведётся по каждой: пока хоть
    /// одна в пути, отправка закрыта.
    func testThreeUploadsCountedIndividually() {
        let attachments = ChatV1Attachments()
        attachments.beginUpload()
        attachments.beginUpload()
        attachments.beginUpload()
        attachments.endUpload()
        attachments.endUpload()
        XCTAssertTrue(attachments.isUploading)
        attachments.endUpload()
        XCTAssertFalse(attachments.isUploading)
    }

    /// Лишний конец не уводит счётчик в минус и не замораживает отправку:
    /// следующая загрузка снова её закрывает.
    func testExtraEndDoesNotFreezeTheCounter() {
        let attachments = ChatV1Attachments()
        attachments.endUpload()
        XCTAssertFalse(attachments.isUploading)
        attachments.beginUpload()
        XCTAssertTrue(attachments.isUploading)
        attachments.endUpload()
        XCTAssertFalse(attachments.isUploading)
    }

    // MARK: - Отправка и очистка

    func testSendTakesTheAttachmentsOnScreen() {
        let attachments = ChatV1Attachments()
        attachments.add(attachment("a"))
        attachments.add(attachment("b"))
        XCTAssertEqual(attachments.idsForSend(), ["a", "b"])
        XCTAssertEqual(attachments.count, 2)
    }

    func testSentAttachmentsLeaveThePendingList() {
        let attachments = ChatV1Attachments()
        attachments.add(attachment("a"))
        attachments.add(attachment("b"))
        let ids = attachments.idsForSend()
        attachments.removeSent(ids)
        XCTAssertTrue(attachments.pending.isEmpty)
    }

    /// Вложение, догруженное, пока шёл запрос, — новое, а не отправленное:
    /// успех снимает ровно отправленный список и оставляет его в ожидании.
    func testAttachmentAddedWhileSendingSurvivesSuccessfulSend() {
        let attachments = ChatV1Attachments()
        attachments.add(attachment("a"))
        let ids = attachments.idsForSend()
        // Пока запрос в пути, догрузился второй файл.
        attachments.add(attachment("b"))
        attachments.removeSent(ids)
        XCTAssertEqual(attachments.pending.map(\.id), ["b"])
    }

    func testRemovingOneAttachmentKeepsTheRest() {
        let attachments = ChatV1Attachments()
        attachments.add(attachment("a"))
        attachments.add(attachment("b"))
        attachments.remove(id: "a")
        XCTAssertEqual(attachments.pending.map(\.id), ["b"])
        attachments.remove(id: "b")
        XCTAssertTrue(attachments.pending.isEmpty)
    }

    // MARK: - Ошибка загрузки

    func testFailureIsShownAndCanBeCleared() {
        let attachments = ChatV1Attachments()
        attachments.fail("нет сети")
        XCTAssertEqual(attachments.error, "нет сети")
        attachments.clearError()
        XCTAssertNil(attachments.error)
    }
}
