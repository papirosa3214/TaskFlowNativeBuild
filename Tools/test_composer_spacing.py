#!/usr/bin/env python3
"""Отступы композера чата: зазоры берутся из токенов, а не из чисел по месту.

Владелец 04.12.2026: «слишком много места между низом телефона и композером…
в 2 раза уменьшил бы». Проверка держит три вещи: токены живут в Metrics,
оба экрана чата берут зазор до клавиатуры и срез полоски «домой» из них,
пилюля не возвращает себе прежние 8 pt.
"""
from pathlib import Path
import argparse
import unittest

parser = argparse.ArgumentParser()
parser.add_argument('--root')
args, unittest_args = parser.parse_known_args()
ROOT = Path(args.root).resolve() if args.root else Path(__file__).resolve().parents[1]


def read(path):
    p = ROOT / path
    return p.read_text() if p.exists() else ''


METRICS = read('Sources/DesignSystem/Theme/Metrics.swift')
ROLE_SCREEN = read('Sources/Features/Roles/RoleChatRoomScreen.swift')
CHATV1_SCREEN = read('Sources/Features/ChatV1/ChatV1ChatScreen.swift')
PILL = read('Sources/Chat/Output/ChatComposerPill.swift')
BAR = read('Sources/Chat/Composer/ChatVoiceComposer.swift')


class ComposerSpacing(unittest.TestCase):
    maxDiff = 400

    def test_tokens_exist(self):
        for name in ('composerBottomTrim', 'composerKeyboardGap', 'composerPillGap'):
            self.assertIn(f'public static let {name}', METRICS)

    def test_keyboard_gap_is_halved(self):
        self.assertIn('composerKeyboardGap: CGFloat = 2', METRICS)

    def test_home_trim_leaves_six_points(self):
        self.assertIn('composerBottomTrim: CGFloat = 28', METRICS)

    def test_pill_gap_is_halved(self):
        self.assertIn('composerPillGap: CGFloat = 2', METRICS)
        self.assertIn('var bottomGap: CGFloat = TFSpacing.composerPillGap', PILL)

    def test_screens_use_keyboard_gap(self):
        for name, screen in (('RoleChatRoomScreen', ROLE_SCREEN), ('ChatV1ChatScreen', CHATV1_SCREEN)):
            self.assertIn('TFSpacing.composerKeyboardGap', screen, name)

    def test_home_indicator_trimmed_once(self):
        # Срез полоски «домой» — в одном месте, модификаторе панели ввода.
        self.assertEqual(BAR.count('-TFSpacing.composerBottomTrim'), 2, 'safeAreaBar + safeAreaInset')

    def test_role_room_passes_pill_gap(self):
        self.assertIn('bottomGap: TFSpacing.composerPillGap', ROLE_SCREEN)


if __name__ == '__main__':
    unittest.main(argv=[__file__] + unittest_args)
