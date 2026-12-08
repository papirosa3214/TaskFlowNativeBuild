import importlib.util
import unittest
from pathlib import Path

SPEC = importlib.util.spec_from_file_location('grabber_guard', Path(__file__).with_name('sheets-grabber-guard.py'))
guard = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(guard)


class GrabberGuardTests(unittest.TestCase):
    def test_detents_without_indicator_is_an_error(self):
        source = """
        content
            .presentationDetents([.medium, .large])
            .background(Color.tfBackground)
        """
        self.assertEqual(guard.scan_source(source), [3])

    def test_detents_with_hidden_indicator_is_fine(self):
        source = """
        content
            .presentationDetents([.medium, .large], selection: $detent)
            .presentationDragIndicator(.hidden)
        """
        self.assertEqual(guard.scan_source(source), [])

    def test_indicator_far_away_does_not_count(self):
        source = """
        a
            .presentationDetents([.medium])
            .padding()
            .background(Color.tfCard)
            .clipShape(shape)
            .frame(height: 200)
            .frame(maxWidth: .infinity)
            .opacity(0.9)
            .presentationDragIndicator(.hidden)
        """
        self.assertEqual(guard.scan_source(source), [3])

    def test_no_detents_no_requirement(self):
        self.assertEqual(guard.scan_source("Text(\"x\").padding()"), [])


if __name__ == "__main__":
    unittest.main()
