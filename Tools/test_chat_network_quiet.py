#!/usr/bin/env python3
"""Run the production retry/poll policy using host Swift, without iOS Simulator."""
from pathlib import Path
import re
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
DEVICE = ROOT / "Sources/Core/DeviceOpsChannel.swift"
LIST = ROOT / "Sources/Features/ChatV1/RoleChatsScreen.swift"
CHAT = ROOT / "Sources/Features/ChatV1/ChatV1ChatScreen.swift"


class NetworkQuietTests(unittest.TestCase):
    def test_retry_and_poll_policies_execute_on_host(self):
        chunks = []
        for path, name in [(DEVICE, "DeviceOpsRetryPolicy")]:
            match = re.search(rf"(?ms)^enum {name} \{{\n.*?^\}}", path.read_text())
            self.assertIsNotNone(match, f"Production policy {name} absent")
            chunks.append(match.group())
        with tempfile.TemporaryDirectory() as tmp:
            script = Path(tmp) / "main.swift"
            script.write_text("import Foundation\n" + "\n".join(chunks) + """
precondition(DeviceOpsRetryPolicy.delay(after: 1) == 8)
precondition(DeviceOpsRetryPolicy.delay(after: 2) == 16)
precondition(DeviceOpsRetryPolicy.delay(after: 3) == 32)
precondition(DeviceOpsRetryPolicy.delay(after: 99) == 60)
precondition(DeviceOpsRetryPolicy.rejected(error: "unauthorized"))
precondition(DeviceOpsRetryPolicy.rejected(error: "device_revoked"))
precondition(DeviceOpsRetryPolicy.rejected(error: nil, closeCode: 4401))
precondition(!DeviceOpsRetryPolicy.rejected(error: "transport"))
precondition(!DeviceOpsRetryPolicy.rejected(error: nil, closeCode: 1006))
""")
            subprocess.run(["swift", str(script)], check=True)

    def test_policy_is_wired_into_entry_points(self):
        self.assertIn("DeviceOpsRetryPolicy.rejected(error: envelope.error)", DEVICE.read_text())
        self.assertIn("isListVisible = false", LIST.read_text())
        self.assertIn("guard let requests = try? await api.pendingSecretInputs", CHAT.read_text())

    def test_chat_catalog_and_secret_input_are_event_driven(self):
        chat, catalog = CHAT.read_text(), LIST.read_text()
        self.assertNotIn("needsListPolling", catalog)
        self.assertNotIn("secretInputPolling", chat)
        self.assertNotIn(".seconds(60)", chat)
        self.assertIn("case .chatCatalogChanged", catalog)
        self.assertIn(".chatSectionsChanged", catalog)
        self.assertIn("case .chatSecretInputsChanged", chat)
        self.assertIn("await refreshPendingSecretInput()", chat[chat.index("case .connected:"):])
        events = (ROOT / "Sources/Core/Realtime/RealtimeEvent.swift").read_text()
        dispatcher = (ROOT / "Sources/Core/Realtime/RealtimeClient.swift").read_text()
        self.assertIn('case "chat:secret_inputs_changed":', events)
        self.assertIn("case .chatSecretInputsChanged(let chatId): return chatId", dispatcher)


if __name__ == "__main__":
    unittest.main()
