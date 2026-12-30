# Testing Pagefin

Use the shared **Pagefin** scheme in Xcode. The native tests exercise the app and its file formats independently of the web prototype.

## Camera measurements

For the local revision, see the [scanner results and limits](SCANNER-RESULTS.md). For a real iPhone comparison, use the [paired field test](SCANNER-COMPARISON.md), [print pack](scanner-pilot/Pagefin-field-test.pdf) and [offline scorecard](scanner-pilot/Pagefin-scorecard.html). Apple and Pagefin can both fail on the same original.

The scanner preference and the recording controls are independent. Apple Scanner is the default. Settings → Diagnostics → Detailed logging records session events, OCR confidence and processing durations. Camera measurements appears only while logging is on. It adds events for Pagefin Experimental. Disabling logging resets this extra switch. No test report is uploaded automatically. The rotating log holds up to 512 KB on the iPhone.

| Event | How to read it |
| --- | --- |
| live.start, live.stop | Session duration, camera measurement state, single-page replacement and current page count. A background and foreground cycle starts a fresh measurement interval. |
| live.sample | On guidance changes and about once per second. Fit 0 means missing, 1 edge fit, 2 print refinement and 3 tracked repair. Edge score is a heuristic vote on a 0–100 scale. Sharpness is a capped Laplacian measure scaled by 100. Luma is mean brightness, 0–255. Detail and clipped are fractions per thousand. Glare estimates a localized bright patch. |
| live.performance | Input FPS counts delivered buffers, analysis FPS counts inspected buffers, dropped counts AVFoundation drops and misses counts inspected frames without a fit. Mean MS covers detector work. Peak MB is the process high-water mark in MiB. Input FPS cannot establish the display refresh rate. |
| live.page, live.crop | Manual shutter and crop decisions, wait and save durations, input and output sizes. Corners run clockwise from top left in thousandths of the frame. Area and nearest margin use thousandths. Skew measures projected nonorthogonality. Jitter is maximum displacement in the 432 × 768 working image. Neither the score nor the corner estimates can verify ground truth on a phone. |
| live.sharperFrame, live.bookTurn | The saved image came from the preceding eligible frame with its own corners, or book mode saved a new page automatically after a disruption. Neither indicates OCR accuracy. |
| live.photoFormat, live.photoResponse | The still dimensions chosen for this camera format, whether zero shutter lag is enabled and the callback delay. A response can arrive without qualifying for use. |
| live.visionExtend, live.visionConflict | A supported outer border slightly expanded a tentative crop, or the camera disputed an inner rectangle. A disputed rectangle must change before Auto tries again. |
| live.undo, live.cancel, live.writeFailed | Removed pages, discarded batch and numeric save error. A replacement uses the normal comparison and undo flow. |
| ocr.batch.start, ocr.completed, ocr.batch.end | Recognition starts after Done. Compare page count with the captured batch, then check time, passes and Vision’s mean confidence per page. Confidence estimates can disagree with transcription accuracy. |

Build 12 adds `extendedEdge` when a long edge continues past a proposed card corner and `verifiedBorder` for signed brightness or color differences at two distances on all four edges. `quietMargin` records a low-texture band just inside a print-aligned sheet. `live.page` records `still=1` only when the independent photograph was used. OCR logs the number of retry regions and changed lines. The measurements do not include text, the print grid or images.

The local revision adds four numeric fields in Pagefin Experimental. `isolatedSheet` marks an upright sheet with consistent brightness changes across the four boundaries. On a print-aligned sheet, `marginSupport` counts the quiet samples on the weakest side out of 32 and `seamSupport` counts samples supporting a boundary on the weakest side. `interruptedMargin` flags a dark crossing on a poorly supported side. These values are diagnostic clues. Judge the saved page against the original.

Guidance codes are 0 searching, 1 move closer, 2 show corners, 3 too dark, 4 reflection, 5 angle, 6 focus, 7 stabilize, 8 ready, 9 turn the page, 10 low edge confidence and 11 center the page. If the scanner waits for a page turn, move the sheet away to reveal a clear background or press the shutter. A manual shot with an uncertain outline retains the entire frame.

For a brief device check, capture two ordinary printed pages, pause over the first to check for duplicates and try Undo once. Try glare, low light and a blank surface. Check the crop, page order and text after Done. Compare with Apple Scanner on the same sheets. Camera measurements contain numeric estimates only. Inspect actual images on the phone for cropped words and missed corners.

## Build 14 verification

The [full main run](https://github.com/N3moStudio/Pagefin/actions/runs/52433495704) on `4cf8a15` passed 176 unit and processing tests, 25 UI tests and the additional dark appearance check using Xcode 26.6. The [camera benchmark](https://github.com/N3moStudio/Pagefin/actions/runs/52433495737) passed. The unsigned app, widget and share extension report version 0.1, build 14 on arm64 iPhoneOS 26.0 or later. Archive integrity, version, architecture and the absence of debug authentication and camera fixture markers were checked after download. The SHA-256 of `Pagefin-0.1-14-unsigned.ipa` is `f14844b5bd5fc8c1aa2c5d002a7a353fc4612b72195ebba6c3ab2d298f28d67a`.

The [earlier branch run](https://github.com/N3moStudio/Pagefin/actions/runs/52425474493) passed 171 unit and processing tests, 25 UI tests and dark appearance before the full-screen reader and preview cover landed. Both runs exercised interrupted capture, folder relocking, overlapping edits, search for corrected text, profile isolation and a local draft that survived a filter change. The final run also verified zoom, page navigation, thumbnail recovery and adding and removing a privacy cover on a detached view hierarchy. [Screenshots and device testing limits](BUILD14.md)

Linux passed 101 Swift tests, 2,500 page operations and the portable camera checks. The [camera workflow](https://github.com/N3moStudio/Pagefin/actions/runs/52425475685) also passed. For measurements of the display filters in WebKit and Chromium and the 450-page search comparison, see [the build guide](BUILD14.md#performance-checks).

## Build 13 verification

The [full main run](https://github.com/N3moStudio/Pagefin/actions/runs/52420298615) on `ebd2f22` passed 161 unit and processing tests, 22 UI tests and the additional dark appearance run with Xcode 26.6. The unsigned arm64 app, widget and share extension all report version 0.1, build 13 and require iPhoneOS 26.0 or later. The SHA-256 of `Pagefin-0.1-13-unsigned.ipa` is `58407e06d3b97e66675b2085490e781ff1901a380899fbb779d9c8d043fb05cd`.

The [focused iPhone 17 run](https://github.com/N3moStudio/Pagefin/actions/runs/52410025591) at `39395d8` compiled the unsigned release using Xcode 26.3. It passed 17 tests of the PIN, Keychain and web policies, and three UI tests. The tests cover an expired prompt, clock rollback, changed enrollment, failure delays, PIN changes and a PIN pause. The UI test simulated cancellation and a successful retry, switched to PIN only and opened the original local profile with the same PIN. [Simulator screenshots](PRIVATE-WEB.md#build-13-simulator-screens)

Only the debug simulator with explicit test flags and an isolated Keychain service can simulate authentication. A device still needs to confirm the system Face ID prompt and interruption behavior. No live account or personal scan was used. Linux passed 96 Swift tests and the portable checks, including 2,500 page operations and all pale desk, noise and faint card checks.

## Build 12 verification

The [final main run](https://github.com/N3moStudio/Pagefin/actions/runs/52407533849) on `c3e0d55` passed all 155 unit and processing tests, 21 UI tests and dark appearance with Xcode 26.6. The [camera benchmark](https://github.com/N3moStudio/Pagefin/actions/runs/52407533866) also passed. The unsigned app, widget and share extension report version 0.1, build 12 and target arm64 iPhoneOS 26.0 or later. The SHA-256 of `Pagefin-0.1-12-unsigned.ipa` is `15260cfd665319ff5d54a40f718fe4387dc79eeb0efbd4bec9a34f860e03ccc1`.

The [older Intel job](https://github.com/N3moStudio/Pagefin/actions/runs/52378503167) at `c7caffa` passed 155 unit and processing tests but reported failures for Undo, filing suggestions, a UI query and app launch. It stalled on a subsequent launch and hit its 165-minute limit. It did not package an IPA. The corrected runs on ARM passed these cases.

The [corrected iPhone 17 run](https://github.com/N3moStudio/Pagefin/actions/runs/52380370082) on `44a1786` passed all 155 unit and processing tests, 21 UI tests and the separate dark appearance check with Xcode 26.6. It includes automatic capture, manual shutter, Undo, a second capture, OCR after Done, receipt entry, preview and the return to the edited total. [Simulator screenshots](BUILD12.md)

The [first simulator pass](https://github.com/N3moStudio/Pagefin/actions/runs/52357297754) covered 152 unit and processing tests, 21 interface tests and dark mode. The package from that run predates the final card and receipt fixes. An [Intel preflight](https://github.com/N3moStudio/Pagefin/actions/runs/52354541319) hit a Swift compiler timeout in the camera view. Splitting the camera layout and notification handlers into smaller expressions let Xcode compile the app on that runner.

A subsequent [Intel test](https://github.com/N3moStudio/Pagefin/actions/runs/52358831350) passed 154 unit and processing tests, including the camera timing checks, and 14 of 21 UI tests. Receipt preview and editing passed. In the failed UI recordings, Undo was disabled while the simulator generated the next page, several OCR operations were still running and the Photos picker was loading. Launch also failed to terminate a prior process. Saving a manual video frame now ends the corresponding tap with the page count update. Tests wait for Undo and Done to be enabled and allow extra time for Vision and Photos on Intel. They still use the real processing calls. GitHub could not assign an [ARM runner](https://github.com/N3moStudio/Pagefin/actions/runs/52375750835) to the next release attempt.

The local Swift suite passed 94 tests. The portable script also checked 2,500 page operations, corner detection, page turns, shaded scenes, faint cards and false triggers. The [camera results](../scripts/replay/live/BUILD12.md) describe first captures, omissions and fresh footage. Neither these pixel replays nor the simulator can verify real iPhone optics or compare the live cameras side by side.

## Build 11 verification

The [full iPhone 17 run](https://github.com/N3moStudio/Pagefin/actions/runs/52283800474) at `30c7756` passed 125 unit and processing tests, 20 UI tests and the additional dark appearance check. Xcode 26.3 compiled the unsigned arm64 device app and both extensions. All three target iPhoneOS 26.0 or later and report version 0.1, build 11. The SHA-256 of `Pagefin-0.1-11-unsigned.ipa` is `cd7af41424a2fd995b59896b743361b1567be3a84e7218004647dc0e8eaabec2`.

GitHub could not allocate a hosted ARM runner on the prior [main attempt](https://github.com/N3moStudio/Pagefin/actions/runs/52281257340). The manual Intel fallback now allows 165 minutes for the same full suite, with the same packaging checks. The default runner still has a 50-minute limit. [Screenshots and Private Web instructions](PRIVATE-WEB.md#build-11-simulator-screens)

The [focused iPhone run](https://github.com/N3moStudio/Pagefin/actions/runs/52269089682) at `c408884` passed nine unit tests and two UI tests. They exercise profile isolation, destination and PIN rules, manual and timed pauses, relocking and app deactivation. The UI tests use local HTML and synthetic profiles. Live Instagram access, device authentication and actual network performance remain unverified.

An [earlier test](https://github.com/N3moStudio/Pagefin/actions/runs/52229439718) expected individual segments to report disabled. The recording showed the switch worked. The test now checks the DMs Only state and actual inbox route after switching profiles and reopening. An [Intel simulator run](https://github.com/N3moStudio/Pagefin/actions/runs/52253539367) demonstrated the new footer kept Scan away from the two support actions. Its screenshots exposed clipping of the large title. The final focused test examines the rendered title independently from the Appearance icon and checks the button frames in all three [spacing layouts](INTERFACE.md#settings-spacing).

Linux passed 83 Swift tests and the portable checks, including 2,500 stack operations and 430 primary camera scenes. There were 16 skips, no wrong or extra shots, and all 210 negative scenes stayed idle. The 90 cards in this set are synthetic. See [recorded camera results](../scripts/replay/live/BUILD9.md#camera-replays) for harder ID and paper sequences. The default remains Apple. The separate `node scripts/test-instagram-view.cjs` checks passed all eight offline filter cases in both WebKit and Chromium. These validate controlled fixtures only.

## Build 10 verification

The [full build 10 run](https://github.com/N3moStudio/Pagefin/actions/runs/52212787032) at `bc47f25` passed 118 unit and processing tests and 19 UI tests on the iPhone 17 simulator. The separate dark appearance run also passed. The unsigned arm64 package includes the app, widget and share extension. Its SHA-256 is `83c26d0ffc0426412650f807fd967e298023c4adb8a8d8ddd9f4b468fff795fc`.

An [earlier full run](https://github.com/N3moStudio/Pagefin/actions/runs/52205612544) finished all UI tests but tried to print the local HTML fixture before WebKit had loaded it. The corrected test waits for navigation to finish, verifies rejection of an unloaded page and checks both the heading and the body of the PDF. The website converter now refuses to print an unfinished page and clears its ready state if the web process exits.

### Private web

[Private web setup and simulator screenshots](PRIVATE-WEB.md) · [Five focused checks on iPhone 17](https://github.com/N3moStudio/Pagefin/actions/runs/52179227026)

The Linux suite passed 78 tests. The iPhone run used a local page and synthetic cookies. It cannot confirm live service availability, real sign-in challenges, camera permissions or the app switcher thumbnail on a physical device.

## Build 9 verification

The [main iPhone workflow](https://github.com/N3moStudio/Pagefin/actions/runs/52177009357) passed the same 132 tests and the separate dark appearance run at `cd6987b`. The [unsigned prerelease](https://github.com/N3moStudio/Pagefin/releases/tag/v0.1.0-beta.9) contains the iPhone app, share extension and widget. Its SHA-256 is `c67a02bd7fb33498e411af49bb5815debee94e370d15a7360e75e814e76c1a43`.

The [integrated iPhone 17 run](https://github.com/N3moStudio/Pagefin/actions/runs/52166157068) at `4482825` compiled the iPhone Release target with Xcode 26.3 and passed 114 unit and processing tests and 18 UI tests. The separate dark appearance run also passed. This includes the library, redaction, backup, OCR, camera, retake and filing fixes described below. The earlier pending notes describe each branch before integration. The main workflow repeats the suite before packaging an unsigned device build.

The [camera workflow](https://github.com/N3moStudio/Pagefin/actions/runs/52156084596) and the portable checks passed. The integrated Linux run covered 76 Swift tests, 2,500 stack operations, 183 fully visible corner cases and seven shutter checks. In 766 synthetic replay scenes the camera captured 360 targets correctly, left 390 controls idle and skipped 16 targets. No wrong or extra captures were recorded. The 12 very pale targets at 6/255 contrast were captured. These measurements do not predict results for every real camera or background.

[Build guide](BUILD9.md) · [Video and camera test details](../scripts/replay/live/BUILD9.md)

## Branch test history

### Library recovery on `fix/library-metadata-recovery`

This change is separate from the pending Build 9 release. On `ae8eaf7`, removing the catalog before loading a synthetic library caused startup cleanup to delete the surviving page. The old cleanup also removed unrelated JPEGs and a directory ending in `.jpg`.

The branch keeps a protected local copy of the current catalog and folder records. It invalidates the previous copy before committing a new revision so recovery cannot undo a deletion or lock change. A missing or truncated file can be repaired from its intact partner. If two valid copies disagree, a read fails, or neither copy of a required record survives, startup stops before displaying documents or cleaning images. Cleanup only removes unreferenced regular files named like Pagefin images. Older libraries could legitimately lack folder records. The first successful upgrade marks both records as required on later launches. This cannot recreate locks lost before migration, recover missing image bytes or replace an independent backup.

- **Linux regression tests** passed all 38 cases with `swift test`. The startup test covers 81 combinations of intact, truncated and missing files. It recovered 25 and blocked 56. All preserved the edited image, original and thumbnail of a trashed scan. Only successful opens reclaimed the extra staged file.
- **Interruption check** used a disposable Linux writer with generated data and the same Archive code. Of 60 restarts, 59 followed forced process termination during a save and one followed a completed write. All recovered the last committed record and retained the page. This exercise does not simulate device power loss.
- **Portable checks** passed with `bash scripts/test-portable.sh`. All 2,500 stack operations, the 183 visible corner cases and four shutter tests passed. The camera again captured 331 targets, ignored 342 controls and skipped 21 targets across 694 scenes. There were no incorrect or duplicate captures. After adding the startup matrix, the expanded Swift suite and optimized stack test passed again.
- **Pending iOS** — run `testMissingLibraryMetadataCannotExposeOrDeleteProtectedPages` as part of the full simulator suite. It checks actual folder passwords, visibility, sync exclusion and blocked writes after loss of both folder records. Check device file protection separately on an iPhone. [The Build 9 iPhone run](https://github.com/N3moStudio/Pagefin/actions/runs/52076265603) never started due to the account payment or spending limit restriction.

### Portable checks

Use Swift 6 and Clang on macOS or Linux. Run only the Foundation and XCTest cases with `swift test`. To also run the corner sweep and all bundled replay checks, install the Python dependencies in a virtual environment and run the script. The project loads no external document data during these tests.

~~~sh
python3 -m venv .build/portable-env
source .build/portable-env/bin/activate
python3 -m pip install numpy==2.2.6 opencv-python-headless==4.12.0.88 pillow==11.3.0
bash scripts/test-portable.sh
~~~

The script starts with the core tests, then verifies 2,500 deterministic stack operations including page moves, retakes, undo, extraction and saving and reopening a 25–75 page catalog. Each step checks page identity and text order. The camera checks write CSV files to build/portable. It tests 430 scenes, 144 shaded scenes, 120 additional noise cases and 72 faint card cases. The recordings used for the large video replay are separate. See [replay instructions](../scripts/replay/live/BUILD9.md#reproduce).

### Redaction checks on `fix/redaction-coverage`

This branch is separate from the pending Build 9 release. The previous editor rounded black rectangles outward in screen points. On a 320 × 480 canvas mapped to a 1,600 × 2,400 bitmap, the old math showed four extra pixels covered at the top of the test selection. The editor now rounds inward on the display pixel grid. The output bitmap rounds outward with a safety margin. A quick drag uses the touch-down and lift locations. A tap or a stroke under two points in either direction produces a warning. Export stops if a marked box is invalid or if the image sequence has changed since the editor opened.

- **Portable coverage** — a clean `swift test` passed 36 tests including six [redaction tests](../PagefinTests/RedactionTests.swift). The geometry sweep checked 3,600 combinations of boxes, page shapes, editor sizes and display scales. A separate seeded sample of 100,000 drags using the Swift model produced 94,036 boxes with complete coverage and rejected 5,964 outside or undersized selections. These checks measure geometry only.
- **Other regressions** — `bash scripts/test-portable.sh` passed 2,500 stack operations, 183 fully visible corner cases and four shutter tests. The 694 camera scenes yielded 331 correct captures, 342 idle controls, 21 skips and zero wrong or duplicate shots. An isolated Linux test combining the core changes here with the library recovery changes from `36e235d` passed all 44 tests.
- **Pending iPhone verification** — run the existing full-page redaction test, `testPartialRedactionsStayOnTheirOwnPagesAndRejectStaleExport` and `testRedactionPreviewAndDiscardProtection` in the simulator. The latter tests exercise two-page PDF rendering, a rejected tap, a reverse drag, Preview and the discard dialog. Check the actual PDF before sharing. Only **Share edited PDF** sends the redacted copy. The original remains unchanged.

### Physical testing

Check camera focus, motion, book turns, glare, real Live Activities, App Group signing, app-to-app delivery, form saving, and interrupted multi-device sync using test documents. Keep the original until you have reviewed every page of the resulting file. Local and simulated tests cannot validate those real-world conditions.

### Missing backup recovery on `fix/backup-recovery`

This change is separate from the pending Build 9 release. The regression reproduced on the old selection logic when two damaged backups hid two intact older copies. **Restore missing backups** now tries earlier copies of a missing scan in descending time order after confirming damage. It marks an older recovery as a draft in **Continue scanning**. Review the pages before saving. Automatic sync and updates to existing scans still use the newest version only. Cancellation, access failures, size limits and an unsupported format stop recovery. The app skips scans present at the start of the sync even if the user deletes them while the provider responds.

The writer reads back a staged file before moving it to a new versioned filename. A forced stop can leave a `Pagefin-*.partial` file in the chosen private folder. Treat it as sensitive. The history reader ignores these files. The check covers the staged bytes and does not confirm delivery to a remote server or revalidate all old backups.

- **Linux** — `swift test` passed 36 tests including six snapshot tests. A temporary combination with library recovery at `36e235d` and redaction at `3acf444` passed all 50 tests. A separate harness ran seven coordinator scenarios with a simulated provider and in-memory settings. No real account or sync folder was used.
- **Interruption exercise** — 36 disposable local writers published generated snapshots. Of 35 forced stops, 24 left the earlier revision current and 11 had completed publication. One writer finished normally. All 36 restarts found a complete revision and the previous backup remained byte-identical.
- **Portable regression** — `bash scripts/test-portable.sh` passed 2,500 stack edits, 183 fully visible corner cases, four shutter tests and 694 camera scenes. The camera captured 331 targets correctly, ignored 342 controls and skipped 21 targets with zero wrong or duplicate shots.
- **Pending iOS** — run `testBrokenLatestImageCanRecoverEarlierDraftWithoutLeakingStagedPages` in Xcode. It damages the second JPEG, checks cleanup and restores the previous version. Verify coordinated writes, provider access loss, external device delivery and low storage using synthetic scans on an iPhone. [GitHub Actions](https://github.com/N3moStudio/Pagefin/actions/runs/52076265603) has yet to start the final Build 9 simulator suite because of the account payment or spending limit restriction.

## Build 8 verification

[GitHub Actions](https://github.com/N3moStudio/Pagefin/actions/runs/52066941749) passed 45 unit and processing tests, 14 UI tests and a separate dark appearance rerun on iPhone 17 Simulator. [Release verification](https://github.com/N3moStudio/Pagefin/actions/runs/52068274382) took the unsigned device package from the same run at commit `3539460`. The package check verifies the widget extension, its version and the app launch scheme.

- **Filing and capture.** The UI tests save a favorite, hand off two sample pages, wait for OCR and find the matching suggestion. Unit tests cover keyword boundaries, ambiguity, incomplete pages, quality warnings, name collisions, fallback after partial writes, PDF output, URL routing and intent dispatch.
- **Signing and conversion.** Tests place a dated stamp, render a marked page, round-trip signature strokes, check explicit Word page breaks, preserve empty spreadsheet cells and inspect text and page count in the fallback PDF.
- **Camera.** The simulator feeds the live detector a blank card and then a printed one with low edge contrast. Only the latter should cause one capture. [Offline replays](../scripts/replay/live/BUILD8.md) document real video clips, synthetic targets, negative scenes and the two known still-image failures.

### Remaining hardware checks

On a device with both targets signed, try both widget sizes and Lock Screen launch, Face ID or Touch ID approval and cancellation, a Files provider that loses connectivity, and physical cards under changing glare. Check the saved copy in the provider and compare with the original before deleting anything. The simulator exercises the routing logic and generated camera scenes. Real optics, camera latency, biometric keychain behavior and third-party delivery require device testing.

## Build 7 verification

[GitHub Actions](https://github.com/N3moStudio/Pagefin/actions/runs/52062361471) passed 37 unit and processing tests and 13 UI tests on iPhone 17 Simulator with iOS 26.5 and Xcode 26.6. The dark appearance rerun passed separately. [Release verification](https://github.com/N3moStudio/Pagefin/actions/runs/52063615660) used the tested device binary from commit `0b4aa6b`.

The experimental-camera UI test checks Apple’s default, persists the Pagefin choice across relaunch, turns on both recording switches, captures a generated page automatically, captures manually, undoes the last shot and submits two pages. It verifies Review and the presence of crop and OCR events, then switches back to Apple. This uses generated camera buffers. The standard Apple UI fixture exercises the completion callback. Real focus, rotation, torch, thermal performance and permissions remain hardware checks.

## OCR number review on `fix/ocr-number-conflicts`

A retry could replace `$12.34` with `$1234` because the digits matched. The [regression cases](../PagefinTests/TextRecoveryTests.swift) also reproduced automatic filing despite a disagreement and a dropped minus sign in copied receipt details. They now cover dates, identifiers, accounting signs, multiple currencies and digit groupings, conflicting high-confidence results, repeated rows, existing edits, stale choices and preview bounds.

On this branch, **Check numbers** opens the affected page. **Compare numbers** shows the printed line with its candidate readings. Apply previews the choices in Text. Undo restores the previous transcript and Done saves the changes. A dispute pauses automatic and preselected filing. Use the favorite manually after checking. Two readings can agree and still be wrong. A manual export remains available.

Linux passed 38 Swift tests. An additional local stress check applied 2,500 choices out of order to 100 synthetic pages, reloading each change and checking repeated amounts, line endings, search boxes and image IDs. In an isolated copy with the library recovery (`36e235d`), redaction (`3acf444`) and backup (`d7717d3`) changes, all 58 portable Swift tests passed. The shared core type-checked and Swift sources parsed for the iOS 26 simulator and device targets.

The full portable run also passed 2,500 stack edits, the 183 visible corner cases and four shutter tests. Across 694 camera scenes, 331 targets were captured correctly, 342 controls stayed idle and 21 targets were skipped. No wrong or duplicate captures occurred. The lowest contrast group still missed five of twelve pale cards.

The [iPhone run](https://github.com/N3moStudio/Pagefin/actions/runs/52076265603) on the Build 9 base remains blocked before runner startup by the account billing or spending limit. This branch still needs an Xcode build and the simulator tests. `testReviewConflictingNumberAndUndo` exercises selection, Undo and reopening the transcript. `testReviewedNumberReachesPDFWithoutChangingOriginalScan` checks the PDFKit text and original bytes. Both use a synthetic booking reference with fixed OCR candidates so a Vision update cannot change the test input.

## OCR checks in build 6

- [Text recovery](../PagefinTests/TextRecoveryTests.swift) checks that a second reading can fill gaps without duplicating lines, dropping embedded text, combining table cells or overwriting a disputed number. It covers insertions, replacements, deletions and an empty transcript.
- [Processing tests](../PagefinTests/ProcessingTests.swift) run Vision on a generated receipt, retry it, inspect the corrected PDF search layer through PDFKit, and import an image-based document under a digital header. These tests verify specific strings. They do not measure a general OCR accuracy rate.
- On a phone, compare the original and the corrected version in a second PDF viewer. Try a subtotal with a decimal separator, a long account reference, accents and very small print. A visually clear scan is still essential. Verify the saved text again after reordering and exporting pages.
- The [camera recovery benchmark](../scripts/replay/RECOVERY.md) runs separately from the app. Its crop scores cannot establish how accurately Vision reads the accepted images.

## Simulator builds

[Build 6](https://github.com/N3moStudio/Pagefin/actions/runs/52058177327) passed 33 unit and processing tests and 12 UI tests on iPhone 17 Simulator with iOS 26.2 and Xcode 26.3. The dark appearance check also passed. Vision found the small receipt reference and the scanned body beneath a digital header. PDFKit read the corrected test string without the old value. The [release workflow](https://github.com/N3moStudio/Pagefin/actions/runs/52059567461) published the [unsigned package](https://github.com/N3moStudio/Pagefin/releases/tag/v0.1.0-beta.6) from commit `d4b7099`. The 1,300,433-byte IPA has SHA-256 `7a7b03017ebe9039607274849887220b8e4f4d3f3f7c4e690df3f5b160859362`.

[Build 5](https://github.com/N3moStudio/Pagefin/actions/runs/52049056403) passed 27 unit and processing tests and 12 UI tests on iPhone 17 Simulator with iOS 26.2 and Xcode 26.3. The separate dark mode run passed. The [release workflow](https://github.com/N3moStudio/Pagefin/actions/runs/52050192994) published the [unsigned iPhone build](https://github.com/N3moStudio/Pagefin/releases/tag/v0.1.0-beta.5) from commit d287d35. The SHA-256 checksum of the 1,290,040-byte IPA is 6e2f7f99d3aa84766d96e650b20e261c0bb25744e8cfb12ec4fecb331ece1a3f.

- The suite replays ten real SmartDoc frames. Before the update, the photo import detector returned one incorrect crop. Afterward, it found four precise outlines and preserved the other six full frames. The test fails if a returned outline misses a labeled corner by more than 0.05 in normalized coordinates. This is a small regression sample. The [full offline comparison](../scripts/replay/README.md) isolates the detectors on a much larger set.
- Covered local checks include QR decoding from an image, combining two ID sides, rejecting a two-page passport layout, signing and restoring, noise reduction, folder and scan access after relaunch, retaining protected images during cleanup, PDF password verification, comments in review copies, Office text extraction and print rendering of local HTML.
- The UI suite opens the Files and Photos pickers, waits for Photos to replace its loading view and verifies that dismissal returns to the originating tool. It also creates a folder and opens the signature pad after the simulated camera handoff. See [the screenshots](../design/native/build5.png).
- Live document capture, automatic shutter behavior, focus, QR camera access, printing to hardware and third-party share delivery remain physical-device checks. The simulator used sample QR and document images. Legacy Office previews vary with the OS. Modern Office conversion preserves text only.

[Build 4](https://github.com/N3moStudio/Pagefin/actions/runs/52000253638) passed 19 unit and processing tests and 11 UI tests on iPhone 17 Simulator with iOS 26.2 and Xcode 26.3. The dark appearance rerun also passed. The source checks cover the positions, labels and available actions on all six tool screens. The picker tests open the system interfaces. Separate tests exercise image export from a saved two-page scan and a generated PDF. The [release workflow](https://github.com/N3moStudio/Pagefin/actions/runs/52001696011) published the verified device package from commit `ec34c80`.

[Tool explanations and input buttons](../design/native/tools.png) · [PDF to images](../design/native/images.png)

[Build 3](https://github.com/N3moStudio/Pagefin/actions/runs/51910840987) passed 17 unit and processing tests plus nine UI tests on iPhone 17 Simulator, iOS 26.2, Xcode 26.3. The system contrast test also passed a second time under dark appearance. The [release workflow](https://github.com/N3moStudio/Pagefin/actions/runs/51913908219) verified the unsigned iPhone package for commit `e848fb6`. Apple’s live camera, its initial crop and shutter behavior still need hardware verification.

[Import, tool sources and diagnostics](../design/native/import.png) · [Settings and themes](../design/native/preferences.png) · [Review and cleanup](../design/native/cleanup.png)

## Automatic filing on `fix/automatic-filing-evidence`

Previously, a receipt matching “Tax” could send an unrelated letter imported alongside it to the same folder. A weak or disputed reading of “Tax” could also authorize a copy. Four regression assertions reproduced these decisions on the original code.

Each selected file or photo now needs a clear keyword match for the same favorite. One PDF or camera session counts as a single document, so a heading can cover its continuation pages. Page counts exist only during import. No source paths are saved for matching. Automatic filing still requires a single approved rule and readable pages without quality or page-order warnings.

A line below 0.65 confidence, a flagged word or a conflicting reading cannot supply the required keyword. Embedded text without confidence scores and corrected text remain eligible. A weak match can still appear in Review. Selecting a suggested folder asks for confirmation with the destination, format and page count. An explicitly launched favorite keeps its existing behavior.

Run the synthetic filing check independently of any storage provider.

~~~sh
mkdir -p build
swiftc -O Pagefin/Core/*.swift scripts/filing-check/main.swift -o build/filing-check
build/filing-check
~~~

The check covers six readings at each of four page positions and all eight ways to group the pages into files. All 10,368 decisions agreed with the expected result. Of those, 912 qualified for a copy and 9,456 stayed local. The check never writes a document.

On Linux, `swift test` passed 34 tests. `bash scripts/test-portable.sh` passed 2,500 stack edits, all 183 fully visible corner cases, four shutter tests and 694 camera scenes. The replay recorded 331 correct captures, 342 idle controls, 21 skips and zero wrong or extra captures. A separate temporary checkout combining the seven earlier fixes passed 76 Swift tests.

Device and simulator syntax checks passed. GitHub blocked [the Build 9 iPhone run](https://github.com/N3moStudio/Pagefin/actions/runs/52076265603) before startup due to billing. The new `testMixedPDFImportKeepsAllPagesLocalForReview` and the confirmation UI still need iOS verification. With synthetic files, check that canceling the three-page confirmation leaves the scan intact and the destination empty.

## Earlier runs

[An earlier full suite](https://github.com/N3moStudio/Pagefin/actions/runs/51884762510) passed on iPhone 17 Simulator, iOS 26.2, Xcode 26.3. All 12 core and processing tests and six UI tests passed. The unsigned iPhone Release build compiled successfully. This run also checks that Scan leaves About unobstructed and that both PDF actions appear in the Library menu. The [previous full suite](https://github.com/N3moStudio/Pagefin/actions/runs/51883637793) passed before the Settings layout adjustment.

[Text review, spreadsheets and Word](../design/native/recognition.png)

[Direct Share and page checks](https://github.com/N3moStudio/Pagefin/actions/runs/51878991539) passed 11 tests. The UI test opened the system share sheet and checked for Copy. The screenshot shows the generated PDF and Save to Files. The test stopped before sending any document.

[The iPhone 17 run](https://github.com/N3moStudio/Pagefin/actions/runs/51877010197) used iOS 26.5 and Xcode 26.6. All six unit tests and three UI tests passed. It used generated pages and checked file output on the simulator. Hardware camera checks and delivery through external apps remain open.

[Main tabs](../design/native/tabs.png) · [Missing pages and export](../design/native/review.png) · [Word export](../design/native/word.png) · [Appearance](../design/native/preferences.png)

[Share in Review and the iOS sheet](../design/native/sharing.png)

The [manual compatibility workflow](../.github/workflows/compatibility.yml) builds the Release configuration for an unsigned generic iPhone and runs the simulator suite on an Intel host. This checks the camera code omitted by simulator-only compile conditions. A successful build still requires an iPhone to exercise the camera.

## Retake and undo on the editing branch

The `fix/retake-edit-protection` branch is based on `ae8eaf7`. Two regression tests first reproduced four failures. A retake dropped the existing discussion. Undo brought back a deleted comment, lost a new comment and overwrote corrected text and edited table cells.

In **Review → Retake**, compare the two images and choose **Keep original**, **Use retake** or **Keep both pages**. If replacing the current page could lose edits or a retained image, **Use retake** offers the choice to keep both in a confirmation dialog. That puts the new page immediately after the original. If you replace a page, its comments follow it. The new image keeps its own OCR and tables.

Select the affected page to **Undo retake**. History follows each page through reordering and multiple retakes while the editor stays open. The app asks before discarding edits made to the new image or notes imported with it. Keeping both during Undo restores the original and puts the edited retake next. Existing comments stay with the original, and new comments stay with the retake. Deleted comments stay deleted. Closing the editor ends undo history. Save both pages before closing if you need both versions later.

Linux checks passed for 38 Swift tests on this branch and 72 in a temporary copy with the six earlier fixes applied. The portable suite also passed 2,500 stack edits, all 183 fully visible corner cases and four shutter tests. The 694 bundled camera scenes produced 331 correct captures, 342 idle controls and 21 skips with no wrong or extra shots.

A separate 5,000-step synthetic exercise checked page identity, order and contents across retakes, moves, keeping both and stale decisions. A local harness using the editor methods with a simulated storage failure verified that the earlier draft remained readable and retrying saved the intended order.

The [Build 9 iPhone run](https://github.com/N3moStudio/Pagefin/actions/runs/52076265603) was blocked before startup by GitHub billing. Debug simulator and Release device sources passed syntax checks only. Run the full iOS suite when available, including `testKeepBothAfterSigningRetakeSurvivesLibraryReopen` and `testUndoRetakeOffersToKeepTheCorrectedVersion`. Also cancel each confirmation on an iPhone and verify that neither the current page nor its position changes.

## Automated coverage

| Test | Evidence |
| --- | --- |
| [Core](../PagefinTests/PagefinTests.swift) | Page IDs, duplicate, order and gap checks, ambiguous dates, quality thresholds, edge support, magnifier clearance, log rotation and erasure, archive migration, undo, safe file names and workbook cells |
| [Page processing](../PagefinTests/ProcessingTests.swift) | Per-page JPEG and PNG output from a two-page PDF, saved OCR batch recovery, Vision on synthetic pages, tilted-page detection, cropping, erasing, bow adjustment, restoring pictures and corrections, high-contrast OCR on printed text, invoice tables, PDF text reuse, byte limits and export data |
| [UI](../PagefinUITests/PagefinUITests.swift) | Scan on three tabs, simulated scanner completion, anchored Library import, all six tool descriptions and source layouts, system file and photo pickers, export to images, crop drag, opt-in diagnostics, multipage Review, cleanup, OCR retry, draft recovery, append, missing-page insertion, retake comparison, undo, PDF, Word, Excel, system share sheet, Appearance and About |

Run **Product → Test** in Xcode, or use the [simulator script](../scripts/test-ios.sh). The [Actions workflow](https://github.com/N3moStudio/Pagefin/actions/workflows/ios.yml) also accepts manual runs. Select a host from the macOS 15 and 26 pools. The workflow selects an installed Xcode 26 and the script selects an available iPhone simulator. No provisioning profile or distribution certificate is required for that run. Open the run’s **Pagefin-simulator** artifact for its screenshots, log and Xcode test report. Artifacts expire after five days.

VisionKit’s document camera requires an iPhone. In simulator Debug UI tests, the scanner screen supplies ordered generated page images to the same finish handler as VisionKit. Other fixtures use printed numbers 1, 2 and 3, a ruled invoice and a tilted page on a gray surface. The camera, its detection outline, exposure and shutter timing remain hardware checks. The test launch arguments isolate UI test scans in a dedicated directory. The reset argument clears that test directory in a debug build.

## Book mode checks on the experimental scanner

This work is on `fix/book-turn-duplicates`, based on `ae8eaf7`. Apple Scanner remains the default. In Pagefin Experimental, enable book mode to compare pages between automatic captures. The app keeps a small grid of print contrast in memory and replaces it after saving a page. It corrects for perspective before comparing neighboring positions, overall layout and fine print. A sheet that swings back while the camera settles cancels the new shot. The `live.bookTurn` event now follows a successful automatic save.

The Linux replay uses the camera’s Swift comparison and shutter code. The generated tests cover a page swinging back, interruptions, a shifted or tilted sheet, sparse print, a failed save and two complete turns. A failed save is simulated by withholding the update to the saved page. No camera hardware or personal scans are involved.

The [SmartDoc 2015](../scripts/replay/README.md) checks use recorded document images with labeled corners. Each staged trial repeats one frame six times, shows three blank frames, then repeats another frame nine times. The sheet can be the same or different. We used these examples during development. They measure repeatability under controlled conditions and cannot predict the success rate on a physical book.

| Staged check | Trials | No first shot | Duplicates, baseline → new | Completed turns, baseline → new |
| --- | ---: | ---: | ---: | ---: |
| Frames 15 and 45, different layouts | 300 | 76 | 6/112 → 0/112 | 91/112 → 95/112 |
| Frames 8 and 65, adjacent layouts | 300 | 66 | 4/117 → 0/117 | 83/117 → 86/117 |

Across both sets the new code retained all 174 previously successful turns and captured seven more. It deferred 48 genuine turns and produced no wrong or extra captures. The baseline used the same staged trials with the prior sampling and shutter behavior.

A missing first shot leaves no saved page to compare, so those trials are excluded from both rates. A deferred turn means the user would need to wait, reframe or tap the shutter. The replay checks each crop against the matching frame after the shutter fires and requires at least 90% overlap by intersection over union. It also fails on a duplicate or a drop below the baseline capture counts.

In an additional local check, 56 staged transitions used moving footage before and after the interruption. The camera avoided duplicates on all 26 returning sheets and captured 23 of 26 new ones. Four trials lacked a first shot. This check used frames 32–40 and 18–26 of seven designs on each of the first four backgrounds, with a steady hold after each sequence. No incorrect or extra shots occurred.

The continuous replay used every third frame from 150 single-document SmartDoc clips. On 8,346 frames, book mode captured 117 sheets correctly, skipped 33 and made no incorrect or extra captures. Those clips test camera motion with a single page. Physical page turns, autofocus and device latency still need iPhone testing.

Swift tests passed on Linux, with 35 tests on this branch and 64 in a temporary copy containing the separate metadata, redaction, backup, OCR and faint-card changes. The portable suite also passed seven shutter tests, 2,500 stack operations and all 183 fully visible corner cases. Across the 694 bundled scenes, 331 targets were captured, 342 controls stayed idle and 21 targets were skipped. There were no incorrect or extra captures.

The iOS 26 source passed syntax checks. The [iPhone run](https://github.com/N3moStudio/Pagefin/actions/runs/52076265603) for Build 9 remains blocked before startup by GitHub billing. This branch has no simulator or device verification.

To repeat the two staged sets and continuous replay, set `SMARTDOC15` to the extracted dataset folder containing `metadata.csv.gz` and use the [portable dependencies](#portable-checks).

~~~sh
bash scripts/test-portable.sh
out=build/portable
p=scripts/replay/live
python3 "$p/book.py" "$out/portrait" --pages "$SMARTDOC15" --out "$out/book.csv"
python3 "$p/book.py" "$out/portrait" --pages "$SMARTDOC15" --alternate --out "$out/adjacent.csv"
python3 "$p/replay.py" "$out/portrait" --book --pages "$SMARTDOC15" --out "$out/book-video.csv"
~~~

## Tool screens

Verify the source buttons on an empty Library and with at least one saved scan. Try Afterhours in light appearance and Ultra compact. On a second pass use larger text. Buttons should stay with the explanation of the tool and leave the bottom navigation unobstructed. Selecting Files or Photos should immediately open the corresponding system picker. With PDF to images and Compress PDF, verify only PDF files can be selected. Use a real page of handwritten notes to assess legibility. The generated OCR test fixture is printed text and provides no handwriting accuracy estimate.

## Diagnostic events

Turn on **Settings → Diagnostics → Detailed logging** before reproducing an issue. Return to Diagnostics, turn logging off, then copy or share the report. Times are UTC. Durations use milliseconds. Confidence, crop coverage and JPEG quality use percentages. Boolean fields use 1 for true and 0 for false. A negative index means no selection. Numeric error codes omit the associated text. The recent list shows up to 60 events, newest first. The full report includes both rotating files in chronological order.

For camera issues, compare the session opening, permission status and scanner completion or cancellation. Apple does not expose live edges or shutter decisions. For dropped pages, compare the page count returned, the number of staged images, batch progress and saved draft counts. Use OCR duration and confidence to distinguish slow recognition from an export problem. Clear the log after troubleshooting.

## Faint card boundaries on `fix/faint-card-boundaries`

Apple Scanner remains the default. The experimental camera could see all four edges on five very pale cards, but a borderline score kept resetting the shutter. For a centered card found with extra contrast, Pagefin now checks the original brightness change at three and six pixels on both sides of each edge. At least 24 of 32 positions on **each** edge must agree before this check can rescue a weak reading. The camera still requires print, focus, acceptable geometry and four steady frames. In optional camera measurements, `confirmedCard=1` means the extra border check passed. It says nothing about the identity or authenticity of a document.

The [new regression](../scripts/replay/live/faint_cards.py) pairs a synthetic card with an empty card and a shaded panel inside a larger page. The last case has print outside the rectangle on one of four sides. Cropping to the panel would discard it. The detector now rejects a proposed card on a bright, even background if there are enough dark pixels beyond the border. This can also defer a real card lying next to other objects. A manual shot with no accepted outline keeps the full frame.

Before the change, 19 of 24 panels caused a false capture and only 19 of 24 cards were captured. Afterward, all 24 cards passed the 90% overlap check, all 24 blank cards and all 24 panels stayed idle, and no extra shots fired. The lowest overlap on a captured card was 98.6%. These generated scenes share layouts with the [shaded desk test](../scripts/replay/live/contrast.py).

The original 694-scene gate went from 331 to 336 correct captures. The five previously skipped cards at a brightness gap of 6/255 reached 98.77% to 99.52% overlap. With the 72 new scenes, the portable run recorded **360 correct captures, 390 idle controls and 16 skips**. No incorrect or duplicate shots occurred. The same run passed 2,500 stack edits, 183 fully visible corner cases and four shutter tests.

The current `bash scripts/test-portable.sh` includes this stress check. To rerun it alone, use the same executable.

~~~sh
python3 scripts/replay/live/faint_cards.py build/portable/portrait --stress --out build/portable/faint-stress.csv
~~~

The 216 stress scenes include 48 correct captures at brightness gaps of 6, 12 and 24 levels out of 255, 128 idle controls and 24 interrupted sequences that each captured exactly once. All 16 targets at a gap of 5 were skipped. This last group measures the limit. A wrong or duplicate shot still fails the test.

The [recording replays](../scripts/replay/live/README.md#reproduce) matched the [Build 9 first shots](../scripts/replay/live/build9-video.csv) on 62 of 120 MIDV-500 ID clips and 117 of 150 SmartDoc paper videos sampled every third frame. All five OpenCV videos stayed idle. Seven of 47 [stationary reference scenes](../scripts/replay/live/build9-reference.csv) passed and 40 were skipped. Across these 12,999 frame samples, no capture changed frame or overlap, and there were no wrong or extra shots. The [full-frame replay](../scripts/replay/live/build9-all-frames.csv) of the same 150 paper videos also matched Build 9 across 24,889 samples, with 122 correct captures, 28 skips and no wrong or duplicate shots. The synthetic gains have yet to be demonstrated on an iPhone.

Linux passed 31 Swift tests on this branch and 59 in an isolated copy with the library recovery, redaction, backup and OCR number review changes. AddressSanitizer and UndefinedBehaviorSanitizer found no errors comparing 72 generated frames with 144 padded and double-resolution buffers. The Swift camera adapter and shared core type-checked. The [Build 9 simulator job](https://github.com/N3moStudio/Pagefin/actions/runs/52076265603) remains blocked before startup by the account billing or spending limit. This branch still needs Xcode and device verification.

## Repeatable geometry checks

From the repository root, run the following with a Swift compiler on macOS or Linux.

```sh
swiftc -O Pagefin/Core/PaperEdges.swift scripts/corners/main.swift -o /tmp/pagefin-corners
/tmp/pagefin-corners
```

The sweep uses 21 rotation angles, three page sizes and three background intensities. All 183 fully visible pages should be identified, with corners within five pixels on a 288 × 384 sample. Six cases intentionally extend past the frame. This checks the paper-to-desk boundary detector in isolation. It does not measure accuracy on real paper or complex backgrounds.

## Checks on a physical iPhone

Use printed test pages with fictional content. Check the build in **Settings → About Pagefin**. Record optional events in **Settings → Diagnostics**.

1. Grant camera access. On white and contrasting backgrounds, verify Apple’s visible edge highlight, automatic shutter and manual corner adjustment. Scan a glossy page and a receipt, then accept the batch. In Pagefin’s Crop editor, drag each corner and ensure the magnifier clears your thumb. Retake one page in poor light. Verify the image, order, count and text on every other page.
2. Repeat with camera access denied. Check that Photos and Files remain available. Cancel an import midway and check the draft.
3. Interrupt capture once before leaving the system camera and once after the first page appears in Pagefin. Record which pages return after unlocking and reopening. Recovery depends on Pagefin receiving, processing and saving each page.
4. In airplane mode import a sample PDF, correct text and export a DOCX. Open it in Word and Pages, edit a paragraph, save and reopen. Compare the page order and characters with the original.
5. Export a PDF under 2 MB and verify the received file’s byte count. Search for a known reference in another reader with automatic text recognition disabled. Check the position of selected words. Test Files, AirDrop, Mail and cancellation in the share sheet.
6. Try all seven interface sizes and nine themes, VoiceOver, Reduce Motion and Reduce Transparency. Verify all controls remain reachable on the smallest supported iPhone.
7. Hold a page still for one second. Verify that the first capture happens once. Lift it away, place the next page in the same position, then repeat in manual mode. Try glossy, bent and narrow paper. Record missed and repeated shots, false warnings and incorrect corners.
8. Try a handwritten shopping list and a paragraph of cursive. Count wrong words before and after the handwriting pass. Check low-confidence suggestions against the image, correct one word and confirm Undo restores unsaved work when retrying.
9. Import a PDF with rotated selectable text and one containing both printed words and raster inserts. Verify search and selection against the source. Try a multi-column invoice, correct an amount and inspect the exported workbook in Excel or Numbers.
10. Turn a page under uneven light, apply the book adjustment and erase a margin mark. Save, terminate, relaunch and restore the original. Confirm the count, text and image match the accepted source.
