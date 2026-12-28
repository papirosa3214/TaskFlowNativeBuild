#!/usr/bin/env python3
"""Both conversation transports must go through the same native presentation."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1] / "Sources/Features/ChatV1"

class SharedSurfaceTests(unittest.TestCase):
    def test_native_and_external_use_single_viewport_and_chrome(self):
        for name in ("ChatV1ChatScreen.swift", "T3ExternalThreadScreen.swift"):
            s = (ROOT/name).read_text()
            self.assertIn("ChatV1FeedViewport(", s, name)
            self.assertIn("ChatV1ConversationSurface(", s, name)
            self.assertIn("ChatV1ComposerChrome(", s, name)
            self.assertNotIn("ScrollViewReader", s, name)
            self.assertNotIn(".onScrollGeometryChange", s, name)
            self.assertNotIn(".chatComposerBar", s, name)
        viewport = (ROOT/"ChatV1FeedViewport.swift").read_text()
        self.assertIn("ChatV1ScrollFollower", viewport)
        self.assertIn("ChatV1TurnAnchor", viewport)
        self.assertIn(".onScrollPhaseChange", viewport)
        self.assertIn("turnAnchor.didPosition", viewport)
        self.assertIn("keepFeedTailOnPanelChange", viewport)

    def test_t3_uses_the_same_row_projection_without_taskflow_storage(self):
        s = (ROOT/"T3ExternalThreadScreen.swift").read_text()
        self.assertIn("ChatV1ProjectedMessageRow(", s)
        self.assertNotIn("ChatV1MessageRow(", s)
        self.assertIn("T3ChatPresentation", s)
        self.assertNotIn("LocalStore", s)
        a = (ROOT/"T3ChatPresentation.swift").read_text()
        self.assertIn("sourceThreadId", a)
        self.assertIn("sourceItemId", a)
        self.assertNotIn("LocalStore", a)

if __name__ == "__main__":
    unittest.main()
