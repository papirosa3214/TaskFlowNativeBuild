import XCTest
@testable import TaskFlow

final class PlanWorkIntervalsPresentationTests: XCTestCase {
    private func line(_ state: String = "blocked", spans: [TFPlanStepSpan] = []) -> TaskPlanStepLine {
        TaskPlanStepLine(id: "builder", roleKey: "builder", roleTitle: "Разработчик", state: state,
                         done: state == "done", skipped: false,
                         startedAt: "2026-12-02 06:14:00", endedAt: "2026-12-02 06:51:00",
                         blockReason: "Нет доступа", reworkCount: 2, spans: spans)
    }

    func testThreePairsRemainSeparateDuringBlock() {
        let step = line(spans: [
            .init(startedAt: "2026-12-02 06:14:00", endedAt: "2026-12-02 06:23:00"),
            .init(startedAt: "2026-12-02 06:33:00", endedAt: "2026-12-02 06:40:00"),
            .init(startedAt: "2026-12-02 06:46:00", endedAt: "2026-12-02 06:51:00")
        ])
        XCTAssertEqual(TFPlanStepTime.text(step, state: .blocked), "09:14 → 09:23\n09:33 → 09:40\n09:46 → 09:51")
    }

    func testUnknownEndOnStoppedStepDoesNotBecomeNow() {
        let step = line(spans: [.init(startedAt: "2026-12-02 06:14:00", endedAt: nil)])
        XCTAssertEqual(TFPlanStepTime.text(step, state: .blocked), "09:14 → —")
        let window = TFPlanStepWindow([line("done")])!
        XCTAssertTrue(window.bars(step).isEmpty)
    }

    func testShortWorkDoesNotPaintAcrossPause() {
        let step = line("done", spans: [
            .init(startedAt: "2026-12-02 06:14:00", endedAt: "2026-12-02 06:14:01"),
            .init(startedAt: "2026-12-02 06:14:02", endedAt: "2026-12-02 06:51:00")
        ])
        let bars = TFPlanStepWindow([step])!.bars(step)
        XCTAssertEqual(bars.count, 2)
        if bars.count == 2 { XCTAssertLessThan(bars[0].start + bars[0].width, bars[1].start) }
    }

    func testOrdinaryBlockDoesNotShowHistoricalReturnArrow() {
        XCTAssertFalse(line().showsRework)
    }

    func testLongHistoryIsNotTruncated() {
        let step = line("done", spans: (0..<5).map { index in
            TFPlanStepSpan(startedAt: "2026-12-02 06:\(20 + index * 2):00", endedAt: "2026-12-02 06:\(21 + index * 2):00")
        })
        XCTAssertEqual(TFPlanStepTime.text(step, state: .done).split(separator: "\n").count, 5)
    }
    func testReturnArrowRequiresConfirmedCurrentReturn() {
        var step = line("working")
        XCTAssertFalse(step.showsRework)
        step.isRework = true
        XCTAssertTrue(step.showsRework)
        step.isRework = false
        XCTAssertFalse(step.showsRework)
    }

    func testOnlyActiveOpenIntervalAdvancesWindow() {
        var step = line("working", spans: [.init(startedAt: "2026-12-02 06:14:00", endedAt: nil)])
        step = TaskPlanStepLine(id: step.id, roleKey: step.roleKey, roleTitle: step.roleTitle,
                               state: step.state, done: false, skipped: false, startedAt: step.startedAt,
                               endedAt: nil, spans: step.spans)
        let early = DateFormats.sqliteUTC("2026-12-02 06:20:00")!
        let later = DateFormats.sqliteUTC("2026-12-02 06:23:00")!
        XCTAssertEqual(TFPlanStepWindow([step], now: early)?.upper, early)
        XCTAssertEqual(TFPlanStepWindow([step], now: later)?.upper, later)
        XCTAssertEqual(TFPlanStepTime.text(step, state: .working), "09:14 → идёт")
        let stopped = line("blocked", spans: [.init(startedAt: "2026-12-02 06:14:00", endedAt: "2026-12-02 06:23:00")])
        XCTAssertEqual(TFPlanStepWindow([stopped], now: later.addingTimeInterval(600))?.upper, later)
    }

    func testExecutorDTOReadsCurrentReturnAndKeepsOldResponseCompatible() throws {
        let old = Data(#"{"state":"blocked","done":false,"skipped":false,"position":1,"rework_count":2}"#.utf8)
        let legacy = try JSONDecoder().decode(APIClient.ExecutorIntervalStep.self, from: old)
        XCTAssertNil(legacy.isRework)
        let current = Data(#"{"state":"working","done":false,"skipped":false,"position":1,"rework_count":1,"is_rework":true,"intervals":[{"started_at":"2026-12-02 06:14:00","ended_at":null}]}"#.utf8)
        let step = try JSONDecoder().decode(APIClient.ExecutorIntervalStep.self, from: current)
        XCTAssertEqual(step.isRework, true)
        XCTAssertEqual(step.intervals?.first?.startedAt, "2026-12-02 06:14:00")
        XCTAssertNil(step.intervals?.first?.endedAt)
    }

}
