# Pagefin 0.1 · build 9

Apple Scanner is the default on a new install. An existing camera preference survives updates. Pagefin is free, runs without an account and keeps backup and sync off until you opt in.

## Capture a stack

- Tap **Scan**. Finish the entire batch to start OCR. For batches of five pages or more, Pagefin requests a Live Activity that shows the number read without the title or page text. It reports progress while the app can run. iOS may suspend work in the background. Reopen an interrupted draft to continue.
- Hold the Home Screen app icon for **Scan document** or **Scan to favorite**. The latter uses the starred favorite from Settings.
- **Settings → Scanner → Pagefin Experimental** turns on Pagefin’s own camera. Keep all four corners visible. Exposed corners near the frame edge turn red. An uncertain outline can still produce a poor crop. Try a matte contrasting surface, tilt away from reflections or tap the shutter. Review printed numbers and holographic areas carefully.
- For page turns, tap the book icon in Pagefin’s automatic camera. Turn the page fully, keep the phone still, and wait for the new print to settle. A quick turn between similar pages can be missed. A tap always captures. The option is for ordinary scans. It’s off when opening the camera.
- **Review → Edit → Clean up page → Restore original** recovers the uncropped image from an ordinary Pagefin camera capture when the app made an automatic crop. It also works for automatically cropped photo imports. Apple supplies a processed image. Change corners in Apple Scanner before saving. Pagefin keeps an uncropped version of the combined ID or passport sheet when it cropped a source image. The two sides stay together.
- **Filters → Lift shadows** evens out illumination. **Remove fingers at edges** looks for small, warm-colored regions connected to a margin and fills them. It cannot reconstruct hidden text. Warm ink and some skin tones can give poor results. Check Preview before applying. Both options start off.

## Edit and share

**Edit → Markup & redact** prepares a separate PDF. Choose Redact and drag completely across each item including all letters, barcodes and margins. Use Previous and Next to review every page. Highlight, Underline, Draw and Type are visual markup. Under Options, add a watermark, page numbers or change line and text size.

**Preview** renders the entire document to fresh page images with the black rectangles drawn last. The new PDF receives only the resulting bitmaps. The source PDF, old pixels behind the rectangles, comments, hidden text layers and editable objects are excluded. Searchability and interactive fields are lost. Inspect the actual exported pages before sending. Use **Share edited PDF** in Preview. Regular Share still sends the original scan. An original you saved or backed up remains in its original location.

**Tools → Fill interactive PDF form** opens the original PDF in Files. Tap its fields and use Share filled PDF to write a copy. Availability depends on PDFKit and the field type. Imported scans are already flattened. Use Type for those. Pagefin does not generate a digital signature.

## Read and find text

Search Library by title, tag, category or text. Open a match to jump to the first matching page. Yellow highlights use the positions of recognized lines. Text edited by hand may have no matching coordinates. Use **Next match** to cycle through matching pages.

For serial numbers, names, a second language or misread codes, open **Text** and tap the sliders beside **Page details & actions**. Pick a supported language or turn off spelling correction. Choose **Retry OCR** or **Read handwriting**. Check the result, then tap Done to keep it or Undo to return to the previous text. Corrections affect the text layer. They leave the visible image unchanged. These options apply only inside this text editor.

Open **Text → Page details & actions**. Pagefin attempts to identify the language, phones, addresses, email addresses, links and dates. Tap a date to review a calendar event before saving. Check web addresses, phone numbers and amounts against the visible page before using them. The receipt summary looks for a merchant, date and labeled subtotal, tax, tip and total. It can pair a label with the amount on the next line. It skips common loyalty points and item counts. Amounts are suggestions based on printed labels. Copy the fields together as a row with spreadsheet headings or correct the text first. Number warnings highlight uncertain OCR. Confident mistakes can still occur.

## Organize the library

- Open **Manage scans** using the checklist at the top of Library. Filter by smart folder or tag. Select documents in the order you want to merge them. The numbers on the rows show the order. Merge and **Edit → Split & extract** create new unlocked copies. Unlock a protected document before using it, and protect the new copy separately.
- **Tags** replaces tags on selected scans. Use commas to separate tags. **Export** can convert the selected scans or cap the size of each PDF. For a password use the regular single-document Export flow.
- **Duplicates** compares ordered image signatures. Compare any text corrections, notes and labels yourself before deleting. The size shown counts available page image files, including retained crop originals and excluding thumbnails. Shared images count once.
- **Recently Deleted** retains scans until you restore or permanently delete them. Protected items stay hidden until unlocked. Permanent deletion releases unreferenced local page images. Copies sent to another app, synced to a provider or retained by a separate scan remain there.

## Bring a file into Pagefin

Share a PDF or image from another app to **Pagefin**. The share extension stages up to 60 files per batch. Open Pagefin and choose Import, Later or Discard shared copy. The ordinary in-app import button continues to offer Files and Photos. The extension requires a working App Group. With a signing method that cannot preserve the group, use Import in Pagefin.

## Optional backup and sync

In **Manage scans → Backup & sync**, choose a private folder in iCloud Drive or a Files provider. Tap **Sync now** to exchange snapshots. On another iPhone choose the same folder. Turning on automatic sync runs a check when Pagefin becomes active with no scan open. It is not a continuously running background service.

Each changed saved scan creates a versioned .pagefin copy with visible images, text, notes and tags. Each scan supports up to 90 MB of image data. Keep the folder private. Files are readable by anyone with access to the chosen folder. The app excludes drafts, locked scans and folders, original uncropped frames, signature templates and folder organization. A later lock does not revoke existing copies. The latest snapshot is used for restore. Conflicting edits are retained as drafts. When a remote version replaces a local scan with private crop originals, Pagefin also keeps the local version as a draft. It defers updates to open documents and checks each restored image against the checksum in the backup. Deletions stay local. **Restore missing backups** can bring back a previously deleted scan. Disconnecting does not erase the folder or historical snapshots.

## Installation and testing

For a signed device build, configure the Pagefin, PagefinWidgets and PagefinShare targets under one team. The host and share extension use the same App Group, group.studio.n3mo.Pagefin. If you change it, update Shared.entitlements and both calls to containerURL. Keep the extension identifiers prefixed with the app bundle ID. The widget target also hosts OCR Live Activities.

The automatic [camera regression workflow](../.github/workflows/scanner.yml) evaluates 120 generated upright documents, 90 card targets, 210 blank or patterned controls, 10 labeled SmartDoc stills and 144 shaded scenes with paired blanks. It reports first shots, skips, duplicate and incorrect shots and runner timing. These tests are separate from the full video replays. They cannot predict camera focus or shutter timing on a phone.

### Further checks

Prioritize data loss and privacy regressions over adding more controls. Exercise recovery after interruptions, multi-device conflicts, offline providers, folder permission expiry, photos entering the share extension, PDF form saving, real Dynamic Island display and keyboard behavior. Measure glare, book turns, diagrams, curved fingers and shadows across a wider range of lighting and skin tones. Preserve all verified behavior and record any regression. Keep Apple as the default.
