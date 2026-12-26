import Foundation
import XCTest
@testable import TaskFlow

final class ChatComposerControlsTests: XCTestCase {
    func testCompactModePresentationPreservesAvailableModes() {
        XCTAssertEqual(RoleChatWorkMode.available(for: ["developer"]), [.work, .plan, .goal])
        XCTAssertEqual(RoleChatWorkMode.available(for: ["researcher"]), [.work, .plan, .goal, .deepResearch])
        XCTAssertEqual(RoleChatWorkMode.allCases.map(\.composerTitle), ["Работа", "План", "Цель", "Ресерч"])
        XCTAssertEqual(RoleChatWorkMode.allCases.map(\.actionIcon), ["zap", "list-todo", "target", "search"])
        XCTAssertEqual(RoleChatWorkMode.deepResearch.rawValue, "deep_research")
    }
    func testSameModelFromTwoProvidersRemainsTwoChoices() throws {
        let options = try JSONDecoder().decode([RoleModelOption].self, from: Data(#"[{"id":"a/shared","title":"Shared","provider":"a","modelID":"shared","contextWindow":1000},{"id":"b/shared","title":"Shared","provider":"b","modelID":"shared","contextWindow":2000}]"#.utf8))
        let groups = RoleModelOption.grouped(options)
        XCTAssertEqual(groups.map(\.provider), ["a", "b"])
        XCTAssertEqual(Set(groups.flatMap(\.models).map(\.id)).count, 2)
        XCTAssertEqual(options[1].contextWindow, 2000)
    }
    func testLegacyModelDoesNotInventProvider() throws {
        let option = try JSONDecoder().decode(RoleModelOption.self, from: Data(#"{"id":"shared","title":"Shared"}"#.utf8))
        // Без провайдера модель попадает в общую группу «Другие» — название
        // провайдера не выдумывается и не берётся из id.
        XCTAssertEqual(option.providerTitle, "Другие")
        XCTAssertNotEqual(option.providerTitle, option.id)
    }
    func testLegacyBareSelectionMigratesOnlyWhenUnambiguous() throws {
        let options = try JSONDecoder().decode([RoleModelOption].self, from: Data(#"[{"id":"a/shared","title":"Shared","provider":"a","modelID":"shared"},{"id":"b/shared","title":"Shared","provider":"b","modelID":"shared"}]"#.utf8))
        XCTAssertNil(RoleModelOption.resolveSelection("shared", in: options))
        XCTAssertEqual(RoleModelOption.resolveSelection("shared", in: [options[0]]), "a/shared")
        XCTAssertEqual(RoleModelOption.resolveSelection("b/shared", in: options), "b/shared")
    }
    func testContextKeepsUnknownValuesUnknownAndDoesNotReusePostCompactionUsage() throws {
        let context = try decodeContext(#"{"roleID":"s","sessionID":"x","model":"m","provider":"p","tokens":null,"contextWindow":1000,"measuredAt":null,"status":"after_compaction","isEstimate":true}"#)
        XCTAssertNil(context.fraction)
        XCTAssertFalse(context.shouldConsiderReset)
        XCTAssertTrue(context.summary.contains("сжатия"))
    }
    func testMeasuredContextKeepsRawCountsAndShowsUnclampedOverflow() throws {
        let context = try decodeContext(#"{"roleID":"s","sessionID":"x","model":"m","provider":"p","tokens":1250,"contextWindow":1000,"measuredAt":"2026-10-26T00:00:00Z","status":"measured","isEstimate":false}"#)
        XCTAssertEqual(context.fraction, 1.25)
        XCTAssertTrue(context.shouldConsiderReset)
        // Сырые числа остаются в снимке, а подпись показывает их компактно
        // («1,3 тыс из 1 тыс») — переполнение видно по проценту, не обрезано.
        XCTAssertEqual(context.tokens, 1250)
        XCTAssertEqual(context.contextWindow, 1000)
        XCTAssertTrue(context.summary.contains("тыс"))
        XCTAssertTrue(context.summary.contains("125%"))
    }
    func testEstimatedContextSummaryIsExplicitlyApproximate() throws {
        let estimate = try decodeContext(#"{"roleID":"s","sessionID":"x","model":"m","provider":"p","tokens":62242,"contextWindow":1000000,"status":"measured","isEstimate":true}"#)
        let exact = try decodeContext(#"{"roleID":"s","sessionID":"x","model":"m","provider":"p","tokens":87221,"contextWindow":1000000,"status":"measured","isEstimate":false}"#)
        XCTAssertTrue(estimate.summary.hasPrefix("Оценка контекста"))
        XCTAssertTrue(estimate.summary.contains("≈6%"))
        XCTAssertTrue(exact.summary.hasPrefix("Контекст"))
        XCTAssertFalse(exact.summary.contains("≈"))
        XCTAssertTrue(exact.summary.contains("9%"))
    }
    func testNoSessionNeverShowsOldMeasurement() throws {
        let context = try decodeContext(#"{"roleID":"s","sessionID":null,"model":null,"provider":null,"tokens":900,"contextWindow":1000,"measuredAt":null,"status":"no_session","isEstimate":false}"#)
        XCTAssertNil(context.fraction)
        XCTAssertFalse(context.shouldConsiderReset)
        XCTAssertEqual(context.summary, "Новая сессия · замера ещё нет")
    }
    func testUnknownFutureStatusIsSafe() throws {
        let context = try decodeContext(#"{"roleID":"s","sessionID":"x","tokens":100,"contextWindow":1000,"status":"future","isEstimate":true}"#)
        XCTAssertNil(context.fraction)
        XCTAssertEqual(context.summary, "Контекст пока недоступен")
    }
    func testSlashSearchOnlyAtStartAndSelectionPreservesArguments() throws {
        let commands = try JSONDecoder().decode([ChatSlashCommand].self, from: Data(#"[{"id":"s","title":"Research","kind":"skill","description":"sources","invocation":"/skill:research "},{"id":"m","title":"web_search","kind":"mcp","description":"search","invocation":"/mcp:web_search "}]"#.utf8))
        XCTAssertEqual(ChatSlashCommand.suggestions(for: "/rese", from: commands).map(\.id), ["s"])
        XCTAssertEqual(ChatSlashCommand.suggestions(for: "/mcp:web", from: commands).map(\.id), ["m"])
        XCTAssertTrue(ChatSlashCommand.suggestions(for: "сравни /rese", from: commands).isEmpty)
        XCTAssertEqual(commands[0].inserting(into: "/rese сравни источники"), "/skill:research сравни источники")
        XCTAssertEqual(commands[0].inserting(into: ""), "/skill:research ")
    }
    func testAssistantResearchAndChatOnlyPolicyDoesNotAffectOtherRoles() {
        XCTAssertEqual(RoleChatWorkMode.available(for: ["secretary"]), [.work, .plan, .goal, .deepResearch])
        XCTAssertEqual(RoleChatWorkMode.available(for: ["builder"]), [.work, .plan, .goal])
        XCTAssertTrue(ChatComposerPolicy.isAssistantOnly(["secretary"]))
        XCTAssertFalse(ChatComposerPolicy.isAssistantOnly(["secretary", "builder"]))
    }
    func testContextAssemblyKeepsServerPartsAndEmptyReason() throws {
        let assembly = try JSONDecoder().decode(ChatContextAssembly.self, from: Data(#"""
        {"roleID":"u-secretary","source":"pi_live","reason":null,"parts":[{"id":"system","title":"Инструкция","tokens":12,"text":"ты помощник"}]}
        """#.utf8))
        XCTAssertEqual(assembly.source, "pi_live")
        XCTAssertNil(assembly.reason)
        XCTAssertEqual(assembly.parts.map(\.id), ["system"])
        XCTAssertEqual(assembly.parts.first?.text, "ты помощник")
        XCTAssertEqual(assembly.parts.first?.tokens, 12)
    }

    func testMissingContextAssemblyIsUnavailableNotInvented() throws {
        let assembly = try JSONDecoder().decode(ChatContextAssembly.self, from: Data(#"""
        {"roleID":"role_hermes","source":"unavailable","reason":"Живой сессии нет","parts":[]}
        """#.utf8))
        XCTAssertEqual(assembly.source, "unavailable")
        XCTAssertEqual(assembly.parts.count, 0)
        XCTAssertEqual(assembly.reason, "Живой сессии нет")
    }

    private func decodeContext(_ text: String) throws -> ChatContextSnapshot {
        try JSONDecoder().decode(ChatContextSnapshot.self, from: Data(text.utf8))
    }
}
