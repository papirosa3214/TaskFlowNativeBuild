"""Structural checks for the single production composer and archived UI."""
from pathlib import Path
import unittest

root = Path(__file__).resolve().parents[1]
def read(path):
    return (root / path).read_text()

class HillOnly(unittest.TestCase):
    def test_composer_has_one_view_and_ignores_saved_style(self):
        source = read("Sources/Chat/Composer/ChatVoiceComposer.swift")
        self.assertIn("var body: some View {\n        glyphCard", source)
        for marker in ["ChatComposerStyle", "standardPanel", "promptRecordingComposer", "promptPreviewComposer"]:
            self.assertNotIn(marker, source)
        self.assertIn("startRecording(alwaysShowLiveText: true)", source)

    def test_settings_offer_no_legacy_style_switches(self):
        settings = read("Sources/Features/Settings/SettingsScreen.swift")
        for marker in ["composerStyleBinding", "glyphComposerBinding", "ChatComposerStyle", "settings.chat-composer-"]:
            self.assertNotIn(marker, settings)
        self.assertNotIn("chat-composer-style", read("Sources/DesignSystem/Hints/HintScenarios.swift"))

    def test_legacy_views_and_assets_live_outside_app_targets(self):
        project = read("project.yml")
        self.assertNotIn("Archive/", project)
        self.assertIn("- path: Sources", project)
        for name in ["TFTabBar.swift", "TFPillTabBar.swift"]:
            self.assertFalse((root / "Sources/DesignSystem/Navigation" / name).exists())
            self.assertTrue(list((root / "Archive/UIComponents/BottomTabBars").rglob(name)))
        legacy = root / "Archive/UIComponents/LegacyChatComposer/Sources/Chat/Composer/ChatVoiceComposer.swift"
        self.assertIn("standardPanel", legacy.read_text())
        self.assertNotIn("reservesTabBarSpace", read("Sources/App/Navigation/RouteDestinationView.swift"))
        self.assertNotIn("rootTabControls", read("Sources/App/Navigation/RootShellView.swift"))

if __name__ == "__main__":
    unittest.main()
