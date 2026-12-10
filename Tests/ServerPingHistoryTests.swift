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
        XCTAssertTrue(history.trace(columns: 110).contains { $0.level > 0 })
        history.record(ms: nil, at: 4)
        XCTAssertEqual(history.signal, .unreachable)
        XCTAssertTrue(history.trace(columns: 110).allSatisfy { $0.level == 0 })
        history.record(ms: 0, at: 7)
        XCTAssertEqual(history.signal, .responding)
        XCTAssertTrue(history.trace(columns: 110).contains { $0.level != 0 })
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
        XCTAssertTrue(history.trace(columns: 100).allSatisfy { $0.level == 0 })
        history.record(ms: 73, at: 19)
        XCTAssertTrue(history.trace(columns: 100).contains { $0.level > 0 })
    }


    func testHeadSweepsRightWrapsAndLeavesNoBrightTrailBehind() {
        var history = ServerPingHistory()
        history.record(ms: 80, at: 10)
        func head(_ time: Double) -> Int? {
            history.trace(columns: 120, now: time).firstIndex { $0.intensity == 1 }
        }
        XCTAssertEqual(head(10.5), 10)
        XCTAssertEqual(head(11), 20)
        XCTAssertEqual(head(15.5), 110)
        XCTAssertEqual(head(16), 0)
        let atWrap = history.trace(columns: 120, now: 15.5)
        XCTAssertGreaterThan(atWrap[111].intensity, atWrap[119].intensity)
        XCTAssertGreaterThan(atWrap[0].intensity, 0)
        XCTAssertEqual(atWrap[109].intensity, 0)
        XCTAssertEqual(history.latestTime, 10)
    }

    func testForwardTailFadesToFourAlmostDarkDots() {
        var history = ServerPingHistory()
        history.record(ms: 80, at: 10)
        let light = history.trace(columns: 120, now: 11).map(\.intensity)
        let forward = Array(light.dropFirst(20).prefix { $0 > 0 })
        XCTAssertGreaterThan(forward.count, 8)
        XCTAssertEqual(forward.first, 1)
        XCTAssertTrue(zip(forward, forward.dropFirst()).allSatisfy { $0 > $1 })
        XCTAssertEqual(forward.suffix(4).count, 4)
        XCTAssertTrue(forward.suffix(4).allSatisfy { $0 > 0 && $0 < 0.06 })
    }

    func testSuccessiveChangesUseDifferentFixedWaveShapes() {
        var history = ServerPingHistory()
        history.record(ms: 80, at: 10)
        history.record(ms: 81, at: 13)
        var firstOnly = ServerPingHistory()
        firstOnly.record(ms: 80, at: 10)
        let a = firstOnly.trace(columns: 120, now: 10.58).first { $0.intensity == 1 }?.level
        let b = history.trace(columns: 120, now: 13.58).first { $0.intensity == 1 }?.level
        XCTAssertNotNil(a)
        XCTAssertNotNil(b)
        XCTAssertNotEqual(a, b)
    }
}
