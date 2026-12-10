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

    func testSignalRemainsNeutralUntilFirstProbeThenShowsRedFlatlineAndRecovers() {
        var history = ServerPingHistory()
        XCTAssertEqual(history.signal, .waiting)
        XCTAssertTrue(history.trace(columns: 110).isEmpty)
        history.record(ms: 80, at: 1)
        XCTAssertEqual(history.signal, .responding)
        XCTAssertTrue(history.trace(columns: 110).contains { $0 > 0 })
        history.record(ms: nil, at: 4)
        XCTAssertEqual(history.signal, .unreachable)
        XCTAssertTrue(history.trace(columns: 110).allSatisfy { $0 == 0 })
        history.record(ms: 0, at: 7)
        XCTAssertEqual(history.signal, .responding)
        XCTAssertTrue(history.trace(columns: 110).contains { $0 < 0 })
    }

    func testHeartbeatShapeDoesNotPretendToMeasureLatency() {
        var fast = ServerPingHistory()
        var slow = ServerPingHistory()
        fast.record(ms: 20, at: 1)
        fast.record(ms: 21, at: 4)
        slow.record(ms: 420, at: 1)
        slow.record(ms: 800, at: 4)
        XCTAssertEqual(fast.trace(columns: 100), slow.trace(columns: 100))
    }


    func testRepeatedValueDoesNotCreateAnotherPulse() {
        var history = ServerPingHistory()
        history.record(ms: 72, at: 1)
        for time in [4.0, 7, 10, 13, 16] {
            history.record(ms: 72, at: time)
        }
        XCTAssertEqual(history.signal, .responding)
        XCTAssertTrue(history.trace(columns: 100).allSatisfy { $0 == 0 })
        history.record(ms: 73, at: 19)
        XCTAssertTrue(history.trace(columns: 100).contains { $0 > 0 })
    }


    func testTraceScrollsLeftWithoutAnotherNetworkProbe() {
        var history = ServerPingHistory()
        history.record(ms: 80, at: 10)
        let initial = history.trace(columns: 121, now: 10)
        let later = history.trace(columns: 121, now: 10.5)
        let first = initial.lastIndex { $0 != 0 }
        let moved = later.lastIndex { $0 != 0 }
        XCTAssertNotNil(first)
        XCTAssertNotNil(moved)
        XCTAssertLessThan(moved ?? 121, first ?? 0)
        XCTAssertTrue(history.trace(columns: 121, now: 17).allSatisfy { $0 == 0 })
        XCTAssertEqual(history.latestTime, 10)
    }

}
