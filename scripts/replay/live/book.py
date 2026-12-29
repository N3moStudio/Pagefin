"""Exercise book mode on staged transitions built from labeled SmartDoc stills.

Repeated frames isolate the saved-page check from camera motion. Only pixels
enter the scanner. These transitions simulate a person turning a book page.
"""

import argparse
import csv
import gzip
import subprocess
from collections import Counter, defaultdict
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import cv2 as cv

from replay import paper, score


def check(job):
    binary, folder, first, second = job
    same = first["model_name"] == second["model_name"]
    pages = list(paper(folder, [first, second], 1))
    images = [
        cv.cvtColor(cv.rotate(rgb, cv.ROTATE_90_CLOCKWISE), cv.COLOR_RGB2BGRA).tobytes()
        for rgb, _ in pages
    ]
    # Hold the first sheet, obscure it, then show either the same or a new sheet.
    phases = [0] * 6 + [None] * 3 + [1] * 9
    blank = bytes([124, 124, 124, 255]) * (432 * 768)
    shots = []
    errors = 0
    with subprocess.Popen([binary, "--book"], stdin=subprocess.PIPE, stdout=subprocess.PIPE) as proc:
        for i, phase in enumerate(phases):
            proc.stdin.write(blank if phase is None else images[phase])
            proc.stdin.flush()
            result = proc.stdout.readline().decode().split()
            if len(result) not in (8, 16):
                raise RuntimeError(f"Invalid camera output at frame {i}")
            if result[0] == "0":
                continue
            source = phases[i - 1] if result[0] == "2" else phase
            points = [(float(y), 1 - float(x)) for x, y in zip(result[8::2], result[9::2])]
            if source is None or source != phase or score(points, pages[source][1])[0] != "good":
                errors += 1
            shots.append(source)
        proc.stdin.close()
        if proc.wait():
            raise RuntimeError("Camera replay failed")

    if errors:
        outcome = "bad crop"
    elif shots.count(0) > 1 or shots.count(1) > 1:
        outcome = "extra shot"
    elif 0 not in shots:
        outcome = "no first shot"
    elif same:
        outcome = "duplicate" if 1 in shots else "held"
    else:
        outcome = "captured" if 1 in shots else "deferred"
    return first["bg_name"], first["model_name"], second["model_name"], outcome


def cases(binary, folder, alternate=False, fresh=None):
    # Use a second pair of frames and neighboring designs as a check on
    # confusing a shared template with a repeated page.
    start, end, offset = (8, 65, -1) if alternate else (15, 45, 13)
    if fresh:
        # Unused moments in the same recordings, with different page
        # pairings. Treat these as repeat views, not independent documents.
        start, end, offset = {
            "middle": (23, 56, 7), "late": (36, 70, -3),
            "early": (4, 38, 9), "cross": (29, 63, -11),
        }[fresh]
    groups = defaultdict(dict)
    with gzip.open(folder / "metadata.csv.gz", "rt") as source:
        for row in csv.DictReader(source):
            number = int(row["frame_index"])
            if number in (start, end):
                groups[row["bg_name"]][row["model_name"], number] = row
    if len(groups) != 5:
        raise ValueError("Expected all five SmartDoc backgrounds")
    for _, rows in sorted(groups.items()):
        names = sorted({name for name, _ in rows})
        if len(names) != 30:
            raise ValueError("Expected 30 layouts per background")
        for i, name in enumerate(names):
            for other in [name, names[(i + offset) % len(names)]]:
                yield binary, folder, rows[name, start], rows[other, end]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary", type=Path)
    parser.add_argument("--pages", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--workers", type=int, default=3)
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--alternate", action="store_true", help="Use frames 8 and 65 and adjacent layouts")
    group.add_argument("--fresh", choices=["middle", "late", "early", "cross"],
                       help="Additional staged transitions from the same clips")
    args = parser.parse_args()
    totals = Counter()
    with ProcessPoolExecutor(args.workers) as pool, args.out.open("w", newline="") as out:
        writer = csv.writer(out, lineterminator="\n")
        writer.writerow(["background", "initial", "following", "result"])
        for result in pool.map(check, cases(args.binary.resolve(), args.pages, args.alternate, args.fresh)):
            writer.writerow(result)
            out.flush()
            totals[result[-1]] += 1
    print(dict(totals))
    if sum(totals.values()) != 300:
        raise SystemExit("Expected 300 staged transitions")
    if totals["bad crop"] or totals["extra shot"] or totals["duplicate"]:
        raise SystemExit("Inspect unexpected captures in the book replay.")
    # Baseline coverage on the same 300 trials. A camera that never
    # captures anything must fail even though it also has no duplicates.
    first, changed = (117, 83) if args.alternate else (112, 91)
    if totals["held"] < first or totals["captured"] < changed:
        raise SystemExit("Fewer initial sheets or completed turns than the baseline.")


if __name__ == "__main__":
    main()
