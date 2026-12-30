# Does Pagefin keep as many usable scans as Apple?

Use the original sheet as the answer key. Two scanners can make the same mistake. If one clips the page and the other misses it entirely, both fail. A shared failure counts against both pass rates.

Pagefin's **Settings → Scanner** selector puts **Apple Scanner** (Apple's [VisionKit document camera](https://developer.apple.com/documentation/visionkit/vndocumentcameraviewcontroller)) and **Pagefin Experimental** in the same app. Use the same build to compare the two camera workflows through the same downstream text and PDF processing. This tests the experience a Pagefin user gets. Apple Notes and Files would require separate tests.

## Start with twelve pairs

1. Print [the fictional targets and paper scorecard](scanner-pilot/Pagefin-field-test.pdf) single-sided. Use actual size on A4. Cut out the receipt and card on sheet C/D. Record scaling if adapting to Letter. Use the [offline scorecard](scanner-pilot/Pagefin-scorecard.html) in a browser or write on page 2. Export the CSV before closing the browser.
2. Use a real iPhone running the intended build. Confirm camera permission, clean the lens, let each scanner open once, then start each trial in a fresh scanning session. Use ordinary Scan with Auto enabled, no torch or flash, and no book or specialty mode. Use the same language, OCR and export settings. Keep the lighting, surface, scale and phone position fixed within each pair. Record the build, iPhone model and iOS version.
3. Follow the first-scanner column, then switch engines and repeat. Start the clock when the entire target is presented and steady. An early automatic shot still counts as the first shot. Use a second timer or screen recording of these fictional sheets. Allow 10 seconds per page and hold the target still for two seconds after the first shot to check for duplicates. No tapping to capture, edits, crop corrections or retakes. On task 11, present F1 then F2, time each separately and record the slower time. Confirm the order after Done.
4. Check the unedited result and PDF against the actual sheet, including the outer marks, smallest print and key values. Check the recognized text separately. If possible, randomize filenames and have another person review the saved scans without scanner names. Resolve grading disagreements against the original before looking at totals.
5. Enter both results for every trial, including timeouts and errors. For 04 and 12 start with the specified partial sheet or empty desk and observe for 10 seconds. Any automatic shot fails. Count the ten document tasks and two controls separately. Compare speed only for single-page cases that both passed. Keep all failed attempts in the success rates.

| Code | What happened |
| --- | --- |
| P | First attempt succeeded within 10 seconds. The page is complete and readable, all expected pages appear once in order, and the exact key values survive in the recognized text. On a control, the shutter stayed idle for the full window. |
| M | No automatic shot by the deadline. |
| C | Part of the sheet or content is missing, or the wrong region was saved. |
| D | Missing, duplicated or out-of-order pages. |
| R | Content is present but unreadable. |
| T | A key value in the recognized text is wrong or missing. |
| F | An automatic shot occurred during a control. |
| E | The app, save, export or observation failed. |

Record one primary code per arm. For overlapping faults on a saved scan use C, D, R, T in that order. Record any other faults separately. The pilot reuses documents and helps identify what to fix. **It cannot substantiate a general claim of parity.** Its exported pilot CSV stays separate from the larger study.

### Check the pilot exports offline

Pagefin [places searchable text under the page image](../Pagefin/Export.swift). On a computer with Python 3.10+ and Poppler’s `pdftotext`, give the [PDF checker](../scripts/replay/live/pilot_pdf.py) a document task number and unedited, unencrypted exports. For example, the following checks the two-page task in two anonymous files.

~~~sh
python3 scripts/replay/live/pilot_pdf.py 11 first.pdf second.pdf
~~~

The tool reports files by position. It checks the page count and exact keys on their expected pages. It flags missing text, swapped identifiers and extra pages and returns a nonzero status for review. Controls 04 and 12 require observation only. The checker cannot see the visible page, determine capture time, judge readability or prove the text is correct elsewhere. A key can appear in more than one place. Verify each visible instance and the app’s Text view against the original before scoring. The checker writes no scan contents or files.

### Investigate a failure on the phone

Keep diagnostic logging consistent for both arms of the scored study. After recording an issue, reproduce it in a separate session on the same fictional sheet. In Pagefin, open **Settings → Diagnostics**, then enable **Detailed logging** and **Camera measurements**. In the [numeric event guide](TESTING.md#camera-measurements), `live.sample` shows whether a fit appeared, `live.visionConflict` can explain an automatic veto, and `live.page` and `live.crop` describe what the app saved. These extra camera events are specific to Pagefin Experimental. Keep the original failure in the scorecard even if the separate diagnostic attempt works.

## Make a claim testable

**Proposed primary endpoint** — the difference in first-attempt usable single-page success rates, Pagefin minus Apple. Each fresh document contributes one pair. A useful starting margin is **two percentage points**, meaning that a deficit of two usable scans per hundred matters. Pick a defensible margin and sample size before the comparison begins. This is a product choice, with no implied certification.

Use this broader protocol only after the pilot. Freeze the candidate, app settings, devices, document population, instructions, thresholds and number of pairs. Archive a copy of the plan and blank schedule before collecting results. For an external claim, have an independent reviewer record that plan and verify the results. Do not use the final sheets or results to tune the candidate. After a change, collect a fresh evaluation.

The standard-library [study tool](../scripts/replay/live/paired_study.py) draws one of ten conditions with equal probability for each document and independently chooses which camera goes first. It also randomizes two kinds of controls. The mix intentionally gives difficult cases weight. Claims apply only to this mix and setup. A claim about actual customer traffic would need a separately specified representative sample.

| Assignment | Set up a new trial |
| --- | --- |
| plain | A full printed page on a contrasting matte desk under even light. |
| pale | White paper on a pale desk with the whole border visible. |
| clutter | Printed, patterned or keyboard-like background with the intended document entirely visible. |
| dim | Low indoor light with readable print and no torch. |
| shadow | A cast shadow across part of the document. |
| reflection | A glossy sheet or sleeve with reflected light near the print. Keep the source text discernible. |
| tilt | Phone angled about 15 degrees away from parallel. |
| receipt | A genuine narrow printed strip with the first and last lines visible. |
| card | A non-sensitive card-sized target. Include both light and dark surfaces across the sample. |
| fine-print | A dense page with 8–10 point type and digits close to a margin. |
| empty | Control with an empty desk, floor or textured surface. |
| partial | Control with the outer sheet out of frame and a printed interior rectangle visible. |

For each assigned condition draw a fresh document independently from the specified population. Write down its anonymous ID, two exact field values and the edge content to check before scanning. For controls, use a fresh scene ID. Do not put real identifiers or scan contents into the worksheet. Vary operators, light levels and desk layouts deliberately in the population. For reproducibility, record how each pair was staged. Use one device and build per study. Analyze a second device separately. Multiple views of the same sheet, repeated video frames and near-identical templates are correlated. With clustered observations, use an analysis that accounts for those clusters before making an inferential claim.

### Run a full study

From the repository root, run Python 3.10 or later. Replace the environment variables with the actual setup. The example counts illustrate the command. Plan the sample size using expected disagreement and desired power.

```sh
tool=scripts/replay/live/paired_study.py
python3 "$tool" plan field-run --pairs 500 --controls 100 --margin-pp 2 \
    --seed 149023 --phone "$PHONE_MODEL" --ios "$IOS_VERSION" \
    --build "$PAGEFIN_BUILD" --population "$POPULATION_DESCRIPTION"
```

Keep `field-run/plan.json` unchanged. Work down `field-run/pairs.csv` in order. Leave the first three columns as generated. Supply a unique anonymous `target` ID, an outcome code in `pagefin` and `apple`, and elapsed seconds in `pagefin_s` and `apple_s` only for successful documents. Leave failure and control times empty. Analyze once when every pair is complete.

```sh
python3 "$tool" score field-run > field-run/report.md
```

The tool rejects missing or duplicated rows, altered assignments, reused IDs and impossible pass times. It cannot verify that the physical procedure was followed or that the plan was frozen. Save the evidence needed for an independent review with the appropriate permissions.

### Read the result

Let W be Pagefin-only passes and L be Apple-only passes. The estimated difference is (W − L) / N, where N includes both-pass and both-fail pairs. The calculator bounds the two paired outcome probabilities with exact binomial limits, allocating 0.0125 to each of four tails by Bonferroni. The lower difference bound subtracts the upper loss bound from the lower win bound. The upper difference bound does the reverse. This gives a conservative interval with at least 95% coverage under independent, identically sampled pairs. The two camera results within a pair can be dependent.

* A lower bound above zero supports higher first-attempt success in this mix.
* A lower bound above −2 points rules out a disadvantage of 2 points or more, if that was the planned margin.
* An interval wholly inside −2 to +2 points supports practical equivalence at that margin. A small but measurable advantage can also lie inside this range.
* An upper bound below zero favors Apple. An interval that still permits a material disadvantage is insufficient evidence for Pagefin parity.

Always show absolute pass rates, shared failures, clipped pages, false triggers, duplicate shots and misses. As a suggested product check, investigate an observed Pagefin pass rate below 95% and review every clipping, count, false-trigger and app error before sign-off. These are review prompts. They are separate from the confidence interval. The tool also reports a one-sided 95% upper bound for each scanner's failed-control rate, counting observation errors conservatively. Even zero failures in 100 controls leaves a risk as high as about 3%. With 300 clean controls, that upper bound is just under 1%. Timing and order comparisons are descriptive.

Sample size depends heavily on how often scanners disagree. In a hypothetical 300-pair tie with 15 unique successes each, this interval spans roughly −6 to +6 points. A 300-pair tie with zero disagreements spans about −1.45 to +1.45. The second example could include hundreds of shared failures. Neither example is a measured Apple result. Do not add trials until a preferred answer appears. If inconclusive, report that result and plan a new independent run.

### What would “in most conditions” mean?

The primary interval measures the planned mix. A strong average can hide weak performance in glare. For a separate claim about **most of these ten conditions**, define the claim before testing. One possible rule requires at least six of ten to clear the same chosen threshold. To claim higher success, use a positive lower bound in each counted condition. To rule out a material disadvantage, use a lower bound above the negative margin. To claim practical equivalence, require both bounds inside the margin.

Use the calculator's **joint** intervals for this rule. They divide the error budget among all four tails of all 11 comparisons, including the full mix. The 95% coverage applies to the full table together, assuming independent sampling according to the plan. Missing conditions contribute no evidence. Always identify the measured conditions, any material losses and low absolute pass rates. For a claim about the average and the individual conditions together, use the full-mix row of that same joint table. The primary interval alone cannot support a statement about most conditions.

### How many pairs might it take?

The following are prospective calculations with a two-point margin and the conservative primary interval. They illustrate the effect of scanner disagreement. Actual disagreement must be estimated from separate work before choosing a sample size.

| Assumed Pagefin-only wins | Assumed Apple-only wins | Independent pairs | Chance of ruling out a two-point deficit | Chance of showing practical equivalence | Chance of showing higher success |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 2% | 2% | 500 | 14.3% | Under 0.1% | Under 0.1% |
| 2% | 2% | 2,500 | 95.9% | 91.8% | 0.1% |
| 5% | 5% | 5,000 | 90.9% | 81.8% | 0.1% |
| 4% | 2% | 2,500 | Over 99.9% | 0.1% | 82.3% |

These calculations treat ties together. They predict neither scanner's absolute pass rate. Additional controls, multiple conditions, multiple devices and correlated documents need separate planning. The optional [planning tool](../scripts/replay/live/plan_power.py) uses SciPy and NumPy. It averages over the binomial number of Pagefin-only wins and the conditional binomial number of Apple-only wins among the remaining pairs.

```sh
python3 scripts/replay/live/plan_power.py --pairs 500 2500 --pagefin-only .02 --apple-only .02
```

## Check code changes separately

Run `bash scripts/test-portable.sh` for the Swift tests, camera checks and fixed generated scenes. Then try fresh poses or the printed-target diagnostic. The latter also needs Poppler's `pdftoppm` and Tesseract with English data.

```sh
p=scripts/replay/live
out=build/portable
python3 "$p/conditions.py" "$out/portrait" --offset 1000 --out "$out/held-conditions.csv"
python3 "$p/printed.py" "$out/portrait" --out "$out/printed.csv"
```

[Local scanner results](SCANNER-RESULTS.md), [recorded replay instructions](../scripts/replay/live/BUILD12.md) and [iPhone testing notes](TESTING.md) describe additional coverage. These checks exercise Pagefin's own code. A replay cannot measure Apple Scanner's live camera, autofocus, high-resolution photo selection, iOS Vision boundary checks, actual text recognition or end-to-end PDF quality.
