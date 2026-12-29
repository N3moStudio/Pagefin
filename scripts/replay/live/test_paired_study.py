"""Fabricated fixtures for the study calculator. No phone measurements here."""

import csv
import tempfile
import unittest
from pathlib import Path

from paired_study import (
    CONTROLS, HEADERS, PAPER, condition_report, exact_lower, interpretation, outcomes, paired_interval,
    prepare, read_pairs, report, schedule,
)


class IntervalTests(unittest.TestCase):
    def test_joint_intervals_widen_and_require_complete_denominators(self):
        low, high = paired_interval(0, 0, 300, comparisons=11)
        self.assertAlmostEqual(-low, 1 - (.05 / 44) ** (1 / 300))
        self.assertAlmostEqual(high, -low)
        self.assertLess(low, -.02)
        self.assertGreater(paired_interval(0, 0, 300)[0], -.02)
        for bad in [(-1, 1, 10, 1), (0, 0, 0, 1), (0, 0, 10, 0)]:
            with self.assertRaises(ValueError):
                paired_interval(*bad)

    def test_conditions_do_not_turn_shared_failures_into_quality(self):
        all_failed = [{"pagefin": "M", "apple": "M", "condition": PAPER[0]}] * 400
        lines = "\n".join(condition_report(all_failed, .02))
        self.assertIn("disadvantage in 1 of 10", lines)
        self.assertIn("supported practical equivalence in 1", lines)
        self.assertIn("favored Pagefin in 0", lines)
        self.assertIn("below 95% observed success in 1 of", lines)
        self.assertEqual(lines.count("No pairs"), 9)

    def test_extremes_and_ties(self):
        self.assertEqual(exact_lower(0, 9, .025), 0)
        self.assertAlmostEqual(exact_lower(1, 9, .025), 1 - .975 ** (1 / 9))
        self.assertAlmostEqual(exact_lower(9, 9, .025), .025 ** (1 / 9))
        bound = 1 - .0125 ** (1 / 300)
        lo, hi = paired_interval(0, 0, 300)
        self.assertAlmostEqual(lo, -bound)
        self.assertAlmostEqual(hi, bound)
        self.assertIn("equivalence", interpretation(lo, hi, .02))

    def test_direction_and_precision(self):
        low, high = paired_interval(70, 20, 500)
        self.assertGreater(low, 0)
        self.assertIn("higher", interpretation(low, high, .02))
        left, right = paired_interval(20, 70, 500)
        self.assertAlmostEqual(low, -right)
        self.assertAlmostEqual(high, -left)
        self.assertIn("larger", interpretation(left, right, .02))
        self.assertIn("Inconclusive", interpretation(*paired_interval(15, 15, 300), .02))
        self.assertIn("Inconclusive", interpretation(-.02, .03, .02))
        self.assertIn("rules out", interpretation(-.01, .04, .02))
        self.assertIn("Inconclusive", interpretation(*paired_interval(0, 0, 10), .02))
        with self.assertRaises(ValueError):
            paired_interval(6, 6, 10)


class StudyTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.folder = Path(self.tmp.name) / "study"
        self.plan = dict(version=1, seed=158, phone="test", ios="test", build="test",
                         population="fixture", pairs=4, controls=2, margin_pp=2.0)
        prepare(self.folder, self.plan)
        self.file = self.folder / "pairs.csv"
        with self.file.open() as f:
            self.rows = list(csv.DictReader(f))
        self.docs = [r for r in self.rows if r["condition"] not in CONTROLS]
        self.idle = [r for r in self.rows if r["condition"] in CONTROLS]
        for i, r in enumerate(self.rows):
            r["target"] = f"Anon{i}"
        for r, (p, a) in zip(self.docs, ["PP", "PT", "CP", "MM"]):
            r.update(pagefin=p, apple=a, pagefin_s="3" if p == "P" else "",
                     apple_s="4.8" if a == "P" else "")
        self.idle[0].update(pagefin="P", apple="F")
        self.idle[1].update(pagefin="E", apple="P")

    def check(self):
        with self.file.open("w", newline="") as f:
            writer = csv.DictWriter(f, HEADERS)
            writer.writeheader()
            writer.writerows(self.rows)
        return read_pairs(self.folder, self.plan)

    def test_initial_schedule_is_blank_and_repeatable(self):
        self.assertEqual(schedule(self.plan), [[r[k] for k in HEADERS[:3]] for r in self.rows])
        with self.assertRaises(ValueError):
            read_pairs(self.folder, self.plan)
        with self.assertRaises(FileExistsError):
            prepare(self.folder, self.plan)
        with self.assertRaises(ValueError):
            schedule(dict(self.plan, margin_pp=float("nan")))

    def test_shared_failure_and_controls(self):
        rows = self.check()
        self.assertEqual(outcomes(self.docs), (1, 1, 1, 1))
        result = report(self.plan, rows)
        self.assertIn("All documents | 4 | 1 | 1 | 1 | 1", result)
        self.assertIn("All controls | 2 | 0 | 1 | 1 | 0", result)
        self.assertIn("Both failed on 1/4", result)
        self.assertIn("-1.80 s", result)
        self.assertIn("below the suggested", result)
        self.assertIn("Review Pagefin", result)
        self.assertIn("Review Apple", result)
        for r in self.docs:
            r.update(pagefin="E", apple="M", pagefin_s="", apple_s="")
        result = report(self.plan, self.check())
        self.assertIn("Both failed on 4/4", result)
        self.assertIn("No shared passes", result)

    def test_bad_times_codes_targets_and_assignments(self):
        for field, value in [("first", "None"), ("condition", "none"), ("trial", "x"),
                             ("apple", ""), ("pagefin", "F"), ("target", "  "),
                             ("target", self.docs[1]["target"].upper()),
                             ("pagefin_s", "NaN"), ("apple_s", "0"), ("apple_s", "10.1")]:
            with self.subTest(field=field, value=value):
                old = self.docs[0][field]
                self.docs[0][field] = value
                with self.assertRaises(ValueError):
                    self.check()
                self.docs[0][field] = old
        self.idle[0]["apple_s"] = "3"
        with self.assertRaises(ValueError):
            self.check()
        self.idle[0].update(apple_s="", apple="M")
        with self.assertRaises(ValueError):
            self.check()

    def test_include_every_planned_pair_once(self):
        last = self.rows.pop()
        with self.assertRaises(ValueError):
            self.check()
        self.rows.append(self.rows[0])
        with self.assertRaises(ValueError):
            self.check()
        self.rows[-1] = last
        self.rows.reverse()
        with self.assertRaises(ValueError):
            self.check()


if __name__ == "__main__":
    unittest.main()
