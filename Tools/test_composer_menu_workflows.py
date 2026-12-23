"""Targeted source-wiring regression for native composer settings and attachments."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
COMPOSER = (ROOT / 'Sources/Chat/Composer/ChatVoiceComposer.swift').read_text()
SCREEN = (ROOT / 'Sources/Features/ChatV1/ChatV1ChatScreen.swift').read_text()
CONTROLS = (ROOT / 'Sources/Chat/Composer/ChatComposerRoleControls.swift').read_text()
CONTEXT = (ROOT / 'Sources/Features/ChatV1/ChatV1ContextPanel.swift').read_text()

class ComposerMenuTests(unittest.TestCase):
    def test_native_sheet_and_explained_options(self):
        for name in ('Режим работы', 'Разрешения', 'Подход к работе'):
            self.assertIn(f'Section("{name}")', COMPOSER)
        self.assertIn('Image(systemName: "gearshape")', COMPOSER)
        self.assertIn('.tfSheet(isPresented: $isWorkMenuPresented)', COMPOSER)
        self.assertIn('.presentationDetents([.medium, .large]', COMPOSER)
        self.assertNotIn('.popover(isPresented: $isWorkMenuPresented', COMPOSER)
        for symbol in ('checkmark.shield', 'xmark.shield', 'checklist', 'arrow.triangle.2.circlepath', 'book', 'circle.slash'):
            self.assertIn(symbol, COMPOSER)
        self.assertIn('workflowSelection.wrappedValue = nil', COMPOSER)
        self.assertIn('workflowSelection.wrappedValue = workflow.id', COMPOSER)
        self.assertIn('modeDescription(mode)', COMPOSER)
        self.assertIn('approachDescription(workflow.id)', COMPOSER)
        self.assertIn('без проверки Qwen', COMPOSER)
        self.assertIn('if let goalManagedMode', COMPOSER)
        self.assertIn('TFErrorBanner(workSettingsError, variant: .inline)', COMPOSER)
        self.assertIn('workSettingsError: workSettingsError', SCREEN)

    def test_native_attachment_menu(self):
        self.assertIn('Image(systemName: "paperclip")', COMPOSER)
        for action in ('.photo', '.file', '.camera'):
            self.assertIn(f'onAttachmentSource({action})', COMPOSER)
        self.assertNotIn('isAttachmentDialogPresented', COMPOSER)
        self.assertNotIn('TFPromptSheetRow("Фото"', COMPOSER)

    def test_shared_field_geometry_and_single_quota_surface(self):
        self.assertNotIn('ChatComposerUsageLine', COMPOSER)
        self.assertNotIn('ChatComposerUsageLine', CONTROLS)
        self.assertIn('minHeight: GlyphComposerGeometry.minimumTextHeight', COMPOSER)
        self.assertIn('GlyphComposerGeometry.textHeight(for: glyphTextHeight', COMPOSER)
        self.assertIn('rateWindows: rateWindows', SCREEN)  # speedometer sheet
        self.assertIn('subscriptionQuotaSection', CONTEXT)
        self.assertNotIn('rateWindows:', CONTROLS.split('struct ChatComposerRateWindow')[0])

    def test_direct_single_selection(self):
        self.assertNotIn('ChatWorkflowsSheet', SCREEN)
        self.assertNotIn('onOpenWorkflows', COMPOSER)
        self.assertIn('workflowSelection: workflowSelectionBinding', SCREEN)
        self.assertIn('workflowID: selected, enabled: true', SCREEN)
        self.assertIn('workflowID: current, enabled: false', SCREEN)
        self.assertIn('await loadChatWorkflows()', SCREEN)
        self.assertIn('guard !workflowSaving, !operationConfirmationSaving else', SCREEN)

if __name__ == '__main__':
    unittest.main()
