import XCTest
@testable import TaskFlow

final class KnowledgeDocumentDestinationTests: XCTestCase {
    func testLiveNoteOpensOriginalEditor() {
        XCTAssertEqual(KnowledgeDocumentDestination.resolve(noteId: "note", documentId: "index", datasetId: "set"), .note("note"))
    }
    func testNoteWithoutIndexStillOpensEditor() {
        XCTAssertEqual(KnowledgeDocumentDestination.resolve(noteId: "note", documentId: nil, datasetId: nil), .note("note"))
    }
    func testArchivedNoteOpensIndexInsteadOfDeletedOriginal() {
        XCTAssertEqual(KnowledgeDocumentDestination.resolve(noteId: "deleted", archived: true, documentId: "index", datasetId: "set"), .indexed(documentId: "index", datasetId: "set"))
    }
    func testExternalFileKeepsDatasetIdentity() {
        XCTAssertEqual(KnowledgeDocumentDestination.resolve(noteId: nil, documentId: "pdf", datasetId: "contracts"), .indexed(documentId: "pdf", datasetId: "contracts"))
    }
    func testMissingAndEmptyIdentifiersAreNotOpenable() {
        XCTAssertNil(KnowledgeDocumentDestination.resolve(noteId: nil, documentId: nil, datasetId: "set"))
        XCTAssertNil(KnowledgeDocumentDestination.resolve(noteId: "", documentId: "", datasetId: "set"))
    }
    func testSearchChunksWithSameFileNameKeepDatasetIdentity() throws {
        let first = try JSONDecoder().decode(ApiKnowledgeChunk.self, from: Data(#"{"document_name":"recipe.md","dataset_id":"one","ragflow_id":"a","text":"Общий текст"}"#.utf8))
        let second = try JSONDecoder().decode(ApiKnowledgeChunk.self, from: Data(#"{"document_name":"recipe.md","dataset_id":"two","ragflow_id":"b","text":"Общий текст"}"#.utf8))
        XCTAssertNotEqual(first.id, second.id)
    }
    func testSearchChunksWithSamePrefixRemainDistinct() throws {
        let prefix = String(repeating: "a", count: 30)
        func chunk(_ suffix: String) throws -> ApiKnowledgeChunk {
            let json = ["document_name":"recipe.md","text":prefix + suffix]
            return try JSONDecoder().decode(ApiKnowledgeChunk.self, from: JSONSerialization.data(withJSONObject: json))
        }
        XCTAssertNotEqual(try chunk("first").id, try chunk("second").id)
    }

}
