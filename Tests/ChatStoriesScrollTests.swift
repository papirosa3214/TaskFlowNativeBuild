import XCTest

/// Упругость ленты чатов (владелец 13.11.2026): «должна быть упругость…
/// аватарки отбивали поле поиска… а то сопротивление вообще нету и оно
/// улетает всё резко». Быстрый флик не утаскивает ряд ролей и полоску
/// проектов — они возвращаются к поиску; задвигает их только палец,
/// протянувший ряд за порог.
final class ChatStoriesScrollTests: XCTestCase {
    private let row: CGFloat = ChatStoriesTestMetrics.rowHeight

    private func policy(limit: CGFloat? = nil) -> ChatStoriesScrollPolicy {
        ChatStoriesScrollPolicy(rowHeight: row, limit: limit)
    }

    @objc func testShortFlickDoesNotPullAnExpandedRowIntoTheHeader() {
        XCTAssertEqual(policy().gestureTarget(projected: row * 4, start: 0, release: row * 0.26,
                                              speed: 1600, wasExpanded: true), 0)
    }

    @objc func testAlmostDockedRowStaysDockedEvenAfterAFlick() {
        for speed: CGFloat in [0, 170, 1700] {
            XCTAssertEqual(policy().gestureTarget(projected: 0, start: 0, release: row * 0.82,
                                                  speed: speed, wasExpanded: true), row)
        }
    }

    @objc func testShortPullAndDeepListMomentumCannotRevealDockedAvatars() {
        XCTAssertEqual(policy().gestureTarget(projected: 0, start: row, release: row * 0.81,
                                              speed: 1400, wasExpanded: false), row)
        XCTAssertEqual(policy().gestureTarget(projected: 0, start: row * 4, release: row * 2,
                                              speed: 1600, wasExpanded: false), row)
    }

    @objc func testDeliberatePullDownRevealsAndListKeepsNormalMomentumOutsideHeader() {
        XCTAssertEqual(policy().gestureTarget(projected: row, start: row, release: row * 0.34,
                                              speed: 150, wasExpanded: false), 0)
        XCTAssertEqual(policy().gestureTarget(projected: row * 5, start: row * 2, release: row * 3,
                                              speed: 1400, wasExpanded: false), row * 5)
    }

    @objc func testFastBorderlinePullDocksWhileDeliberatePullReveals() {
        XCTAssertEqual(policy().gestureTarget(projected: 0, start: row, release: row * 0.34,
                                              speed: 1400, wasExpanded: false), row)
    }

    @objc func testExpandedModeRestoresTheRowEvenBeforeTheListGainsScrollRange() {
        var placement = ChatStoriesInitialPlacement()
        XCTAssertEqual(placement.takeTarget(offset: row, spare: 0, rowHeight: row, mode: .expanded), 0)
        XCTAssertNil(placement.takeTarget(offset: row, spare: row, rowHeight: row, mode: .expanded))

        var alreadyAtTop = ChatStoriesInitialPlacement()
        XCTAssertNil(alreadyAtTop.takeTarget(offset: 0, spare: row + 2, rowHeight: row, mode: .expanded))
        XCTAssertNil(alreadyAtTop.takeTarget(offset: row, spare: row + 2, rowHeight: row, mode: .expanded))
    }

    @objc func testOnlySettledAvatarModesCanBeRemembered() {
        XCTAssertEqual(ChatStoriesMode.settled(offset: 0.25, rowHeight: row), .expanded)
        XCTAssertNil(ChatStoriesMode.settled(offset: row / 2, rowHeight: row))
        XCTAssertEqual(ChatStoriesMode.settled(offset: row - 0.25, rowHeight: row), .compact)
        XCTAssertEqual(ChatStoriesMode.settled(offset: 400, rowHeight: row), .compact)
        XCTAssertNil(ChatStoriesMode.settled(offset: 0, rowHeight: 0))
    }

    @objc func testSharedAvatarsStayOpaqueAtBothHandoffs() {
        var visible: Set<String> = []
        for step in 0...400 {
            let offset = CGFloat(step) * row / 400
            let progress = StoryAvatarProgress.progress(offset: offset, rowHeight: row)
            let layers = ChatStoriesAvatarLayers(offset: offset, progress: progress, reduceMotion: false)
            let copies = [("row", layers.row), ("flight", layers.flight), ("toolbar", layers.toolbar)]
            let opaque = copies.filter { $0.1 == 1 }
            if opaque.count != 1 || copies.contains(where: { $0.1 != 0 && $0.1 != 1 }) {
                XCTFail("Expected exactly one opaque copy at offset \(offset)")
                break
            }
            visible.formUnion(opaque.map(\.0))
            if layers.toolbar == 1 { XCTAssertEqual(ChatStoriesDock.lift(progress: progress), 1) }
            if layers.row == 1 { XCTAssertLessThanOrEqual(offset, ChatStoriesHandoff.distance) }
        }
        XCTAssertEqual(visible, ["row", "flight", "toolbar"])
    }

    @objc func testReducedMotionSwitchesWithoutAnIntermediateFlight() {
        let open = ChatStoriesAvatarLayers(offset: 10, progress: 0.5, reduceMotion: true)
        let closed = ChatStoriesAvatarLayers(offset: 80, progress: 0.49, reduceMotion: true)
        XCTAssertEqual(open.row, 1)
        XCTAssertEqual(closed.toolbar, 1)
        XCTAssertEqual(open.flight + closed.flight, 0)
    }

    @objc func testSearchStaysAtTheEdgeDuringTheFirstFewPointsOfPull() {
        for pull: CGFloat in [-8, 0] {
            XCTAssertEqual(ChatStoriesSearchSlack.lag(pull: pull), 0)
        }
        for pull: CGFloat in [1, 5, 9] {
            XCTAssertEqual(pull - ChatStoriesSearchSlack.lag(pull: pull), 0)
        }
    }

    @objc func testSearchCatchesUpWithoutOvershootOrAJump() {
        var previous: CGFloat = 0
        for step in 0...240 {
            let pull = CGFloat(step) / 4
            let lag = ChatStoriesSearchSlack.lag(pull: pull)
            let position = pull - lag
            XCTAssertGreaterThanOrEqual(lag, 0)
            XCTAssertLessThanOrEqual(lag, 18)
            XCTAssertGreaterThanOrEqual(position, previous)
            XCTAssertLessThan(position - previous, 0.6)
            previous = position
        }
        XCTAssertGreaterThan(ChatStoriesSearchSlack.lag(pull: 20), 8)
        XCTAssertEqual(ChatStoriesSearchSlack.lag(pull: 52), 0)
    }

    @objc func testToolbarDoesNotAppearWhileAnAvatarIsStillInFlight() {
        for step in 0...100 {
            let progress = CGFloat(step) / 100
            if ChatStoriesDock.toolbarOpacity(progress: progress) > 0 {
                XCTAssertEqual(ChatStoriesDock.lift(progress: progress), 1, accuracy: 0.0001)
            }
        }
        XCTAssertLessThan(ChatStoriesDock.lift(progress: 0.16), 1)
        XCTAssertEqual(ChatStoriesDock.toolbarOpacity(progress: 0.16), 0)
    }

    @objc func testDockHandoffBlendsOnlyAtTheLandedPoseAndIsReversible() {
        XCTAssertEqual(ChatStoriesDock.lift(progress: 0.08), 1, accuracy: 0.0001)
        XCTAssertEqual(ChatStoriesDock.toolbarOpacity(progress: 0.08), 0, accuracy: 0.0001)
        XCTAssertEqual(ChatStoriesDock.toolbarOpacity(progress: 0.04), 0.5, accuracy: 0.0001)
        XCTAssertEqual(ChatStoriesDock.toolbarOpacity(progress: 0), 1)
        XCTAssertEqual(ChatStoriesDock.toolbarOpacity(progress: 1), 0)
    }

    @objc func testInitialPlacementWaitsForRoomAndIssuesOnlyOneRequest() {
        var placement = ChatStoriesInitialPlacement()
        XCTAssertNil(placement.takeTarget(offset: 0, spare: row - 4, rowHeight: row, mode: .compact))
        XCTAssertEqual(placement.takeTarget(offset: 0, spare: row + 2, rowHeight: row, mode: .compact), row)
        XCTAssertNil(placement.takeTarget(offset: 0, spare: row + 2, rowHeight: row, mode: .compact))
    }

    @objc func testInitialPlacementNeverOverridesTouchOrRestoredPosition() {
        var placement = ChatStoriesInitialPlacement()
        placement.yieldToUser()
        XCTAssertNil(placement.takeTarget(offset: 0, spare: row + 2, rowHeight: row, mode: .compact))
        var restored = ChatStoriesInitialPlacement()
        XCTAssertNil(restored.takeTarget(offset: row, spare: row + 2, rowHeight: row, mode: .compact))
        XCTAssertNil(restored.takeTarget(offset: 0, spare: row + 2, rowHeight: row, mode: .compact))
    }

    @objc func testAvatarHandoffIsContinuousAndUsesSameReducedMotionBoundary() {
        XCTAssertEqual(ChatStoriesHandoff.rowOpacity(offset: 18, progress: 0.8, reduceMotion: false), 0)
        XCTAssertEqual(ChatStoriesHandoff.rowOpacity(offset: 9, progress: 0.9, reduceMotion: false), 0.5)
        XCTAssertEqual(ChatStoriesHandoff.rowOpacity(offset: 0, progress: 1, reduceMotion: false), 1)
        XCTAssertEqual(ChatStoriesHandoff.rowOpacity(offset: 9, progress: 0.49, reduceMotion: true), 0)
        XCTAssertEqual(ChatStoriesHandoff.rowOpacity(offset: 9, progress: 0.50, reduceMotion: true), 1)
    }

    @objc func testShortListStillStopsAtItsAvailableEnd() {
        XCTAssertEqual(policy(limit: row).gestureTarget(projected: row * 4, start: row,
                                                        release: row, speed: 1700, wasExpanded: false), row)
    }

    @objc func testSlowPushDocksBeforeTheOldNearEndThreshold() {
        XCTAssertEqual(policy().gestureTarget(projected: row * 3, start: 0, release: row * 0.72,
                                              speed: 250, wasExpanded: true), row)
    }

    /// Пока лента не ушла от «спрятано» на slack, кружки стоят.
    @objc func testAvatarsHangOnSlackBeforeMoving() {
        let row: CGFloat = 76, slack: CGFloat = 26
        // Спрятано — 0.
        XCTAssertEqual(StoryAvatarProgress.progress(offset: row, rowHeight: row, slack: slack), 0)
        // Внутри верёвки — всё ещё 0: поле уже поехало, кружки висят.
        XCTAssertEqual(StoryAvatarProgress.progress(offset: row - 10, rowHeight: row, slack: slack), 0)
        XCTAssertEqual(StoryAvatarProgress.progress(offset: row - slack, rowHeight: row, slack: slack), 0)
        // Раскрыто — 1.
        XCTAssertEqual(StoryAvatarProgress.progress(offset: 0, rowHeight: row, slack: slack), 1)
        // Середина верёвки — между краями, а не край.
        let mid = StoryAvatarProgress.progress(offset: (row - slack) / 2, rowHeight: row, slack: slack)
        XCTAssertTrue(mid > 0.4 && mid < 0.6, "середина верёвки: \(mid)")
    }


    @objc func testSearchStopsBelowHeaderBeforeCompression() {
        for travel: CGFloat in [1, 20, 40, 60] {
            let shape = ChatSearchCompression(offset: row + travel, rowHeight: row, topGap: 16)
            // Position in the viewport: content origin - actual scrolling + rendered translation.
            let headerBottom: CGFloat = 112
            let rawScrollOffset = row + travel - headerBottom
            let fieldTop = row + 16 - rawScrollOffset + shape.translation
            XCTAssertGreaterThanOrEqual(fieldTop, headerBottom + 16)
        }
    }

    @objc func testSearchCompressionResistsEarlyDrag() {
        let shape = ChatSearchCompression(offset: row + 40, rowHeight: row, topGap: 16)
        XCTAssertGreaterThan(shape.visibleHeight, 20)
        XCTAssertLessThan(shape.visibleHeight, 40)
    }

    @objc func testWorkingRolesAppearBeforeIdleSecretaryAndOtherRoles() {
        XCTAssertEqual(ChatStoriesOrder.activeFirst(["secretary", "builder", "qa", "researcher"], working: ["qa", "researcher"]),
                       ["qa", "researcher", "secretary", "builder"])
    }

    @objc func testWorkingAndIdleRolesKeepTheirRelativeOrder() {
        XCTAssertEqual(ChatStoriesOrder.activeFirst(["a", "b", "c", "d"], working: ["b", "d"]), ["b", "d", "a", "c"])
        XCTAssertEqual(ChatStoriesOrder.activeFirst(["a", "b"], working: []), ["a", "b"])
    }

    @objc func testManualAvatarOrderOverridesWorkingStatus() {
        let ids = ["assistant", "developer", "hermes"]
        XCTAssertEqual(ChatStoriesOrder.resolved(ids, working: ["developer"], stored: "hermes,assistant,developer"),
                       ["hermes", "assistant", "developer"])
        XCTAssertEqual(ChatStoriesOrder.resolved(ids, working: ["hermes"], stored: ""),
                       ["hermes", "assistant", "developer"])
    }

    @objc func testManualAvatarOrderAppendsNewRolesAndIgnoresUnavailableOrDuplicateIDs() {
        XCTAssertEqual(ChatStoriesOrder.resolved(["a", "b", "c"], working: ["a"], stored: "gone,b,b"),
                       ["b", "a", "c"])
        XCTAssertEqual(ChatStoriesOrder.resolved(["a", "b"], working: ["b"], stored: "gone"),
                       ["b", "a"])
    }

    @objc func testSmallListAvatarsNeverPlayEvenWithAnimationAndLiveTurn() {
        XCTAssertFalse(AvatarPlaybackPolicy.shouldPlay(settingEnabled: true, liveTurn: true, allowed: false, hasLoop: true))
        XCTAssertFalse(AvatarPlaybackPolicy.shouldPlay(settingEnabled: true, liveTurn: false, allowed: false, hasLoop: true))
    }

    @objc func testTopRowHonorsAnimationSettingAndAvailableLoop() {
        XCTAssertTrue(AvatarPlaybackPolicy.shouldPlay(settingEnabled: true, liveTurn: false, allowed: true, hasLoop: true))
        XCTAssertFalse(AvatarPlaybackPolicy.shouldPlay(settingEnabled: false, liveTurn: false, allowed: true, hasLoop: true))
        XCTAssertFalse(AvatarPlaybackPolicy.shouldPlay(settingEnabled: true, liveTurn: true, allowed: true, hasLoop: false))
    }
}

/// Метрики для теста: те же, что в приложении (`ChatStoriesLayout`), но без
/// SwiftUI — файл политики обязан собираться отдельно.
enum ChatStoriesTestMetrics {
    static let rowHeight: CGFloat = 76
}
