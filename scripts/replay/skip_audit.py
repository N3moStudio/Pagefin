"""Diagnose skipped MIDV sequences without changing or reranking any captures."""

import argparse
import csv
from dataclasses import replace
from itertools import groupby
from pathlib import Path

from capture_profiles import Shutter, quality
from profile_replay import card_observations, replay

FIELDS = [
    "clip",
    "visible",
    "longest_visible",
    "tracked",
    "still_passes",
    "highlight_blocks",
    "would_fire_without_highlight_check",
    "category",
]


def audit(name, stream):
    frames = list(stream)
    row = replay(name, "card", frames)
    if row["capture_result"] != "skipped":
        raise ValueError(f"Unexpected trigger in {name}")
    visible = [all(0 <= x <= 1 and 0 <= y <= 1 for x, y in truth) for _, truth in frames]
    longest = max((len(list(group)) for yes, group in groupby(visible) if yes), default=0)
    tracker = Shutter("card")
    tracked = stills = 0
    without_highlights = False
    for observation, _ in frames:
        tracked += int(observation is not None)
        stills += int(quality(observation, "card") == "ok")
        # Counterfactual only. The actual shutter stays frozen.
        relaxed = replace(observation, highlight=0, streaks=0) if observation else None
        if tracker.observe(relaxed) == "capture":
            without_highlights = True
    if longest < 4:
        category = "Limited visibility"
    elif without_highlights:
        category = "Highlights"
    elif not stills:
        category = "Outline or framing"
    else:
        category = "Stability or timing"
    return [
        name,
        sum(visible),
        longest,
        tracked,
        stills,
        row["highlight_blocks"],
        int(without_highlights),
        category,
    ]


def skips(files):
    for file in files:
        with file.open(newline="") as f:
            for row in csv.DictReader(f):
                if row["source"] != "MIDV-500":
                    raise ValueError(f"Expected MIDV data in {file}")
                if row["capture_result"] == "skipped":
                    yield row["clip"]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("dataset", type=Path)
    parser.add_argument("results", type=Path, nargs="+")
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    with args.out.open("w", newline="") as f:
        writer = csv.writer(f, lineterminator="\n")
        writer.writerow(FIELDS)
        for name in sorted(skips(args.results)):
            doc, clip = name.split("/")
            writer.writerow(audit(name, card_observations(args.dataset / doc / "images" / clip)))


if __name__ == "__main__":
    main()
