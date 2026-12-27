"""Regression checks for the optional video shutter. Requires OpenCV and NumPy."""
import unittest
import numpy as np

from external import normalize, score
from motion import GRID, Shutter


class MotionTests(unittest.TestCase):
    def setUp(self):
        self.shutter = Shutter()
        self.corners = np.array([[142, 38], [242, 38], [242, 178], [142, 178]])
        self.gray = np.full((432, 768), 90, np.uint8)
        rng = np.random.default_rng(147)
        self.gray[76:356, 284:484] = rng.integers(155, 256, (280, 200), dtype=np.uint8)

    def frame(self, dx=0, mode="print"):
        points = ((self.corners + [dx, 0]) / GRID).tolist()
        return self.shutter.update(points, mode, gray=np.roll(self.gray, dx*2, axis=1))

    def test_small_pan_needs_four_aligned_detections(self):
        self.assertEqual([self.frame(x) for x in [0, 3, 6, 9]], [False, False, False, True])
        self.assertEqual(self.shutter.reason, "registered")

    def test_camera_moving_too_fast(self):
        self.assertFalse(any(self.frame(x) for x in [0, 9, 18, 27]))

    def test_gap_resets_and_only_the_latest_can_trigger(self):
        for _ in range(3):
            self.assertFalse(self.frame())
        self.assertFalse(self.shutter.update([], "none"))
        self.assertEqual([self.frame() for _ in range(4)], [False, False, False, True])
        self.assertEqual(self.shutter.reason, "steady")
        self.assertFalse(self.shutter.update([], "none"))
        self.assertIsNone(self.shutter.reason)

    def test_low_detail_and_edge_clipping_are_rejected(self):
        self.gray.fill(200)
        self.assertFalse(any(self.frame() for _ in range(6)))
        self.shutter = Shutter()
        self.assertFalse(any(self.frame(-140, "edge") for _ in range(6)))

    def test_portrait_coordinates_rotate_with_pixels(self):
        portrait = [(100, 200), (900, 200), (900, 1200), (100, 1200)]
        turned = normalize(portrait, (1080, 1920))
        self.assertEqual(turned[0], (200/1920, 1-100/1080))
        self.assertEqual(score(turned, turned), ("good", 1.0))
        self.assertEqual(score([], turned), ("skipped", None))
        self.assertEqual(score([(x/2, y) for x, y in turned], turned)[0], "poor")


if __name__ == "__main__":
    unittest.main()
