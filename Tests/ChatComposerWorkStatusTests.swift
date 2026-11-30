import Foundation
import XCTest
@testable import TaskFlow

/// Пилюля хода над полем ввода: секундомер и словечки.
/// Логика чистая, поэтому проверяется на хосте стендом
/// `Tools/test_chat_composer_work_status.py` (без симулятора, правило
/// владельца 25.10.2026).
final class ChatComposerWorkStatusTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    /// Секундомер: «0:42», минуты не переполняются в часы.
    func testClockFormatsSecondsAndMinutes() {
        XCTAssertEqual(ChatComposerWorkStatus.clock(from: start, to: start), "0:00")
        XCTAssertEqual(ChatComposerWorkStatus.clock(from: start, to: start.addingTimeInterval(42)), "0:42")
        XCTAssertEqual(ChatComposerWorkStatus.clock(from: start, to: start.addingTimeInterval(61)), "1:01")
        XCTAssertEqual(ChatComposerWorkStatus.clock(from: start, to: start.addingTimeInterval(3_725)), "62:05")
    }

    /// Время ещё не пришло (часы разошлись) — не «-1:-1».
    func testClockNeverGoesNegative() {
        XCTAssertEqual(ChatComposerWorkStatus.clock(from: start, to: start.addingTimeInterval(-5)), "0:00")
    }

    /// Семя хода: то же начало — то же семя, другой ход — другое семя.
    func testSeedComesFromStartOfTurn() {
        XCTAssertEqual(ChatComposerWorkStatus.seed(for: start), 1_700_000_000)
        XCTAssertEqual(ChatComposerWorkStatus.seed(for: start), ChatComposerWorkStatus.seed(for: start))
        XCTAssertNotEqual(
            ChatComposerWorkStatus.seed(for: start),
            ChatComposerWorkStatus.seed(for: start.addingTimeInterval(1))
        )
    }

    /// Начало хода берётся с сервера: вход в чат заново его не сдвигает.
    /// Владелец 30.11.2026: «время сбрасывается», потому что экран считал
    /// его от собственного появления, а не от реального хода роли.
    func testTurnStartComesFromServer() {
        let server = Date(timeIntervalSince1970: 1_700_000_100)
        XCTAssertEqual(
            ChatComposerWorkStatus.turnStart(
                working: true, turnID: "t1", startedAt: 1_700_000_100,
                shownTurnID: nil, shownStart: nil),
            server
        )
    }

    /// Ход кончился — счётчика нет, даже если прежнее время показано.
    func testTurnStartIsDroppedWhenWorkIsOver() {
        XCTAssertNil(ChatComposerWorkStatus.turnStart(
            working: false, turnID: "t1", startedAt: 1_700_000_100,
            shownTurnID: "t1", shownStart: Date(timeIntervalSince1970: 1_700_000_000)))
    }

    /// Тот же ход: повторный ответ сервера не перезапускает секундомер.
    func testSameTurnKeepsShownStart() {
        let shown = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertEqual(
            ChatComposerWorkStatus.turnStart(
                working: true, turnID: "t1", startedAt: 1_700_000_500,
                shownTurnID: "t1", shownStart: shown),
            shown
        )
    }

    /// Новый ход — новое серверное начало.
    func testNewTurnTakesServerStart() {
        XCTAssertEqual(
            ChatComposerWorkStatus.turnStart(
                working: true, turnID: "t2", startedAt: 1_700_000_700,
                shownTurnID: "t1", shownStart: Date(timeIntervalSince1970: 1_700_000_000)),
            Date(timeIntervalSince1970: 1_700_000_700)
        )
    }

    /// Сервер не назвал начало — счётчик не выдумываем.
    func testMissingServerStartShowsNoCounter() {
        XCTAssertNil(ChatComposerWorkStatus.turnStart(
            working: true, turnID: "t1", startedAt: 0,
            shownTurnID: nil, shownStart: nil))
    }

    /// Словечки: список живых глаголов, а не «Работает».
    func testWordsAreLiveVerbs() {
        XCTAssertGreaterThanOrEqual(TFActivityWords.all.count, 20)
        XCTAssertTrue(TFActivityWords.all.allSatisfy { !$0.trimmingCharacters(in: .whitespaces).isEmpty })
        XCTAssertFalse(TFActivityWords.all.contains("Работает"))
        XCTAssertFalse(TFActivityWords.all.contains("работает"))
    }

    /// Словечко меняется по времени и первому слову хода.
    func testWordFollowsTimeAndSeed() {
        let first = TFActivityWords.word(at: start, seed: 0)
        XCTAssertTrue(TFActivityWords.all.contains(first))
        XCTAssertEqual(first, TFActivityWords.word(at: start, seed: 0))
        XCTAssertNotEqual(first, TFActivityWords.word(at: start, seed: 1))
        XCTAssertEqual(
            first,
            TFActivityWords.word(
                at: start.addingTimeInterval(TFActivityWords.period * Double(TFActivityWords.all.count)),
                seed: 0
            )
        )
        XCTAssertNotEqual(first, TFActivityWords.word(at: start.addingTimeInterval(TFActivityWords.period), seed: 0))
    }

    /// Период смены словечка — как у кубика хода (`TFActivityStatus`), 3,5 с.
    func testWordPeriod() {
        XCTAssertEqual(TFActivityWords.period, 3.5)
    }
}
