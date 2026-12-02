import XCTest
@testable import TaskFlow

final class KnowledgeDocumentEditorTests: XCTestCase {
    private func body(_ text: String = "Исходник", editable: Bool = true, revision: String = "v1") throws -> ApiKnowledgeDocumentBody {
        let json: [String: Any] = ["markdown":text,"source_text":text,"editable":editable,"revision":revision]
        return try JSONDecoder().decode(ApiKnowledgeDocumentBody.self, from: JSONSerialization.data(withJSONObject: json))
    }
    @MainActor
    func testReadOnlyDocumentCannotBeEditedOrSaved() async throws {
        var saves = 0
        let model = KnowledgeDocumentEditorViewModel(fetch: { try self.body(editable: false) }, replace: { _, _ in saves += 1; return try self.body() })
        await model.load(); model.beginEditing(); await model.save()
        XCTAssertFalse(model.canEdit); XCTAssertFalse(model.isEditing); XCTAssertEqual(saves, 0)
    }
    @MainActor
    func testSaveSendsExactDraftAndReadRevisionThenAdoptsServerResult() async throws {
        var sent: [String] = []
        let model = KnowledgeDocumentEditorViewModel(fetch: { try self.body() }, replace: { text, revision in
            sent = [text, revision]; return try self.body("Подтверждён сервером", revision: "v2")
        })
        await model.load(); model.beginEditing(); model.draft = "  новый текст\n"
        await model.save()
        XCTAssertEqual(sent, ["  новый текст\n", "v1"])
        XCTAssertEqual(model.document?.markdown, "Подтверждён сервером")
        XCTAssertEqual(model.document?.revision, "v2")
        XCTAssertFalse(model.isEditing); XCTAssertFalse(model.isSaving); XCTAssertNil(model.errorMessage)
    }
    @MainActor
    func testConflictKeepsDraftAndOriginalVersionForExplicitRetry() async throws {
        struct Conflict: LocalizedError { var errorDescription: String? { "Документ уже изменён" } }
        let model = KnowledgeDocumentEditorViewModel(fetch: { try self.body() }, replace: { _, _ in throw Conflict() })
        await model.load(); model.beginEditing(); model.draft = "Мой черновик"
        await model.save()
        XCTAssertTrue(model.isEditing); XCTAssertFalse(model.isSaving)
        XCTAssertEqual(model.draft, "Мой черновик"); XCTAssertEqual(model.document?.revision, "v1")
        XCTAssertEqual(model.errorMessage, "Документ уже изменён")
    }
    @MainActor
    func testCancelDiscardsDraftWithoutNetworkWrite() async throws {
        var saves = 0
        let model = KnowledgeDocumentEditorViewModel(fetch: { try self.body() }, replace: { _, _ in saves += 1; return try self.body() })
        await model.load(); model.beginEditing(); model.draft = "Не сохранять"; model.cancelEditing()
        XCTAssertFalse(model.isEditing); XCTAssertEqual(model.draft, "Исходник"); XCTAssertEqual(saves, 0)
    }
    func testOlderServerIsReadOnly() throws {
        let body = try JSONDecoder().decode(ApiKnowledgeDocumentBody.self, from: Data(#"{"markdown":"старый сервер"}"#.utf8))
        XCTAssertFalse(body.editable); XCTAssertNil(body.sourceText); XCTAssertNil(body.revision)
    }
    @MainActor
    func testInputDuringSaveRemainsInEditorWithConfirmedNewRevision() async throws {
        var release: CheckedContinuation<ApiKnowledgeDocumentBody, Error>?
        let started = expectation(description: "сохранение началось")
        let model = KnowledgeDocumentEditorViewModel(fetch: { try self.body() }, replace: { _, _ in
            try await withCheckedThrowingContinuation { release = $0; started.fulfill() }
        })
        await model.load(); model.beginEditing(); model.draft = "Отправленный снимок"
        let saving = Task { await model.save() }
        await fulfillment(of: [started], timeout: 2)
        model.draft = "Новый ввод во время запроса"
        release?.resume(returning: try body("Отправленный снимок", revision: "v2"))
        await saving.value
        XCTAssertTrue(model.isEditing)
        XCTAssertEqual(model.draft, "Новый ввод во время запроса")
        XCTAssertEqual(model.document?.revision, "v2")
    }

}
