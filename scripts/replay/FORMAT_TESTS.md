# Pagefin camera experiments for IDs and mixed documents

**Keep VisionKit in the iPhone app.** The new camera code runs offline. It improves ID capture on unseen document designs, but misses many scans and still struggles with varied paper layouts. We have no device results or head-to-head comparison with Apple.

## How many first shots were correct?

The [previous motion-aware shutter](FIELD_TESTS.md) and [new detector](capture_profiles.py) ran on the same 100 MIDV-500 clips. Each contains 30 frames. A correct crop reaches 90% intersection over union (IoU) against the annotated document on a 768 × 432 camera-space mask. Only the first trigger in each clip counts. A later, better shot cannot replace it. Both detectors had zero below-threshold first shots in these runs.

| Document set | Previous correct | New correct | New skipped |
| --- | ---: | ---: | ---: |
| 70 used during development | 13 | 45 | 25 |
| 10 unseen Austrian ID clips | 2 | 9 | 1 |
| 10 unseen Algerian passport clips | 1 | 5 | 5 |
| 10 unseen US passport card clips | 1 | 5 | 5 |
| **30 unseen clips combined** | **4** | **19** | **11** |

The 70 development videos include the previous round's 20 reserved clips. We chose the three additional document types before testing, then committed [1448f67](https://github.com/N3moStudio/Pagefin/commit/1448f67) before evaluating any of those 30 clips. No shutter changes followed. The smallest passing first overlap was 94.51% on development data and 93.78% on the new videos. Across both sets, all 17 previous successes were retained. The ten views of each design are correlated.

Compare the [70 development results](results/card-development.csv) with the previous [50](results/midv-motion.csv) and [20](results/midv-reserved.csv). The 30 new clips have separate [previous](results/midv-motion-comparison.csv) and [new](results/card-reserved.csv) results.

For an additional safety check we continued after each first shot. Of 3,000 total frames, 790 would have been eligible. None fell below threshold. No eligible frame had a labeled corner outside the image, even though 1,070 frames showed only part of a document. These are repeated observations of the same clips. The overlap score clips the target to the view, so we count off-screen corners separately. This metric cannot establish legibility, OCR quality, or whether glare obscures sensitive details.

## What changed

The replay operator selects a profile before the clip. The detector sees only RGB pixels. It does not receive ground truth, filenames, prior predictions from another profile or document-specific dimensions.

- **Cards and passports** use line pairs from luminance and color contrast. Candidate outlines need four supported edges, plausible proportions and visible margins.
- **Mixed documents** use the same search with separate geometry checks for long receipts. Sampling beyond each proposed edge helps distinguish a sheet from a printed rule, a table or a rectangle within a larger poster. Weak separation on one side can veto the entire crop.
- **Highlights** are checked in a perspective-corrected preview. A connected near-white patch covering over 5% or bright streaks against a darker page can veto a shot. White stock may cause false alarms and diffuse reflections can still pass.
- **Motion** requires four consecutive tracked observations. The shutter allows small translations and checks how much the corners move relative to the center. A miss clears history. Only the current frame needs to pass the final quality checks.

These experiments are independent of the earlier general paper detector. The [150 SmartDoc 2015 videos and 600 restarts](FIELD_TESTS.md) were tested with that earlier path. They are excluded here. No automatic selection between the three paths has been validated.

## Why 36 ID clips were skipped

[Per-clip audit](results/skips.csv) assigns the first matching explanation in the following order. Several factors can overlap.

| Group | Clips | Check |
| --- | ---: | --- |
| Limited visibility | 12 | No four consecutive labeled frames showed the entire document. This describes the footage. The detector never sees these labels. |
| Highlights | 8 | Replaying with only the highlight veto disabled would have triggered. This does not establish that text was readable. |
| Outline or framing | 12 | No single frame passed every quality check. |
| Stability or timing | 4 | At least one frame passed on its own but the shutter never saw enough agreement. |

In the CSV, `tracked` counts observations above the tracking floor and `still_passes` counts those that pass all instantaneous checks. `highlight_blocks` counts flagged observations, including frames that other checks could also reject. The actual shutter stayed unchanged during this audit.

## Mixed pages and distractions

[SmartDoc 2017](https://smartdoc.univ-lr.fr/smartdoc-2017-task/smartdoc-2017-downloads/) has one labeled reference still for each video. The [previous detector](results/smartdoc17-motion.csv) reported 4 correct, 6 below threshold and 37 missing on these stills. The [new mixed-document profile](results/wide.csv) returned **9 correct, 1 below threshold and 37 skipped** after single-frame quality checks. The earlier detector returned its raw proposal. These are end-to-end outputs from different selection policies. All 47 clips informed development.

Both receipt videos triggered on frame 4. On their reference stills, receipt02 reached 97.89%. Receipt01 reached 57.08%. Visual inspection suggests the scanner followed the whole slip while the annotation ends partway along it. We count that as a failure.

The mixed-document shutter fired on 11 of 47 videos over 20,027 frames. The other 36 never triggered. We inspected the 11 first shots visually. The supplied labels do not grade those trigger frames, so every trigger remains **unscored**. The detector skipped the inner panel of sample37. Reflections on sample10 and soft projected slides on samples 25 and 27 illustrate why outline accuracy alone is insufficient.

We also replayed [five OpenCV Extra clips](https://github.com/opencv/opencv_extra/tree/ebb4b9942af3e7ba064cc0b357e40baf9cc9ec37/testdata). Neither profile fired across [818 frames](results/distractors.csv) sampled at 5 fps with a centered 16:9 crop. Four clips show fireworks, traffic, a room and a desktop monitor. One includes a book used to obscure a face. The book clip is ambiguous, so these are stress tests without labeled targets. A wider set of handheld scenes with no document is still needed.

The next useful test is to distinguish reflections that obscure text from evenly lit white paper. Keep the first-shot and partial-frame checks in place and reserve new document types for that evaluation.

## Reproduce

The run used Python 3.12, NumPy 2.5.5, OpenCV 5.1.0, Pillow 13.0.0 and FFmpeg 7.1.5. Decoding and line extraction can vary across builds. The previous baseline also requires clang++ with C++17. Run the tools outside the dataset folders. No third-party frames, scan content or OCR text are stored in this repository by these experiments.

Use the TIFF sequences and quadrilaterals described by [Arlazarov et al.](https://arxiv.org/abs/1807.05786) from the [MIDV-500 mirror](https://www.kaggle.com/datasets/kontheeboonmeeprakob/midv500). Keep document folders 01, 04, 06, 11, 18, 21, 26, 31, 41 and 48 in the original layout. The [earlier instructions](FIELD_TESTS.md#reproduction) cover SmartDoc 2017 downloads, checksums and the original baseline. The commands below assume the repository root and an external data directory.

~~~sh
tools="$PWD/scripts/replay"
(cd "$tools" && python3 -m unittest -q test_experiment test_motion test_profiles)
cd /path/to/data
python3 "$tools/profile_replay.py" midv500 --source midv --out card-development.csv
python3 "$tools/profile_replay.py" midv500 --source midv --ids 4 18 48 --out card-reserved.csv
python3 "$tools/external.py" midv500 --source midv --motion --ids 4 18 48 --out midv-motion-comparison.csv
python3 "$tools/skip_audit.py" midv500 card-development.csv card-reserved.csv --out skips.csv
python3 "$tools/profile_replay.py" . --source smartdoc17 --out wide.csv
python3 "$tools/distractors.py" opencv-clips --download --out distractors.csv
~~~

The development run reused RGB frames prepared with the same resize and rotation as the CLI. Reserved TIFFs and labels were extracted one sequence at a time from the archive and evaluated with the same functions. Frame numbers are one-based. The wide and ID CSVs count all frames, including those after the first trigger. Empty score fields indicate a skipped or unscored result.
