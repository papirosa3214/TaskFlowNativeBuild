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
        for path, name in [(DEVICE, "DeviceOpsRetryPolicy"), (LIST, "ChatListRefreshPolicy"), (CHAT, "SecretInputRefreshPolicy")]:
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
precondition(!ChatListRefreshPolicy.shouldPoll(visible: false, foreground: true, connected: false))
precondition(!ChatListRefreshPolicy.shouldPoll(visible: true, foreground: false, connected: false))
precondition(!ChatListRefreshPolicy.shouldPoll(visible: true, foreground: true, connected: true))
precondition(ChatListRefreshPolicy.shouldPoll(visible: true, foreground: true, connected: false))
precondition(SecretInputRefreshPolicy.interval(isWorking: true) == 5)
precondition(SecretInputRefreshPolicy.interval(isWorking: false) == 30)
""")
            subprocess.run(["swift", str(script)], check=True)

    def test_policy_is_wired_into_entry_points(self):
        self.assertIn("DeviceOpsRetryPolicy.rejected(error: envelope.error)", DEVICE.read_text())
        self.assertIn("reloadSilently(includeCatalog: false)", LIST.read_text())
        self.assertIn("isListVisible = false", LIST.read_text())
        self.assertIn("SecretInputRefreshPolicy.interval", CHAT.read_text())
        self.assertIn("guard let requests = try? await api.pendingSecretInputs", CHAT.read_text())


if __name__ == "__main__":
    unittest.main()
