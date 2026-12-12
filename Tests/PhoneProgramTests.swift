import XCTest
@testable import TaskFlow

final class PhoneProgramTests: XCTestCase {
    func testStreamingAndHistoryHaveSameProgram() throws {
        let start = "```openui-swift\nroot = Col([])\n"
        for closing in ["", "`", "``", "```"] {
            let program = try XCTUnwrap(PhoneProgram(start + closing, streaming: true))
            XCTAssertEqual(program.source, "root = Col([])\n")
            XCTAssertEqual(program.streaming, closing != "```")
        }
        let history = try XCTUnwrap(PhoneProgram(start + "```", streaming: false))
        XCTAssertFalse(history.streaming)
        XCTAssertEqual(history.source, "root = Col([])\n")
    }

    func testDoesNotInterceptLegacyContent() {
        for language in ["openui", "html", "widget", "json", "tf-json", "swift"] {
            XCTAssertNil(PhoneProgram("```\(language)\ncontent\n```", streaming: false))
        }
    }
}
