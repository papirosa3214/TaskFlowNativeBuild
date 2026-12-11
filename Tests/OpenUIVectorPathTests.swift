import XCTest
import SwiftUI
#if canImport(TaskFlow)
@testable import TaskFlow
#endif
final class OpenUIVectorPathTests: XCTestCase {
    func testReadsRelativeGeometryAndClosesPath() throws {
        let path = try XCTUnwrap(OpenUIVectorPath.read("M10 10 h20 v30 h-20 Z"))
        XCTAssertEqual(path.boundingBoxOfPath, CGRect(x: 10, y: 10, width: 20, height: 30))
    }
    func testArcUsesSvgEndpointSemantics() throws {
        let path = try XCTUnwrap(OpenUIVectorPath.read("M0 10 A10 10 0 0 1 20 10"))
        XCTAssertEqual(path.currentPoint.x, 20, accuracy: 0.001)
        XCTAssertEqual(path.currentPoint.y, 10, accuracy: 0.001)
        XCTAssertGreaterThan(path.boundingBoxOfPath.height, 9.9)
    }
    func testRejectsMalformedGeometryWithoutLooping() {
        XCTAssertNil(OpenUIVectorPath.read("M not-a-path"))
        XCTAssertNil(OpenUIVectorPath.read("L 1 2"))
    }
    func testReadsOriginalLucideArtwork() throws {
        let shapes = try XCTUnwrap(OpenUIVectorShape.read(#"<path d="M12 3v18"/><circle cx="12" cy="12" r="3"/>"#))
        XCTAssertEqual(shapes.count, 2)
    }
}
