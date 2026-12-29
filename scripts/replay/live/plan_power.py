"""Prospective power examples for the Pagefin paired study. Requires scipy and numpy.

These are hypothetical planning inputs and should never be substituted for an
observed outcome. The success floor and control checks are separate.
"""
from argparse import ArgumentParser

import numpy as np
from scipy.stats import beta, binom


def probabilities(n, wins, losses, margin=.02, comparisons=1):
    if n < 1 or wins < 0 or losses < 0 or wins + losses > 1 or wins >= 1:
        raise ValueError("Use valid counts and probabilities for wins and losses")
    if not (0 < margin < 1 and comparisons >= 1):
        raise ValueError("Invalid margin or comparisons")
    k = np.arange(n+1)
    tail = .05 / (4 * comparisons)
    low = np.r_[0., beta.ppf(tail, k[1:], n-k[1:]+1)]
    high = 1 - low[::-1]
    w = binom.pmf(k, n, wins)
    # Conditional on W=k, L is binomial on n-k remaining observations.
    # For fixed k the lower bound decreases as losses increase.
    def cdf(index):
        return binom.cdf(index, n-k, losses / (1-wins))
    noninferior = np.searchsorted(high, low+margin, side="left")-1
    better = np.searchsorted(high, low, side="left")-1
    # For equivalence the upper bound must also be below +margin.
    minimum = np.searchsorted(low, high-margin, side="right")
    p = cdf(noninferior)
    eq = np.maximum(p - cdf(minimum-1), 0.)
    return tuple(float(w @ x) for x in (p, eq, cdf(better)))


if __name__ == "__main__":
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("--pairs", nargs="+", type=int, required=True)
    parser.add_argument("--pagefin-only", type=float, required=True, help="Probability from 0 to 1")
    parser.add_argument("--apple-only", type=float, required=True, help="Probability from 0 to 1")
    parser.add_argument("--margin-pp", type=float, default=2)
    parser.add_argument("--comparisons", type=int, default=1)
    args = parser.parse_args()
    print("Hypothetical power for planned tests")
    print("Pairs | Deficit excluded | Equivalence | Higher success")
    for n in args.pairs:
        p = probabilities(n, args.pagefin_only, args.apple_only, args.margin_pp/100, args.comparisons)
        print(n, *(f"{x:.1%}" for x in p), sep=" | ")
