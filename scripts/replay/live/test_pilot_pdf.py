"""Fixtures for PDF review. These are not scans or Apple measurements."""

import shutil
import unittest
from pathlib import Path
from subprocess import CompletedProcess
from unittest.mock import patch

from pilot_pdf import TASKS, check, extract, has_value


class PilotPDFTests(unittest.TestCase):
    def test_first_attempt_requires_exact_values(self):
        self.assertFalse(check("01", ["Reference A68421\nTotal $428.60."]))
        for text in ["A68421 428.600", "A684217 428.60", "A68421 1,428.60", "A68421 428,60",
                     "A68421 428.6", "a68421 428.60", "A68421 428.60.2"]:
            self.assertTrue(check("01", [text]), text)
        self.assertFalse(has_value("427", "0427"))
        self.assertTrue(check("03", ["B61590 10427"]))
        self.assertNotIn("04", TASKS)
        self.assertNotIn("12", TASKS)
        self.assertEqual(len(TASKS), 10)

    def test_page_order_count_and_blank_text(self):
        first, last = "Record F31082", "Record F79361"
        self.assertFalse(check("11", [first, last]))
        for pages in ([last, first], [first], [first, first], [first, last, last],
                      [first + " " + last, last], [first, "  "]):
            self.assertTrue(check("11", pages), pages)
        self.assertTrue(check("05", [""]))
        self.assertTrue(check("05", []))

    @patch("pilot_pdf.subprocess.run")
    def test_preserve_blank_pages(self, run):
        run.return_value = CompletedProcess([], 0, b"sample\f\f")
        self.assertEqual(extract(Path("sample.pdf")), ["sample", ""])
        run.return_value = CompletedProcess([], 0, b"sample")
        with self.assertRaises(ValueError):
            extract(Path("sample.pdf"))

    @unittest.skipUnless(shutil.which("pdftotext"), "Optional Poppler check")
    def test_printed_field_pack_matches_all_ten_document_tasks(self):
        pdf = Path(__file__).resolve().parents[3] / "docs/scanner-pilot/Pagefin-field-test.pdf"
        pages = extract(pdf)
        self.assertEqual(len(pages), 8)
        for task, source in zip(TASKS, (3, 3, 4, 5, 5, 5, 6, 6, 3, 7), strict=True):
            selection = pages[source-1:source-1+len(TASKS[task])]
            self.assertFalse(check(task, selection), task)
        self.assertTrue(check("11", pages[-2:][::-1]))


if __name__ == "__main__":
    unittest.main()
