# Testing Pagefin

Use the shared **Pagefin** scheme in Xcode. The native tests exercise the app and its file formats independently of the web prototype.

## Simulator builds

[The latest full suite](https://github.com/N3moStudio/Pagefin/actions/runs/51884762510) passed on iPhone 17 Simulator, iOS 26.2, Xcode 26.3. All 12 core and processing tests and six UI tests passed. The unsigned iPhone Release build compiled successfully. This run also checks that Scan leaves About unobstructed and that both PDF actions appear in the Library menu. The [previous full suite](https://github.com/N3moStudio/Pagefin/actions/runs/51883637793) passed before the Settings layout adjustment.

[Guided capture, crop and book adjustment](../design/native/cleanup.png) · [Text review, spreadsheets and Word](../design/native/recognition.png)

[Direct Share and page checks](https://github.com/N3moStudio/Pagefin/actions/runs/51878991539) passed 11 tests. The UI test opened the system share sheet and checked for Copy. The screenshot shows the generated PDF and Save to Files. The test stopped before sending any document.

[The iPhone 17 run](https://github.com/N3moStudio/Pagefin/actions/runs/51877010197) used iOS 26.5 and Xcode 26.6. All six unit tests and three UI tests passed. It used generated pages and checked file output on the simulator. Hardware camera checks and delivery through external apps remain open.

[Main tabs](../design/native/tabs.png) · [Missing pages and export](../design/native/review.png) · [Word export](../design/native/word.png) · [Appearance and diagnostics](../design/native/preferences.png)

[Share in Review and the iOS sheet](../design/native/sharing.png)

The [manual compatibility workflow](../.github/workflows/compatibility.yml) builds the Release configuration for an unsigned generic iPhone and runs the simulator suite on an Intel host. This checks the camera code omitted by simulator-only compile conditions. A successful build still requires an iPhone to exercise the camera.

## Automated coverage

| Test | Evidence |
| --- | --- |
| [Core](../PagefinTests/PagefinTests.swift) | Page IDs, duplicate, order and gap checks, ambiguous dates, quality thresholds, stable corners, repeated shutter suppression, archive migration, undo, safe file names and workbook cells |
| [Page processing](../PagefinTests/ProcessingTests.swift) | Vision on synthetic pages, tilted-page detection, cropping, erasing, bow adjustment, restoring pictures and corrections, high-contrast OCR on printed text, invoice tables, PDF text reuse, byte limits and export data |
| [UI](../PagefinUITests/PagefinUITests.swift) | Scan on three tabs, simulated shutter, multipage Review, cleanup, OCR retry, draft recovery, append, missing-page insertion, retake comparison, undo, PDF, Word, Excel, system share sheet, Appearance and About |

Run **Product → Test** in Xcode, or use the [simulator script](../scripts/test-ios.sh). The [Actions workflow](https://github.com/N3moStudio/Pagefin/actions/workflows/ios.yml) also accepts manual runs. Select a host from the macOS 15 and 26 pools. The workflow selects an installed Xcode 26 and the script selects an available iPhone simulator. No provisioning profile or distribution certificate is required for that run. Open the run’s **Pagefin-simulator** artifact for its screenshots, log and Xcode test report. Artifacts expire after five days.

The simulator-only buttons generate images with the printed numbers 1, 2 and 3, a ruled invoice and a page at an angle on a gray surface. The sample shutter sends a JPEG through cropping and OCR. It bypasses live camera input and hardware timing. Recognition, storage and exports use the app’s production code. The test launch arguments isolate UI test data in a dedicated directory. The reset argument only clears that test directory in a debug build.

## Repeatable geometry checks

From the repository root, run the following with a Swift compiler on macOS or Linux.

```sh
swiftc -O Pagefin/Core/PaperEdges.swift scripts/corners/main.swift -o /tmp/pagefin-corners
/tmp/pagefin-corners
```

The sweep uses 21 rotation angles, three page sizes and three background intensities. All 183 fully visible pages should be identified, with corners within five pixels on a 288 × 384 sample. Six cases intentionally extend past the frame. This checks the paper-to-desk boundary detector in isolation. It does not measure accuracy on real paper or complex backgrounds.

## Checks on a physical iPhone

Use printed test pages with fictional content. Record the build using **Settings → About Pagefin → Copy diagnostics**.

1. Grant camera access, scan a glossy page and a receipt, then accept the batch. Retake one page in poor light. Verify the image, order, count and text on every other page.
2. Repeat with camera access denied. Check that Photos and Files remain available. Cancel an import midway and check the draft.
3. Interrupt capture once before leaving the system camera and once after the first page appears in Pagefin. Record which pages return after unlocking and reopening. Recovery depends on Pagefin receiving, processing and saving each page.
4. In airplane mode import a sample PDF, correct text and export a DOCX. Open it in Word and Pages, edit a paragraph, save and reopen. Compare the page order and characters with the original.
5. Export a PDF under 2 MB and verify the received file’s byte count. Search for a known reference in another reader with automatic text recognition disabled. Check the position of selected words. Test Files, AirDrop, Mail and cancellation in the share sheet.
6. Try all seven interface sizes and nine themes, VoiceOver, Reduce Motion and Reduce Transparency. Verify all controls remain reachable on the smallest supported iPhone.
7. Hold a page still for one second. Verify that the first capture happens once. Lift it away, place the next page in the same position, then repeat in manual mode. Try glossy, bent and narrow paper. Record missed and repeated shots, false warnings and incorrect corners.
8. Try a handwritten shopping list and a paragraph of cursive. Count wrong words before and after the handwriting pass. Check low-confidence suggestions against the image, correct one word and confirm Undo restores unsaved work when retrying.
9. Import a PDF with rotated selectable text and one containing both printed words and raster inserts. Verify search and selection against the source. Try a multi-column invoice, correct an amount and inspect the exported workbook in Excel or Numbers.
10. Turn a page under uneven light, apply the book adjustment and erase a margin mark. Save, terminate, relaunch and restore the original. Confirm the count, text and image match the accepted source.
