"""Check the searchable text of unedited Pagefin field-test PDFs using Poppler.

Give a task number and one or more PDFs in review order. Only file numbers and
findings are printed. The visible page, timing and app text still need review.
"""

import argparse
import re
import subprocess
from pathlib import Path

KEYS = {"A": ("A68421", "428.60"), "B": ("0427", "B61590"),
        "C": ("C48207", "32.80"), "D": ("D73916", "5804"),
        "E": ("E51627", "8629"), "F1": ("F31082",), "F2": ("F79361",)}
TASKS = {"01": ("A",), "02": ("A",), "03": ("B",), "05": ("C",), "06": ("D",),
         "07": ("D",), "08": ("E",), "09": ("E",), "10": ("A",), "11": ("F1", "F2")}


def has_value(text, expected):
    # Reject substrings of longer IDs, decimal amounts and grouped numbers.
    return bool(re.search(r"(?<!\w)(?<!\d[.,])" + re.escape(expected)
                          + r"(?!\w)(?![.,]\d)", text))


def check(task, pages):
    targets = TASKS[task]
    if len(pages) != len(targets):
        return [f"Expected {len(targets)} pages and found {len(pages)}. Review page count."]
    issues = []
    for i, (target, text) in enumerate(zip(targets, pages), 1):
        if not text.strip():
            issues.append(f"Page {i} has no extractable text. Check Text and the PDF export.")
            continue
        unexpected = [label for label in targets if label != target
                      and any(has_value(text, k) for k in KEYS[label])]
        if unexpected:
            issues.append(f"Page {i} includes another page’s identifier. Check order and duplicates.")
        missing = [key for key in KEYS[target] if not has_value(text, key)]
        if missing:
            issues.append(f"Page {i} is missing " + " and ".join(missing) + ".")
    return issues


def extract(path):
    # Poppler emits one form feed per page, including blank pages. Do not
    # strip blank pages or merge their text into that of adjacent pages.
    result = subprocess.run(
        ["pdftotext", "-layout", "-enc", "UTF-8", str(path.resolve()), "-"],
        check=True, capture_output=True, timeout=30,
    )
    blocks = result.stdout.decode("utf-8").split("\f")
    if len(blocks) < 2 or blocks[-1].strip():
        raise ValueError("Incomplete PDF text output")
    return blocks[:-1]


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("task", choices=TASKS, help="Pilot document number. Idle controls have no PDF.")
    cli.add_argument("pdf", nargs="+", type=Path)
    args = cli.parse_args()
    flagged = False
    for i, filename in enumerate(args.pdf, 1):
        try:
            issues = check(args.task, extract(filename))
        except FileNotFoundError:
            cli.error("Install Poppler with pdftotext to run the PDF text check")
        except (OSError, ValueError, subprocess.SubprocessError):
            issues = ["PDF text was unavailable. Check the export and file access."]
        if issues:
            flagged = True
            print(f"File {i} · " + " ".join(issues))
        else:
            print(f"File {i} · Expected page count and exact values found.")
    print("Verify the visible scans, page edges, recognized text and timing against the field sheet.")
    return int(flagged)


if __name__ == "__main__":
    raise SystemExit(main())
