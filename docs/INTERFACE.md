# Pagefin interaction guide

[Appearance study](../design/appearance.png) · [Scan study](../design/scanning.png) · [Interactive walkthrough](../design/preview.html)

The walkthrough uses fictional documents and a simulated camera. Download and open the self-contained HTML file in a browser. Its glass, dialogs and device frame approximate the intent. In production, let iOS draw its controls and system prompts.

## Follow the studio’s iPhone patterns

| Existing work | Pagefin decision |
| --- | --- |
| [Elsepin root tabs](https://github.com/N3moStudio/Elsepin/blob/main/Elsepin/Features/Map/RootView.swift) and [Setline app](https://github.com/N3moStudio/Setline/blob/main/Sources/App/SetlineApp.swift) | Native floating bottom selection with each tab’s own navigation history. Keep the tab bar visible at the roots. |
| [Elsepin settings](https://github.com/N3moStudio/Elsepin/blob/main/Elsepin/Features/Settings/SettingsView.swift) and [Appearance](https://github.com/N3moStudio/Elsepin/blob/main/Elsepin/Features/Settings/AppearanceSettingsView.swift) | Preserve the two angled swatches behind the active icon, live preview, theme button, segmented surfaces, size value, stepped slider and A buttons. Use a document sample in place of map content. |
| [Elsepin palettes](https://github.com/N3moStudio/Elsepin/blob/main/Shared/ElsepinAppearance.swift), [size policy](https://github.com/N3moStudio/Elsepin/blob/main/Shared/AppearancePolicy.swift) and [dynamic sizing](https://github.com/N3moStudio/Elsepin/blob/main/Elsepin/Support/AppearancePresentation.swift) | Use the same nine palette names, light/dark colors, size order and first-launch behavior. Maintain independent Pagefin defaults. |
| [Pearl’s theme grid](https://github.com/N3moStudio/Pearl/blob/main/App/Views/AppearanceView.swift) and [Tendelm’s settings](https://github.com/N3moStudio/Kept/blob/personal/Tendelm/Views/Settings/AppearanceView.swift) | Show each theme’s name and two swatches. Use a checkmark in addition to color. Offer system, light and dark choices for the native app. |
| [Pearl’s removal flow](https://github.com/N3moStudio/Pearl/blob/main/App/Views/QueueView.swift) and [Setline’s discard alert](https://github.com/N3moStudio/Setline/blob/main/Sources/App/WorkoutSheet.swift) | Use the platform confirmation styles and specific verbs. State what will be lost. |
| [Elsepin speed slider](https://github.com/N3moStudio/Elsepin/blob/main/Elsepin/Features/Routes/SpeedSlider.swift) | During a drag, never reposition a held thumb from delayed model updates. Read out the value to VoiceOver and allow adjustment without dragging. |

The palette values and interaction references come from N3moStudio’s existing apps. The study contains original Pagefin markup and sample artwork. No map-specific settings or additional Home Screen icons are part of Pagefin.

## Navigation

**Library** opens to a large title, search, Scan, Import and recent thumbnails. With an empty library, offer the two actions and one sentence explaining on-device processing. Tapping a document restores the last viewed page. Search covers titles and recognized text.

**Tools** starts a task such as Extract text, Convert to Word, Compress or Merge. Pick a source only after choosing the task. Hide unavailable tools in production.

**Settings** opens with Appearance, followed by capture, recognition, export, privacy, storage, help and credits. Keep one navigation stack per tab.

Use a SwiftUI `TabView` and let the system move the selected pill. Give the camera and focused review a full-screen presentation. A sheet presents export choices, with the filename and current selection kept visible. Use system share and file pickers for the final handoff. [Apple’s SwiftUI navigation guidance](https://developer.apple.com/videos/play/wwdc2025/323/)

## Appearance contract

1. **Settings card.** Make the entire row a button with 20 pt padding, a 54 pt Crease preview, two swatches rotated −15° and −7°, title, current value such as “Porcelain · Crease” and a disclosure chevron. At accessibility sizes remove decorative swatches first and let text wrap.
2. **Preview.** Open Appearance with a live sample document, a “Theme · Porcelain” pill and a sample title, type and page count underneath. Use fictional content so private scans never appear in settings. Tap the preview to choose a theme. Follow it with a read-only Crease row.
3. **Themes.** Start with Porcelain. Offer Glacier, Afterhours, Porcelain, Ion, Ember, Bloom, Blueprint, Titanium and Sand. Adapt the grid to one column when needed. Keep the page image, text recognition, crop and Home Screen icon unchanged.
4. **Surfaces.** Start with Liquid Glass and offer Solid. Prefer native tab bars, menus, sliders and sheets. Apply glass only to additional controls that need it. Group nearby custom glass controls in `GlassEffectContainer`. Use opaque app surfaces for Solid or Reduce Transparency. Respect system choices for OS-owned elements. [Apple materials](https://developer.apple.com/design/human-interface-guidelines/materials) · [Custom glass controls](https://developer.apple.com/documentation/SwiftUI/Applying-Liquid-Glass-to-custom-views)
5. **Text & spacing.** Show a live value above a native [stepped slider](https://developer.apple.com/documentation/swiftui/slider/init%28value%3Ain%3Astep%3Aoneditingchanged%3A%29), with an A button on each side. Disable only the unavailable step. Preserve 44 pt tap targets and system accessibility text sizes. Put the controls within thumb reach.
6. **Persistence.** Store the theme, material, display and interface size separately under Pagefin keys. Check whether a size value exists before reading its integer. Zero is a valid saved choice. Default missing and invalid entries to −2. Changing display preferences must not recreate a draft, camera session or navigation stack.

| Stored size | Label | Behavior |
| --- | --- | --- |
| −2 | Ultra compact | First launch and invalid preferences. Disable decrease. |
| −1 | Extra compact | Step up from the default. |
| 0 | Compact | Keep this choice after relaunch. |
| 1 | Small | Use normal layout with smaller text. |
| 2 | Standard | Explicit reset destination. Hide Reset to Standard here. |
| 3 | Large | Increase type and spacing. |
| 4 | Largest | Disable increase. Allow wrapping. |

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

- Slide or tap between tabs, come back and verify navigation state. Changing tabs must never initiate a camera permission request.
- Try all seven size stops, endpoint buttons, reset, relaunch and corrupt preferences. Confirm the nine palettes work in light and dark with both surfaces.
- Repeat with VoiceOver, accessibility text, increased contrast, Reduce Motion and [Reduce Transparency](https://developer.apple.com/documentation/swiftui/environmentvalues/accessibilityreducetransparency). No clipped values, unreachable buttons or color-only warnings.
- Move the quality control while a large PDF is being measured. The thumb must stay under the finger and the displayed estimate must belong to the current selection.
- Cancel each destructive flow. Verify page IDs, current page, transcript, crop and selection are identical to their prior state.
