from pathlib import Path
import unittest
ROOT = Path(__file__).resolve().parents[1]
MENU = (ROOT / 'Sources/Features/ChatV1/ChatV1ThreadMenu.swift').read_text()
RESOURCES = (ROOT / 'Sources/Features/ChatV1/ChatV1ThreadResourcesSheet.swift').read_text()
class MaterialsTests(unittest.TestCase):
    def test_workspace_is_files_first(self):
        self.assertIn('section: .files, workspaceChoice: composerSession.workspaceChoice', MENU)
        self.assertIn('$0 != .files || !(canEdit && chat.hasOwnSettings)', MENU)
        self.assertIn('Сменить папку', RESOURCES)
        self.assertIn('ChatWorkspaceBrowser(choice: workspaceChoice)', RESOURCES)
    def test_role_contacts_one_entry(self):
        self.assertIn('case roleContacts, files, attachments', RESOURCES)
        self.assertIn('"Обращения к ролям"', RESOURCES)
        self.assertIn('case .roleContacts:', RESOURCES)
        self.assertIn('Section("Вызовы и поручения")', RESOURCES)
        self.assertIn('Section("Входящие и исходящие обращения")', RESOURCES)
        self.assertIn('systemImage: section.symbol', MENU)
        self.assertIn('systemImage: "archivebox"', MENU)
        self.assertIn('case "done", "completed", "finished": "Завершён"', RESOURCES)
    def test_user_artifacts_only(self):
        self.assertIn('filter { $0.kind != "tool_output" }', RESOURCES)
        self.assertNotIn('ToolResultArtifactSheet', RESOURCES)
        self.assertIn('ChatHTMLView(html: text, allowsCommands: false)', RESOURCES)
        self.assertIn('ChatV1AttachmentPreview', RESOURCES)
if __name__ == '__main__': unittest.main()
