import XCTest
@testable import TaskFlow

final class MemoryEssenceViewModelTests: XCTestCase {
    private struct Failure: LocalizedError {
        var errorDescription: String? { "Сервер недоступен" }
    }
    private func envelope(_ chats: String = "[]") throws -> MemoryEssenceEnvelope {
        try JSONDecoder().decode(MemoryEssenceEnvelope.self, from: Data(("{\"chats\":" + chats + "}").utf8))
    }
    private func result(_ failed: Int = 0) throws -> MemoryEssenceExportResult {
        try JSONDecoder().decode(MemoryEssenceExportResult.self, from: Data("{\"exported\":2,\"failed\":\(failed),\"skipped\":0}".utf8))
    }
    @MainActor
    func testLoadShowsLoadingBeforeRequestReturns() async throws {
        var loadingDuringFetch = false
        var model: MemoryEssenceViewModel!
        model = MemoryEssenceViewModel(fetch: {
            loadingDuringFetch = model.isLoading
            return try self.envelope()
        }, send: { _ in try self.result() })
        await model.load()
        XCTAssertTrue(loadingDuringFetch)
        XCTAssertFalse(model.isLoading)
        XCTAssertTrue(model.hasLoaded)
    }
    @MainActor
    func testPartialExportExplainsFailureAndRefreshesSnapshot() async throws {
        var reads = 0
        var sent: [String] = []
        let model = MemoryEssenceViewModel(fetch: {
            reads += 1
            return try self.envelope()
        }, send: { id in sent.append(id); return try self.result(1) })
        await model.export(chatId: "chosen-chat")
        XCTAssertEqual(sent, ["chosen-chat"])
        XCTAssertEqual(reads, 1)
        XCTAssertTrue(model.errorMessage?.contains("1") == true)
        XCTAssertNil(model.exportingChatId)
    }
    @MainActor
    func testRefreshFailureAfterExportIsNotErased() async throws {
        let model = MemoryEssenceViewModel(fetch: { throw Failure() }, send: { _ in try self.result() })
        await model.export(chatId: "chat")
        XCTAssertEqual(model.errorMessage, "Сервер недоступен")
        XCTAssertFalse(model.hasLoaded)
        XCTAssertFalse(model.isLoading)
    }
    @MainActor
    func testSuccessfulRetryClearsError() async throws {
        var failing = true
        let model = MemoryEssenceViewModel(fetch: {
            if failing { throw Failure() }
            return try self.envelope()
        }, send: { _ in try self.result() })
        await model.load()
        XCTAssertNotNil(model.errorMessage)
        failing = false
        await model.load()
        XCTAssertNil(model.errorMessage)
        XCTAssertTrue(model.hasLoaded)
    }
    @MainActor
    func testFailedReloadKeepsLastSnapshot() async throws {
        var failing = false
        let model = MemoryEssenceViewModel(fetch: {
            if failing { throw Failure() }
            return try self.envelope("[{\"chat_id\":\"chat\",\"role\":\"builder\",\"entries\":2,\"unsynced\":1,\"last\":[]}]")
        }, send: { _ in try self.result() })
        await model.load()
        failing = true
        await model.load()
        XCTAssertEqual(model.chats.map(\.chatId), ["chat"])
        XCTAssertNotNil(model.errorMessage)
    }
}
