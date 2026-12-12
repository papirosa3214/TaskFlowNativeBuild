"""Contract checks for the native delete affordances (no simulator)."""
from pathlib import Path
import unittest

root = Path(__file__).resolve().parents[1]
def source(path):
    return (root / "Sources" / path).read_text()

class ChatPurgeEntrypoints(unittest.TestCase):
    def test_owner_can_delete_from_read_only_thread(self):
        menu = source("Features/ChatV1/ChatV1ThreadMenu.swift")
        self.assertIn("if isOwner {\n                Section {\n                    if canEdit { archiveButton }\n                    deleteButton", menu)
        self.assertIn("guard actions.begin(.purge)", menu)
        self.assertIn("try await api.purgeRoleChat(id: chat.id)", menu)
        self.assertIn('.confirmationDialog("Удалить чат навсегда?"', menu)

    def test_permanent_and_colleague_rows_have_delete(self):
        view = source("Features/ChatV1/RoleChatsScreen.swift")
        self.assertIn("if isOwner { purgeButton(chat) }", view)
        self.assertIn(".contextMenu { if isOwner { purgeButton(chat) } }", view)
        self.assertIn('if let chat = chats.first(where: { $0.id == dm.chatID })', view)

    def test_avatar_and_role_page_do_not_require_active_main_chat(self):
        view = source("Features/ChatV1/RoleChatsScreen.swift")
        self.assertIn("let roles = rooms?.roles ?? []", view)
        self.assertNotIn("$0.personalChatID != nil } ?? []", view)
        self.assertIn("let personalID = rolePersonalChatID", view)
        self.assertIn("if let personalID, !excludedChatIDs", view)

    def test_avatar_tap_always_routes_to_role_chats(self):
        stories = source("Features/Roles/ChatStoriesHeader.swift")
        route = stories.split("var destination: AppRoute {", 1)[1].split("\n    }", 1)[0].strip()
        self.assertIn("NavigationLink(value: story.destination)", stories)
        self.assertEqual(route, ".chatRole(id: id)")
        routing = source("App/Navigation/RouteDestinationView.swift")
        self.assertIn("case .chatRole(let id):\n        RoleChatsScreen(openedScope: .role(id))", routing)
        self.assertIn("return Button(action: onTapStack)", stories)

    def test_permanent_delete_clears_client_cache_only_after_success(self):
        api = source("Core/Networking/APIClient+RoleChats.swift")
        part = api.split("func purgeRoleChat", 1)[1].split("\n    }", 1)[0]
        self.assertLess(part.index("try await request"), part.index("removePurgedChat"))
        store = source("Core/Store/LocalStore.swift")
        part = store.split("func removePurgedChat", 1)[1].split("\n    }", 1)[0]
        for table in ("chat", "message", "chat_v1_draft"):
            self.assertIn("DELETE FROM " + table + " WHERE", part)

if __name__ == "__main__":
    unittest.main()
