# Pagefin feature list

[Build 12 feature guide](docs/BUILD12.md) · [Simulator results](docs/TESTING.md#build-12-verification) · [Camera results](scripts/replay/live/BUILD12.md)

This checklist includes features already in the developer build that still need physical iPhone verification. Every box represents a user outcome to test on iPhone. The design study illustrates selected flows. Check a box only after the native app passes its test. Use the identifiers in issues, tests and commits.

| Stage | What it means |
| --- | --- |
| First | Prove the full path from a two-page scan to a searchable PDF and editable Word file on a real phone. |
| Launch | Finish the everyday scanner experience before a first public release. |
| Next | Add specialist tools after the core proves reliable. |
| Explore | Investigate quality, privacy, ongoing cost or demand before promising the feature. |

## Capture

- [ ] **C01 · First · One-tap scan** — Open the camera from the scan icon above the right end of the bar on Library, Tools and Settings. Ask for permission on first use. Hold Scan to append to the most recent document. Cancel an empty capture to return to the starting tab.
- [ ] **C02 · First · Multipage capture** — Collect a batch with Apple’s document scanner. Begin text recognition only after the batch is returned. Resume interrupted recognition from the saved draft.
- [ ] **C03 · First · Automatic and manual shutter** — Verify Apple’s edge detection and both system capture modes on a physical iPhone.
- [ ] **C04 · First · Correct perspective** — Straighten a tilted page and let the user move all four corners before accepting it.
- [ ] **C05 · First · Replace one page** — Flag a potentially blurry page, compare a retake with the original at the same zoom and offer Undo. Preserve every other page and its edits.
- [ ] **C06 · Launch · Camera fallback** — With access denied or camera unavailable, offer Settings, Photos and Files without losing a draft.
- [ ] **C07 · Launch · Low light** — Provide flash control and a readable low-light hint. Avoid washing out thermal receipts.
- [ ] **C08 · Launch · Quality check** — Flag likely glare, cut-off text, low contrast and blank pages. Allow every warning to be dismissed.
- [ ] **C09 · Launch · Duplicate warning** — Compare adjacent captures. Ask before removing either copy.
- [ ] **C10 · Next · Long batch** — Scan a 50-page packet with a running count, pause and resume. For a gap in printed page numbers offer Insert here or Ignore.
- [ ] **C11 · Next · Hands-free capture** — Capture after a page turn, announce success with a haptic or sound and suppress repeated shots of the same sheet.
- [ ] **C12 · Explore · Guided framing** — Give spoken left, right and distance hints with an optional level and overhead stand mode.

## Import and receive

- [ ] **I01 · First · Photos** — Pick several images in the intended order without granting library-wide access. Respect orientation.
- [ ] **I02 · First · PDFs from Files** — Open scanned or text PDFs from Files for a one-off task or import them into Library. Preserve the source and avoid adding a duplicate text layer.
- [ ] **I03 · Launch · Incoming share extension** — Accept PDF and image attachments shared from other apps. Queue the import for review.
- [ ] **I04 · Launch · Mixed documents** — Combine selected PDF pages, HEIC, JPEG and PNG images and fresh scans in one draft.
- [ ] **I05 · Launch · Page selection** — Preview, choose a range or select nonconsecutive pages before importing a large document.
- [ ] **I06 · Launch · Problem files** — Handle damaged, unavailable and password-protected files with an actionable message. Open protected documents only with the supplied password.
- [ ] **I07 · Next · Clipboard** — Paste an image using a visible Paste control. Never inspect the clipboard on launch.
- [ ] **I08 · Next · Batch intake** — Import a folder or multiple PDFs as separate documents, showing per-file progress and retry.
- [ ] **I09 · Explore · More sources** — Evaluate multipage TIFF, web-to-PDF and long screenshots. Preserve page order and mark unsupported items.

## Page editing and image cleanup

- [ ] **E01 · First · Page strip** — Hold and drag numbered thumbnails in both Capture and Review. Preserve selection, warnings and text. Support edge scrolling, adding pages, removal and undo.
- [ ] **E02 · First · Crop and rotate** — Rotate by 90 degrees or adjust crop. Keep visible content, OCR coordinates and export in sync.
- [ ] **E03 · Launch · Filters** — Compare Original, Auto, Color, Grayscale and high-contrast Black & White before applying.
- [ ] **E04 · Launch · Fine adjustments** — Use a bottom glass slider for brightness, contrast and sharpness with a value, reset and before/after preview.
- [ ] **E05 · Launch · Batch adjustments** — Apply a filter to selected pages or all pages without changing crops.
- [ ] **E06 · Launch · Non-destructive history** — Undo, redo and return to the accepted source image without repeated compression.
- [ ] **E07 · Launch · Shadow cleanup** — Reduce uneven lighting while retaining pale pencil marks, stamps and signatures.
- [ ] **E08 · Next · Deskew** — Correct small rotation errors with fine angle control and a reference grid.
- [ ] **E09 · Next · Eraser** — Remove edge clutter, holes and stray marks on a copy. Clearly distinguish cleanup from permanent redaction.
- [ ] **E10 · Next · Paper layout** — Fit, fill or center content with adjustable margins, orientation and background. Warn about clipping.
- [ ] **E11 · Explore · Curved pages** — Flatten a bound page and remove fingers from margins with an original-versus-result check.

## Text recognition and editing

- [ ] **T01 · First · Offline OCR** — Recognize printed text in captured pages, photos and image-only PDFs in airplane mode. Start with printed English.
- [ ] **T02 · First · Searchable PDF** — Embed selectable text aligned with the image. Find and copy a reference in a second reader with automatic OCR disabled.
- [ ] **T03 · First · Editable transcript** — Tap Text to read page by page, select words, copy a selection, a page or the whole document.
- [ ] **T04 · First · Correct mistakes** — Edit a misread name or number. Update search, TXT and Word output. Preserve the original pixels.
- [ ] **T05 · First · Recognition failures** — Distinguish processing, partial, failed and complete. Allow retry or a clearly labeled image-only export.
- [ ] **T06 · Launch · Search matches** — Show the matched phrase and page number. Jump to and highlight that location on the scan.
- [ ] **T07 · Launch · Languages** — Offer automatic recognition and a manual choice from languages supported on this device. Explain limitations.
- [ ] **T08 · Launch · Uncertain words** — Mark uncertain lines for review and reveal the corresponding crop. Prioritize totals, dates and reference codes.
- [ ] **T09 · Launch · Corrected PDF text** — Map verified edits to the hidden text layer. Never leave old text underneath corrections or duplicate selectable words.
- [ ] **T10 · Next · Reading order** — Preserve paragraphs, bullets, columns, headings and page breaks across a packet. Offer manual correction.
- [ ] **T11 · Next · Smart actions** — Tap detected phone numbers, email, links, addresses or dates. Ask before adding a contact or event.
- [ ] **T12 · Next · Read aloud** — Speak selected text or a document with pause, rate and voice controls and page progress.
- [ ] **T13 · Next · Tables** — Detect headers, rows and columns, then let the user fix cells before spreadsheet export.
- [ ] **T14 · Explore · Handwriting** — Measure recognition on real class notes and mixed print. Clearly flag low-confidence output.
- [ ] **T15 · Explore · Translation** — Compare source and translation side by side. Identify available offline languages and any network need.
- [ ] **T16 · Explore · Document questions** — Summarize a scan or answer questions with links back to the exact pages. State when evidence is missing.

## Export and conversion

- [ ] **X01 · First · Word DOCX** — Write real editable paragraphs and page breaks from corrected text. Open, change and resave in Word and Pages. Explain reflow.
- [ ] **X02 · First · Plain text** — Save UTF-8 TXT with paragraph and page boundaries. Test punctuation and accented characters.
- [ ] **X03 · First · Image PDF** — Preserve visual appearance when recognition is off. Keep small print legible at normal zoom.
- [ ] **X04 · First · Export review** — Confirm filename, format, page count and actual finished byte size before handing off a copy.
- [ ] **X05 · Launch · Compress PDF** — Compress a copy from Library, Files or Photos. Drag between Smaller and Sharper to update the estimate. Show measured bytes after rendering.
- [ ] **X06 · Launch · Size target** — Try 1 MB, 2 MB, 5 MB or a custom limit. If impossible at readable quality, propose splitting the file.
- [ ] **X07 · Launch · Page images** — Save all or selected pages as numbered JPEG or PNG files in the correct order.
- [ ] **X08 · Launch · PDF sizing** — Offer original proportions, A4, US Letter and Legal, with a per-page preview.
- [ ] **X09 · Launch · Page ranges** — Share selected pages, the current page or the entire document, with matching text and thumbnails.
- [ ] **X10 · Next · Excel and CSV** — Export reviewed tables as XLSX or CSV with preserved dates, decimals and leading zeros. Keep untrusted text literal.
- [ ] **X11 · Next · Layout-aware Word** — Recreate headings, lists, images and simple tables where reliable. Offer text-only export for complex layouts.
- [ ] **X12 · Next · More text formats** — Export selectable rich text, Markdown and HTML, including links and headings.
- [ ] **X13 · Next · Packaging** — Batch export several files in a ZIP, avoiding name collisions and unintended extra pages.
- [ ] **X14 · Explore · Archival PDF** — Offer PDF/A only after independent conformance validation, including fonts and color profiles.
- [ ] **X15 · Explore · Additional formats** — Test one page per PowerPoint slide, TIFF and accessible tagged PDF with real receiving apps.

## Share and send

- [ ] **S01 · First · Native share sheet** — Send the chosen file type to compatible destinations such as Mail, Messages, AirDrop, Word or a messaging app. Verify the received attachment.
- [ ] **S02 · First · Save to Files** — Choose On My iPhone, iCloud Drive or an installed Files provider. Handle replacement and cancellation safely.
- [ ] **S03 · First · Share text** — Copy or share selected recognized words directly without creating a file.
- [ ] **S04 · Launch · Share recovery** — Keep the draft and options when sharing is canceled or fails. Offer Save to Files if an app is missing.
- [ ] **S05 · Launch · Print** — Use AirPrint with page range, orientation and scaling preview.
- [ ] **S06 · Launch · Multiple attachments** — Export separate PDFs or a merged PDF from a library selection. Show the combined size.
- [ ] **S07 · Next · Reusable destinations** — Save a folder, name pattern and format as a preset. Reconfirm access if the folder moves.
- [ ] **S08 · Next · Handoff checklist** — Show selected pages, file size, OCR status and any outstanding warnings. Never claim delivery based on opening the share sheet.
- [ ] **S09 · Explore · Private links** — Consider expiring links with explicit upload consent, access controls and revoke/delete actions.
- [ ] **S10 · Explore · Remote delivery** — Assess fax or direct provider integrations only if iOS sharing falls short. Show price, recipient and data transfer before sending.

## PDF tools, forms and signatures

- [ ] **P01 · Launch · Reader** — Zoom, scroll, jump by thumbnail and find in document. Restore the last page on reopen. Open tools directly on this document without choosing it again.
- [ ] **P02 · Launch · Merge** — Choose PDFs or scans and preview the combined order. Preserve existing selectable text.
- [ ] **P03 · Launch · Split and extract** — Create new files at page boundaries or from specified ranges. Keep the original untouched.
- [ ] **P04 · Launch · Markup** — Draw, highlight, underline or add a text box. Undo changes and export a flattened copy.
- [ ] **P05 · Launch · Handwritten signature** — Draw, resize and place a signature. Ask before saving it for reuse. Describe it as a visual signature.
- [ ] **P06 · Next · Forms** — Fill actual PDF fields and checkboxes, then reopen the saved copy and verify the values.
- [ ] **P07 · Next · Reusable stamps** — Place dates, initials, page numbers, a custom stamp or a watermark on chosen pages.
- [ ] **P08 · Next · Bookmarks and outlines** — Add named destinations and navigate a long document by section.
- [ ] **P09 · Next · Compare** — Compare versions side by side with matching zoom and visible page differences.
- [ ] **P10 · Explore · Edit visible PDF text** — Test font substitution and layout integrity. Explain when only an editable transcript is practical.
- [ ] **P11 · Explore · Signing workflow** — Evaluate certificate-based digital signatures and signature requests separately from drawing a signature.

## Library and search

- [ ] **L01 · First · Local library** — Save a named document with a thumbnail, page count and modification date. Reopen it after restart without signing in.
- [ ] **L02 · First · Full-text search** — Find a scan by its title or a phrase inside it. Reflect corrections and deletions.
- [ ] **L03 · First · Recover drafts** — Recover accepted pages and edits after an interruption. Distinguish an unfinished scan from an exported file.
- [ ] **L04 · Launch · Organize** — Create nested folders and tags, move items in bulk and surface Favorites and Recent.
- [ ] **L05 · Launch · Manage files** — Rename, duplicate, move and share without overwriting the source. Make duplicate names unambiguous.
- [ ] **L06 · Launch · Browse** — Switch list/grid and sort by title, size, date or page count. Filter by tag, format or recognition status.
- [ ] **L07 · Launch · Recently Deleted** — Restore a deleted document or permanently remove it after an explicit confirmation. Show remaining retention time.
- [ ] **L08 · Launch · Filename suggestions** — Suggest a title from a date, merchant or heading. Fall back to a timestamp and allow editing.
- [ ] **L09 · Next · Smart folders** — Save a search for unfiled receipts, recent contracts or documents needing review.
- [ ] **L10 · Next · Storage management** — Identify large scans, clear disposable previews and check suspected duplicate files side by side.
- [ ] **L11 · Next · Version history** — Restore a previous page order, crop or transcript without losing the current version.
- [ ] **L12 · Next · Backup and restore** — Export a portable library with folders, originals and edits. Preview conflicts before import.
- [ ] **L13 · Explore · Optional iCloud sync** — Keep local capture working offline, show upload state and test conflicting edits, deletion and account changes.

## Specialist scanning modes

- [ ] **M01 · Next · ID cards** — Capture front and back, align both on one sheet and choose scale. Explain which data stays in the library.
- [ ] **M02 · Next · Receipts** — Extract merchant, date, currency, tax, tip and total for confirmation. Export an expense summary with source references.
- [ ] **M03 · Next · Invoices** — Review invoice number, due date, supplier and line items. Flag arithmetic mismatches without changing values.
- [ ] **M04 · Next · Books** — Split one spread into left and right pages with adjustable gutter, reading direction and page order.
- [ ] **M05 · Next · Whiteboards** — Correct perspective and glare while preserving colored markers and diagrams.
- [ ] **M06 · Next · Business cards** — Preview name, company, phone and email before adding a contact or exporting a vCard.
- [ ] **M07 · Next · QR and barcodes** — Detect and copy the encoded value. Show the destination before opening a link.
- [ ] **M08 · Next · Photos and artwork** — Preserve color and texture. Skip aggressive whitening and unnecessary text recognition.
- [ ] **M09 · Explore · Long receipts** — Stitch overlapping captures, warn on missing rows and retain the individual images.
- [ ] **M10 · Explore · Bulk separation** — Detect separator sheets or QR markers to divide a packet, then ask the user to approve the boundaries.
- [ ] **M11 · Explore · Study aids** — Turn selected passages into flashcards with source page links and editable answers.

## Privacy and user control

- [ ] **D01 · First · Local processing** — Capture, OCR, search, convert and export without network or account. Test with airplane mode on.
- [ ] **D02 · First · Data boundaries** — Keep scans and indexes in protected app storage. Avoid document text, filenames and images in logs. Clean abandoned temporary copies.
- [ ] **D03 · Launch · Permissions** — Ask for camera or photo access at the point of use. Explain limited access and let the user continue with other sources.
- [ ] **D04 · Launch · App lock** — Optional Face ID or device passcode on return, configurable timeout and obscured app-switcher previews.
- [ ] **D05 · Launch · Metadata** — Omit source GPS and device metadata from new exports by default. Explain the limits of passing through existing PDFs.
- [ ] **D06 · Launch · Deletion** — Purge originals, OCR, index entries, previews, versions and temporary files when permanently deleted. Clarify that exported copies remain.
- [ ] **D07 · Next · Password-protected PDF** — Use supported platform protection for new exports and verify that a second reader prompts correctly.
- [ ] **D08 · Next · Permanent redaction** — Create a new sanitized copy. Ensure hidden text, annotations, attachments, old revisions and thumbnails cannot reveal the removed area.
- [ ] **D09 · Next · Sensitive information review** — Suggest possible account numbers and addresses for manual confirmation. Never claim automatic detection catches everything.
- [ ] **D10 · Next · Private folders** — Separate locked documents from normal previews, search results, widgets and recent activity.
- [ ] **D11 · Explore · Temporary session** — Offer a one-time export without intentionally archiving the original. Explain recipient and backup limitations.

## iPhone controls and appearance

- [ ] **A01 · First · Bottom tab bar** — Use Library, Tools and Settings with native Liquid Glass selection. Keep each tab’s place. Scan opens a task above the tabs.
- [ ] **A02 · First · Appearance card** — Show Crease over two offset theme swatches, current theme and chevron. Make the entire row tappable.
- [ ] **A03 · First · Live preview** — Tap the document illustration to open Theme. Changing appearance updates the sample and preserves open work.
- [ ] **A04 · First · Seven sizes** — Start at Ultra compact. Support Extra compact, Compact, Small, Medium, Large and Largest via a stepped slider above the bottom tab bar and two A buttons.
- [ ] **A05 · First · Reset and remember** — Reset to Ultra compact at the minimum stop. Persist the choice. Missing or invalid stored size falls back to Ultra compact.
- [ ] **A06 · First · Glass and Solid** — Default to Liquid Glass. Offer Solid for app surfaces. Keep paper and OCR text opaque, including in dark mode.
- [ ] **A07 · First · Native confirmations** — Discard with a clear consequence, destructive action and Cancel. Cancel keeps all pages and edits.
- [ ] **A08 · First · Crease only** — Show the approved mark across the app, theme preview and Home Screen. Changing a theme never changes the app icon.
- [ ] **A09 · Launch · Nine themes** — Porcelain, Glacier, Afterhours, Ion, Ember, Bloom, Blueprint, Titanium and Sand. Check light and dark palettes.
- [ ] **A10 · Launch · Accessibility** — Test VoiceOver reading order, adjustable values, larger text, contrast, reduced motion and transparency. Keep controls at least 44 pt high.
- [ ] **A11 · Launch · Haptics** — Give distinct, optional feedback for capture, retake and completion. Always include a visible equivalent.
- [ ] **A12 · Launch · Settings** — Keep capture defaults, language, export presets, storage, privacy and help easy to find. Keep version and credits in About Pagefin. Offer separate opt-in Diagnostics with a bounded local log and explicit copy, share and erase actions.
- [ ] **A13 · Next · Localization** — Translate labels, dates and names. Check long strings, right-to-left reading and mixed-script filenames.

## Shortcuts, automation and services

- [ ] **W01 · Next · Action Button and Shortcuts** — Expose Scan Document and Scan to Text through App Intents, respecting lock and permission prompts.
- [ ] **W02 · Next · Widgets and Control Center** — Start a new scan quickly without exposing the last document.
- [ ] **W03 · Next · Workflows** — Save a sequence such as scan receipt, name it by month and merchant, make a small PDF and save to Expenses.
- [ ] **W04 · Next · Batch queue** — Process selected files with pause, cancel, progress and individual retries. Keep completed work.
- [ ] **W05 · Next · Reminders** — Offer a due-date reminder from a reviewed invoice with an editable title and date.
- [ ] **W06 · Explore · Connected folders** — Evaluate direct Drive, Dropbox, OneDrive, WebDAV or SMB destinations when Files does not cover the workflow.
- [ ] **W07 · Explore · Collaboration** — Consider shared folders, access roles and activity history only with explicit enrollment, revocation and recovery.

## Reliability and release

- [ ] **Q01 · First · Save safely** — Simulate storage exhaustion, interruption, canceled sharing and an OCR error. Preserve the last good document.
- [ ] **Q02 · Launch · Large documents** — Check a 50-page packet on the lowest supported iPhone. Record peak memory, time and legibility. Cancel and resume without loss.
- [ ] **Q03 · Launch · Real-world test set** — Test skew, glare, faded receipts, mixed PDFs, tables, signatures, colored paper and missing corners with synthetic or consented samples.
- [ ] **Q04 · Launch · No surprise charges** — Decide pricing separately. Explain any future limit before capture. Keep existing local files accessible.
- [ ] **Q05 · Launch · Device testing** — Check small and large iPhones, rotation, incoming calls, lock and unlock, offline startup and recovery after relaunch.
- [ ] **Q06 · Launch · Help and privacy** — Explain where scans live, what leaves the device and how to recover drafts. Offer feedback with no documents attached by default.
