import XCTest
@testable import TaskFlow

final class JevSettingsTests: XCTestCase {
    func testScenarioPatchDoesNotOverwriteConnectionOrOtherScenarios() throws {
        let data = try JSONEncoder().encode(JevSettingsPatch(skillsEnabled: false))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(object.keys), ["skillsEnabled"])
        XCTAssertEqual(object["skillsEnabled"] as? Bool, false)
    }

    func testConnectionPatchOmitsUnchangedKey() throws {
        let data = try JSONEncoder().encode(JevSettingsPatch(baseUrl: "https://example.com", model: "jev", timeoutMs: 3000))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertNil(object["apiKey"])
        XCTAssertNil(object["skillsEnabled"])
    }

    func testNewScenarioPatchesSendOnlyTheChosenFlag() throws {
        for (patch, key, expected) in [
            (JevSettingsPatch(chatIntentEnabled: true), "chatIntentEnabled", true),
            (JevSettingsPatch(reportReviewEnabled: false), "reportReviewEnabled", false),
            (JevSettingsPatch(memoryWriteEnabled: true), "memoryWriteEnabled", true),
        ] {
            let data = try JSONEncoder().encode(patch)
            let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Bool])
            XCTAssertEqual(fields, [key: expected])
        }
    }

    func testScenarioFlagsDecodeFromCurrentAndOlderServers() throws {
        let data = Data(#"{"baseUrl":"https://opencode.ai/inference/systemone","model":"jev-1.13-free","timeoutMs":10000,"hasApiKey":true,"planProfileEnabled":true,"subtaskRoleEnabled":true,"memoryRecallEnabled":true,"memoryWriteEnabled":true,"skillsEnabled":true,"thoughtReviewEnabled":true,"chatIntentEnabled":false,"reportReviewEnabled":true}"#.utf8)
        let settings = try JSONDecoder().decode(JevSettings.self, from: data)
        XCTAssertEqual(settings.chatIntentEnabled, false)
        XCTAssertEqual(settings.reportReviewEnabled, true)
        XCTAssertTrue(settings.memoryWriteEnabled)
        var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        legacy.removeValue(forKey: "chatIntentEnabled")
        legacy.removeValue(forKey: "reportReviewEnabled")
        let older = try JSONDecoder().decode(JevSettings.self, from: JSONSerialization.data(withJSONObject: legacy))
        XCTAssertNil(older.chatIntentEnabled)
        XCTAssertNil(older.reportReviewEnabled)
        XCTAssertTrue(older.memoryWriteEnabled)
    }

    func testConnectionResultDecodesBothServerOutcomes() throws {
        let success = try JSONDecoder().decode(JevConnectionResult.self, from: Data(#"{"ok":true,"models":["jev"],"ms":42}"#.utf8))
        XCTAssertTrue(success.ok)
        XCTAssertTrue(success.message.contains("42 мс"))
        let failure = try JSONDecoder().decode(JevConnectionResult.self, from: Data(#"{"ok":false,"error":"Ключ не задан"}"#.utf8))
        XCTAssertFalse(failure.ok)
        XCTAssertTrue(failure.message.contains("Ключ не задан"))
    }
}
