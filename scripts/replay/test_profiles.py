"""Deterministic synthetic frames. Real-document accuracy is measured separately."""

import unittest
from dataclasses import replace

import cv2 as cv
import numpy as np
from capture_profiles import Shutter, detect, quality
from external import score


def fixture(w=454, h=284, glare=False, x=384, table=False):
    im = np.full((432, 768, 3), 39, np.uint8)
    x1, y1 = x - w // 2, 216 - h // 2
    cv.rectangle(im, (x1, y1), (x1 + w, y1 + h), (210, 215, 212), -1)
    if table:
        cv.rectangle(im, (x1 + 50, y1 + 40), (x1 + w - 50, y1 + h - 40), (52, 40, 32), 6)
    for y in range(y1 + 54, y1 + h - 40, 20):
        cv.line(im, (x1 + 56, y), (x1 + w - 55, y), (34, 32, 40), 2)
    if glare:
        cv.circle(im, (x, 216), 70, (255, 255, 255), -1)
    return im


class ProfileTests(unittest.TestCase):
    def test_id_waits_for_four_frames_and_resets(self):
        obs = detect(fixture(), "card")
        h = Shutter("card")
        self.assertEqual([h.observe(obs) for _ in range(3)], ["settling"] * 3)
        self.assertEqual(h.observe(None), "missing")
        flipped = replace(obs, corners=np.roll(obs.corners, 2, axis=0))
        self.assertEqual(
            [h.observe(x) for x in [flipped, obs, obs, flipped]], ["settling"] * 3 + ["capture"]
        )
        self.assertEqual(h.observe(replace(obs, corners=obs.corners + [14, 0])), "moving")
        corners = obs.corners.copy()
        corners[2, 0] -= 12
        self.assertEqual(h.observe(replace(obs, corners=corners)), "moving")

    def test_receipts_and_table_within_a_page(self):
        for w, h, table in [(530, 378, True), (630, 132, False), (120, 370, False)]:
            with self.subTest(size=(w, h)):
                obs = detect(fixture(w, h, table=table), "wide")
                self.assertEqual(quality(obs, "wide"), "ok")
                truth = [
                    (0.5 + x * w / 1536, 0.5 + y * h / 864)
                    for x, y in ((-1, -1), (1, -1), (1, 1), (-1, 1))
                ]
                self.assertEqual(score(obs.points, truth)[0], "good")
                self.assertEqual(quality(obs, "card") == "ok", table)

    def test_no_paper_cut_off_page_and_internal_rule(self):
        blank = np.full((432, 768, 3), 200, np.uint8)
        rule = blank.copy()
        cv.rectangle(rule, (120, 30), (648, 402), (13, 26, 44), 6)
        for profile in ("card", "wide"):
            for frame in [blank, fixture(x=200), rule]:
                h = Shutter(profile)
                obs = detect(frame, profile)
                self.assertNotIn("capture", [h.observe(obs) for _ in range(6)])

    def test_clipped_patch_blocks_capture_until_clear(self):
        for profile in ("card", "wide"):
            h = Shutter(profile)
            bright = detect(fixture(glare=True), profile)
            self.assertEqual([h.observe(bright) for _ in range(6)], ["highlight"] * 6)
            clear = detect(fixture(), profile)
            self.assertEqual(h.observe(clear), "capture")

    def test_thin_streaks_on_a_dark_page(self):
        im = (fixture() * 0.69).astype(np.uint8)
        for x in range(230, 490, 34):
            cv.line(im, (x, 95), (x + 55, 295), (239, 239, 239), 2)
        for profile in ("card", "wide"):
            obs = detect(im, profile)
            self.assertEqual(obs.highlight, 0)
            self.assertEqual(quality(obs, profile), "highlight")

    def test_unexpected_frames_and_modes(self):
        with self.assertRaises(ValueError):
            detect(np.zeros((10, 10, 3), np.uint8), "wide")
        with self.assertRaises(ValueError):
            Shutter("unknown")


class ReplayTests(unittest.TestCase):
    def test_first_shot_cannot_be_replaced_by_a_better_one(self):
        from profile_replay import replay

        obs = detect(fixture(), "card")
        clipped = [(-0.1, 0), (1, 0), (1, 1), (0, 1)]
        stream = [(obs, clipped)] * 4 + [(obs, obs.points)] * 26
        row = replay("test", "card", stream)
        self.assertEqual(row["first_capture"], 4)
        self.assertEqual(row["capture_result"], "poor")
        self.assertEqual(row["eligible"], 27)
        self.assertEqual(row["partial_frames"], 4)
        self.assertEqual(row["partial_eligible"], 1)
        self.assertEqual(row["poor_eligible"], 1)

    def test_unlabeled_triggers_have_no_score(self):
        from profile_replay import replay

        obs = detect(fixture(), "wide")
        row = replay("test", "wide", [(obs, None)] * 12)
        self.assertEqual(row["capture_result"], "unscored")
        self.assertIsNone(row["capture_iou"])


class AuditTests(unittest.TestCase):
    def test_skipped_sequence_categories(self):
        from skip_audit import audit

        obs = detect(fixture(), "card")
        bright = replace(obs, highlight=0.3)
        clipped = [(-0.1, 0), (1, 0), (1, 1), (0, 1)]
        self.assertEqual(audit("test", [(None, clipped)] * 30)[-1], "Limited visibility")
        self.assertEqual(audit("test", [(None, obs.points)] * 30)[-1], "Outline or framing")
        self.assertEqual(audit("test", [(bright, obs.points)] * 30)[-1], "Highlights")
        alternating = [(obs, obs.points), (None, obs.points)] * 15
        self.assertEqual(audit("test", alternating)[-1], "Stability or timing")
        with self.assertRaises(ValueError):
            audit("test", [(obs, obs.points)] * 30)
