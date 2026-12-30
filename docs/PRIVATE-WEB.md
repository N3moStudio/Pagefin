# Private Web

## Open Private Web

In **Settings → About Pagefin**, tap the lock next to the studio name or hold the Crease icon for a second. Choose a numeric PIN of any length, tap **Next**, then enter it again. A longer PIN is harder to guess. Choose one different from your iPhone passcode. An existing eight-digit PIN still works. There is no forgotten-PIN recovery.

WebKit opens Instagram’s mobile website after you unlock. Sign in on the site itself. The settings panel shows the current site and the account panel marks the active profile. A supported Facebook sign-in page also shows its host at the top. Outside links stay closed. The website determines which features and sign-in challenges are available. Pagefin does not bundle a native Instagram client.

## Move and open the toolbar

Drag the **…** button to an open spot on the page. The position follows the size of the browser and persists across visits. Tap it to expand the toolbar. The **×** collapses the controls. VoiceOver also offers **Move to opposite edge** and **Reset position**.

| Control | Action |
| --- | --- |
| Back and Forward | Move through this profile’s history. A dim arrow means there is no page in that direction. |
| Reload | Refresh the current page. This can discard an unsent draft. |
| Person | Switch accounts, add one, or tap the active account’s **…** to edit it. |
| Sliders | Open Instagram view, jump to the inbox, manage Face ID and PIN, or close Private Web. |
| Home | Go to the feed. When Home is hidden this becomes an inbox button. |

For quicker access to messages, choose **… → Sliders → Instagram view → Open to → Inbox**. This keeps Home available. DMs Only also opens the inbox and restricts other destinations.

**Hold the floating button** until the icon changes, then release to open the inbox. Dragging cancels the shortcut, even if you move back to the starting point. Change the shortcut under **… → Sliders → Hold the menu**. Your choice applies across profiles. VoiceOver lists the shortcut as an action on the button.

You can also choose **Choose account**, **Previous account**, **Instagram view** or **Close private web**. Previous account switches between the last two profiles used during this visit. It opens the picker until you have visited a second account. Switching accounts closes the current page and can discard a draft.

## Video in messages

**Keep chat open** is on by default. From a DM thread, tap a same-site link to a single post or Reel. Pagefin opens the selected link, including the carousel position, in a viewer using that profile. Chat audio pauses while the viewer is open.

* Tap **1×** to choose 0.75×, 1×, 1.25×, 1.5× or 2× for supported videos in this viewer. Each new viewer starts at 1×.
* Tap **Reopen original post** (the circular arrow) if you have moved to another clip. If a post stalls for six seconds before it opens, you can retry or go back to the chat.
* Tap **Back to chat** to close the viewer. Pagefin keeps the conversation open underneath without copying the draft or saving a chat history. Instagram can still refresh the page and iOS can reclaim memory. Leaving Private Web closes both pages.

Turn off **… → Sliders → Instagram view → Keep chat open** for ordinary page navigation. DMs Only blocks shared posts and Reels. Hiding Reels still applies to shared links.

For inline video, Pagefin asks WebKit to play in place and pauses the previous clip when another starts. Instagram controls directly uploaded videos, previews without links, expiring media and playback availability. Pagefin does not collect a message list or video file URLs.

On WebKit versions with navigation events, the display filters stop watching document changes while you read messages or watch Stories. On older versions they still check for route changes. Pagefin uses the current account’s WebKit history and cache. Opening an account never preloads another account’s messages.

## Choose Face ID or PIN

Private Web starts with **PIN only**, including after an upgrade. Face ID applies to all Private Web profiles on this iPhone. It leaves scanning, file passwords and saved signature access unchanged.

1. Unlock Private Web and tap **… → Sliders → Face ID & PIN**. If you paused the PIN, turn it back on first.
2. Choose **Duration** for hours and minutes, **Date & time** for an end date, or **Manual** to keep Face ID first until you switch it off. Duration starts at one hour.
3. Tap **Enable Face ID**, confirm your current Pagefin PIN and complete the system Face ID check. Finish any web draft first, since this reloads your start page.
4. On the next visit, use Face ID or tap **Use PIN** to type your Pagefin PIN. From the keypad you can retry Face ID. To stop using it early, choose **… → Sliders → Face ID & PIN → Use PIN only**.

The timer sets which prompt comes first. You still authenticate on every visit. When time runs out, the next unlock uses the PIN, even if the timer ended during a Face ID check. An open session stays open until you leave it. Replacing the PIN, starting a PIN pause or detecting a changed Face ID enrollment turns the preference off. Keep your PIN even if you usually use Face ID. You need it to change your PIN or extend the schedule.

Pagefin uses Apple's biometric authentication prompt. It stores an app-specific enrollment state and your timing preference in this device's Keychain. It does not collect a face image. If Face ID is unavailable, use your PIN. Repeated incorrect PINs can temporarily block both methods.

## Choose what you see

Choose **… → Sliders → Instagram view**. Each account keeps its own settings. **Done** updates display filters on the current page when it is still allowed. Choosing a mode that excludes the page opens the new start page. Finish any draft before changing accounts or switching away from a page. If a page fails to load, use **Retry** next to the message.

| Choice | What changes |
| --- | --- |
| Light | Leave the usual sections visible. |
| Calm | Hide Reels, suggested posts and the Explore grid. |
| Minimal | Hide all six distractions, including Home, Stories and counts. Start in the inbox. |
| Custom | Set each of those six switches yourself. |
| DMs Only | Start in the inbox and restrict navigation to messages and sign-in. Switch it off to restore your choices. |
| Open to | Start in Home or Inbox while keeping both available. Hiding Home always starts in Inbox. |
| Keep chat open | Open supported post and Reel links above the conversation. |
| Grayscale | Show the website in shades of gray. |

These are optional display filters within Pagefin. They do not change the installed Instagram app or your Instagram account settings. Some site updates, languages and layouts may display items the filters miss. Suggested posts and counts rely partly on English interface labels. The filters do not stop the website from downloading hidden items. If a page or sign-in stops working, switch off DMs Only, select Light and try again.

## Switch accounts

Use **Add account** for a separate persistent WebKit profile. Choose an account in **… → Person** to switch. Pagefin remembers the last one you selected. Tap **…** beside the selected account to give a profile a local name such as Work. Leave the name blank to restore its number. Profile editing is unavailable during a PIN pause.

* **Clear sign-in** disconnects the old local web session and returns to Library. The account slot keeps its name and display settings.
* **Remove account** also removes those settings and the slot. This is available when more than one profile exists. Neither operation deletes the Instagram account itself.

Pagefin retires the old store identifier before asking WebKit to delete its data. If WebKit is busy or iOS interrupts removal, Pagefin retries on the next Private Web visit. Other profiles keep their own website data.

## PIN and leaving the app

**Change PIN** sets a new PIN for this private space. **Pause PIN** offers hours and minutes, a specific local date and time, or a manual pause. Confirm the pause with your current PIN. **Anyone using your unlocked phone can open every profile during a pause.** The menu changes to an open lock. Choose **Turn PIN On** to end a pause early. This closes Private Web. PIN changes are disabled during a pause.

Choose **… → Sliders → Close private web**, swipe home or open the app switcher to return to Library. Interruptions that make the app inactive close an open browser even during a PIN pause. A timed pause also closes the active view when it expires. WebKit may keep you signed in between visits. An unfinished post or challenge may need to be restarted. **Hide app preview** under Appearance controls the whole app’s switcher cover. Turning it off leaves Private Web’s separate relock behavior intact.

The PIN gates access through Pagefin. It does not encrypt website content or hide activity from the site, network, iOS or a screen recording. A device-only Keychain record keeps a salted verifier, PIN length, failed-attempt counter, optional pause, random profile identifiers and view choices. Attempts are delayed after five consecutive failures. These settings and website data stay out of scan backups, OCR, search and diagnostics. Opening the scanner does not load the website.

## Verification and review

The source and these instructions are public. Disclose Private Web in any listing and include entry points and setup steps in App Review notes. Check service terms and permissions before distribution.

Open the [offline demo](../design/private-web-demo.html) from a downloaded copy of the source with the adjacent `shared-posts` folder. It uses sample messages and two original clips. Type a draft, play either clip, change the speed and return. It runs independently of the iPhone app and needs no sign-in.

The GitHub Actions **private-web** suite covers the keypad, settings, account separation, holding the button, returning to a draft and going to Library on focus loss with local HTML and synthetic cookies. The full suite runs on main. With Swift, Node, Playwright and H.264 playback installed, run `node scripts/test-instagram-view.cjs` for offline browser checks. The script compiles the app’s scripts, intercepts page requests and plays two MP4s in WebKit and Chromium. It checks which video pauses and which one changes speed.

On a physical iPhone, enter a sample draft and open two different shared clips in the same thread. Match the first frame to each preview and use **Back to chat** between clips. Check your draft and scroll position after each return. Repeat with two directly uploaded videos, then test switching profiles and backgrounding the app during playback. Verify that audio stops and Library appears on backgrounding. Check both Light and your usual filters.

A simulator cannot confirm live account login, two-factor challenges, playback, service changes or the exact app-switcher thumbnail on a physical phone. Keep personal accounts, recordings and sign-in details out of tests.

## Build 13 simulator screens

The [iPhone 17 test](https://github.com/N3moStudio/Pagefin/actions/runs/52410025591) used an isolated Keychain record and local pages. It simulated enrollment, cancellation and a successful retry. It then turned off Face ID and checked that the PIN still opened the same profile. The release app uses iOS authentication. Confirm the system prompt, a match, cancellation and a return from the app switcher on an iPhone before relying on Face ID.

<p>
  <img src="../design/native/build13/duration.png" width="220" alt="Choose a duration, date and time or manual end for Face ID">
  <img src="../design/native/build13/retry.jpg" width="220" alt="Pagefin PIN keypad with a Face ID retry button after cancellation">
  <img src="../design/native/build13/pin.jpg" width="220" alt="PIN-only keypad after switching off Face ID">
</p>

## Build 11 simulator screens

The [iPhone 17 checks](https://github.com/N3moStudio/Pagefin/actions/runs/52253539367) tested six-digit setup, account switching, inbox selection, manual pause, relocking and returning to Library. The web content used a local sample. No Instagram account was signed in.

![Calm and DMs Only in Instagram view](../design/native/instagram-views.png)

![Create PIN, duration, date and time, and manual pause](../design/native/pin-options.png)

## Build 10 reference screens

The [build 10 feature run](https://github.com/N3moStudio/Pagefin/actions/runs/52179227026) compiled the Release target with Xcode 26.6. Four tests and one UI walkthrough passed. The walkthrough opened the browser with both the lock and the icon, entered a test PIN, switched profiles and returned to Library after Home. Separate tests checked Keychain persistence, cookie isolation, navigation rules and immediate hiding on deactivation. The screenshots below show the blank PIN prompt and the screen after returning to Pagefin.

<img src="../design/native/private-pin.png" width="250" alt="Pagefin PIN prompt with circular glass number keys"> <img src="../design/native/return-to-library.png" width="250" alt="Library after returning to the app">
