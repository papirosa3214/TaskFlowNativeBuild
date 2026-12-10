import XCTest
#if canImport(TaskFlow)
@testable import TaskFlow
#endif

final class ServerPingHistoryTests: XCTestCase {
    func testTimeoutBreaksTheLineWithoutBecomingZero() {
        var history = ServerPingHistory()
        history.record(ms: 25, at: 1)
        history.record(ms: nil, at: 4)
        history.record(ms: 100, at: 7)
        XCTAssertEqual(history.runs.map { $0.map(\.ms) }, [[25], [100]])
    }

    func testRealZeroIsKeptButOldSamplesArePruned() {
        var history = ServerPingHistory()
        history.record(ms: 99, at: 1)
        history.record(ms: 0, at: 92)
        XCTAssertEqual(history.runs.map { $0.map(\.ms) }, [[0]])
        XCTAssertEqual(history.latestTime, 92)
    }

    func testSamplingPauseDoesNotConnectSeparateRuns() {
        var history = ServerPingHistory()
        history.record(ms: 25, at: 1)
        history.record(ms: 27, at: 4)
        history.record(ms: 100, at: 24)
        XCTAssertEqual(history.runs.map { $0.map(\.ms) }, [[25, 27], [100]])
    }
}
