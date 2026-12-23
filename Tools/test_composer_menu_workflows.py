"""Targeted source-wiring regression for native composer menu."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
COMPOSER = (ROOT / 'Sources/Chat/Composer/ChatVoiceComposer.swift').read_text()
SCREEN = (ROOT / 'Sources/Features/ChatV1/ChatV1ChatScreen.swift').read_text()

class ComposerMenuTests(unittest.TestCase):
    def test_native_sections_and_shields(self):
        for name in ('Режим работы', 'Разрешения', 'Подход к работе'):
            self.assertIn(f'Section("{name}")', COMPOSER)
        for symbol in ('checkmark.shield', 'xmark.shield'):
            self.assertIn(symbol, COMPOSER)
        self.assertIn('Picker("Подход к работе", selection: workflowSelection)', COMPOSER)
        self.assertIn('String?.none', COMPOSER)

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
