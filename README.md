<p align="center"><img src="design/icons/Crease.png" alt="Pagefin, a folded white P on graphite" width="104"></p>

<h1 align="center">Pagefin</h1>

<p align="center">An iPhone PDF scanner by N3moStudio</p>

**Native developer build · iPhone · iOS 26+ · Free**

Pagefin opens Apple’s document scanner by default and runs on-device text recognition when you finish scanning. It reads text, looks for tables and stores documents on the iPhone. The app works without signing in. It can import images and PDFs, then export a searchable PDF, editable Word document, Excel workbook, plain text, JPEG or PNG.

[![Pagefin iPhone tests](https://github.com/N3moStudio/Pagefin/actions/workflows/ios.yml/badge.svg)](https://github.com/N3moStudio/Pagefin/actions/workflows/ios.yml)

[**Build 12 guide**](docs/BUILD12.md) · [**Feature list**](FEATURES.md) · [**Build plan**](docs/PLAN.md) · [**Interface guide**](docs/INTERFACE.md) · [**Scanner comparison**](docs/RESEARCH.md)

![Library, Tools and Settings on iPhone Simulator](design/native/tabs.png)

## Build 15 · Return after unlocking

Reopen [Private Web](docs/PRIVATE-WEB.md#return-after-switching-apps) with your PIN to resume the last page while Pagefin stays in memory. A fresh launch follows the account’s Home or Inbox preference. A previously configured PIN pause still applies.

### Back to chat

In [Private Web](docs/PRIVATE-WEB.md#video-in-messages), open a shared post or Reel over a conversation, change the playback speed and return to the same page. Drag **…** to move it, tap for controls or hold for your favorite shortcut. Try the [offline demo](design/private-web-demo.html) by opening the HTML file from the downloaded source with its adjacent `shared-posts` folder.

## Build 14 · Reading, search and recovery

Tap a scan in review to read it full screen. Pinch or double-tap to zoom. Search in Library or Tools opens the first page containing the matching text. You can retry a camera interruption without discarding the pages already staged by Pagefin Experimental.

**Settings → Appearance → Hide app preview** is on by default. Private Web supports local account labels, one-tap retry after a network failure and display changes that preserve the current page when allowed.

[Guide and testing limits](docs/BUILD14.md) · [Private Web](docs/PRIVATE-WEB.md) · [Test results](docs/TESTING.md#build-14-verification)

## Build 12 · Scan modes and recognition

Hold **Scan** to choose a mode. In **Tools**, tap **More** for Receipt, Book, Whiteboard, Handwriting and Batch. Finish scanning before reviewing any text. For a long receipt, overlap each section by about a third. Check the total before copying a row to a spreadsheet.

Choose **Settings → Scanner → Pagefin Experimental** to try the custom camera. It checks faint borders, compares the print before choosing a sharper frame and can use a higher-resolution photo when the page matches. A manual shot is available if Auto waits. Apple Scanner remains the default.

[How to use the modes](docs/BUILD12.md) · [Camera results](scripts/replay/live/BUILD12.md) · [Simulator checks](docs/TESTING.md#build-12-verification)

## Build 11 · Settings and Private Web

Choose **Settings → Appearance → Settings spacing**. Compact keeps the original layout. Balanced and Roomy add space around each row while leaving the app’s interface size unchanged.

[Private Web](docs/PRIVATE-WEB.md) opens the Instagram mobile website in separate profiles. Open it with the lock in **Settings → About Pagefin**. Choose your own PIN length, optionally pause the prompt and set each profile to start at Home or Inbox. Scanning works independently of the website.

## Run the iPhone app

Open [Pagefin.xcodeproj](Pagefin.xcodeproj) in Xcode 26 or later. Select the **Pagefin** scheme and an **iPhone running iOS 26 or later**. Press **⌘R** to run or **⌘U** to test. On a physical iPhone, sign Pagefin, PagefinWidgets and PagefinShare with the same team. The extension IDs end in .widgets and .share. Provision the same App Group for the host and share extension. [Installation notes](docs/BUILD9.md#installation-and-testing) The project has no external packages or signing credentials.

- On **iPhone**, tap Scan on Library, Tools or Settings. By default, Apple handles page detection, automatic or manual shutter, corners and perspective correction. Keep scanning until the batch is ready, then finish in the system camera. Adjust any cut-off edges there. Pagefin cannot recover anything outside the image Apple returns.
- Pagefin saves the returned pages in order, recognizes their text and opens Review. If interrupted during recognition, open the draft to finish the remaining pages.
- **Import** offers **Files** and **Photos**. Tools use this same picker for external documents. The simulator can import real test files. The UI tests simulate the scanner’s completed batch with generated images.
- Hold **Scan** and choose **Add to last scan**. Hold a library row for **Add pages** or choose **Import** for a new document. Open a scan and choose **Edit → Document tools**, or start in Tools with a one-off copy from Files or Photos.
- In **Review**, drag a thumbnail onto another to reorder. Tap Retake, choose the source, compare the images at the same zoom and keep either. Use **Undo retake** before leaving the editor. Change a suggested title in **Edit → Rename**. Closing a draft keeps it under **Continue scanning**. Save moves it into Recent.
- **Share** at the bottom right of Review prepares a searchable PDF and opens the iOS share sheet. You can also hold a Library row and choose **Share PDF** or **Save PDF to Files**. In Review, use **Edit → Save PDF to Files** for the direct picker. Choose **Export** to change format, pages or size.
- **Edit → Clean up page** shows an offset magnifier while you drag a crop corner. You can also erase marks in margins, adjust curved book pages or boost contrast. Check Preview, then Apply to refresh recognition. Restore original returns to the earliest image retained by Pagefin. Edits and erased marks can be recovered from that image. Use **Markup & redact** to make a separate redacted PDF.
- **Text** highlights words to check. Tap a suggestion to select it. Retry OCR or try the handwriting pass and review its result before tapping Done. Search the Library for Receipt, Invoice or Contract. **Edit → Category** lets you correct the guess.
- **Tools → Tables to Excel** looks for tables on one page at a time. Pick a thumbnail, inspect and edit cells, then prepare the file. Each table on that page becomes a sheet. Cells are literal text so leading zeroes and identifiers survive. Convert amounts to numbers in Excel before calculating totals.
- In **Export**, choose PDF and a size limit, prepare the file and check its actual size in the result. Inspect the PDF before sharing. Use a smaller page range if the limit is too low. Word, plain text and the PDF search layer use your saved corrections. The visible page stays the same. Anyone reading the scan can still see the original text. Use **Edit → Markup & redact** and inspect the flattened copy before sharing it.
- In **Settings**, Appearance defaults to Porcelain, Liquid Glass and Ultra compact. Tap the theme at the bottom right of the preview to switch palettes. Find build information in About Pagefin.
- To report a problem, go to **Settings → Diagnostics**. Enable **Detailed logging**, reproduce the issue, then turn logging off. Copy or share the report. Pagefin keeps up to 512 KB on this iPhone until you clear it. Logs omit page images, recognized text, file names and paths. Nothing is sent automatically.

[Compare Pagefin with QuickScan and CamScanner](docs/FEATURE-COMPARISON.md) · [What to build next](docs/FEATURE-COMPARISON.md#what-would-save-the-most-time-next)

## New in build 9

![Experimental camera, markup and settings in the first simulator run](design/native/build9-preview.png)

These images come from the first iPhone 17 simulator pass. The final device package still needs a successful run. [Verification details](docs/TESTING.md#build-9-verification)

- **Library → Manage scans** selects a batch in order. Add tags, find duplicates, merge scans, export copies, restore deletions or set up optional backup in a private Files folder.
- **Review → Edit** splits pages or creates a separate annotated, numbered or redacted PDF. Draw over sensitive information with Redact. Inspect Preview, then use **Share edited PDF**. Regular Share still exports the original.
- **Text** finds receipt amounts, phone numbers, dates and links. Retry with a chosen language or turn off spelling correction for codes. Check the result before saving.
- **Pagefin Experimental** can wait for book pages to turn and retain the uncropped camera frame. Apple Scanner remains the default. [Capture instructions and limitations](docs/BUILD9.md#capture-a-stack)

## Faster filing in build 8

![Export favorites, a suggestion after OCR and a dated stamp on iPhone Simulator](design/native/build8.png)

1. Open **Settings → Export favorites → New favorite**. For example, name it **Receipts**, select **PDF**, choose a size limit and use **Date and merchant**. Pagefin guesses the merchant from the first few lines of text. The date comes from the document’s last edit.
2. Pick a folder in Files or leave the destination on the share sheet. Hold **Scan** and tap **Receipts** to use it for a new batch. You can also use **Edit → Export favorites** in Review. A folder favorite writes a copy when processing finishes. Repeated names receive a number. It never replaces the original scan.
3. For a suggestion, add comma-separated phrases like **receipt, sales tax**. A normal new scan or import can show a matching favorite after recognition. Tap to export or dismiss it. To skip the tap for a single match, choose a folder, turn on automatic filing and confirm. Multiple matches, incomplete recognition, quality warnings or page-order issues require review. An explicitly selected favorite takes precedence.
4. Choose the starred favorite in Settings. Add **Scan document** or **Scan to favorite** to the Home or Lock Screen. The medium Scan widget offers both. Shortcuts also lets you choose a specific favorite. These launch the camera in Pagefin. Finish the batch to process it.

**Privacy.** A Files folder may sync outside this iPhone. Check its provider before enabling a rule. OCR can misread a keyword. Favorite copies have no PDF password. Use **Export → Require PDF password** for sensitive documents.

## Trying the camera in build 9

Choose **Settings → Scanning → Scanner → Pagefin Experimental**. The selection applies to Scan, Add pages, Retake and the ID and passport layouts. Switch back to **Apple Scanner** there at any time. Imports still offer Files and Photos.

1. Hold the phone upright. Frame all four corners against a contrasting surface. Try the torch in dim light. Tilt the phone slightly if the reflection warning appears.
2. **Auto** waits for a steady outline with sufficient detail. Move the sheet clear of the camera before presenting the next page. If the background has a busy pattern or paper remains in view, use the white shutter for the next page. Tap **Auto** to change to **Manual**. The white shutter works in either mode.
3. Tap the thumbnail to undo the last capture. **Done** sends the batch to Pagefin for recognition. Check the crop and text in Review. Automatic cropping can lose margins. A manual shot keeps the whole frame when the outline is uncertain.
4. For a test report, enable both **Detailed logging** and **Camera measurements** in **Settings → Diagnostics** before opening Scan. Afterward, return to Diagnostics and tap Share. Stop logging and clear the report when finished.

Experimental capture saves the analyzed video frame, using the 4K preset when available and HD otherwise. The camera holds pending pages in protected temporary files until Done. Only pages already handed off and staged can recover through drafts. [Replay results and remaining limitations](scripts/replay/live/BUILD9.md) · [How to read diagnostics](docs/TESTING.md#camera-measurements)

## Reading small print in build 6

Pagefin looks for smaller printed characters during the first on-device reading. With fewer than three lines or at least a quarter of lines below 65% confidence, it tries a second reading with increased contrast and sharpening. **Text → Retry OCR** always requests the additional pass. Pagefin preserves existing high-confidence lines, rejects overlapping duplicates and looks for missing lines. Check amounts and identifiers against the original before sharing.

When a PDF contains just a typed header or footer and a scanned body, Pagefin can keep the typed text and read the body. The mixed-page check runs when the PDF contains up to six lines confined to the top and bottom fifths of the page. Other partial text layers may require **Retry OCR**.

Corrections to existing lines keep their measured positions in the exported PDF. Added lines have approximate positions. If you delete the transcript, the app omits the search layer for that page. Some PDF viewers may recognize the image independently.

## Free document tools

![Tools, Folders and signature pad in the simulator](design/native/build5.png)

- **Scan** opens the camera selected in Settings. In Tools, **ID card** combines each pair of sides onto one page. **Passport** centers each scanned page on a white sheet. Check both layouts before sharing. They have no identity verification or exact physical sizing.
- **QR code** reads a live code or saved photo. Check the result before opening HTTPS links. The app never opens a scanned address automatically.
- **Library → Folders** groups scans. The menu beside each row lets you move a scan or set a password. Tap Edit and drag the handles to reorder. Locks hide items inside Pagefin and reengage when it enters the background. The app uses iOS file protection and stores a salted password verifier. It does not separately encrypt each library item with its password. **Export → Require PDF password** protects an individual PDF copy. Regular Share, review copies and Print have no PDF password.
- **Edit → Sign page** opens a signature pad. Draw once or explicitly save a named signature. New saved signatures require the iPhone passcode to reopen. Previous biometric templates stay protected in the old keychain record and cannot be opened by this build. Swipe left in Saved signatures to delete a template. Templates live in this device’s keychain. Removing the device passcode can make them unavailable. Marks already applied to scans remain visible.
- **Sign page → Stamp** offers Paid, Received, custom text, colors and an optional date. Save stamps for reuse or use one once. Stamp presets are regular settings. Choose **Place**, drag the mark, resize it and tap **Apply**. Both signatures and stamps become pixels on the page. They preserve the previous OCR and add no digital certificate.
- **Edit → Clean up page → Filters** offers gray, ink and color adjustments, plus noise reduction. **Edit → Print PDF** opens the system print sheet.
- **Edit → Comments** adds page notes and quoted replies. Use **Share review copy** to include them in the PDF. Import a returned PDF to read its text annotations. Other apps may flatten notes. Standard Pagefin sharing omits Pagefin notes. Copies do not sync or trigger remote notifications.
- **Create PDF** accepts PDFs, images, TXT and CSV. For DOCX, XLSX and PPTX, Pagefin tries an iOS print preview and checks for expected text. If that fails, a local converter lays out paragraphs and cells with page breaks between slides and sheets. XLSM and PPTM always use this converter. Macros are never run. Legacy DOC, XLS and PPT depend on iOS preview support. The local converter omits graphics, charts, formatting and formula calculation. Verify the resulting pages against the source, especially totals, dates, hidden data and page breaks. Office conversions open in Review before export. The web option loads a public HTTPS site in a temporary browser and uses its print layout. Check the result before sharing.
- Choose installed apps and cloud locations from the iOS share sheet and Files. No subscription, hosted document service or automatic upload is required.

## Choosing a tool

**Fill interactive PDF form** opens a PDF from Files in PDFKit. Edit supported fields, then share a copy. For a scan with no interactive fields, use **Edit → Markup & redact → Type**.

[Tools and inputs](design/native/tools.png) · [Export pages as images](design/native/images.png)

The conversion tools below can start with a scan in Library. The buttons above your saved scans open the iPhone file or photo picker. Pagefin works on a temporary copy when you choose a file this way. To keep it in Library, tap Save from Review.

| Tool | When to use it | Other sources |
| --- | --- | --- |
| Compress PDF | Make a copy that fits an email or upload limit. Check the measured size before sharing. | PDF from Files |
| Convert to Word | Edit the words in a scan as paragraphs in a DOCX file. Page layout can change. | Files or Photos |
| Extract text | Copy printed text into a message or look up a reference number. | Files or Photos |
| PDF to images | Send a single page as a picture or export a range as separately numbered JPEG or PNG files. | PDF from Files |
| Tables to Excel | Check the rows of a price list or invoice, then save the table as an XLSX file. | Files or Photos |
| Sign document | Draw, reuse a signature or place a stamp. | Files or Photos |
| Create PDF | Save a web page or make a PDF from images or text. | Files, Photos or a web address |
| Handwriting | Try to turn a handwritten note into editable text. Check the result before saving it. | Files or Photos |

**Handwriting** sharpens the page, boosts contrast and reruns the same on-device text recognizer with a lower threshold for small characters. Undo returns to the previous reading. Cursive, names and numbers can be unreliable.

**JPEG** reuses the stored scan image and is usually smaller. **PNG** is useful when another app requires PNG. It avoids additional lossy encoding and cannot restore detail lost when the scan was created. To convert a photo, import it in Library and use Export from Review.

![A missing page, retake comparison and PDF output in the native app](design/native/review.png)

[Batch review and cleanup](design/native/cleanup.png) · [OCR, Excel and Word](design/native/recognition.png) · [Sharing](design/native/sharing.png) · [Settings and themes](design/native/preferences.png) · [Import and diagnostics](design/native/import.png)

## Test automation

[Build 9 iPhone tests](https://github.com/N3moStudio/Pagefin/actions/runs/52076265603) · [Camera and video results](scripts/replay/live/BUILD9.md) · [Portable tests for macOS or Linux](docs/TESTING.md#portable-checks)

The portable suite uses the same core Swift source and camera implementation as the app. Use `swift test` for the model tests or `bash scripts/test-portable.sh` for the full portable checks. Prepare a device package only after the iPhone workflow passes.

[Build 8 passed 59 tests on iPhone 17 Simulator](https://github.com/N3moStudio/Pagefin/actions/runs/52066941749) and a separate dark-mode rerun. The [unsigned iPhone IPA](https://github.com/N3moStudio/Pagefin/releases/tag/v0.1.0-beta.8) includes the PagefinWidgets extension. Sign the app and extension for your device. [Camera replays](scripts/replay/live/BUILD8.md) · [Test coverage and device checks](docs/TESTING.md#build-8-verification)

[Build 7 passed 50 tests on iPhone 17 Simulator](https://github.com/N3moStudio/Pagefin/actions/runs/52062361471) and a separate dark-mode run. The [unsigned iPhone IPA](https://github.com/N3moStudio/Pagefin/releases/tag/v0.1.0-beta.7) requires signing. See [the camera results](scripts/replay/live/README.md) for skips, duplicate checks and known crop failures.

[Build 6 passed 45 tests on iPhone 17 Simulator with iOS 26.2](https://github.com/N3moStudio/Pagefin/actions/runs/52058177327), followed by the dark appearance rerun. The [unsigned iPhone package](https://github.com/N3moStudio/Pagefin/releases/tag/v0.1.0-beta.6) requires signing. The [card recovery benchmark](scripts/replay/RECOVERY.md) covers 120 ID and passport videos. The [general paper benchmark](scripts/replay/README.md) uses 24,889 labeled frames. Both are offline experiments.

[GitHub Actions](https://github.com/N3moStudio/Pagefin/actions/workflows/ios.yml) runs the shared scheme on a macOS runner when app, project or test files change on main or in a pull request. You can also run it manually. Run `bash scripts/test-ios.sh` on a Mac for the same checks. Set `SIMULATOR_ID` to select a specific installed device. Results include the Xcode log, test bundle and screenshots from synthetic scans. The UI tests use a separate library. See [test coverage and device checks](docs/TESTING.md).

## Current limits

- Imported PDFs keep extractable text and its position on each page. Image-only pages use OCR. A scanned copy preserves the visible page as an image. Interactive forms, signature validity, links and vector graphics remain in the source file. Check the original against Review when the PDF mixes photos with typed text.
- Page checks compare printed numbers, long matching transcripts and identical images. Review offers suggestions for gaps, duplicates and order. These checks can miss inconsistent numbering. Only the user can move or remove a page.
- The handwriting option enhances ink and reruns Vision OCR. Check names, totals, cursive and unusual scripts manually. The book slider corrects a smooth bow. The eraser paints white over a selected area and cannot reconstruct hidden letters.
- Test focus, perspective, glare, camera permissions, interruptions and sharing with installed apps on an actual iPhone. This is development software. Keep original documents backed up. Deleted scans move to Recently Deleted. Permanent deletion there cannot be undone from the local Library. Separate backups and exported copies stay in their own locations.

## Explore the earlier web prototype

[Download the iPhone walkthrough](design/preview.html) or [the interactive roadmap](roadmap.html) and open either HTML file in a browser. Both work as standalone files. In GitHub use **Download raw file**. The walkthrough simulates scanning, recognition, compression, conversion and sharing. The file picker uses the names, types and sizes of selected files locally. Nothing is uploaded.

- [Scan from any main tab](design/scan-options.png). A circular icon sits above the right end of the bottom bar in Library, Tools and Settings. Close the camera before capturing a page to return to that tab.
- Open [Settings → About Pagefin](design/about.png) and tap **Copy diagnostics** to include the preview build and display settings in a bug report. The report excludes documents and file names.
- Tap the scan icon at bottom right. Capture three sheets in a row and tap **Review**. Tap **View** on the blur warning, retake page two, then add or arrange pages before exporting.
- In the camera or Review, hold a thumbnail until it lifts, slide it into the highlighted gap and release. A quick swipe scrolls the strip. For a long document, pause near either edge while dragging.
- [Watch the three-page scan and reordering in both screens](design/quick-scan.mp4). In the desktop walkthrough, **3 pages** jumps straight into a scan in progress.
- Slide the bottom bar to **Settings → Appearance**. Tap the document preview to choose a theme. Try Solid and the size slider above the tab bar. Reset returns it to Ultra compact at the minimum stop.
- The first run uses **Ultra compact**, Liquid Glass and Porcelain. Your appearance choices stay in this browser.

![The Pagefin Settings card, Appearance controls and Ion theme](design/appearance.png)

### Prototype document tools

- **From Library**, open a saved scan and tap the grid icon. The tool uses that document, including the page order and any text corrections.
- **From Tools**, choose Compress PDF, Convert to Word, Extract text or Export images. Search saved scans or choose a PDF or image from Files or multiple images from Photos. You can use a tool without adding the file to Library.
- To keep a selection in the demo until you reload, choose **Library → Import → Add to Library**. This adds a temporary entry with file details. The walkthrough never reads the file contents.

![Using Compress PDF with a saved scan, a file or photos and adjusting image quality](design/tools.png)

### Design scenario

Imagine submitting a two-page rental agreement from a desk at the end of an appointment.

1. Tap **Scan**. Capture both pages in a single session.
2. Pagefin flags a blurry second page. Replace just that page before leaving.
3. Open **Text**, find the booking reference, correct one character and copy it.
4. Choose **Searchable PDF** to keep the page appearance or **Word** for editable paragraphs. See the final size before sharing.
5. Save to Files or choose a compatible app in the iPhone share sheet. Find the agreement again by searching for the booking reference.

![Library with lower-right Scan, camera with three captured pages and review](design/scanning.png)

## Design decisions

- **iPhone only.** Native SwiftUI with Liquid Glass for controls. Keep the page surface opaque, sharp and color accurate.
- **Crease is the app icon.** [Editable vector](design/icons/Crease.svg) · [1024 × 1024 PNG](design/icons/Crease.png). Keep the white and slate paper folds on graphite. Let iOS mask the square corners.
- **Privacy by default.** Keep document storage and text recognition local. Any later cloud service requires a deliberate choice.

The earlier web walkthrough uses scripted sample documents. Use the Xcode project to test real OCR, file creation and the camera.

## Track the work

The [145-item checklist](FEATURES.md) covers 13 areas. **First** is the first working build, **Launch** adds release requirements, **Next** adds specialist tools and **Explore** needs validation. These are proposed priorities. Start with the two-page OCR and export test in the [plan](docs/PLAN.md).

The interactive roadmap filters by area, stage and progress. Checkmarks stay in the browser. Export the visible items to CSV to keep a snapshot. To update the shared plan, edit `FEATURES.md`, run `python3 scripts/build_tracker.py` and commit the refreshed `roadmap.html`.

## Test the walkthrough

With Node, Playwright and its Chromium and WebKit browsers installed, run `node scripts/test_preview.cjs`. The test loads the standalone HTML locally. It checks Scan on all three tabs, a three-page retake, text edits, compression estimates and the exact fields in a diagnostic report. The clipboard is simulated during this test.

The web tests run separately from the Xcode test suite.
