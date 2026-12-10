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


    func testHeadSweepsRightAndOverwritesThePreviousPassOnWrap() {
        var history = ServerPingHistory()
        history.record(ms: 80, at: 10)
        func head(_ time: Double) -> Int? {
            history.trace(columns: 120, now: time).firstIndex { $0.intensity == 1 }
        }
        XCTAssertEqual(head(10.5), 12)
        XCTAssertEqual(head(11), 24)
        XCTAssertEqual(head(14.5), 108)
        XCTAssertEqual(head(15), 0)

        let beforeWrap = history.trace(columns: 120, now: 14.5)
        let afterWrap = history.trace(columns: 120, now: 15.25)
        XCTAssertEqual(beforeWrap[119].intensity, 0)
        XCTAssertGreaterThan(afterWrap[119].intensity, 0)
        XCTAssertGreaterThan(afterWrap[4].intensity, afterWrap[20].intensity)
        XCTAssertEqual(history.latestTime, 10)
    }

    func testOldTraceDoesNotFlashDarkWhenHeadWraps() {
        var history = ServerPingHistory()
        history.record(ms: 80, at: 10)
        history.record(ms: 84, at: 14.24)
        let before = history.trace(columns: 120, now: 14.99)
        let after = history.trace(columns: 120, now: 15)

        // The tooth on the right and its baseline should age by one dot,
        // not switch brightness just because the head moved to the left.
        XCTAssertGreaterThan(abs(before[115].level), 0.1)
        for column in [28, 60, 90, 110, 115, 119] {
            XCTAssertEqual(before[column].level, after[column].level, accuracy: 1e-8)
            XCTAssertLessThan(abs(before[column].intensity - after[column].intensity), 0.04)
        }
    }

    func testStationaryWaveIsOverwrittenRatherThanDraggedAcrossTheGrid() {
        var history = ServerPingHistory()
        history.record(ms: 80, at: 10)
        let a = history.trace(columns: 120, now: 11)
        let b = history.trace(columns: 120, now: 12)
        let c = history.trace(columns: 120, now: 15.05)
        let d = history.trace(columns: 120, now: 15.8)
        XCTAssertGreaterThan(a[12].level, 0)
        XCTAssertEqual(a[12].level, b[12].level, accuracy: 1e-8)
        XCTAssertEqual(a[12].level, c[12].level, accuracy: 1e-8)
        XCTAssertLessThan(c[12].intensity, a[12].intensity)
        XCTAssertEqual(d[12].level, 0)
    }

    func testFourDimDotsSeparateTheFreshLineFromThePreviousPass() {
        var history = ServerPingHistory()
        history.record(ms: 80, at: 10)
        let light = history.trace(columns: 120, now: 15 + 20.0 / 24).map(\.intensity)
        XCTAssertGreaterThan(light[19], 0.7)
        XCTAssertEqual(light[20], 1)
        XCTAssertTrue(light[21...24].allSatisfy { $0 > 0 && $0 < 0.06 })
        XCTAssertGreaterThan(light[28], light[24])
        XCTAssertLessThan(light[119], light[0])
    }

    func testDarkGapKeepsItsWidthAcrossTheGridEdge() {
        var history = ServerPingHistory()
        history.record(ms: 80, at: 10)
        let light = history.trace(columns: 120, now: 19 + 22.0 / 24).map(\.intensity)
        XCTAssertEqual(light[118], 1)
        XCTAssertTrue([119, 0, 1, 2].allSatisfy { light[$0] > 0 && light[$0] < 0.06 })
        XCTAssertGreaterThan(light[3], 0.06)
    }

    func testTwoConsecutivePeaksGetTwoThenThreeDotsOfRightwardOffset() {
        var history = ServerPingHistory()
        history.record(ms: 80, at: 10)
        history.record(ms: 81, at: 12.5)
        let trace = history.trace(columns: 120, now: 14)
        let first = (0..<30).max { trace[$0].level < trace[$1].level }
        let second = (60..<90).max { trace[$0].level < trace[$1].level }
        // Unshifted crests would land at dot 10 and dot 70.
        XCTAssertEqual(first, 12)
        XCTAssertEqual(second, 73)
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
