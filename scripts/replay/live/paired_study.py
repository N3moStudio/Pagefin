"""Plan and score independent, paired, single-page tests on a physical iPhone.

No network, scanner images, phone identifiers or third-party packages required.
See docs/SCANNER-COMPARISON.md for the protocol and statistical assumptions.
"""

import argparse
import csv
import json
import math
import random
import statistics
from collections import Counter
from pathlib import Path

PAPER = ("plain", "pale", "clutter", "dim", "shadow", "reflection", "tilt",
         "receipt", "card", "fine-print")
CONTROLS = ("empty", "partial")
HEADERS = ["trial", "condition", "first", "target", "pagefin", "pagefin_s", "apple", "apple_s"]
CODES = {"P": "pass", "M": "miss", "C": "clipped", "D": "page count/order",
         "T": "text error", "R": "unreadable", "E": "error", "F": "false shot"}


def schedule(plan):
    """Generate condition and order independently before any outcomes are known."""
    for field in ("phone", "ios", "build", "population"):
        if not isinstance(plan[field], str) or not plan[field].strip() or "\n" in plan[field]:
            raise ValueError(f"Missing or invalid {field}")
    if plan["version"] != 1 or type(plan["seed"]) is not int:
        raise ValueError("Invalid study plan")
    if not 0 < plan["margin_pp"] < 100:
        raise ValueError("Choose a positive margin in percentage points below 100")
    rng = random.Random(plan["seed"])
    roles = ["Apple", "Pagefin"]
    rows = []
    for count, prefix, choices in [(plan["pairs"], "D", PAPER), (plan["controls"], "C", CONTROLS)]:
        if type(count) is not int or not 1 <= count <= 100000:
            raise ValueError("Plan 1 to 100000 trials per group")
        for i in range(1, count + 1):
            rows.append([f"{prefix}{i:06}", rng.choice(choices), rng.choice(roles)])
    rng.shuffle(rows)
    return rows


def prepare(folder, plan):
    planned = schedule(plan)
    folder.mkdir(parents=True, exist_ok=False)
    (folder / "plan.json").write_text(json.dumps(plan, indent=2) + "\n", encoding="utf-8")
    with (folder / "pairs.csv").open("x", encoding="utf-8", newline="") as file:
        writer = csv.writer(file, lineterminator="\n")
        writer.writerow(HEADERS)
        writer.writerows(row + [""] * 5 for row in planned)


def read_pairs(folder, plan):
    expected = schedule(plan)
    with (folder / "pairs.csv").open(encoding="utf-8-sig", newline="") as file:
        reader = csv.DictReader(file, strict=True)
        if reader.fieldnames != HEADERS:
            raise ValueError("Expected the original pairs.csv header")
        rows = list(reader)
    if len(rows) != len(expected):
        raise ValueError("Keep all planned rows including misses, errors and controls")
    targets = set()
    for row, assigned in zip(rows, expected):
        trial = assigned[0]
        if None in row or None in row.values() or [row[k] for k in HEADERS[:3]] != assigned:
            raise ValueError(f"{trial} missing, out of order or different from plan")
        target = row["target"].strip().casefold()
        if not target or target in targets:
            raise ValueError(f"{trial} requires a unique anonymous target or scene ID")
        targets.add(target)
        idle = row["condition"] in CONTROLS
        for arm in ("pagefin", "apple"):
            code = row[arm].strip().upper()
            allowed = {"P", "E", "F"} if idle else set(CODES) - {"F"}
            if code not in allowed:
                raise ValueError(f"{trial} missing or invalid {arm} outcome")
            row[arm] = code
            time = arm + "_s"
            if code == "P" and not idle:
                try:
                    seconds = float(row[time])
                except ValueError:
                    seconds = math.nan
                if not 0 < seconds <= 10:
                    raise ValueError(f"{trial} requires 0 < {arm} seconds <= 10 for a pass")
                row[time] = seconds
            elif row[time].strip():
                raise ValueError(f"{trial} leave {arm} time blank for a failure or control")
    return rows


def exact_lower(k, n, tail):
    """One-sided Clopper-Pearson bound. Invert P(X >= k) using the binomial PMF."""
    if not 0 <= k <= n or not n or not 0 < tail < 1:
        raise ValueError("Invalid binomial inputs")
    if not k:
        return 0.0
    if k == n:
        return tail ** (1 / n)
    coefficient = math.lgamma(n + 1) - math.lgamma(k + 1) - math.lgamma(n - k + 1)
    lo, hi = 0.0, k / n
    for _ in range(56):
        p = (lo + hi) / 2
        term = math.exp(coefficient + k * math.log(p) + (n - k) * math.log1p(-p))
        total = term
        # At p <= k/n, terms decrease from k to n.
        for j in range(k, n):
            term *= (n - j) * p / ((j + 1) * (1 - p))
            if total + term == total:
                break
            total += term
        if total < tail:
            lo = p
        else:
            hi = p
    return lo


def paired_interval(wins, losses, n, comparisons=1):
    """Conservative simultaneous 95% interval for P(Pagefin only) - P(Apple only).

    Each count has a binomial marginal over n independent cases. No independence
    between scanners is assumed. The four tails for each planned comparison
    share a single 5% error budget.
    """
    if any(type(k) is not int or k < 0 for k in (wins, losses, n, comparisons)):
        raise ValueError("Counts must be nonnegative integers")
    if comparisons == 0 or n == 0 or wins + losses > n:
        raise ValueError("A comparison needs distinct wins and losses within its observed pairs")
    tail = .05 / (4 * comparisons)

    def bounds(k):
        return exact_lower(k, n, tail), 1 - exact_lower(n - k, n, tail)

    win, loss = bounds(wins), bounds(losses)
    return win[0] - loss[1], win[1] - loss[0]


def outcomes(rows):
    counts = Counter((row["pagefin"] == "P", row["apple"] == "P") for row in rows)
    return tuple(counts[key] for key in ((True, True), (True, False), (False, True), (False, False)))


def interpretation(low, high, margin):
    if low > 0:
        return "Evidence of higher first-pass success for Pagefin in this mix."
    if high < -margin:
        return "Evidence of a Pagefin disadvantage larger than the specified margin."
    if low > -margin and high < margin:
        return "The entire interval lies inside the practical equivalence margin."
    if low > -margin:
        return "This rules out the specified Pagefin disadvantage. An advantage remains unproven."
    return "Inconclusive. A Pagefin disadvantage of the specified size remains possible."


def condition_report(docs, margin):
    """A joint 95% screen across the ten named conditions and their planned mix."""
    lines = [
        "", "## Does the result hold across conditions?", "",
        "Use this table for claims about multiple conditions. It allows for all ten "
        "conditions and the full mix together, so the intervals are wider than the primary "
        "interval. All differences and bounds are in percentage points.", "",
        "| Condition | Pagefin passes | Apple passes | Difference | Joint lower | Joint upper |",
        "|---|---:|---:|---:|---:|---:|",
    ]
    within = higher = similar = low_quality = 0
    for name in ("Full mix", *PAPER):
        group = docs if name == "Full mix" else [r for r in docs if r["condition"] == name]
        n = len(group)
        if not n:
            lines.append(f"| {name} | No pairs | — | — | — | — |")
            continue
        both, wins, losses, _ = outcomes(group)
        low, high = paired_interval(wins, losses, n, comparisons=1 + len(PAPER))
        lines.append(f"| {name} | {both + wins}/{n} | {both + losses}/{n} | "
                     f"{100*(wins-losses)/n:+.2f} | {100*low:+.2f} | {100*high:+.2f} |")
        if name in PAPER:
            within += low > -margin
            higher += low > 0
            similar += low > -margin and high < margin
            low_quality += (both + wins) / n < .95
    lines += [
        "", f"The joint intervals ruled out the specified disadvantage in {within} of {len(PAPER)} "
        f"planned conditions, supported practical equivalence in {similar} and favored Pagefin in {higher}. "
        "These counts overlap. A condition with no pairs contributes no evidence.",
        f"Pagefin fell below 95% observed success in {low_quality} of the conditions with data. "
        "A tie can include many shared failures. Review absolute success and individual errors separately.",
    ]
    return lines


def report(plan, rows):
    docs = [r for r in rows if r["condition"] in PAPER]
    controls = [r for r in rows if r["condition"] in CONTROLS]
    n = len(docs)
    both, wins, losses, neither = outcomes(docs)
    low, high = paired_interval(wins, losses, n)
    margin = plan["margin_pp"] / 100
    lines = [
        "# Paired first attempts", "",
        f'{plan["phone"]} · iOS {plan["ios"]} · Pagefin {plan["build"]}',
        f'Population · {plan["population"]}', "",
        f"Pagefin passed {both + wins}/{n} ({(both + wins) / n:.1%}). "
        f"Apple passed {both + losses}/{n} ({(both + losses) / n:.1%}). "
        f"Both failed on {neither}/{n}.",
        f"Pagefin minus Apple was {100 * (wins - losses) / n:+.2f} percentage points. "
        f"The conservative 95% interval runs from {100 * low:+.2f} to {100 * high:+.2f} points. "
        f"The planned margin was {margin * 100:g} points.",
        interpretation(low, high, margin),
    ]
    if high < 0:
        lines.append("The interval also favors Apple on first-pass success.")
    if (both + wins) / n < .95:
        lines.append("Pagefin is below the suggested 95% observed success target, regardless of the gap.")
    lines += [
        "", "## Review by condition", "",
        "| Condition | Pairs | Both pass | Pagefin only | Apple only | Both fail |",
        "|---|---:|---:|---:|---:|---:|",
    ]

    def summarize(label, group):
        fields = " | ".join(map(str, outcomes(group)))
        lines.append(f"| {label} | {len(group)} | {fields} |")

    summarize("All documents", docs)
    for name in PAPER:
        summarize(name, [r for r in docs if r["condition"] == name])
    for engine in ("Apple", "Pagefin"):
        summarize(engine + " first", [r for r in docs if r["first"] == engine])
    summarize("All controls", controls)
    for name in CONTROLS:
        summarize(name, [r for r in controls if r["condition"] == name])

    lines += condition_report(docs, margin)
    lines += ["", "## Failures and timing", ""]
    for key in ("pagefin", "apple"):
        name = "Pagefin" if key == "pagefin" else "Apple"
        failures = Counter(r[key] for r in docs if r[key] != "P")
        summary = ", ".join(f"{CODES[c]} {k}" for c, k in sorted(failures.items()))
        wrong = sum(r[key] == "F" for r in controls)
        errors = sum(r[key] == "E" for r in controls)
        # Treat observation errors as failed controls to keep the denominator fixed.
        upper = 1 - exact_lower(len(controls) - wrong - errors, len(controls), .05)
        lines.append(f"* {name} document failures — {summary or 'none'}. "
                     f"Controls had {wrong} false shots and {errors} errors in {len(controls)} trials. "
                     f"The one-sided 95% upper bound for a failed control is {upper:.2%}.")
        review = [r["trial"] for r in rows if r[key] in ("C", "D", "F", "E")]
        if review:
            lines.append(f"* Review {name} crops, page counts, false shots or errors before sign-off — "
                         + ", ".join(review))
    matched = [r for r in docs if r["pagefin"] == r["apple"] == "P"]
    if matched:
        median = statistics.median
        p = median(r["pagefin_s"] for r in matched)
        a = median(r["apple_s"] for r in matched)
        gap = median(r["pagefin_s"] - r["apple_s"] for r in matched)
        lines += ["", f"On {len(matched)} shared passes the median times were {p:.2f} s for Pagefin "
                  f"and {a:.2f} s for Apple. The median paired difference was {gap:+.2f} s."]
    else:
        lines += ["", "No shared passes for a timing comparison."]
    lines += [
        "", "The interval assumes independent pairs sampled from the planned mix and one final analysis. "
        "Order and timing summaries are descriptive. Review shared failures and absolute quality "
        "before making a release decision. Findings apply to this setup only.",
    ]
    return "\n".join(lines) + "\n"


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    commands = cli.add_subparsers(dest="action", required=True)
    create = commands.add_parser("plan", help="Write an unfilled schedule in a new directory")
    create.add_argument("folder", type=Path)
    for name in ("phone", "ios", "build", "population"):
        create.add_argument("--" + name, required=True)
    for name in ("pairs", "controls", "seed"):
        create.add_argument("--" + name, type=int, required=True)
    create.add_argument("--margin-pp", type=float, required=True)
    analyze = commands.add_parser("score", help="Validate every pair and print the Markdown report")
    analyze.add_argument("folder", type=Path)
    args = vars(cli.parse_args())
    action = args.pop("action")
    folder = args.pop("folder")
    try:
        if action == "plan":
            prepare(folder, dict(version=1, **args))
            print(f"Keep a frozen copy of {folder}/plan.json and the blank schedule. "
                  f"Enter both results for each trial in {folder}/pairs.csv.")
        else:
            plan = json.loads((folder / "plan.json").read_text(encoding="utf-8"))
            print(report(plan, read_pairs(folder, plan)), end="")
    except (OSError, KeyError, TypeError, ValueError, csv.Error) as error:
        cli.error(str(error))


if __name__ == "__main__":
    main()
