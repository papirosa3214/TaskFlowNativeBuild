#!/usr/bin/env python3
"""Contract checks for the native OpenUI map in the existing renderer."""
import pathlib
import unittest

SOURCE = (pathlib.Path(__file__).resolve().parents[1] /
          'Sources/Features/ChatV1/PhoneOpenUIBlock.swift').read_text()

class OpenUIMapTests(unittest.TestCase):
    def test_registered_in_official_sdk(self):
        self.assertIn('IntelligentUI.library.extend(components: [TFOpenUIMap.self])', SOURCE)
        self.assertIn('.openUILibrary(taskFlowOpenUILibrary)', SOURCE)

    def test_natively_draws_markers_and_route(self):
        for token in ('@OpenUIName("Map")', '@OpenUIName("MapMarker")',
                      'MapKit.Map', 'Marker(', 'MapPolyline(', '(-90...90)', '(-180...180)'):
            self.assertIn(token, SOURCE)

if __name__ == '__main__':
    unittest.main()
