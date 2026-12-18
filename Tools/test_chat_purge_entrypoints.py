"""Contract checks: chat routes point at PureThreads, not old RoleChatsScreen."""
from pathlib import Path
import unittest

root = Path(__file__).resolve().parents[1]

def source(path: str) -> str:
    return (root / "Sources" / path).read_text()

class ChatRouteEntrypoints(unittest.TestCase):
    def test_main_chat_routes_use_pure_threads(self):
        routing = source("App/Navigation/RouteDestinationView.swift")
        self.assertIn("case .chat:", routing)
        self.assertIn("PureThreadsScreen()", routing)
        self.assertIn("case .chatArchive:", routing)
        self.assertIn("case .chatRole(let id):", routing)
        self.assertIn("case .roleChat(let id):", routing)
        self.assertIn("PureThreadScreen(threadID: id)", routing)
        self.assertNotIn("RoleChatsScreen", routing)
        self.assertNotIn("ChatArchiveScreen", routing)
        self.assertNotIn("ChatV1RoomLoader", routing)
        self.assertNotIn("ChatV1ChatScreen", routing)

    def test_orphan_old_screens_removed(self):
        chat_v1 = root / "Sources" / "Features" / "ChatV1"
        self.assertFalse((chat_v1 / "RoleChatsScreen.swift").exists())
        self.assertFalse((chat_v1 / "ChatArchiveScreen.swift").exists())
        self.assertFalse((chat_v1 / "ChatV1RoomLoader.swift").exists())
        self.assertFalse((chat_v1 / "ChatV1ChatScreen.swift").exists())
        self.assertTrue((chat_v1 / "PureThreadsScreen.swift").exists())
        self.assertTrue((chat_v1 / "PureThreadScreen.swift").exists())

    def test_old_chat_purge_entrypoints_removed(self):
        self.assertFalse((root / "Sources" / "Core" / "Networking" / "APIClient+RoleChats.swift").exists())
        for path in (root / "Sources").rglob("*.swift"):
            text = path.read_text(encoding="utf-8", errors="ignore")
            self.assertNotIn("func purgeRoleChat", text)
            self.assertNotIn("func archiveRoleChat", text)

if __name__ == "__main__":
    unittest.main()
