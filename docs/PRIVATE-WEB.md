# Private Web · build 11

## Open Private Web

In **Settings → About Pagefin**, tap the lock next to the studio name or hold the Crease icon for a second. Choose a numeric PIN of any length, tap **Next**, then enter it again. A longer PIN is harder to guess. Choose one different from your iPhone passcode. An existing eight-digit PIN still works. There is no forgotten-PIN recovery.

WebKit opens Instagram’s mobile website after you unlock. Sign in on the site itself. The floating menu shows the current site and account. A supported Facebook sign-in page also shows its host at the top. Outside links stay closed. The website determines which features and sign-in challenges are available. Pagefin does not bundle a native Instagram client.

## Choose what you see

Open the floating **…** menu and choose **Instagram view**. Each account keeps its own settings. **Done** reopens your start page if you made changes, so finish any draft first.

| Choice | What changes |
| --- | --- |
| Light | Leave the usual sections visible. |
| Calm | Hide Reels, suggested posts and the Explore grid. |
| Minimal | Hide all six distractions, including Home, Stories and counts. Start in the inbox. |
| Custom | Set each of those six switches yourself. |
| DMs Only | Start in the inbox and restrict navigation to messages and sign-in. Switch it off to restore your choices. |
| Open to | Start in Home or Inbox while keeping both available. Hiding Home always starts in Inbox. |
| Grayscale | Show the website in shades of gray. |

These are optional display filters within Pagefin. They do not change the installed Instagram app or your Instagram account settings. Some site updates, languages and layouts may display items the filters miss. Suggested posts and counts rely partly on English interface labels. The filters do not stop the website from downloading hidden items. If a page or sign-in stops working, switch off DMs Only, select Light and try again.

## Switch accounts

Use **Add account** for a separate persistent WebKit profile. Choose a numbered account to switch. Pagefin remembers the last profile you selected. **Clear this sign-in** clears that profile’s local website data and returns to Library. The other profiles stay separate.

## PIN and leaving the app

**Change PIN** sets a new PIN for this private space. **Pause PIN** offers hours and minutes, a specific local date and time, or a manual pause. Confirm the pause with your current PIN. **Anyone using your unlocked phone can open every profile during a pause.** The menu changes to an open lock. Choose **Turn PIN On** to end a pause early. This closes Private Web. PIN changes are disabled during a pause.

Close Private Web from the menu, swipe home or open the app switcher to return to Library. Interruptions that make the app inactive close the view even during a PIN pause. A timed pause also closes the active view when it expires. WebKit may keep you signed in between visits. An unfinished post or challenge may need to be restarted.

The PIN gates access through Pagefin. It does not encrypt website content or hide activity from the site, network, iOS or a screen recording. A device-only Keychain record keeps a salted verifier, PIN length, failed-attempt counter, optional pause, random profile identifiers and view choices. Attempts are delayed after five consecutive failures. These settings and website data stay out of scan backups, OCR, search and diagnostics. Opening the scanner does not load the website.

## Verification and review

The source and these instructions are public. Disclose Private Web in any listing and include entry points and setup steps in App Review notes. Check service terms and permissions before distribution.

The GitHub Actions **private-web** suite exercises the keypad, settings, account separation, focus loss and return to Library with local HTML and synthetic cookies. The full suite runs on main. With Swift, Node and Playwright installed, run `node scripts/test-instagram-view.cjs` for offline browser checks. The script compiles the app’s view filters, intercepts every page request and exercises each choice in WebKit and Chromium.

A simulator cannot confirm live account login, two-factor challenges, playback, service changes or the exact app-switcher thumbnail on a physical phone. Keep personal accounts, recordings and sign-in details out of tests.

## Build 11 simulator screens

The [iPhone 17 checks](https://github.com/N3moStudio/Pagefin/actions/runs/52253539367) tested six-digit setup, account switching, inbox selection, manual pause, relocking and returning to Library. The web content used a local sample. No Instagram account was signed in.

![Calm and DMs Only in Instagram view](../design/native/instagram-views.png)

![Create PIN, duration, date and time, and manual pause](../design/native/pin-options.png)

## Build 10 reference screens

The [build 10 feature run](https://github.com/N3moStudio/Pagefin/actions/runs/52179227026) compiled the Release target with Xcode 26.6. Four tests and one UI walkthrough passed. The walkthrough opened the browser with both the lock and the icon, entered a test PIN, switched profiles and returned to Library after Home. Separate tests checked Keychain persistence, cookie isolation, navigation rules and immediate hiding on deactivation. The screenshots below show the blank PIN prompt and the screen after returning to Pagefin.

<img src="../design/native/private-pin.png" width="250" alt="Pagefin PIN prompt with circular glass number keys"> <img src="../design/native/return-to-library.png" width="250" alt="Library after returning to the app">
