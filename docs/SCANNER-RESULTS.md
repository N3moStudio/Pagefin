# Pagefin Experimental scanner results

**Keep Apple Scanner as the default.** This local revision improved how Pagefin handles narrow paper, light printing and rectangles inside a larger page. The automatic shutter missed 652 of 1,067 real smartphone photographs in a short replay. Six bad crops remained in the two newest staged page-turn sets. There is no Apple result in these numbers.

The comparison uses the [build 14 sources](https://github.com/N3moStudio/Pagefin/commit/1de2ee52f23fbcad2ac72066db275468945142ee) and the local camera code frozen at `e341dda`. Later commits add test tools and documentation. The [iPhone protocol](SCANNER-COMPARISON.md) compares both cameras to the physical original, allows both to fail and keeps the first attempt.

## What counts

Both versions receive the same pixels in the same order. Each scene starts with a fresh detector and shutter. The C++ detector and Swift shutter see no labels. The replay checks the first saved outline against the labeled frame, including the previous frame when selected for sharpness. A later shot cannot rescue a bad first shot. Extra shots fail. Every skipped target stays in the denominator. A control passes only if the shutter stays idle.

The main outline threshold is 90% intersection over union. The mixed scenes, printed tickets, special receipt checks and HD fixtures also require all four points 3% inward from the corners. CORD uses word boxes instead of page corners. A good outline alone cannot establish readable text, accurate OCR, correct page order or a usable PDF.

## Recorded inputs

The two result columns show **pass / miss / error** counts, in that order. The repeated frames of a single still are one case. Several rows reuse documents or video clips. A combined real-world success percentage would be misleading.

| Input | Cases | Build 14 | Revision |
| --- | ---: | ---: | ---: |
| Smartphone photos set aside until the code was frozen | 1,067 | 348 / 651 / 68 | 348 / 652 / 67 |
| SmartDoc 2015 paper, all 24,889 frames | 150 | 146 / 4 / 0 | 146 / 4 / 0 |
| Same recordings, 8,346 frames at stride three | 150 | 123 / 27 / 0 | 123 / 27 / 0 |
| MIDV-500, first 25 designs | 250 | 138 / 112 / 0 | 138 / 112 / 0 |
| MIDV-500, remaining 25 designs, retested | 250 | 124 / 119 / 7 | 128 / 122 / 0 |
| SmartDoc 2017 reference stills | 47 | 8 / 39 / 0 | 8 / 39 / 0 |
| OpenCV background videos | 9 | 9 / 0 / 0 | 9 / 0 / 0 |
| CORD receipt photos with word annotations | 100 | 17 / 82 / 1 | 19 / 80 / 1 |

The four full-rate paper misses were `magazine005`, `patent005`, `tax002` and `tax005`, all on background 05. The lower sampling rate left fewer chances for a steady view. The SmartDoc 2017 stills each ran for five observations. All nine background videos stayed idle across 1,281 frames.

Each ID design supplied ten 30-frame clips. The first run on the remaining 25 designs, with `aa1caad`, exposed seven poor crops on two designs. These results informed the change to check for a second rim around a dark printed rectangle. Four poor crops became good captures. Three became skips. All 124 previously successful clips stayed successful. The result is a regression check on those designs.

Across the 500 ID clips, 73 never showed all four labeled corners inside the image for four consecutive frames. Pagefin skipped all 73. Of the 427 clips with at least one four-frame stretch, the revision passed 266 and skipped 161. This is a descriptive split chosen after testing. It does not establish that the sheet was stable, legible or free of glare. Every clip still counts.

### What the separate phone photos revealed

Both versions passed the same 348 of 1,067 photos (32.6%) at 90% overlap. Only one result changed. Photo 1074 went from a poor crop to a miss. The revision never returned an outline on 503 of the 652 misses. It produced at least one outline on the remaining 149. Finding the page is the most frequent bottleneck here. Of the 348 passing outlines, 48 excluded at least one virtual margin mark. These are short, static replays of challenging photographs, so the rate cannot be extrapolated to live iPhone use.

As a stricter follow-up, another replay checked the four inner points on **the same photos**. It reproduced every initial capture count, first-shot result and overlap value. This diagnostic was added after seeing early results. It tests whether a good outline might still exclude edge content. It does not check actual lettering.

| Follow-up requiring 3% inner marks | Photos | Passes before | Passes after |
| --- | ---: | ---: | ---: |
| All photos · 3% margins | 1,067 | 300 | 300 |
| Angle deviation · under 10° | 854 | 273 | 273 |
| Angle deviation · 10° to under 20° | 159 | 25 | 25 |
| Angle deviation · 20° or more | 54 | 2 | 2 |
| Page area · under 25% | 272 | 46 | 46 |
| Page area · 25% to under 50% | 654 | 214 | 214 |
| Page area · 50% or more | 141 | 40 | 40 |
| Portrait photo | 286 | 83 | 83 |
| Landscape photo | 781 | 217 | 217 |

Angle deviation is the largest departure from a right angle at any labeled corner. Area is the fraction of the original photograph covered by the sheet. The three breakdowns each count the same photos. The labels can be imprecise and several images may show the same document. Only two of 54 photographs in the most oblique group passed this stricter check. This is a priority for live testing. These descriptive groups cannot establish an advantage over Apple.

### Real receipts

The CORD photographs often frame receipts tightly. A pass requires at least 98% of each visible annotated word box to survive. A large crop that includes background can pass this test. The revision added two passes and retained the original 17. Both versions clipped one box out of 23 on row 32, leaving 93.2% of that box. A receipt that does not trigger the shutter remains a miss. These results give no estimate of OCR accuracy.

In a follow-up, 77 photos had all annotated word corners at least 5% in from each image edge, measured along the corresponding dimension. These included all 19 passes, the clipped receipt and 57 misses. The other 23 were all missed. Word margins do not guarantee a visible outer paper edge.

## Fixed checks and new placements

The portable suite contains 1,666 cases, mostly generated. Ten of them are labeled paper stills. The checks passed their regression thresholds. Passing the suite allows specific known skips, including the 16 faintest cards.

| Outcome | Build 14 | Revision |
| --- | ---: | ---: |
| Accepted target outlines | 593 / 752 | 711 / 752 |
| No automatic shot on a target | 157 | 41 |
| Wrong target outlines | 2 | 0 |
| Unwanted shots on controls | 44 / 914 | 0 / 914 |

* In the 444 mixed scenes, correct targets rose from 159 to 199 of 204. The camera went from 28 unwanted shots to none on 240 controls. On cluttered desks, successes went from 7 to 12 of 12. On three receipt widths, they went from 0 to 35 of 36. The remaining skips were `receipt/610` and four standalone cards.
* The separate 216-case stress test went from 16 unwanted shots on 64 printed panels to zero. All 48 regular low-contrast cards and 24 interrupted cards worked. All 16 extremely faint cards were missed by both versions.
* With light printing on dark tickets, successes went from 0 to 48 of 48. All 36 blank and partial controls and 72 bright distractors stayed idle. With different poses chosen after the freeze, the same outcomes recurred.
* On a second set of narrow receipt tests the revision captured 30 of 36 versus zero before. On new poses it captured 29 of 36 versus zero. All the remaining misses were on pale surfaces. Each set kept all 48 controls idle.
* Three further sweeps of 228 placements used offsets 1,000, 10,300 and 24,400. The revision captured 132 of 132 and stayed idle on 96 of 96 in each. The baseline captured 94, 94 and 93 correctly, with one wrong outline in each of the first and last groups. The final sweep used poses set aside after the freeze. The designs recur across sweeps.

### Printed sheets at HD resolution

Seven fictional targets from the [field pack](scanner-pilot/Pagefin-field-test.pdf) were rendered under four desk conditions. Eight translated views per scene used 1080 × 1920 BGRA buffers with 32 padding bytes per row. Correct outlines rose from 24 to 28 of 28. One of six empty or partial scenes triggered on build 14. The revision ignored all six.

A separate OpenCV rectification and Tesseract check recovered 23 of 48 exact key values before and 31 after. Cropping to the labeled reference recovered 33. Timeouts counted as zero. Tesseract reported some lines too small to recognize. This diagnostic uses a different text engine from the app. The [pilot PDF checker](SCANNER-COMPARISON.md#check-the-pilot-exports-offline) separately checks the embedded text in actual exports.

## Staged page changes

Each row covers 150 reappearances of the same sheet and 150 changes to a different sheet on the same background. The first view lasts six frames, a gray interruption lasts three, and the second view lasts nine. A same-sheet pass needs one valid first capture and no further shots. A changed-sheet pass needs both valid shots in order. The counts under “bad” are trials containing an incorrect outline or invalid capture phase. A missing first shot or an uncompleted turn also fails.

| Set | Frames and layout offset | Same page passed, before → after | New page passed, before → after | Bad, before → after |
| --- | --- | ---: | ---: | ---: |
| Original | 15 → 45, +13 | 124 → 123 | 101 → 101 | 4 → 0 |
| Neighboring layouts | 8 → 65, −1 | 131 → 128 | 100 → 96 | 6 → 0 |
| Middle frames | 23 → 56, +7 | 113 → 113 | 92 → 92 | 0 → 0 |
| Late frames | 36 → 70, −3 | 106 → 105 | 79 → 79 | 6 → 0 |
| New early view | 4 → 38, +9 | 130 → 127 | 98 → 97 | 5 → 2 |
| New second view | 29 → 63, −11 | 117 → 116 | 91 → 90 | 7 → 4 |

Build 14 also saved one duplicate in the neighboring layout set. The revision had no duplicates. The first four sets informed development or were used for regression. The last two sets used different moments in the same recordings after the freeze. On these the revision reduced bad captures from 12 to 6 but also reduced completed turns from 189 to 187 of 300 and correct holds from 247 to 243 of 300. **Three checks still failed.** The late frames had no wrong crops, but their 105 holds and 79 completed turns fell short of the 112 and 91 required by the script. Both new views failed because the scanner saved incorrect crops. The second view also fell one completed turn below the threshold, with 90 of 91 required. The original, neighboring and middle views passed.

All six remaining errors in the last two sets occurred on background 05. The early view failed when `datasheet003` returned or changed to `magazine002`. The second view failed for `datasheet001` to `paper005`, a repeated `paper005`, a repeated `tax001` and `tax001` to `magazine005`. A repeated starting frame can cause two failures. Each case uses two still views from existing recordings.

## What changed in the camera

* Pagefin checks for printed content outside a rectangle and a second, consistent border around dark cards. Light text on dark tickets can supply evidence of print.
* An upright receipt can pass at a width-to-height ratio down to 0.24 if its four borders, print, exposure, position and stability support it. A second brightness estimate helps on uniform desks.
* The shutter requires evidence for uncertain print-aligned margins within its short stability window. Book mode checks for the same layout and detail after a page moves. The more cautious rule also cost some genuine turns.

## Code checks and cost

Linux passed 115 Swift tests, 2,500 stack operations, 20 replay and scoring tests, five audit tests, four pilot PDF checks and eight paired-study tests. The separate corner utility found 183 of 189 tilted sheets with a largest reported corner error of 4.41 pixels at 288 × 384. A second run in a clean source export passed the full portable suite. Its nine scene tables matched the original 1,666 outcomes byte for byte. A subsequent audit-only change reports all failures together. Its fifth audit test passed separately. The new workflow steps were checked locally. There is no new Xcode, GitHub Actions or physical iPhone run for this revision.

On 88 generated source frames the C++ observations and corners were identical across 176 row-padded comparisons including doubled input dimensions. The checks also ran with address and undefined-behavior sanitizers. Median child CPU times in milliseconds per frame are shown below. The tests alternated build order for six rounds after warming up. Each round used 88 preview frames or 22 HD frames and included process startup. The second run pinned both versions to the same logical CPU. Other jobs were running, so small changes are inconclusive. These are Linux diagnostics and do not measure iPhone speed, heat or battery use.

| Linux run | 432 × 768, before → after | 1080 × 1920, before → after |
| --- | ---: | ---: |
| Shared machine | 14.66 → 14.31 | 35.77 → 36.49 |
| Same logical CPU | 14.24 → 11.88 | 25.39 → 21.68 |

The recorded tests simulate eight observations per second, usually at 432 × 768 BGRA. Neither replay rate predicts the live phone’s frame rate. Autofocus, exposure changes, motion, the Vision boundary check, high-resolution photo selection, iOS text recognition and final PDF output all require device testing.

## Reproduce the results

Tested with Swift 6.2.1, clang 17, Python 3.12.14, NumPy 2.2.6, OpenCV 4.12.0 and Pillow 11.3.0 on x86-64 Linux. The CORD probe used PyArrow 21.0.0. The optional HD check used Poppler 26.05 and Tesseract 5.5 with English data. Run from the repository root in Bash. To reproduce build 14 from a clone with history, copy only the replay entry point into a throwaway export so both versions accept `--hd`. The production camera stays at the selected revision.

~~~sh
p=scripts/replay/live
out="$PWD/build/scanner-review"
mkdir -p "$out"
bash scripts/test-portable.sh
camera="$PWD/build/portable/portrait"
before=$(mktemp -d)
git archive 1de2ee52f23fbcad2ac72066db275468945142ee Pagefin scripts/replay/live | tar -x -C "$before"
cp "$p/main.swift" "$before/$p/main.swift"
bash "$before/$p/build.sh" "$out/hd"
python3 "$p/cpu_compare.py" "$out/hd" "$camera" --out "$out/cpu.csv"
~~~

Use the [recorded input guide](../scripts/replay/live/BUILD12.md#sources-and-reproduction) for the SmartDoc sets, OpenCV backgrounds, original 25 MIDV designs, audit commands and directory layouts. Replay the remaining 25 MIDV-500 designs from a separate directory with `--ids`. All 500 clips use the same bilinear resize and normalized labels. The local run used losslessly cached RGB arrays after resizing the TIFFs. No ID images, personal receipt details or raw photographs are in the results package.

The main and stricter photo runs use Shima Dizaj’s [A New Image Dataset for Document Corner Localization, v3](https://doi.org/10.17632/x3nm4cxr83.3), [Dizaj & Soheili, MVIP 2020](https://doi.org/10.1109/MVIP49855.2020.9116896). The [archive](https://data.mendeley.com/public-api/zip/x3nm4cxr83/download/3) has SHA-256 `5c6eed91420075e63d1ea0fc0fb0b8862f99f09e17aea0f27b7b08c71b9d66f8`. The description lists 1,111 images. There were 1,094 numbered JPEGs with matching labels and 1,085 distinct byte sequences after removing copies. Conflicting labels for byte-identical photos use the lower overlap. The scorer excluded 18 nonconvex or out-of-frame annotations before scoring either arm. The excluded numbers were 36, 51, 63, 78, 126, 179, 212, 329, 350, 371, 1025, 1031, 1066, 1081, 1082, 1083, 1087 and 1089.

The receipt probe uses [CORD v2 by Park and colleagues at NAVER CLOVA](https://huggingface.co/datasets/naver-clova-ix/cord-v2), [test split at 7f0115a](https://huggingface.co/datasets/naver-clova-ix/cord-v2/resolve/7f0115a4b758a71d6473b8d085751692da2fef98/data/test-00000-of-00001-9c204eb3f4e11791.parquet), SHA-256 `51c65f1788faff392abe2a0b55b023eb23e9be551c509138eaa3a832514224e7`. Both photo sets are licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). The test fits each whole image to the preview while preserving aspect ratio, extends edge pixels into unused space and repeats each still for six observations. The corner set uses EXIF display orientation. Repeated stills do not simulate a true video.

Set `CORNERS_ZIP` and `CORD_TEST` to those two files. Use `SMARTDOC15` for the extracted paper recordings and `MIDV_REMAINING` for the other 25 designs.

~~~sh
python3 "$p/corner_photos.py" "$CORNERS_ZIP" "$out/hd" "$camera" \
    --original-out "$out/original-photos.csv" --revision-out "$out/revision-photos.csv"
python3 "$p/photo_margins.py" "$CORNERS_ZIP" "$out/hd" "$camera" --out "$out/photo-margins.csv"
for arm in original revision; do
    binary="$camera"
    if [[ "$arm" == original ]]; then binary="$out/hd"; fi
    dest="$out/$arm"
    mkdir -p "$dest"
    python3 "$p/replay.py" "$binary" --ids "$MIDV_REMAINING" --out "$dest/unseen.csv"
    python3 "$p/cord_probe.py" "$binary" "$CORD_TEST" --out "$dest/cord.csv"
    python3 "$p/printed.py" "$binary" --out "$dest/final-printed.csv"
    for offset in 1000 10300 24400; do
        python3 "$p/conditions.py" "$binary" --offset "$offset" --out "$dest/poses-$offset.csv"
    done
    for group in tickets lights receipts; do
        python3 "$p/print_checks.py" "$binary" --group "$group" --offset 17700 --out "$dest/$group-new.csv"
    done
    python3 "$p/book.py" "$binary" --pages "$SMARTDOC15" --out "$dest/book.csv"
    python3 "$p/book.py" "$binary" --pages "$SMARTDOC15" --alternate --out "$dest/adjacent.csv"
    for view in middle late early cross; do
        python3 "$p/book.py" "$binary" --pages "$SMARTDOC15" --fresh "$view" --out "$dest/$view.csv"
    done
done
~~~

The generated scripts write their CSVs before checking the thresholds. For build 14, rerun the individual commands in [the portable script](../scripts/test-portable.sh) with `"$out/hd"` and separate outputs. Use the current scoring scripts for both arms. The recorded failures cause nonzero exits for several build 14 groups and the three staged tests described above. Preserve the completed CSVs and review the specific failures. A truncated run is invalid. The replay tests do not replace the [device comparison](SCANNER-COMPARISON.md).
