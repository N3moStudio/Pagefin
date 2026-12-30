"""Validate complete recorded-camera runs without reading scans or re-running the shutter."""

import argparse
import csv
from pathlib import Path

HERE = Path(__file__).resolve().parent
FRESH_DESIGNS = (
    "02_aut_drvlic_new", "16_deu_passport_new", "32_lva_passport", "38_rou_drvlic", "44_ukr_id"
)
ADDITIONAL_DESIGNS = (
    "07_chl_id", "22_est_id", "29_irn_drvlic", "34_mda_passport", "46_ury_passport"
)
EXTRA_CONTROLS = {
    "1920x1080.avi": 33, "big_buck_bunny.avi": 26, "video_for_test.avi": 6, "vtest.avi": 398,
}
SCENES = ("CA", "CS", "HA", "HS", "KA", "KS", "PA", "PS", "TA", "TS")


def book_failures(totals, *, alternate=False):
    """Report all applicable staged checks. A bad crop can coexist with too few turns."""
    count = sum(totals.values())
    if count != 300:
        return [f"Expected 300 staged transitions, received {count}."]
    failures = []
    for outcome in ("bad crop", "extra shot", "duplicate"):
        if totals.get(outcome, 0):
            cases = totals[outcome]
            failures.append(f"{outcome.capitalize()} in {cases} " + ("trial." if cases == 1 else "trials."))
    # Count only successful holds and turns. A silent camera must fail.
    holds, turns = (117, 83) if alternate else (112, 91)
    for key, label, minimum in (("held", "Correct holds", holds),
                                ("captured", "Completed turns", turns)):
        value = totals.get(key, 0)
        if value < minimum:
            failures.append(f"{label} fell below the minimum ({value} of {minimum}).")
    return failures


def records(files):
    indexed = {}
    for path in files:
        with path.open(newline="") as stream:
            for row in csv.DictReader(stream):
                key = row["source"], row["clip"]
                if key in indexed:
                    raise ValueError(f"Duplicate clip {key}")
                indexed[key] = row
    return indexed


def expected(sampled=False):
    prior = records([HERE / x for x in (
        "build9-video.csv", "build9-additional-ids.csv", "build9-reference.csv"
    )])
    if not sampled:
        prior.update(records([HERE / "build9-all-frames.csv"]))
    for design in FRESH_DESIGNS + ADDITIONAL_DESIGNS:
        for scene in SCENES:
            key = "ids", f"{design}/{scene}"
            if key in prior:
                raise ValueError(f"Additional clip already in baseline {key}")
            prior[key] = {"samples": "30", "result": "new"}
    for name, samples in EXTRA_CONTROLS.items():
        prior["negative", name] = {"samples": str(samples), "result": "clear"}
    return prior


def compare(rows, baseline):
    if rows.keys() != baseline.keys():
        raise ValueError(f"Unexpected or missing clips {sorted(rows.keys() ^ baseline.keys())}")
    failures = []
    totals = {}
    for key, row in rows.items():
        previous = baseline[key]
        group = "new IDs" if previous["result"] == "new" else key[0]
        if group == "new IDs" and key[1].split("/")[0] in ADDITIONAL_DESIGNS:
            group = "additional IDs"
        stats = totals.setdefault(group, [0, 0, 0, 0, 0])
        samples = int(row["samples"])
        captures = int(row["captures"])
        stats[0] += samples
        stats[1] += 1
        stats[2] += row["result"] in ("good", "clear")
        stats[3] += int(row["incorrect"])
        stats[4] += int(row["extra"])
        if samples != int(previous["samples"]) or not 0 <= int(row["outlines"]) <= samples:
            failures.append((key, "incomplete replay"))
        if captures == 0:
            outcome = "clear" if group == "negative" else "skipped"
            if row["result"] != outcome or row["first"] or row["iou"]:
                failures.append((key, "invalid wait"))
            if previous["result"] == "good":
                failures.append((key, "lost baseline capture"))
        elif (captures != 1 or group == "negative" or row["result"] != "good"
              or not 3 <= int(row["first"]) <= samples or int(row["outlines"]) < 3
              or not 0.90 <= float(row["iou"]) <= 1):
            failures.append((key, "incorrect first shot or extra capture"))
        if int(row["incorrect"]) or int(row["extra"]):
            failures.append((key, "incorrect or repeated capture"))
    return totals, failures


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("reports", type=Path, nargs="+")
    parser.add_argument("--sampled", action="store_true", help="Use every third paper frame")
    args = parser.parse_args()
    totals, failures = compare(records(args.reports), expected(args.sampled))
    for name, (frames, count, correct, wrong, extra) in sorted(totals.items()):
        print(f"{name}: {correct}/{count} correct or idle, {frames} frames, {wrong} wrong, {extra} extra")
    if failures:
        raise SystemExit(f"Camera check failed: {failures}")
