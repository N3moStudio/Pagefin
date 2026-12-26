# Testing Pagefin

Use the shared **Pagefin** scheme in Xcode. The native tests exercise the app and its file formats independently of the web prototype.

## First native build

[The iPhone 17 run](https://github.com/N3moStudio/Pagefin/actions/runs/51877010197) used iOS 26.5 and Xcode 26.6. All six unit tests and three UI tests passed. It used generated pages and checked file output on the simulator. Hardware camera checks and delivery through external apps remain open.

[Main tabs](../design/native/tabs.png) · [Missing pages and export](../design/native/review.png) · [Word export](../design/native/word.png) · [Appearance and diagnostics](../design/native/preferences.png)

## Automated coverage

| Test | Evidence |
| --- | --- |
| [Core](../PagefinTests/PagefinTests.swift) | Ordered page IDs, gap warnings and dismissal, undo after replacement, archive reload, invalid catalogs, title safety and XML escaping |
| [Page processing](../PagefinTests/ProcessingTests.swift) | Apple Vision on generated images, searchable text and page count in PDFKit, importing a rendered PDF page, measured byte limits, rejection of an impossible limit and readable export data |
| [UI](../PagefinUITests/PagefinUITests.swift) | Scan availability on the three tabs, relaunch after interruption, appending to the same document, missing-page insertion, retake comparison, undo, export, Appearance and About |

Run **Product → Test** in Xcode, or use the [simulator script](../scripts/test-ios.sh). The [Actions workflow](https://github.com/N3moStudio/Pagefin/actions/workflows/ios.yml) also accepts manual runs. Open the run’s **Pagefin-simulator** artifact for its screenshots, log and Xcode test report. Artifacts expire after five days.

The simulator-only buttons generate images with the printed numbers 1, 2 and 3. Recognition, storage and exports use the app’s production code. The test launch arguments isolate UI test data in a dedicated directory. The reset argument only clears that test directory in a debug build.

## Checks on a physical iPhone

Use printed test pages with fictional content. Record the build using **Settings → About Pagefin → Copy diagnostics**.

1. Grant camera access, scan a glossy page and a receipt, then accept the batch. Retake one page in poor light. Verify the image, order, count and text on every other page.
2. Repeat with camera access denied. Check that Photos and Files remain available. Cancel an import midway and check the draft.
3. Interrupt capture once before leaving the system camera and once after the first page appears in Pagefin. Record which pages return after unlocking and reopening. Recovery depends on Pagefin receiving, processing and saving each page.
4. In airplane mode import a sample PDF, correct text and export a DOCX. Open it in Word and Pages, edit a paragraph, save and reopen. Compare the page order and characters with the original.
5. Export a PDF under 2 MB and verify the received file’s byte count. Search for a known reference in another reader with automatic text recognition disabled. Check the position of selected words. Test Files, AirDrop, Mail and cancellation in the share sheet.
6. Try all seven interface sizes and nine themes, VoiceOver, Reduce Motion and Reduce Transparency. Verify all controls remain reachable on the smallest supported iPhone.
