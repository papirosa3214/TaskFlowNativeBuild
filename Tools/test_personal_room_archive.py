"""Contract checks for owner-visible archive entry points, no simulator."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1] / "Sources/Features/ChatV1"


class PersonalRoomArchiveTests(unittest.TestCase):
    def test_owner_can_archive_permanent_personal_room_without_enabling_rename(self):
        view = (ROOT / "RoleChatsScreen.swift").read_text()
        self.assertIn("if isOwner && !chat.isPermanentRoom {", view)
        self.assertIn('if isOwner && !chat.isArchived && (!chat.isPermanentRoom || chat.roomKind == "personal") {', view)
        self.assertIn("Task { await moveToArchive(chat) }", view)
        self.assertIn("if isOwner { purgeButton(chat) }", view)

    def test_chat_menu_keeps_archive_and_delete_separate(self):
        menu = (ROOT / "ChatV1ThreadMenu.swift").read_text()
        self.assertIn('if !chat.isArchived && (canEdit || chat.roomKind == "personal") { archiveButton }', menu)
        self.assertIn("deleteButton", menu)
        self.assertIn("try await api.archiveRoleChat(id: chat.id)", menu)


if __name__ == "__main__":
    unittest.main()
