# Pagefin interaction guide

[Appearance study](../design/appearance.png) · [Scan study](../design/scanning.png) · [Interactive walkthrough](../design/preview.html) · [Three-page demonstration](../design/quick-scan.mp4)

The walkthrough uses fictional documents and a simulated camera. Download and open the self-contained HTML file in a browser. Its glass, dialogs and device frame approximate the intent. In production, let iOS draw its controls and system prompts.

The [native screens](../design/native/tabs.png) show the current SwiftUI app. The prototype includes proposed features beyond the developer build. The guided camera uses AVFoundation and keeps the thumbnail strip visible while scanning. The optional VisionKit camera hands the whole batch to Pagefin when it closes.

## Follow the studio’s iPhone patterns

| Existing work | Pagefin decision |
| --- | --- |
| [Elsepin root tabs](https://github.com/N3moStudio/Elsepin/blob/main/Elsepin/Features/Map/RootView.swift) and [Setline app](https://github.com/N3moStudio/Setline/blob/main/Sources/App/SetlineApp.swift) | Native floating bottom selection with each tab’s own navigation history. Keep the tab bar visible at the roots. |
| [Elsepin settings](https://github.com/N3moStudio/Elsepin/blob/main/Elsepin/Features/Settings/SettingsView.swift) and [Appearance](https://github.com/N3moStudio/Elsepin/blob/main/Elsepin/Features/Settings/AppearanceSettingsView.swift) | Preserve the two angled swatches behind the active icon, live preview, theme button, segmented surfaces, size value, stepped slider and A buttons. Use a document sample in place of map content. |
| [Elsepin palettes](https://github.com/N3moStudio/Elsepin/blob/main/Shared/ElsepinAppearance.swift), [size policy](https://github.com/N3moStudio/Elsepin/blob/main/Shared/AppearancePolicy.swift) and [dynamic sizing](https://github.com/N3moStudio/Elsepin/blob/main/Elsepin/Support/AppearancePresentation.swift) | Use the same nine palette names, light/dark colors, size order and first-launch behavior. Pagefin labels the fifth step Medium and resets to Ultra compact. Maintain independent Pagefin defaults. |
| [Pearl’s theme grid](https://github.com/N3moStudio/Pearl/blob/main/App/Views/AppearanceView.swift) and [Tendelm’s settings](https://github.com/N3moStudio/Kept/blob/personal/Tendelm/Views/Settings/AppearanceView.swift) | Show each theme’s name and two swatches. Use a checkmark in addition to color. Offer system, light and dark choices for the native app. |
| [Pearl’s removal flow](https://github.com/N3moStudio/Pearl/blob/main/App/Views/QueueView.swift) and [Setline’s discard alert](https://github.com/N3moStudio/Setline/blob/main/Sources/App/WorkoutSheet.swift) | Use the platform confirmation styles and specific verbs. State what will be lost. |
| [Elsepin speed slider](https://github.com/N3moStudio/Elsepin/blob/main/Elsepin/Features/Routes/SpeedSlider.swift) | During a drag, never reposition a held thumb from delayed model updates. Read out the value to VoiceOver and allow adjustment without dragging. |

The palette values and interaction references come from N3moStudio’s existing apps. The study contains original Pagefin markup and sample artwork. No map-specific settings or additional Home Screen icons are part of Pagefin.

## Navigation

**Library** opens with Import beside its title, then search and recent thumbnails. Place a circular 60 pt button at the lower right, 14 pt above the full-width floating tab bar. Center a 28 pt scan icon inside it. Keep “Scan” as the accessibility label. Reserve enough bottom padding that the final row can scroll above it. Hide Scan on deeper screens. With an empty library, offer the two actions and one sentence explaining on-device processing. Tapping a document restores the last viewed page. Search covers titles and recognized text.

Use [the same Scan position](../design/scan-options.png) on Library, Tools and Settings. Returning from an empty capture restores the tab where it started. The button stays hidden on deeper screens, including Appearance and About Pagefin.

**Tools** includes Compress PDF, Convert to Word, Extract text, Export images, Tables to Excel and Handwriting. After choosing a tool, pick a PDF or image from Files, one or more images from Photos, or a saved scan from the searchable Library. Let people finish a one-off task without adding the original to Library. Keep **Import** in Library for people who want to save the source. Hide unavailable tools in production.

**From an open document**, tap the grid icon labeled “Document tools”. Show the title and page count above the tools and skip source selection. Use the current page order and corrected text. Back returns to the open document. Always work on a copy.

**Compress PDF** compares the original and estimated output size as the quality slider moves. In the native app, render a copy, show its measured size and let the user share or save it. The walkthrough uses illustrative estimates. Its local picker only uses file metadata for the current session and never sends the file anywhere.

**Settings** opens with Appearance. Finish with a single [About Pagefin row](../design/about.png) showing the current build and a disclosure chevron. Keep the Crease icon and studio credit inside the details screen. Keep one navigation stack per tab.

**Copy diagnostics** copies only the fields shown in About. The walkthrough labels its own revision as Preview 7. It shows the frame dimensions, runtime and active display preferences. For the iPhone build, use the actual app version and build number, distribution channel, iOS version, device model and display preferences. Omit document names, paths, images, recognized text, identifiers and raw logs. Show confirmation after the copy succeeds. If the clipboard is unavailable in the walkthrough, select the same text for manual copying. Nothing is sent automatically.

Use a SwiftUI `TabView` and let the system move the selected pill. Give the camera and focused review a full-screen presentation. A sheet presents export choices, with the filename and current selection kept visible. Use system share and file pickers for the final handoff. [Apple’s SwiftUI navigation guidance](https://developer.apple.com/videos/play/wwdc2025/323/)

## One-handed multipage scanning

1. **Start.** One tap on Scan opens the camera. Frame a page, keep the shutter centered, and leave Review disabled until the first capture. No page-count setup.
2. **Keep scanning.** After every shot, increment the captured count, append a numbered thumbnail and keep the next page framed. For example, after three captures the live preview says “Page 4” while the header says “3 pages captured”. Show the latest thumbnails automatically and let earlier pages scroll back into view.
3. **Inspect.** Tap Review at bottom right or tap a thumbnail. Swipe through the stack, or use Previous and Next. A warning badge follows the affected page if its position changes. Tap View to inspect it, then Keep or Retake. Canceling a retake leaves the document unchanged.
4. **Edit.** Add returns to capture and appends to the same set. Hold a thumbnail in either Capture or Review to move it. Arrange retains arrow controls and removal with undo. Keep source, OCR and warnings together. Preserve the selected page when undoing a removal.
5. **Finish.** Tap Share for the entire PDF or Export to adjust size, format and page range. Hold a Library document to share or save a copy directly. Exporting one sheet works without an extra camera step.

### Moving pages in both thumbnail strips

- Tap to inspect. Swipe immediately to scroll. Hold for about a third of a second until the page lifts above the finger. Never make Next or Add draggable.
- Slide left or right. Preview the destination with a numbered label and dashed gap. Shift neighboring thumbnails to make room. Scroll near the edges on long scans.
- Release to insert the sheet at the new position. Follow the current page by identity through the move, even during a retake. Update numbering, warnings and text order together. Camera Undo always removes the newest capture, regardless of its current position.
- Moving far outside the strip, a canceled touch or Escape cancels the move. The walkthrough also accepts Alt + Left or Right on a focused thumbnail. Offer equivalent accessibility actions in the iPhone build.

The illustrated camera is a proposed custom viewfinder. Check the system scanner against this interaction first. If its controls cannot provide the live count, strip and placement, prototype a custom camera before committing to this exact screen.

## Appearance contract

1. **Settings card.** Make the entire row a button with 20 pt padding, a 54 pt Crease preview, two swatches rotated −15° and −7°, title, current value such as “Porcelain · Crease” and a disclosure chevron. At accessibility sizes remove decorative swatches first and let text wrap.
2. **Preview.** Open Appearance with a live sample document, a “Theme · Porcelain” pill and a sample title, type and page count underneath. Use fictional content so private scans never appear in settings. Tap the preview to choose a theme. Follow it with a read-only Crease row.
3. **Themes.** Start with Porcelain. Offer Glacier, Afterhours, Porcelain, Ion, Ember, Bloom, Blueprint, Titanium and Sand. Adapt the grid to one column when needed. Keep the page image, text recognition, crop and Home Screen icon unchanged.
4. **Surfaces.** Start with Liquid Glass and offer Solid. Prefer native tab bars, menus, sliders and sheets. Apply glass only to additional controls that need it. Group nearby custom glass controls in `GlassEffectContainer`. Use opaque app surfaces for Solid or Reduce Transparency. Respect system choices for OS-owned elements. [Apple materials](https://developer.apple.com/design/human-interface-guidelines/materials) · [Custom glass controls](https://developer.apple.com/documentation/SwiftUI/Applying-Liquid-Glass-to-custom-views)
5. **Text & spacing.** Show a live value above a native [stepped slider](https://developer.apple.com/documentation/swiftui/slider/init%28value%3Ain%3Astep%3Aoneditingchanged%3A%29), with an A button on each side. Disable only the unavailable step. Preserve 44 pt tap targets and system accessibility text sizes. Place the size block last, below Display and just above the bottom bar. Keep the minimum at the left end. The Reset button returns to Ultra compact without shifting the track or the A buttons.
6. **Persistence.** Store the theme, material, display and interface size separately under Pagefin keys. Check whether a size value exists before reading its integer. Zero is a valid saved choice. Default missing and invalid entries to zero. Changing display preferences must not recreate a draft, camera session or navigation stack.

| Stored size | Label | Behavior |
| --- | --- | --- |
| 0 | Ultra compact | First launch, reset and invalid preferences. Disable decrease and hide Reset. |
| 1 | Extra compact | Step up from the default. |
| 2 | Compact | Keep this choice after relaunch. |
| 3 | Small | Use normal layout with smaller text. |
| 4 | Medium | Intermediate density between Small and Large. |
| 5 | Large | Increase type and spacing. |
| 6 | Largest | Disable increase. Allow wrapping. |

The scanning controls use the same interaction language. A quality slider shows an estimate while dragging, cancels obsolete estimates and displays the finished byte count after rendering. Use brightness and contrast sliders in Edit. Keep app density independent of export quality.

## Confirmations

| Situation | System component and copy | Outcome |
| --- | --- | --- |
| Close a new two-page draft | Alert asking “Discard this scan?” with “Both pages and your text edits will be lost.” | Cancel keeps the draft and selected page. Discard removes only that draft. Use the actual count for other drafts. |
| Delete a saved document | Confirmation dialog asking “Move this document to Recently Deleted?” | Move to Recently Deleted or Cancel. Offer Undo where possible. |
| Empty Recently Deleted | Alert asking “Permanently delete 4 documents?” with “You can’t undo this.” | Delete Permanently or Cancel. Use the current selection count. |
| Blur or glare | Inline warning on the affected page | Retake or Keep. Let the user proceed. |
| Export failed | Present the recoverable reason and retry options | Keep the draft, chosen format and size. |
| Save succeeded | Brief status in the existing screen | Avoid an extra dismissal step. |

Use SwiftUI `.alert` and [`.confirmationDialog`](https://developer.apple.com/documentation/swiftui/view/confirmationDialog%28_%3AisPresented%3AtitleVisibility%3Aactions%3A%29). Give buttons the appropriate cancel and destructive roles. Let the system place them.

## Device checks

- On each main tab, start Scan, cancel before capturing and verify the same tab returns. Verify that deeper screens keep Scan hidden.
- Change the theme and size. Open About Pagefin and check the displayed and copied settings match. Use a distinctive sample file name and edited transcript to confirm neither enters the report.
- Slide or tap between tabs, come back and verify navigation state. Changing tabs must never initiate a camera permission request.
- Try all seven size stops, endpoint buttons, reset, relaunch and corrupt preferences. Confirm the nine palettes work in light and dark with both surfaces.
- Repeat with VoiceOver, accessibility text, increased contrast, Reduce Motion and [Reduce Transparency](https://developer.apple.com/documentation/swiftui/environmentvalues/accessibilityreducetransparency). No clipped values, unreachable buttons or color-only warnings.
- Move the quality control while a large PDF is being measured. The thumb must stay under the finger and the displayed estimate must belong to the current selection.
- Cancel each destructive flow. Verify page IDs, current page, transcript, crop and selection are identical to their prior state.
