"""Small offline regression suite. Uses only the ten JPEGs shipped with the tests."""
from collections import deque
import json
from pathlib import Path
import subprocess
import tempfile
import unittest

from PIL import Image
from experiment import SIZE, compile_detector, predict
from metrics import mask, steady


class ReplayTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        temp = tempfile.TemporaryDirectory()
        cls.addClassCleanup(temp.cleanup)
        cls.binary = compile_detector(temp.name)

    def test_native_tracking(self):
        root = Path(__file__).resolve().parent / "experimental"
        checks = self.binary.parent / "check-tracker"
        subprocess.run(["clang++", "-std=c++17", "-Wall", "-Wextra", "-Werror",
                        root / "detector.cpp", root / "test_tracker.cpp", "-o", checks], check=True)
        subprocess.run([checks], check=True)

    def test_stability_requires_every_corner(self):
        def outline(offset):
            return [(offset / 384, 0), (1, 0), (1, 1), (0, 1)]
        history = deque([outline(0)] * 3, maxlen=4)
        self.assertFalse(steady(history))
        history.append(outline(6))
        self.assertTrue(steady(history))
        history.append(outline(6.01))
        self.assertFalse(steady(history))
        history.clear()
        history.append(outline(0))
        self.assertFalse(steady(history))

    def test_truncated_input(self):
        result = subprocess.run([self.binary], input=b"partial", capture_output=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(result.stdout, b"")

    def test_recorded_outlines_and_empty_frames(self):
        root = Path(__file__).resolve().parents[2] / "PagefinTests/Replay"
        truth = json.loads((root / "SmartDoc.json").read_text())
        self.assertEqual(len(truth), 10)
        for args in ([], ["--track"]):
            with self.subTest(options=args):
                self.check_recorded_frames(args, root, truth)

    def check_recorded_frames(self, args, root, truth):
        with subprocess.Popen([self.binary, *args], stdin=subprocess.PIPE, stdout=subprocess.PIPE) as proc:
            for name, target in truth.items():
                with self.subTest(name=name), Image.open(root / (name + ".jpeg")) as im:
                    im.draft("RGB", SIZE)
                    rgb = im.convert("RGB").resize(SIZE, Image.Resampling.BILINEAR).tobytes()
                    points, _, _ = predict(proc, rgb)
                    self.assertEqual(len(points), 4)
                    a, b = mask(points), mask(target)
                    self.assertGreaterEqual((a & b).bit_count() / (a | b).bit_count(), .9)
                    # A prior good frame must never leak into an empty scene.
                    for gray in [0, 128, 255]:
                        empty = bytes([gray]) * len(rgb)
                        self.assertEqual(predict(proc, empty)[0], [])
            proc.stdin.close()
            self.assertEqual(proc.wait(), 0)


if __name__ == "__main__":
    unittest.main()
