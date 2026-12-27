# Pagefin Experimental · build 8

Apple Scanner is still the default. In Pagefin Experimental, the first search uses color. If the result is weak, the detector also looks for a lighter object on a darker surface or a darker object on a lighter surface. It checks the shape, tilt, margins and position of these extra outlines. When the rim of the viewfinder stays bright, the detector boosts edge contrast. The shutter checks for print on the original image, which helps reject a blank patch with sensor noise.

## Recorded sequences

The score counts the first automatic capture only. A correct shot requires at least 90% intersection over union with the annotated target. We continue replaying to catch duplicate or incorrect later shots. The same paper videos appear at two sampling rates.

| Inputs | Build 7 correct | Build 8 correct | Build 8 skips | Incorrect or extra shots |
| --- | ---: | ---: | ---: | ---: |
| 120 MIDV-500 ID and passport clips | 30 | 57 | 63 | 0 |
| 150 SmartDoc 2015 paper clips, every third frame | 117 | 117 | 33 | 0 |
| Same 150 clips, all 24,889 frames | 122 | 122 | 28 | 0 |
| Five OpenCV videos without a page | 5 stayed idle | 5 stayed idle | — | 0 |

[Per-clip data](build8-video.csv) · [Denser replay](build8-all-frames.csv) · [Previous measurements](README.md)

## Cards and pale desks

[Generated page scenes](build8-portrait.csv) use 40 samples per surface. The number of correctly captured sheets changed from 0 to 33 on pale desks. It stayed at 35 on dark desks and 38 on midtone desks. None of 120 distractors triggered a shot. The distractors include patterned surfaces, shadows and noisy blank rectangles.

[Generated card scenes](build8-cards.csv) repeat 30 placements at each of three brightness levels against a desk at level 216 out of 255. The same placements are repeated with all content removed. The [build 7 baseline](build8-cards-baseline.csv) skipped all 90 printed targets. The first build 8 candidate found 60 but skipped the 30 cards with brightness 229. After adjusting the edge contrast it captured all 90 printed targets. Both builds ignored all 90 blanks. This is a small controlled set with a single printed design. It measures edge recovery and false triggers under these conditions. It says nothing about reading an ID number.

## Remaining failures

[SmartDoc 2017 reference stills](build8-reference.csv) were repeated five times each. Seven passed, 38 were skipped and two were cropped incorrectly. The same two cases failed in build 7. The first cut off part of a colored illustration and the second exceeded the annotated area. The replay exits with an error on these failures. A skip means the scanner would wait for another angle or a manual shot. Always check that all edges and small print survived.

These are development and regression results. They do not compare the live iPhone camera with Apple Scanner. See the [replay commands and source data](README.md#reproduce). Run the extra paired card test with the same executable.

~~~sh
python3 scripts/replay/live/cards.py /tmp/pagefin-live --out cards.csv
~~~
