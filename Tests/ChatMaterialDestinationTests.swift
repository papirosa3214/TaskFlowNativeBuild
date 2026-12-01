import Foundation
import XCTest
@testable import TaskFlow

final class ChatMaterialDestinationTests: XCTestCase {
    let id = "aae18cc4-1dcc-4ea9-80a9-ee4b0e5ea9ad"
    func testLibraryLinkOpensOriginalNote() {
        XCTAssertEqual(ChatMaterialDestination.resolve("note://" + id), .note(id))
    }
    func testLegacyTaskFlowLinkOpensOriginalNote() {
        XCTAssertEqual(ChatMaterialDestination.resolve("taskflow://note/" + id), .note(id))
        for suffix in ["/extra", "?secret=1", "#fragment"] {
            XCTAssertNil(ChatMaterialDestination.resolve("taskflow://note/" + id + suffix))
        }
        XCTAssertNil(ChatMaterialDestination.resolve("taskflow://task/" + id))
        XCTAssertNil(ChatMaterialDestination.resolve("taskflow://note/not-a-uuid"))
    }
    func testExistingDocumentIDStillOpensNote() {
        XCTAssertEqual(ChatMaterialDestination.resolve(id, kind: "document"), .note(id))
        XCTAssertEqual(ChatMaterialDestination.resolve(id, kind: "artifact"), .note(id))
        XCTAssertNil(ChatMaterialDestination.resolve(id, kind: "file"))
    }
    func testTaskLinkStaysInternal() {
        XCTAssertEqual(ChatMaterialDestination.resolve("task://" + id), .task(id))
    }
    func testFileLinkOpensFileScreen() {
        XCTAssertEqual(ChatMaterialDestination.resolve("filepath:src/a.ts:23"), .file(path: "src/a.ts", line: 23))
        XCTAssertEqual(ChatMaterialDestination.resolve("filepath:src/a.ts"), .file(path: "src/a.ts", line: nil))
        XCTAssertEqual(ChatMaterialDestination.resolve("filepath:/Users/max/Проекты/X/a.swift:7-9"),
                       .file(path: "/Users/max/Проекты/X/a.swift", line: 7))
        for bad in ["filepath:", "filepath: ", "filepath:src/a b.ts", "filepath://host/a.ts"] {
            XCTAssertNil(ChatMaterialDestination.resolve(bad), bad)
        }
    }

    func testExternalLinkAndUnopenablePaths() {
        XCTAssertEqual(ChatMaterialDestination.resolve("https://example.com/report"), .web(URL(string: "https://example.com/report")!))
        for ref in ["/tmp/backup.db", "docs/report.md", "file:///tmp/report.md", "note://", "note://../secret", "javascript:alert(1)"] {
            XCTAssertNil(ChatMaterialDestination.resolve(ref))
        }
    }
}
