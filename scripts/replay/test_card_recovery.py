"""Regression cases for the optional motion-based card shutter."""

import unittest
from dataclasses import replace

import cv2 as cv
import numpy as np

from capture_profiles import Shutter, detect
from card_recovery import CardRecovery, consistent_motion, enough_detail
from test_profiles import fixture


class CardTests(unittest.TestCase):
    def setUp(self):
        self.im = fixture()
        self.card = detect(self.im, "card")
        self.weak = replace(self.card, score=4.0)

    def test_uniform_translation_and_rotation_but_not_perspective_jump(self):
        q = self.card.corners
        r = cv.getRotationMatrix2D((192, 108), 4, 1.03)
        moved = cv.transform(q[None], r)[0] + [6, 2]
        self.assertTrue(consistent_motion([q, moved, moved], False))
        self.assertFalse(consistent_motion([q, q, q + [21, 0]], True))
        warped = q.copy()
        warped[0] += [19, -7]
        self.assertFalse(consistent_motion([q, q, warped], True))

    def test_motion_recovery_needs_a_complete_current_frame(self):
        extra = CardRecovery()
        base = Shutter("card")
        results = []
        for dx in (0, 11, 22):
            m = np.array([[1, 0, 2 * dx], [0, 1, 0]], dtype=np.float32)
            obs = replace(self.weak, corners=self.weak.corners + [dx, 0])
            frame = cv.warpAffine(self.im, m, (768, 432))
            self.assertNotEqual(base.observe(obs), "capture")
            results.append(extra.observe(obs, frame))
        self.assertNotIn("capture", results[:-1])
        self.assertEqual(results[-1], "capture")
        self.assertNotEqual(extra.observe(None, self.im), "capture")
        for _ in range(2):
            self.assertNotEqual(extra.observe(self.weak, self.im), "capture")

    def test_border_weak_side_highlights_and_low_detail(self):
        blank = fixture()
        blank[88:345, 165:604] = 211
        highlight = self.im.copy()
        cv.circle(highlight, (385, 220), 25, (255, 255, 255), -1)
        self.assertTrue(enough_detail(self.im, self.card.corners))
        self.assertFalse(enough_detail(highlight, self.card.corners))
        clipped = self.weak.corners.copy()
        clipped[:, 1] -= clipped[:, 1].min() - 1
        for item, im in (
            (replace(self.weak, corners=clipped), self.im),
            (replace(self.weak, weakest_edge=0.24), self.im),
            (replace(self.weak, highlight=0.06), self.im),
            (replace(self.weak, streaks=0.02), self.im),
            (self.weak, blank),
            (self.weak, highlight),
            (self.weak, cv.GaussianBlur(self.im, (31, 31), 9)),
        ):
            shutter = CardRecovery()
            for _ in range(6):
                self.assertNotEqual(shutter.observe(item, im), "capture")

    def test_four_frame_baseline_remains_available(self):
        shutter = CardRecovery()
        item = replace(self.card, ratio=0.82)
        self.assertEqual(
            [shutter.observe(item, self.im) for _ in range(4)], ["settling"] * 3 + ["capture"]
        )
