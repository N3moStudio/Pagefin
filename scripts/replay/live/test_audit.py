"""A missing video or a bad second trigger must never count as a perfect run."""

import unittest
from audit import compare, expected


class AuditTests(unittest.TestCase):
    def setUp(self):
        self.key = ("ids", "fixture/AA")
        self.baseline = {self.key: {"samples": "30", "result": "good"}}
        self.valid = dict(samples="30", captures="1", result="good", first="4",
                          outlines="12", iou="0.90", incorrect="0", extra="0")

    def test_denominators(self):
        cases = expected()
        self.assertEqual(sum(k[0] == "pages" for k in cases), 150)
        self.assertEqual(sum(k[0] == "ids" and v["result"] != "new" for k, v in cases.items()), 150)
        self.assertEqual(sum(v["result"] == "new" for v in cases.values()), 100)
        self.assertEqual(sum(int(v["samples"]) for k, v in cases.items() if k[0] == "pages"), 24889)
        self.assertEqual(sum(k[0] == "negative" for k in cases), 9)
        self.assertEqual(sum(int(v["samples"]) for k, v in cases.items() if k[0] == "negative"), 1281)

    def test_no_credit_for_wrong_or_extra_captures(self):
        self.assertFalse(compare({self.key: self.valid}, self.baseline)[1])
        for changes in [dict(extra="1", captures="2"), dict(incorrect="1"), dict(iou="0.89999"),
                        dict(samples="29"), dict(first="31"), dict(first="2"), dict(outlines="1"), dict(iou="nan"),
                        dict(first="", iou="", result="skipped", captures="0")]:
            with self.subTest(changes=changes):
                self.assertTrue(compare({self.key: self.valid | changes}, self.baseline)[1])
        with self.assertRaises(ValueError):
            compare({}, self.baseline)

    def test_empty_scene_must_stay_idle(self):
        key = ("negative", "fixture")
        baseline = {key: {"samples": "30", "result": "clear"}}
        self.assertTrue(compare({key: self.valid}, baseline)[1])
        idle = self.valid | dict(first="", iou="", result="clear", captures="0")
        self.assertFalse(compare({key: idle}, baseline)[1])


if __name__ == "__main__":
    unittest.main()
