import contextlib
import importlib.util
import io
import os
import tempfile
import unittest
from pathlib import Path

SPEC = importlib.util.spec_from_file_location('design_guard_icons', Path(__file__).with_name('design-system-guard.py'))
guard = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(guard)


class IconAssetGateTests(unittest.TestCase):
    """`Image("Lucide-book")` без ассета рисует пустоту, но сборка зелёная."""

    def tree(self, files, assets):
        root = tempfile.mkdtemp()
        os.makedirs(os.path.join(root, 'Resources', 'Assets.xcassets'), exist_ok=True)
        for name in assets:
            os.makedirs(os.path.join(root, 'Resources', 'Assets.xcassets', name), exist_ok=True)
        for name, text in files.items():
            path = os.path.join(root, 'Sources', name)
            os.makedirs(os.path.dirname(path), exist_ok=True)
            Path(path).write_text(text, encoding='utf-8')
        return root

    def gate(self, root):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            code = guard.icon_asset_gate(root)
        return code, out.getvalue()

    def test_missing_asset_fails_with_name(self):
        root = self.tree({'Composer.swift': 'TFActionIcon(name: "book", size: 20)'}, ['Lucide-plus.imageset'])
        code, text = self.gate(root)
        self.assertEqual(code, 1)
        self.assertIn('Lucide-book.imageset', text)
        self.assertIn('Composer.swift', text)

    def test_present_asset_passes(self):
        root = self.tree({'Composer.swift': 'TFActionIcon(name: "book", size: 20)'}, ['Lucide-book.imageset'])
        code, text = self.gate(root)
        self.assertEqual((code, text), (0, ''))

    def test_prefixed_name_and_action_icon_are_checked(self):
        root = self.tree({'Modes.swift': 'var actionIcon: String {\n    switch self { case .work: "bot"; case .plan: "list-todo" }\n}\nTFActionIcon(name: "Lucide-ghost")'}, [])
        code, text = self.gate(root)
        self.assertEqual(code, 1)
        self.assertIn('Lucide-bot.imageset', text)
        self.assertIn('Lucide-ghost.imageset', text)


if __name__ == '__main__':
    unittest.main()
