"""Check the post-capture warning independently of the motion model."""

import unittest

import cv2 as cv
import numpy as np

from capture_profiles import detect
from reflection_audit import audit, possible_reflection
from test_profiles import fixture


class ReflectionTests(unittest.TestCase):
    def test_long_diagonal_reflection_and_plain_stock(self):
        clean = fixture()
        outline = detect(clean, "card")
        self.assertFalse(possible_reflection(clean, outline.corners))
        self.assertFalse(possible_reflection(np.full_like(clean, 255), outline.corners))
        glare = clean.copy()
        cv.line(glare, (260, 270), (500, 170), (255, 255, 255), 13)
        self.assertTrue(possible_reflection(glare, outline.corners))
        dot = clean.copy()
        cv.circle(dot, (384, 216), 12, (255, 255, 255), -1)
        self.assertFalse(possible_reflection(dot, outline.corners))

    def test_first_frame_is_preserved_when_retry_arrives(self):
        clean = fixture()
        outline = detect(clean, "card")
        glare = clean.copy()
        cv.line(glare, (280, 250), (470, 195), (255, 255, 255), 12)
        sequence = [(glare, outline.points)] * 5
        flagged = audit("streak", sequence)
        self.assertEqual(flagged["reflection_warning"], 1)
        self.assertEqual(flagged["unflagged_result"], "skipped")
        second = audit("streak", sequence + [(clean, outline.points)] * 2)
        self.assertEqual(second["first_capture"], flagged["first_capture"])
        self.assertEqual(second["first_unflagged"], 6)
        self.assertEqual(second["unflagged_result"], "good")
