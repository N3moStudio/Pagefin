"""Small deterministic scenes for the committed iPhone detector and shutter."""

import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

import cv2 as cv
import numpy as np
from PIL import Image

from conditions import BLOCKED, GAPS, PANEL_SEEDS, TARGETS, check_results, grade, receipt, samples
from cord_probe import fractions, photo
from photo_margins import geometry
from corner_photos import display_size, fit, grade as photo_grade, usable


class ScoringTests(unittest.TestCase):
    def test_geometry_uses_original_labels_and_the_stricter_alternate(self):
        a = np.float32([[0, 0], [150, 0], [150, 400], [0, 400]])
        b = np.float32([[0, 0], [150, 0], [150, 100], [0, 250]])
        self.assertEqual(geometry([a], (300, 400)), ("portrait", .5, 0.))
        orientation, area, angle = geometry([a, b], (300, 400))
        self.assertEqual(orientation, "portrait")
        self.assertAlmostEqual(area, 150 * 175 / 120000)
        self.assertAlmostEqual(angle, 45.)
        self.assertEqual(geometry([b, a], (300, 400)), (orientation, area, angle))

    def test_corner_photo_orientation_matches_the_labels(self):
        # EXIF orientation 6 rotates the display clockwise. It is undone
        # when the displayed portrait frame enters the landscape replay.
        source = Image.new("RGB", (400, 300), "white")
        source.paste("black", (30, 50, 110, 200))
        source.getexif()[274] = 6
        self.assertEqual(display_size(source), (300, 400))
        box = np.float32([[100, 30], [250, 30], [250, 110], [100, 110]])
        self.assertTrue(usable([box], display_size(source)))
        frame, boxes = fit(source, [box])
        self.assertEqual(frame.shape, (432, 768, 3))
        ys, xs = np.where(frame[:, :, 0] < 128)
        bounds = np.float32([[xs.min(), ys.min()], [xs.max()+1, ys.min()],
                             [xs.max()+1, ys.max()+1], [xs.min(), ys.max()+1]]) / [768, 432]
        self.assertGreater(photo_grade(bounds.tolist(), boxes)[1], .97)

    def test_invalid_or_conflicting_photo_labels_cannot_inflate_scores(self):
        rect = np.float32([[0, 0], [100, 0], [100, 200], [0, 200]])
        self.assertFalse(usable([rect], (99, 200)))
        other = rect.copy()
        other[1] = (10, 100)
        self.assertFalse(usable([rect, other], (100, 200)))
        page = rect / 200
        displaced = page + [.25, 0]
        good, bad = [page.tolist(), displaced.tolist()]
        self.assertEqual(photo_grade(good, [good])[0], "good")
        self.assertEqual(photo_grade(good, [good, bad])[0], "poor")
        self.assertEqual(photo_grade(good, [bad, good]), photo_grade(good, [good, bad]))

    def test_photo_word_coverage_across_padding_and_rotation(self):
        for width, height in ((432, 768), (320, 1000), (960, 1280)):
            # A synthetic box at the edge of the original photo. Padding
            # must never add to its visible area.
            quad = dict(x1=0, y1=0, x2=width, y2=0, x3=width, y3=height, x4=0, y4=height)
            image = Image.new("RGB", (width, height), "white")
            rgb, truth = photo(image, {"valid_line": [{"words": [{"quad": quad}]}]})
            self.assertEqual(rgb.shape, (432, 768, 3))
            x, y, sx, sy, _ = truth
            for portion in (.5, .97, 1):
                points = [(0, 0), (portion * width, 0), (portion * width, height), (0, height)]
                poly = [((j * sy + y) / 768, 1 - (i * sx + x) / 432) for i, j in points]
                self.assertAlmostEqual(fractions(poly, truth)[0], portion, places=5)

    def test_unlabelled_photo_is_not_a_success(self):
        with self.assertRaises(ValueError):
            photo(Image.new("RGB", (432, 768)), {"valid_line": []})

    def test_overlap_alone_cannot_pass_a_clipped_margin(self):
        page = [(0, 0), (1, 0), (1, 1), (0, 1)]
        clipped = [(.05, 0), (1, 0), (1, 1), (.05, 1)]
        self.assertEqual(grade(page, page), ("good", 1))
        result, iou = grade(clipped, page)
        self.assertGreater(iou, .90)
        self.assertEqual(result, "clipped")

    def test_motion_and_reflection_require_recovery(self):
        for kind, blocked in [("motion", 5), ("reflection", 6), ("glare", 12)]:
            valid = [truth is not None for _, truth in samples(kind, 600)]
            self.assertEqual(valid, [False] * blocked + [True] * (12 - blocked))

    def test_empty_or_silent_runs_cannot_pass(self):
        rows = [
            dict(clip=f"{kind}/{i}", samples=12, result="good" if kind in TARGETS else "clear",
                 captures=int(kind in TARGETS), incorrect=0, extra=0)
            for kind in TARGETS + BLOCKED for i in range(600, 612)
        ]
        for name in ("standalone-card", "panel-edge", "panel-lines"):
            target = name == "standalone-card"
            rows.extend(dict(clip=f"{name}/{gap:+d}-{i}", samples=7, result="good" if target else "clear",
                             captures=int(target), incorrect=0, extra=0)
                        for gap in GAPS for i in PANEL_SEEDS)
        check_results(rows, 0)
        for invalid in [[], rows[:-1], [rows[1]] + rows[1:],
                        [dict(rows[0], samples=11)] + rows[1:],
                        [dict(rows[0], result="skipped", captures=0)] + rows[1:],
                        [dict(rows[0], extra=1)] + rows[1:],
                        rows[:-1] + [dict(rows[-1], captures=1)]]:
            with self.assertRaises(ValueError):
                check_results(invalid, 0)


def printed(background=55, paper=215, shift=0):
    image = np.full((768, 432), background, np.uint8)
    image[148:620, 41 + shift : 391 + shift] = paper
    for y in range(180, 596, 50):
        cv.putText(
            image,
            "Marina Studio",
            (55 + shift, y),
            cv.FONT_HERSHEY_SIMPLEX,
            0.60,
            10,
            1,
            cv.LINE_AA,
        )
    return image


def book_page(second=False, dx=0, dy=0):
    image = np.full((768, 432), 55, np.uint8)
    image[148:620, 41:391] = 215
    x = 194 if second else 60
    for i in range(10):
        cv.putText(image, "Budget 04" if second else "Volume 02", (x + dx, 186 + dy + 42 * i),
                   cv.FONT_HERSHEY_SIMPLEX, .70, 20, 2, cv.LINE_AA)
    return image


class LiveTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        temp = tempfile.TemporaryDirectory()
        cls.addClassCleanup(temp.cleanup)
        cls.binary = Path(temp.name, "replay")
        subprocess.run(
            ["bash", Path(__file__).with_name("build.sh"), cls.binary], check=True
        )

    def test_camera_row_padding_preserves_observations(self):
        source = Path(__file__).resolve().parent
        app = source.parents[2] / "Pagefin"
        checker = self.binary.parent / "check_buffer"
        subprocess.run([
            "clang++", "-std=c++17", "-O2", "-ffp-contract=off", "-Wall", "-Wextra", "-Werror",
            "-I", app, app / "PaperDetector.cpp", source / "check_buffer.cpp", "-o", checker,
        ], check=True)
        with subprocess.Popen([sys.executable, source / "buffer_frames.py"], stdout=subprocess.PIPE) as buffers:
            result = subprocess.run([checker], stdin=buffers.stdout, stdout=subprocess.PIPE, check=True)
            self.assertEqual(buffers.wait(), 0)
        self.assertIn(b"88 source frames matched 176 padded observations", result.stdout)

    def process(self, frames, *, book=False, hd=False):
        outcomes = []
        command = [self.binary] + (["--book"] if book else []) + (["--hd"] if hd else [])
        with subprocess.Popen(
            command, stdin=subprocess.PIPE, stdout=subprocess.PIPE
        ) as proc:
            for frame in frames:
                pixels = cv.cvtColor(frame, cv.COLOR_GRAY2BGRA)
                if hd:
                    pixels = cv.resize(pixels, (1080, 1920), interpolation=cv.INTER_LINEAR)
                    pixels = np.pad(pixels, ((0, 0), (0, 8), (0, 0)), constant_values=255)
                proc.stdin.write(pixels.tobytes())
                proc.stdin.flush()
                values = proc.stdout.readline().decode().split()
                self.assertIn(len(values), (8, 16))
                outcomes.append(
                    (int(values[0]) > 0, int(values[1]), list(map(float, values[8:])))
                )
            proc.stdin.close()
            self.assertEqual(proc.wait(), 0)
        return outcomes

    def test_padded_hd_rows_preserve_page_geometry(self):
        page = printed()
        for hd in (False, True):
            events = self.process([page] * 6, hd=hd)
            self.assertEqual([i for i, e in enumerate(events) if e[0]], [3])
            np.testing.assert_allclose(events[3][2], [41/432, 148/768, 391/432, 148/768,
                                                      391/432, 620/768, 41/432, 620/768], atol=.01)

    def test_long_receipts_on_dim_and_pale_desks_need_visible_print(self):
        for desk, white, ink in [(38, 126, 12), (203, 235, 42), (65, 232, 32)]:
            def observe(image):
                return self.process([cv.GaussianBlur(image, (3, 3), .75)] * 6)

            frame = np.full((768, 432), desk, np.uint8)
            frame[79:689, 126:306] = white
            self.assertFalse(any(shot for shot, _, _ in observe(frame)))
            frame[79:689, 126:306] = np.interp(receipt(), [28, 232], [ink, white])
            events = observe(frame)
            self.assertEqual([i for i, e in enumerate(events) if e[0]], [3])
            np.testing.assert_allclose(events[3][2], [126/432, 79/768, 306/432, 79/768,
                                                      306/432, 689/768, 126/432, 689/768], atol=.01)
            if desk > 180:
                cv.putText(frame, "EXTERNAL 0458", (68, 54), cv.FONT_HERSHEY_SIMPLEX, .6, 38, 2, cv.LINE_AA)
                self.assertFalse(any(shot for shot, _, _ in observe(frame)))

    def test_dark_and_light_desks_use_same_coordinates(self):
        for background in [22, 65, 115, 160, 190]:
            events = self.process([printed(background, 245)] * 8)
            self.assertEqual([i for i, e in enumerate(events) if e[0]], [3])
            for x, y in zip(
                events[3][2],
                [
                    41 / 432,
                    148 / 768,
                    391 / 432,
                    148 / 768,
                    391 / 432,
                    620 / 768,
                    41 / 432,
                    620 / 768,
                ],
            ):
                self.assertAlmostEqual(x, y, delta=0.012)

    def test_page_turn_and_temporary_dropout(self):
        sheet = printed()
        clear = np.full_like(sheet, 124)
        frames = [sheet] * 8 + [clear] * 5 + [sheet] * 6 + [clear] * 8 + [sheet] * 9
        self.assertEqual(
            [i for i, e in enumerate(self.process(frames)) if e[0]], [3, 30]
        )

    def test_book_holds_if_a_page_swings_back_before_the_shutter(self):
        a, b = book_page(), book_page(second=True)
        blank = np.full_like(a, 124)
        for duration in (3, 4, 5, 6):
            with self.subTest(duration=duration):
                frames = [a] * 6 + [blank] * 3 + [b] * duration + [a] * 10
                result = self.process(frames, book=True)
                self.assertEqual([i for i, e in enumerate(result) if e[0]], [3])

    def test_book_holds_after_reframing_the_same_print(self):
        a = book_page()
        blank = np.full_like(a, 124)
        for dx, dy in ((11, 9), (0, 19), (-10, 20)):
            with self.subTest(dx=dx, dy=dy):
                frames = [a] * 6 + [blank] * 3 + [book_page(dx=dx, dy=dy)] * 10
                result = self.process(frames, book=True)
                self.assertEqual([i for i, e in enumerate(result) if e[0]], [3])

    def test_book_accepts_two_complete_turns(self):
        a, b = book_page(), book_page(second=True)
        blank = np.full_like(a, 124)
        frames = [a] * 6 + [blank] * 3 + [b] * 10 + [blank] * 3 + [a] * 10
        result = self.process(frames, book=True)
        self.assertEqual([i for i, e in enumerate(result) if e[0]], [3, 15, 28])

    def test_glare_focus_and_darkness(self):
        glare = printed()
        cv.circle(glare, (216, 330), 67, 255, -1)
        for guide, image in [
            (4, glare),
            (6, cv.GaussianBlur(printed(), (19, 19), 6)),
            (3, np.full_like(glare, 24)),
        ]:
            result = self.process([image] * 6)
            self.assertEqual(result[-1][1], guide)
            self.assertFalse(any(e[0] for e in result))

    def test_card_portrait_is_not_an_outer_edge(self):
        # The left strip is part of the card. A thumb obscures its upper
        # corner and a high-contrast portrait competes with the real border.
        for desk, strip, radius in [(92, 190, 48), (65, 165, 75), (92, 202, 54)]:
            image = np.full((768, 432), desk, np.uint8)
            image[256:480, 30:403] = strip
            image[256:480, 78:403] = 211
            for y in range(285, 465, 26):
                cv.putText(image, "Pagefin card", (165, y), cv.FONT_HERSHEY_SIMPLEX,
                           0.6, 22, 1, cv.LINE_AA)
            image[310:406, 64:78] = 36
            cv.ellipse(image, (114, 351), (26, 42), 0, 0, 360, 110, -1)
            cv.circle(image, (24, 249), radius, desk, -1)
            for view in (image, cv.flip(image, 1)):
                events = self.process([view] * 6)
                for shot, _, corners in events:
                    if shot:
                        self.assertLess(max(corners[0], corners[6]) * 432, 42)
                        self.assertGreater(min(corners[2], corners[4]) * 432, 390)

    def test_card_still_captures_above_aligned_background_lines(self):
        # A row of keys or a desk seam can continue past both corners
        # without being part of the card. Keep the original short edges.
        for desk, stripe, depth in [(20, 85, 20), (80, 140, 8)]:
            image = np.full((768, 432), desk, np.uint8)
            image[256:256 + depth, :] = stripe
            image[256:480, 44:388] = 222
            for y in range(278, 465, 26):
                cv.putText(image, "Sample card", (85, y), cv.FONT_HERSHEY_SIMPLEX,
                           0.7, 22, 1, cv.LINE_AA)
            shots = [corners for fired, _, corners in self.process([image] * 8) if fired]
            self.assertEqual(len(shots), 1)
            for i in (0, 6):
                self.assertAlmostEqual(shots[0][i] * 432, 44, delta=3)
            for i in (2, 4):
                self.assertAlmostEqual(shots[0][i] * 432, 388, delta=3)

    def test_motion_and_blank_rectangles(self):
        moving = [printed(shift=15 * (-1) ** i) for i in range(10)]
        blank = np.full((768, 432), 75, np.uint8)
        blank[144:624, 43:389] = 238
        result = self.process(moving + [blank] * 8)
        self.assertFalse(any(e[0] for e in result))


if __name__ == "__main__":
    unittest.main()
