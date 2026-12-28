"""Contract + native decoder stand, no Xcode app build."""
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
MODEL = ROOT / "Sources/Core/Models/ChatEssenceStatus.swift"

class EssencePanelTests(unittest.TestCase):
    def test_native_contract_and_empty_state(self):
        main = r'''
import Foundation
@main struct Check {
    static func main() throws {
        let data = Data(#"{"roles":[{"role":"secretary","name":"Помощник","status":"unknown","model":"ollama/qwen3.5:9b","last_attempt_at":null,"last_attempt_model":null,"last_success_at":null,"error":null,"pending_messages":6,"min_messages":6,"cooldown_minutes":10,"waiting_reason":"next_turn","entries":0,"synced":0,"prompt":""}]}"#.utf8)
        let model = try JSONDecoder().decode(ChatEssencePanel.self, from: data).roles[0]
        precondition(model.statusTitle == "Нет подтверждённой попытки")
        precondition(model.pendingMessages == 6 && model.synced == 0 && model.prompt.isEmpty)
        let error = String(decoding: data, as: UTF8.self)
            .replacingOccurrences(of: #""status":"unknown""#, with: #""status":"error""#)
            .replacingOccurrences(of: #""error":null"#, with: #""error":"rate_limit""#)
        let failed = try JSONDecoder().decode(ChatEssencePanel.self, from: Data(error.utf8)).roles[0]
        precondition(failed.statusTitle == "Ошибка")
        precondition(failed.errorTitle == "Лимит запросов модели")
        let empty = try JSONDecoder().decode(ChatEssencePanel.self, from: Data(#"{"roles":[]}"#.utf8))
        precondition(empty.roles.isEmpty)
    }
}
'''
        with tempfile.TemporaryDirectory() as d:
            source = Path(d) / "Stand.swift"
            source.write_text(main)
            binary = Path(d) / "stand"
            subprocess.run(["xcrun","swiftc",str(MODEL),str(source),"-o",str(binary)],check=True)
            subprocess.run([str(binary)],check=True)

    def test_owner_menu_uses_uncached_thread_api(self):
        menu = (ROOT / "Sources/Features/ChatV1/ChatV1ThreadMenu.swift").read_text()
        api = (ROOT / "Sources/Core/Networking/APIClient+MemoryBanks.swift").read_text()
        sheet = (ROOT / "Sources/Features/ChatV1/ChatV1EssenceSheet.swift").read_text()
        self.assertIn('if isOwner',menu)
        self.assertIn('Label("Журнал смыслов"',menu)
        self.assertIn('ChatV1EssenceSheet(chatID: chat.id)',menu)
        self.assertIn('"/threads/\\(chatId)/essence", caching: false',api)
        self.assertIn('Тезисы для следующего хода',sheet)
        self.assertIn('role.prompt',sheet)
        self.assertIn('.refreshable',sheet)
        self.assertNotIn('appendEssence',sheet)

if __name__ == "__main__":
    unittest.main()
