import XCTest
@testable import TaskFlow

/// Полотно «Координации»: уровни этапов, видимые связи и то, какую правку плана
/// собирает каждый плюс. Чистая логика, симулятор не нужен.
final class CoordinationBoardTests: XCTestCase {
    private func node(_ slot: String, role: String = "builder", skipped: Bool = false) -> ApiCollaborationPlanNode {
        ApiCollaborationPlanNode(
            slotKey: slot, roleKey: role, required: true, expectedResult: "Результат \(slot)",
            instructions: nil, origin: nil, addedBy: nil, addedReason: nil, iteration: nil, reworkOfKey: nil,
            skippedAt: skipped ? "2026-11-05" : nil, skipReason: nil, taskId: nil, taskTitle: nil, executionState: nil,
            sourcePlanStatus: nil, sourcePlanVersion: nil, sourcePlanId: nil, sourceSlotKey: nil, sourceSubtaskId: nil,
            workChoice: nil, originalTitle: nil, plannedWork: nil, requiresChoice: nil, responsible: nil, waitingFor: nil,
            resultDocument: nil, submissionReceipt: nil
        )
    }

    private func edge(_ from: String, _ to: String) -> ApiCollaborationPlanEdge {
        ApiCollaborationPlanEdge(fromSlotKey: from, toSlotKey: to, startCondition: "submitted")
    }

    private func plan(_ nodes: [ApiCollaborationPlanNode], _ edges: [ApiCollaborationPlanEdge] = [],
                      profile: String = "delivery") -> ApiCollaborationPlan {
        ApiCollaborationPlan(id: "p", taskId: "t", revision: 1, status: "approved", profile: profile, rationale: "",
                             nodes: nodes, edges: edges, version: 1, pendingProposals: nil,
                             branchSnapshot: nil, branchRootTaskId: nil)
    }

    /// a → (b, c) → d: классический ромб из параллельных этапов.
    private var diamond: ApiCollaborationPlan {
        plan([node("a"), node("b"), node("c"), node("d")],
             [edge("a", "b"), edge("a", "c"), edge("b", "d"), edge("c", "d")])
    }

    // MARK: - «По размеру» в превью и на весь экран

    /// Кнопка «По размеру» и первый кадр: план выше окна ужимается, а не
    /// обрезается — окно обязано показывать
    /// весь этапный граф целиком (владелец 14.12.2026).
    /// Уменьшается, но не раздувается и центрируется.
    func testFitCentersWholePlanInViewport() {
        let tall = CoordinationBoard.fit(size: CGSize(width: 300, height: 420),
                                         viewport: CGSize(width: 340, height: 260))
        XCTAssertEqual(Double(tall.zoom), 260.0 / 420.0, accuracy: 0.001)
        XCTAssertEqual(Double(tall.pan.width), (340 - 300 * tall.zoom) / 2, accuracy: 0.5)
        XCTAssertEqual(Double(tall.pan.height), 0, accuracy: 0.5)

        let small = CoordinationBoard.fit(size: CGSize(width: 300, height: 120),
                                          viewport: CGSize(width: 340, height: 220))
        XCTAssertEqual(small.zoom, 1)
        XCTAssertEqual(small.pan.width, 20, accuracy: 0.5)
        XCTAssertEqual(small.pan.height, 50, accuracy: 0.5)
    }

    /// На весь экран верхний отступ под шапку и статус не даёт «Триггеру»
    /// уйти под шапку, низ учитывает домашний индикатор.
    func testFitRespectsTopInsetAndBottomInset() {
        let fit = CoordinationBoard.fit(size: CGSize(width: 300, height: 200),
                                        viewport: CGSize(width: 400, height: 800),
                                        topInset: 100, horizontalInset: 16, bottomInset: 34)
        XCTAssertEqual(fit.zoom, 1)
        XCTAssertEqual(fit.pan.width, 50, accuracy: 0.5)
        let visible = 800 - 100 - 34
        XCTAssertEqual(fit.pan.height, 100 + (visible - 200) / 2, accuracy: 0.5)
        XCTAssertGreaterThanOrEqual(fit.pan.height, 100)
    }

    /// Слишком высокий план не сжимается в точку: нижняя граница та же, что
    /// у общего диапазона зума (0,3), а верхний узел всё равно остаётся ниже шапки.
    func testFitClampsZoomAndKeepsTopNodeBelowHeader() {
        // 666 доступной высоты на 2000 высоты плана: 0,333 — ещё выше границы.
        let fit = CoordinationBoard.fit(size: CGSize(width: 300, height: 2000),
                                        viewport: CGSize(width: 400, height: 800),
                                        topInset: 100, horizontalInset: 16, bottomInset: 34)
        XCTAssertEqual(fit.zoom, 666.0 / 2000.0, accuracy: 0.001)
        XCTAssertEqual(fit.pan.height, 100, accuracy: 0.5)

        // 3000 высоты — уже ниже границы: упирается ровно в общий минимум зума.
        let clamped = CoordinationBoard.fit(size: CGSize(width: 300, height: 3000),
                                            viewport: CGSize(width: 400, height: 800),
                                            topInset: 100, horizontalInset: 16, bottomInset: 34)
        XCTAssertEqual(clamped.zoom, TFGraph.zoom.lowerBound)
        XCTAssertEqual(clamped.pan.height, 100, accuracy: 0.5)
    }

    /// Идентификатор шторки нового этапа привязан к UUID, а не к подсказке
    /// о месте в графе: изменение подсказки не снимает уже открытый редактор.
    func testAddSheetIdIsStablePerSheetInstance() {
        let token = UUID()
        let first = PlanWindowSheet.add(id: token, preset: CoordinationBoard.StepPreset(after: ["a"]))
        let second = PlanWindowSheet.add(id: token, preset: CoordinationBoard.StepPreset(after: ["a", "b"], before: ["c"]))
        XCTAssertEqual(first.id, second.id)
        let another = PlanWindowSheet.add(id: UUID(), preset: CoordinationBoard.StepPreset(after: ["a"]))
        XCTAssertNotEqual(first.id, another.id)
    }

    // MARK: - Профиль плана: команда или один оркестратор

    func testOrchestratedProfileIsOrchestratorOnly() {
        let solo = plan([node("orchestrate", role: "code_orchestrator"), node("assemble", role: "code_orchestrator")],
                        profile: "orchestrated")
        XCTAssertTrue(CoordinationBoard.isOrchestratorOnly(solo))
    }

    func testOrchestratorProfileStaysOrchestratorOnlyAfterHeHiredRoles() {
        let grown = plan([node("orchestrate", role: "code_orchestrator"), node("work", role: "builder")],
                         profile: "orchestrated")
        XCTAssertTrue(CoordinationBoard.isOrchestratorOnly(grown))
    }

    func testPlanWhereOnlyTheOrchestratorWorksIsOrchestratorOnly() {
        let solo = plan([node("orchestrate", role: "code_orchestrator")], profile: "single_executor")
        XCTAssertTrue(CoordinationBoard.isOrchestratorOnly(solo))
    }

    func testTeamPlanOpensCoordination() {
        XCTAssertFalse(CoordinationBoard.isOrchestratorOnly(diamond))
        let withOrchestrator = plan([node("orchestrate", role: "code_orchestrator"), node("work", role: "builder")])
        XCTAssertFalse(CoordinationBoard.isOrchestratorOnly(withOrchestrator))
    }

    func testEmptyPlanIsNotOrchestratorOnly() {
        XCTAssertFalse(CoordinationBoard.isOrchestratorOnly(plan([])))
    }

    // MARK: - Уровни и связи

    func testParallelStagesShareALevel() {
        XCTAssertEqual(CoordinationBoard.levels(of: diamond), [["a"], ["b", "c"], ["d"]])
    }

    func testStageSitsBelowItsLongestChain() {
        let uneven = plan([node("a"), node("b"), node("c")], [edge("a", "b"), edge("b", "c"), edge("a", "c")])
        XCTAssertEqual(CoordinationBoard.levels(of: uneven), [["a"], ["b"], ["c"]])
    }

    func testUnrelatedChainsStartOnTheFirstLevel() {
        let chains = plan([node("a"), node("b"), node("x")], [edge("a", "b")])
        XCTAssertEqual(CoordinationBoard.levels(of: chains), [["a", "x"], ["b"]])
    }

    func testBrokenCycleStillShowsEveryStage() {
        let loop = plan([node("a"), node("b")], [edge("a", "b"), edge("b", "a")])
        XCTAssertEqual(Set(CoordinationBoard.levels(of: loop).flatMap { $0 }), ["a", "b"])
    }

    func testRedundantLinkIsHiddenAfterInsertion() {
        // Вставка x между a и b оставляет на сервере и a → b: рисовать её незачем.
        let inserted = plan([node("a"), node("x"), node("b")], [edge("a", "b"), edge("a", "x"), edge("x", "b")])
        let links = CoordinationBoard.visibleLinks(of: inserted)
        XCTAssertEqual(links.map(\.from), ["a", "x"])
        XCTAssertEqual(links.map(\.to), ["x", "b"])
    }

    // MARK: - Что собирает каждый плюс

    func testPlusOnLinkInsertsBetween() {
        let preset = CoordinationBoard.insert(between: "a", and: "b")
        XCTAssertEqual(preset.after, ["a"])
        XCTAssertEqual(preset.before, ["b"])
    }

    func testPlusBesideLevelWaitsForTheSameAndHoldsOnlyNotStartedNext() {
        let preset = CoordinationBoard.beside(level: ["b", "c"], in: diamond, pending: ["d"])
        XCTAssertEqual(preset.after, ["a"])
        XCTAssertEqual(preset.before, ["d"])
        let started = CoordinationBoard.beside(level: ["b", "c"], in: diamond, pending: [])
        XCTAssertEqual(started.before, [], "начатый этап нельзя заставить ждать новый")
    }

    func testPlusBesideFirstLevelStartsANewChainAtOnce() {
        let preset = CoordinationBoard.beside(level: ["a"], in: diamond, pending: [])
        XCTAssertEqual(preset.after, [])
    }

    func testPlusAtTheEndWaitsForTheLastStages() {
        XCTAssertEqual(CoordinationBoard.atEnd(of: diamond).after, ["d"])
        let chains = plan([node("a"), node("b")])
        XCTAssertEqual(CoordinationBoard.atEnd(of: chains).after, ["a", "b"])
    }

    func testSkippedStageIsNotWaitedForAtTheEnd() {
        let withSkipped = plan([node("a"), node("b", skipped: true)], [edge("a", "b")])
        XCTAssertEqual(CoordinationBoard.atEnd(of: withSkipped).after, ["a"])
    }

    func testSplitKeepsTheRolePlaceAndNotStartedNext() {
        let preset = CoordinationBoard.split(node("b", role: "designer"), in: diamond, pending: ["d"])
        XCTAssertEqual(preset.roleKey, "designer")
        XCTAssertEqual(preset.after, ["a"])
        XCTAssertEqual(preset.before, ["d"])
    }

    func testAppendedTaskKeepsWhatWasWritten() {
        XCTAssertEqual(CoordinationBoard.appended("  ещё кусок ", to: "Сделать экран"), "Сделать экран\n\nещё кусок")
        XCTAssertEqual(CoordinationBoard.appended("кусок", to: nil), "кусок")
        XCTAssertEqual(CoordinationBoard.appended("кусок", to: "  "), "кусок")
    }

    func testBoardStopsGrowingAtServerLimit() {
        let full = plan((0..<16).map { node("s\($0)") })
        XCTAssertFalse(CoordinationBoard.canGrow(full))
        XCTAssertTrue(CoordinationBoard.canGrow(diamond))
    }

    // MARK: - Mission Control

    private func slot(_ key: String, role: String = "builder", done: Bool = false, active: Bool = false,
                      owner: Bool = false, skipped: Bool = false) -> MissionProgress.Slot {
        MissionProgress.Slot(key: key, roleKey: role, isDone: done, isActive: active, needsOwner: owner, isSkipped: skipped)
    }

    private let orchestrate = "orchestrate"
    private let assemble = "assemble"

    func testStatusFollowsTheOrchestratorWork() {
        let boss = "code_orchestrator"
        var slots = [slot(orchestrate, role: boss, active: true), slot(assemble, role: boss)]
        XCTAssertEqual(MissionProgress.status(slots: slots, paused: false), "Оркестратор раскладывает работу")
        slots = [slot(orchestrate, role: boss, done: true), slot("build", active: true), slot(assemble, role: boss)]
        XCTAssertEqual(MissionProgress.status(slots: slots, paused: false), "Команда работает")
        slots = [slot(orchestrate, role: boss, done: true), slot("build", done: true), slot(assemble, role: boss, active: true)]
        XCTAssertEqual(MissionProgress.status(slots: slots, paused: false), "Оркестратор собирает итог")
        slots = [slot(orchestrate, role: boss, done: true), slot("build", done: true), slot(assemble, role: boss, done: true)]
        XCTAssertEqual(MissionProgress.status(slots: slots, paused: false), "Завершена")
    }

    func testPauseAndOwnerOutrankTheRest() {
        let slots = [slot("a", active: true), slot("b", owner: true)]
        XCTAssertEqual(MissionProgress.status(slots: slots, paused: true), "На паузе")
        XCTAssertEqual(MissionProgress.status(slots: slots, paused: false), "Ждёт вас")
        XCTAssertEqual(MissionProgress.status(slots: [slot("a")], paused: false), "Ждёт запуска")
    }

    func testProgressCountsWithoutSkipped() {
        let slots = [slot("a", done: true), slot("b"), slot("c", skipped: true)]
        XCTAssertEqual(MissionProgress.progress(slots: slots).done, 1)
        XCTAssertEqual(MissionProgress.progress(slots: slots).total, 2)
    }

    func testOrchestratorIsOneSessionOnCurrentStep() {
        let boss = "code_orchestrator"
        let early = [slot(orchestrate, role: boss, active: true), slot("b"), slot(assemble, role: boss)]
        XCTAssertEqual(MissionProgress.sessions(slots: early), [orchestrate, "b"])
        let late = [slot(orchestrate, role: boss, done: true), slot("b", done: true), slot(assemble, role: boss, active: true)]
        XCTAssertEqual(MissionProgress.sessions(slots: late), [assemble, "b"])
    }

    func testDefaultSessionIsWhereTheWorkIs() {
        let boss = "code_orchestrator"
        let slots = [slot(orchestrate, role: boss, done: true), slot("a", done: true), slot("b", active: true), slot(assemble, role: boss)]
        XCTAssertEqual(MissionProgress.defaultSession(slots: slots), "b")
        let stuck = [slot(orchestrate, role: boss, done: true), slot("a", owner: true), slot(assemble, role: boss)]
        XCTAssertEqual(MissionProgress.defaultSession(slots: stuck), "a")
        let idle = [slot(orchestrate, role: boss, done: true), slot(assemble, role: boss)]
        XCTAssertEqual(MissionProgress.defaultSession(slots: idle), orchestrate)
    }

    func testResumeLeavesWorkingAndFinishedAlone() {
        XCTAssertTrue(MissionProgress.canPause(slots: [slot("a", active: true)], paused: false))
        XCTAssertFalse(MissionProgress.canPause(slots: [slot("a", done: true)], paused: false))
        XCTAssertTrue(MissionProgress.canPause(slots: [slot("a", done: true), slot("b")], paused: true))
    }

    func testNumbersReadLikeInTheHeader() {
        XCTAssertEqual(MissionProgress.duration(seconds: 36191), "10:03:11")
        XCTAssertEqual(MissionProgress.duration(seconds: 65), "0:01:05")
        XCTAssertEqual(MissionProgress.tokens(0), "—")
        XCTAssertEqual(MissionProgress.tokens(950), "950")
        XCTAssertEqual(MissionProgress.tokens(18240), "18 тыс.")
        XCTAssertEqual(MissionProgress.tokens(1_250_000), "1,3 млн")
    }

    // MARK: - Раскладка

    private let metrics = CoordinationBoard.Metrics(cardWidth: 100, cardHeight: 50, columnGap: 10, levelGap: 40, plusSize: 30)

    func testLayoutPlacesLevelsTopDownAndParallelSideBySide() {
        let layout = CoordinationBoard.layout(levels: [["a"], ["b", "c"], ["d"]], metrics: metrics, editable: false, minWidth: 0)
        XCTAssertEqual(layout.size.width, 210, accuracy: 0.5)
        XCTAssertEqual(layout.size.height, 230, accuracy: 0.5)
        XCTAssertEqual(layout.centers["b"]?.x ?? 0, 50, accuracy: 0.5)
        XCTAssertEqual(layout.centers["c"]?.x ?? 0, 160, accuracy: 0.5)
        XCTAssertEqual(layout.centers["a"]?.x ?? 0, 105, accuracy: 0.5)
        XCTAssertEqual(layout.centers["d"]?.y ?? 0, 205, accuracy: 0.5)
    }

    func testEditableLayoutMakesRoomForPluses() {
        let layout = CoordinationBoard.layout(levels: [["a"], ["b", "c"]], metrics: metrics, editable: true, minWidth: 0)
        XCTAssertEqual(layout.besidePlus.count, 2)
        XCTAssertNotNil(layout.endPlus)
        let c = layout.centers["c"]!
        let plus = layout.besidePlus[1]
        XCTAssertGreaterThan(plus.x - 15, c.x + 50, "боковой плюс не наезжает на карточку")
        XCTAssertGreaterThanOrEqual(layout.size.width, plus.x + 15)
        XCTAssertGreaterThanOrEqual(layout.size.height, layout.endPlus!.y + 15)
    }

    func testLayoutCentersOnWideScreen() {
        let layout = CoordinationBoard.layout(levels: [["a"]], metrics: metrics, editable: false, minWidth: 400)
        XCTAssertEqual(layout.size.width, 400, accuracy: 0.5)
        XCTAssertEqual(layout.centers["a"]?.x ?? 0, 200, accuracy: 0.5)
    }

    func testTriggerSitsAboveRootStages() {
        let plain = CoordinationBoard.layout(levels: [["a"], ["b"]], metrics: metrics,
                                             editable: false, minWidth: 0)
        let withTrigger = CoordinationBoard.layout(levels: [["a"], ["b"]], metrics: metrics,
                                                   editable: false, minWidth: 0, trigger: true)
        XCTAssertNil(plain.triggerCenter)
        XCTAssertEqual(withTrigger.rootSlots, ["a"])
        let trigger = withTrigger.triggerCenter
        XCTAssertEqual(trigger?.x ?? 0, withTrigger.size.width / 2, accuracy: 0.5)
        XCTAssertEqual((withTrigger.centers["a"]?.y ?? 0) - (trigger?.y ?? 0),
                       CoordinationBoard.triggerSize.height / 2 + CoordinationBoard.triggerGap + metrics.cardHeight / 2,
                       accuracy: 0.5)
        XCTAssertGreaterThan(withTrigger.size.height, plain.size.height)
    }

    func testTriggerIsHiddenForEmptyPlan() {
        let layout = CoordinationBoard.layout(levels: [], metrics: metrics,
                                             editable: false, minWidth: 0, trigger: true)
        XCTAssertNil(layout.triggerCenter)
        XCTAssertTrue(layout.rootSlots.isEmpty)
    }
}
