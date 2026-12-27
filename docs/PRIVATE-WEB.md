# Private web · build 10 preview

## Find it

Open **Settings → About Pagefin**. Tap the lock beside the studio name or hold the Crease icon for a second. Enter an eight-digit PIN twice on first use. Choose a separate PIN from your iPhone passcode. Tap Delete to correct a digit. Cancel returns to Library when the dots are empty. The keys follow Pagefin’s Glass and Reduce Transparency settings. This preview has no forgotten-PIN recovery.

Once unlocked, the web view opens Instagram over HTTPS. Sign in on the website. Pagefin never needs your Instagram password for the PIN. Check the site name in the header before entering credentials. Network access, sign-in challenges and available features depend on the service. Links outside Instagram and the supported Facebook sign-in hosts stay closed.

## Switch accounts

Tap the profile button in the top right and choose **Add account**. Sign into another account in that profile. Choose a numbered profile from the same menu to switch back. Each has a separate persistent WebKit data store. Switching loads the Instagram home page for the chosen profile. Account names and browsing history do not appear on the keypad.

Choose **Clear this sign-in** to clear the selected profile’s local website data. Other profiles remain separate. Use **Change PIN** while unlocked to replace the PIN for the whole private space.

## Leave and lock

Tap **Close private web**, swipe home, or open the app switcher. Pagefin hides the web view, stops loading and returns to Library. Each new visit requires the PIN. Interruptions that make the app inactive also close the session. An unfinished post or sign-in challenge may need to be restarted. WebKit may keep the website signed in between visits.

The PIN limits access through Pagefin. It does not encrypt website content or hide activity from the website, the network, iOS or a screen recording. Pagefin stores a salted PIN verifier, an attempt counter and random profile identifiers in a device-only Keychain record. It starts delaying further attempts after five consecutive failures. Pagefin does not add website data to scan backups, OCR, search, or the diagnostics log. A normal scan never loads Instagram.

## Verification and review

The source and these instructions are public. Include this entry point, the PIN setup steps and the use of a third-party website in App Review notes and disclose the feature in any listing. Check the service’s terms and required permissions before distributing it.

The GitHub Actions iPhone workflow can run **private-web** checks on a feature branch. The tests use isolated profiles and a local HTML fixture in the debug simulator. They exercise both entry points, setup, an incorrect PIN, account switching, cookie separation, loss of focus, backgrounding and manual close. They never use a real Instagram account. The full suite remains mandatory on main.

For a device check, use a test account on a personal iPhone. Check login, two-factor authentication, both profiles, sign-out, video playback and the app-switcher thumbnail. Confirm that returning shows Library and reopening requires the PIN. Keep real credentials and screenshots out of Actions.

## iPhone 17 simulator

The [build 10 feature run](https://github.com/N3moStudio/Pagefin/actions/runs/52179227026) compiled the Release target with Xcode 26.6. Four tests and one UI walkthrough passed. The walkthrough opened the browser with both the lock and the icon, entered a test PIN, switched profiles and returned to Library after Home. Separate tests checked Keychain persistence, cookie isolation, navigation rules and immediate hiding on deactivation. The screenshots below show the blank PIN prompt and the screen after returning to Pagefin.

<img src="../design/native/private-pin.png" width="250" alt="Pagefin PIN prompt with circular glass number keys"> <img src="../design/native/return-to-library.png" width="250" alt="Library after returning to the app">
