# Recovering moving cards without accepting clipped views

Pagefin's iPhone camera still uses VisionKit. This opt-in experiment applies only to the offline ID and passport profile. The earlier [mixed-document results](FORMAT_TESTS.md) and [general paper benchmark](FIELD_TESTS.md) are separate.

## First captures

A correct first shot has at least 90% intersection over union with the labeled document in a 768 × 432 camera-space mask. Later shots cannot replace a failed first attempt. A skip means the shutter never fired. The same input frames were used for both versions.

| MIDV-500 clips | Previous correct | Recovery correct | Recovery skips | Below threshold |
| --- | ---: | ---: | ---: | ---: |
| 100 development videos | 64 | 73 | 27 | 0 |
| 10 new Chinese ID videos | 6 | 6 | 4 | 0 |
| 10 new Greek passport videos | 6 | 7 | 3 | 0 |
| **All 120** | **76** | **86** | **34** | **0** |

The previous shutter also had zero below-threshold first shots. Recovery retained all 76 of its successes and recovered ten skips. The lowest first overlap was 93.78% overall and 97.58% on the new videos. Only the last 20 were held out. The results on those 20 amount to one additional correct capture, on a passport against a keyboard. Each design appears in ten related clips. This is a small generalization check.

We used [MIDV-500](https://arxiv.org/abs/1807.05786) from the [same mirror](https://www.kaggle.com/datasets/kontheeboonmeeprakob/midv500) as before. This round used all 100 previous clips for development. We froze the algorithm at [1cc9d39](https://github.com/N3moStudio/Pagefin/commit/1cc9d39) before evaluating designs 09 and 25. The first capture and every subsequent eligible frame were scored. None of 1,157 eligible frames were below threshold. No triggers occurred on the 1,298 frames in which any annotated corner was outside the view. The frame counts include repeats within the same recording.

- Compare [the previous 70](results/card-development.csv) and [previous 30](results/card-reserved.csv) with [all 100 after recovery](results/recovered-cards.csv).
- Compare the 20 new clips [before](results/fresh-cards-before.csv) and [after](results/fresh-cards-after.csv).
- Both camera profiles also stayed idle on [818 sampled frames from five OpenCV clips](results/recovery-distractors.csv). These are the same [distraction tests](FORMAT_TESTS.md#mixed-pages-and-distractions) as before.

## What changed

[Card recovery](card_recovery.py) keeps the original four-frame rule. A second path checks three consecutive proposals, including lower-scoring outlines on pale or busy backgrounds. It fits rotation, scale and translation to all corners. If the card changes shape, touches the frame, lacks separation from the surrounding surface or has too little interior detail, this extra path waits. A small overexposed spot can also block it. These extra checks apply only to recovered shots. The detector never reads labels, filenames or later frames.

Of the [36 earlier skips](results/skips.csv), the additional path recovered five categorized under outline or framing and all four under stability or timing. The remaining 27 include 12 with limited visibility, eight blocked by highlights and seven with weak outlines or framing. We deliberately kept the original highlight limits.

## Does a good outline mean the text is readable?

No. In the Greek passport example captured against the keyboard, a narrow reflection crossed text even though the first overlap exceeded 98%. The [separate reflection audit](reflection_audit.py) checks a rectified preview for narrow near-white regions with darker surroundings. We developed it after reviewing the new footage. This is exploratory and does not affect the shutter, the reported scores or the iPhone app.

The [audit](results/reflection-audit.csv) flagged nine of the 86 first shots. Eight clips had a later eligible frame without that warning. Their overlaps still passed, but visual review showed that some streaks simply moved or changed shape. One clip had no such alternative. The flags have no ground-truth glare labels. The next test should compare actual character and number recognition across frames before substituting one capture for another.

## Reproduction

Use the [dataset layout and dependencies](FORMAT_TESTS.md#reproduce). The previous 100 clips are under ten document directories. Add 09 and 25 for the held-out check. Use a clean working directory for results.

~~~sh
tools="$PWD/scripts/replay"
(cd "$tools" && python3 -m unittest -q test_experiment test_motion test_profiles test_card_recovery test_reflection_audit)
cd /path/to/data
python3 "$tools/profile_replay.py" midv500 --source midv --recover --ids 1 4 6 11 18 21 26 31 41 48 --out recovered-cards.csv
python3 "$tools/profile_replay.py" midv500 --source midv --ids 9 25 --out fresh-cards-before.csv
python3 "$tools/profile_replay.py" midv500 --source midv --recover --ids 9 25 --out fresh-cards-after.csv
python3 "$tools/distractors.py" opencv-clips --download --recover --out recovery-distractors.csv
python3 "$tools/reflection_audit.py" midv500 --ids 1 4 6 9 11 18 21 25 26 31 41 48 --out reflection-audit.csv
~~~

We read a mix of unpacked TIFFs and individual archive ranges to limit disk usage. We used the same frame preparation, normalization, shutter and scoring functions as the commands above. No raw identity documents, images or recognized text are included with this report.
