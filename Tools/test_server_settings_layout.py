#!/usr/bin/env python3
"""Check the real Swift routing and inline switch behavior without a server or simulator."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
screens = root / "Sources/Features/Settings"
src = (screens / "ServerSettingsScreen.swift").read_text()
scope = src[src.index("enum ServerSettingsScope"):src.index("struct ServerSettingsScreen")]
assert 'ServerSettingsScreen(scope: .linear)' in (screens / "IntegrationsScreen.swift").read_text()
mem = (screens / "TaskflowMemoryScreen.swift").read_text()
assert 'ServerSettingsScreen(scope: .essence)' in mem and 'AppRoute.memoryObserverSettings' in mem
assert 'route: .memoryObserverSettings' not in (screens / "SettingsScreen.swift").read_text()

stub = """
import Foundation
import Observation
struct APIClient {
    var write: @MainActor (String, JSONValue) async throws -> Void = { _, _ in }
    func updateServerSetting(key: String, value: JSONValue) async throws { try await write(key, value) }
    func serverSettings() async throws -> ServerSettingsSnapshot { fatalError("not used") }
    func serverSettingsLog() async throws -> [ServerSettingLog] { [] }
}
enum APIError: Error { case server(Int, String) }
private func displayLabel(_ setting: ServerSetting) -> String { setting.label }
"""
checks = r'''
@main struct Checks {
    @MainActor static func main() async throws {
        func setting(_ key: String, _ group: String, _ kind: String = "bool") throws -> ServerSetting {
            let data = try JSONSerialization.data(withJSONObject: ["key":key, "label":key, "group":group,
                "kind":kind, "default":false])
            return try JSONDecoder().decode(ServerSetting.self, from: data)
        }
        let queue = try setting("chat_queue_defer_enabled", "чаты")
        let linear = try setting("linear_autoimport_enabled", "автоимпорт")
        let outbound = try setting("linear_sync_enabled", "linear")
        let observer = try setting("memory_observer_enabled", "память")
        let essence = try setting("essence_batch_enabled", "память")
        let compact = try setting("compaction_token_threshold_enabled", "лимиты")
        let idle = try setting("stall_after_min", "тишина", "duration_min")
        let obsolete = try setting("chat_short_limit", "лимиты")
        let duplicate = try setting("memory_duplicate_similarity", "память")
        let future = try setting("future_key", "новый раздел")
        let expected: [(ServerSettingsScope, [String])] = [
            (.server, [queue.key, compact.key, idle.key, future.key]), (.group("чаты"), [queue.key]),
            (.linear, [linear.key, outbound.key]), (.essence, [essence.key])
        ]
        for (page, keys) in expected {
            precondition([queue, linear, outbound, observer, essence, compact, idle, obsolete, duplicate, future]
                .filter(page.contains).map { $0.key } == keys, "wrong partition: \(page)")
        }
        precondition(ServerSettingsScope.usesInlineToggle(queue))
        precondition(!ServerSettingsScope.usesInlineToggle(idle))
        precondition(!ServerSettingsScope.usesInlineToggle(observer))

        let model = ServerSettingsViewModel()
        let start = ServerSettingsSnapshot(settings: [linear], values: [linear.key: .bool(false)], updatedAt: [:])
        model.snapshot = start
        var calls = 0
        model.api.write = { key, value in
            precondition(key == linear.key && value == .bool(true))
            precondition(model.snapshot?.values[key] == .bool(false))
            precondition(model.savingKey == key)
            calls += 1
            enum Denied: Error { case failure }
            if calls == 1 { throw Denied.failure }
        }
        await model.setToggle(linear, true)
        precondition(model.snapshot?.values[linear.key] == .bool(false) && model.error != nil && model.savingKey == nil)
        await model.setToggle(linear, true)
        precondition(model.snapshot?.values[linear.key] == .bool(true) && model.error == nil && model.savingKey == nil)
        await model.setToggle(linear, true)
        precondition(calls == 2, "unchanged value should not write")
        print("PASS: scopes, obsolete keys, inline switch success/error/no-op")
    }
}
'''
contracts = (root / "Sources/Core/Networking/APIClient+ServerSettings.swift").read_text()
dto = contracts.split("extension APIClient {")[0]
value_text = "extension JSONValue {" + contracts.split("extension JSONValue {", 1)[1]
value = root / "Sources/Core/Common/JSONValue.swift"
with tempfile.TemporaryDirectory() as d:
    code = Path(d) / "ScopedSettings.swift"
    model = scope.replace("private let api = APIClient()", "var api = APIClient()")
    code.write_text(stub + dto + model + checks + "\n" + value_text)
    binary = Path(d) / "check"
    subprocess.run(["swiftc", "-parse-as-library", str(value), str(code), "-o", str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
