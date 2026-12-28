#!/usr/bin/env python3
"""Starter is presentation only, scoped to an empty ordinary Assistant thread."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
SCREEN = ROOT / "Sources/Features/ChatV1/ChatV1ChatScreen.swift"
STARTER = ROOT / "Sources/Features/ChatV1/ChatV1NewThreadStarter.swift"


class NewThreadStarterTests(unittest.TestCase):
    def test_scoped_to_loaded_empty_owner_assistant_thread(self):
        screen = SCREEN.read_text()
        predicate = screen.split("private var showsNewThreadStarter: Bool {", 1)[1].split("\n    }", 1)[0]
        for requirement in (
            "chat.isAssistantOnly", "chat.hasOwnSettings", "chat.roomKind == nil",
            "chat.parentChatID == nil", "chat.branchOfChatID == nil",
            "chat.lastMessage == nil", "!chat.isArchived",
            "session.currentUser?.role == .owner", "!isReadOnlyDirectRoom",
            "buzzClient == nil", "serverAnswerKnown", "feedSnapshotReceived",
            "!historyFailed", "!feedReadFailed", "!isLoadingHistory",
            "feedProjection.rows.isEmpty", "serverHasOlder != true",
            "!isSending", "!awaitingServerStart", "!feedProjection.isWorking",
        ):
            self.assertIn(requirement, predicate)
        self.assertIn("feedSnapshotReceived = true", screen)
        self.assertIn('showsNewThreadStarter ? "Новый тред"', screen)

    def test_preserves_scroll_view_and_composer(self):
        screen = SCREEN.read_text()
        self.assertIn("scrollableFeed\n                .overlay", screen)
        self.assertIn("ChatV1FeedViewport(", screen)
        self.assertIn("if showsNewThreadStarter", screen)
        self.assertIn("ChatV1NewThreadStarter(workspace: composerSession.workspaceChoice)", screen)
        self.assertIn("ChatV1ConversationSurface(", screen)
        self.assertIn("composer: { composerChrome }", screen)

    def test_real_workspace_and_machine_status_only(self):
        source = STARTER.read_text()
        self.assertIn("ChatWorkspaceMenu(choice: workspace)", source)
        self.assertIn("workspace.title", source)
        self.assertIn("workspace.selected", source)
        self.assertIn('api.request(.get, "/machines")', source)
        self.assertIn("isLocalServer", source)
        self.assertIn("machine.online", source)
        self.assertIn("workspace.remoteEnvironments.first", source)
        self.assertIn("roots.isEmpty", source)
        self.assertIn("workspace.selectEnvironment(id, root: roots.first)", source)
        self.assertIn("Машина закрепляется за тредом после первого сообщения", source)
        choice = (ROOT / "Sources/Chat/Composer/ChatWorkspaceChoice.swift").read_text()
        self.assertIn('"/threads/\\(chatID)/remote-placement"', choice)
        self.assertIn("receipt.draft?.environmentId == id", choice)
        self.assertIn("receipt.workspace.environmentId == id", choice)
        self.assertIn("guard !environmentLocked", choice)
        self.assertIn("environmentSelectionPending", SCREEN.read_text())

        self.assertNotIn(".put", source)
        self.assertNotIn("chat.id", source)
        self.assertNotIn("UUID()", source)


if __name__ == "__main__":
    unittest.main()
