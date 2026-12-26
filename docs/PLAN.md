# Pagefin for iPhone

Start with one test. A customer has two minutes at a rental counter to scan a two-page agreement. They need to send a readable PDF, paste the reference number into a message and edit a copy in Word later. The paper goes back to the owner.

Pagefin succeeds when the customer can do all three things offline, knows if page two needs another shot and can find the file again next month. Sending through an online service can wait until the connection returns.

## Decisions

| Confirmed | Proposed for the first build |
| --- | --- |
| Pagefin, private N3moStudio repository, iPhone only | Native SwiftUI, Xcode 26, Swift 5 language mode and iOS 26 for Liquid Glass |
| Crease only, Elsepin’s Appearance card, sizes and themes | Porcelain as the starting theme, follow system light and dark by default |
| Liquid Glass navigation, sliders and Apple confirmation prompts. The scan icon floats above the lower-right end of the bar on all three main tabs. | Import sits beside the Library title. Keep build details in the About Pagefin row in Settings. |
| Text recognition, conversion and broad sharing | On-device recognition starting with printed English, editable DOCX, TXT, PDF, Files and the iOS share sheet |
| Full premium feature roadmap | Local storage first. No required login, watermark, subscription or cloud service in the first build |

The working name is chosen. App Store availability, commercial name clearance, pricing, distribution and final deployment target remain open. If earlier iOS support matters, measure the extra testing and add standard system controls where glass is unavailable.

## First build and acceptance checks

| Order | Work | Demonstration required |
| --- | --- | --- |
| 1. Prove export | Start with two synthetic page images. Build OCR, TXT, DOCX and searchable PDF before polishing the camera. | Search for MS-2604 in another PDF reader with recognition disabled. Copy it once. Open the DOCX in Word and Pages, change a paragraph and save it. |
| 2. Make a safe draft | Give documents and pages stable IDs. Write accepted source pages, thumbnails, edits and transcript separately. | Kill and reopen after accepting two pages. Rotate, reorder, retake and undo without mismatching text or changing an imported original. |
| 3. Capture real paper | Present the system scanner. Support Photos and Files. Start with post-capture checks. | In airplane mode, capture a sharp page and a blurred page. Replace only page two. Handle denied camera permission with import. |
| 4. Build the iPhone shell | Connect the library, text editor, search, settings and export sheet. Follow the [interaction specification](INTERFACE.md). | Change a theme, size and surface. Cancel a discard prompt. Return to the same document with changes intact. |
| 5. Share a finished copy | Write a typed temporary file. Offer Files, compatible share destinations and Copy Text. | Open the received attachment. Verify name, pages, type, size, search and selection. Cancellation leaves the draft usable. |

The [automated suite](TESTING.md) exercises parts of all five rows. The remaining on-device checks still count toward **First**. **Launch** adds daily editing, real import and sharing edge cases, accessibility, organization and privacy tests. Specialist modes and ongoing service costs wait for evidence from actual use. See the [full backlog](../FEATURES.md).

## Everyday improvements

The native build includes these workflows. Accepted pages autosave as drafts, and the first recognized heading and date provide an editable filename suggestion. Use these cases for testing.

| When this happens | Try this behavior |
| --- | --- |
| A page was left on the desk after saving | Hold Scan and choose **Add to last scan**. Append a page to the existing library record and save it under the same title. Offer the same action from the document menu. |
| A long packet jumps from printed page 3 to page 5 | Flag the possible gap in Review. Offer **Insert here** and **Ignore**. Only suggest a gap when numbering is consistent. Never reorder automatically. |
| An upload form has a 2 MB limit | Choose **2 MB**, prepare the copy and pinch to zoom in **Inspect PDF**. Show the measured size and offer a smaller page range if the file cannot fit. |
| A second shot might be worse than the first | Compare both versions at the same zoom and keep either. Undo restores the earlier page image and transcript during the same editing session. |

## What each export means

| User chooses | Result | Boundary to explain |
| --- | --- | --- |
| Copy text / TXT | Editable recognized characters, with corrections and page order | Formatting, handwriting and tables can be imperfect. |
| Searchable PDF | The visible scan plus an embedded text layer with page coordinates | The first build embeds machine OCR. Until corrected-layer support passes T09, tell the user that transcript corrections apply to text and Word only. |
| Word (.docx) | Real editable paragraphs with explicit page breaks | Text reflows. Rebuilding complex layouts and tables is separate work. |
| Image PDF or JPEG/PNG | Page appearance at the chosen image quality | No selectable text is promised. State which pages will export. |
| Excel / CSV | Reviewed rows and cells from tables or receipts, planned later | Ask for human review before exporting totals and dates. |

**Share out.** Prepare the file, identify its type, show its actual size and present the native sheet. The receiving app decides which formats it accepts. Offer Save to Files and Copy Text when a preferred app is missing. A completed handoff is different from confirmed delivery.

**Share in.** Include a share extension for PDFs and images at launch. Stage a protected copy in an App Group, finish the extension promptly, then let Pagefin validate and import that copy. Avoid memory-intensive OCR in the extension.

## Architecture and important tradeoffs

1. **Capture.** Wrap [VisionKit’s document camera](https://developer.apple.com/documentation/visionkit/vndocumentcameraviewcontroller) in a full-screen presentation. The system provides the camera interface and returns page images on completion. Treat the accepted image as the earliest available original. Pagefin can recover pages after they arrive. Test interruptions inside the system camera separately. The [multipage design](INTERFACE.md#one-handed-multipage-scanning) calls for a live strip with press-and-hold reordering, a running count and in-camera undo. If the system UI cannot supply them, use an AVFoundation prototype to evaluate those controls, per-shot persistence and edge detection on hardware.
2. **Page processing.** Import images in order. Normalize orientation before [Core Image perspective correction](https://developer.apple.com/documentation/coreimage/ciperspectivecorrection). Store edits as parameters over a stable source. Inspect a lower-resolution version for blur and clipping. Keep a manual override. Avoid applying perspective correction twice.
3. **Recognition.** Run [Vision text recognition](https://developer.apple.com/documentation/vision/recognizing-text-in-images) locally on the final oriented image. Store normalized bounds, confidence, page revision, recognized strings and user corrections. Reprocess changed pages only. A retake invalidates old OCR. Offer a comparison if a reprocess would erase a correction.
4. **PDF.** Inspect existing text page by page. Keep born-digital originals intact and preserve existing text where possible. Test [PDFKit’s saved OCR option](https://developer.apple.com/documentation/pdfkit/pdfdocumentwriteoption/savetextfromocroption) and independently inspect output. A viewer may recognize a bitmap on demand, which can hide export bugs. If alignment or corrected text requires explicit positioning, draw one text layer using the final page transform and Core Graphics. Never combine the two OCR strategies on a single page. [Apple’s PDFKit session](https://developer.apple.com/videos/play/wwdc2022/10089/)
5. **Word.** The first build writes three fixed, uncompressed ZIP entries with escaped WordprocessingML to create an Office Open XML package with document relationships, paragraphs, runs and page breaks. Confirm recipients can edit it in Word. Treat converted files as new copies. [Microsoft’s document structure reference](https://learn.microsoft.com/en-us/office/open-xml/word/structure-of-a-wordprocessingml-document)
6. **Data.** Keep page files in Application Support and metadata in a local store. A document owns an ordered list of page IDs, title, timestamps, tags and draft state. A page links a source, transforms, thumbnail, quality flags and OCR revision. An export records a snapshot of page IDs, output choices and revision. Write atomically, separate regenerable caches and test file protection and backup behavior.
7. **Sharing.** Use [ShareLink](https://developer.apple.com/documentation/swiftui/sharelink/) or [UIActivityViewController](https://developer.apple.com/documentation/uikit/uiactivityviewcontroller) with a real file URL and type. Keep the file accessible for the handoff, then purge temporary copies after completion or a bounded recovery period. Support cancellation throughout. [Share extension handling](https://developer.apple.com/library/archive/documentation/General/Conceptual/ExtensibilityPG/ExtensionScenarios.html)
8. **Performance.** Process a bounded number of pages at a time off the main actor. Persist each finished page and discard full-size buffers as soon as possible. Reject stale background results based on revision. Keep UIKit, navigation state, alerts and progress on the main actor. Measure on the oldest supported device before setting speed or memory targets.

## Release tests

- **Text integrity.** Use a two-page fixture with names, a booking code, punctuation, accents, prices and a deliberately rotated page. Check extraction and word positions independently after crop, rotate, reorder, retake and export. Verify existing PDF text is neither lost nor doubled.
- **Sharing.** Try Files, AirDrop, Mail and an installed app that accepts DOCX. Check the resulting file opens. Test unavailable providers, failed writes, canceled sharing and a 2 MB request that cannot be met at legible quality.
- **Capture.** Include glossy paper, faint receipts, shadows, skew, colored stamps and small print. Record missed warnings and false alarms. Keep the original copy and allow the user to ignore warnings.
- **Recovery.** Test low storage, interrupted exports, locking during OCR, termination after import and recovery with no network. Inspect Recently Deleted, caches and index cleanup.
- **Privacy.** Use synthetic or consented samples. If permanent redaction ships, rebuild a sanitized output and inspect extracted text, rendered pages, metadata, attachments and thumbnails. A painted rectangle alone fails the test.
- **Appearance.** Follow the [iPhone control checks](INTERFACE.md). Test the smallest supported phone and a Max model, with VoiceOver and accessibility text sizes.
- **Packaging.** A Mac with compatible Xcode is required to build, sign and inspect the app. Use an iPhone for camera, real material rendering, haptics and receiving-app checks. Simulator fixtures can cover the other flows. No signing credentials belong in the repository.

## Skills for the build

Use **SwiftUI UI Patterns** for navigation and state, **SwiftUI Liquid Glass** for native controls, **iOS Simulator Browser** and **iOS Debugger Agent** for the first runnable UI, then **SwiftUI Performance Audit** and **iOS Memgraph Leaks** for long batches. Use **iOS App Intents** when adding Shortcuts. The PDF file skill can help inspect exported fixtures. The app itself uses native frameworks.
