# Minimized Windows

A lightweight macOS app that lists your minimized windows. Right-click or Control-click the center of the menu bar, then choose a window to restore it.

Useful if you keep your Dock hidden or [**have your Dock disabled**](https://github.com/numeono/macOS#disable-the-dock).

<p align="center">
  <img src="assets/app-icon.png" alt="Minimized Windows app icon" width="160">
</p>

![macOS](https://img.shields.io/badge/macOS-12.0%2B-blue)
![Swift](https://img.shields.io/badge/Swift-5.9-orange)
![License](https://img.shields.io/badge/license-MIT-green)

![Minimized Windows menu showing minimized windows from several apps](assets/minimized-windows-menu.jpg)

## Controls

The middle third of each display's menu bar opens the picker, including the topmost pixel. Clicks in the outer thirds go to macOS. The picker always opens under the midpoint of the display you clicked.

- Right-click or Control-click once to leave the list open. You can release Control or move the pointer immediately. A second right-click or Control-click leaves the picker open. Left-click a window to restore it, left-click outside to dismiss it, or press Escape.
- To select in one gesture, press in the same area, hold for at least 0.2 seconds, then drag down at least 8 points. Release over a highlighted window. AppKit confirms the selection and restores the window. Releasing without a highlighted item cancels.
- Choose Quit in the dropdown to stop the app.

The dropdown uses a native macOS menu, including the system glass material, corner treatment, spacing, selection highlight, and separator above Quit. It is at least 360 points wide and sits just below the menu bar. The material follows the macOS version, appearance, and accessibility settings. Titles show their first 41 characters followed by an ellipsis when needed. Hover over an entry to see its full title in a tooltip. Each window row has an app icon, with image visibility explicitly enabled on macOS 27. Windows appear under app headings such as Notes and TextEdit. The headings are alphabetical. Within each app, the most recently minimized window comes first. Windows with no recorded minimize event follow in title order. This includes windows minimized before launch and apps that omit the notification.

Ordinary left-clicks and drags pass through unchanged. Control-click also supports dragging into the list and releasing to select a window. You can release Control after starting the gesture. Double-click activation is not enabled. With an automatically hidden menu bar, reveal the bar first. On macOS 13 and later, the app registers itself to launch at login and checks the resulting status. If approval is needed or registration fails, it shows a setup window linking to Login Items. Keep the app in Applications and open it once after installing. On macOS 12, add it manually in System Preferences → Users & Groups → Login Items. Launch at login starts the app after you sign in, not before login.

## Accessibility setup

Open Accessibility Settings from the setup window and enable Minimized Windows. The app checks permission when you return from Settings. You can also choose Try Again. If an update leaves an enabled entry that macOS no longer recognizes, remove that entry and add the current copy from Applications. A one-time confirmation explains how to open the list. If the gesture stops working after a permission change, reopen the app in Applications to check access again.

## Requirements

- macOS 12.0 (Monterey) or later
- Accessibility permission (required to detect and restore minimized windows)

## Installation

### Build from source

```bash
git clone https://github.com/numeono/minimized-windows.git
cd minimized-windows
bash build.sh
mv "build/Minimized Windows.app" /Applications/
open "/Applications/Minimized Windows.app"
```

The setup window links to:
**System Settings → Privacy & Security → Accessibility → add "Minimized Windows"**

### Requirements for building

- Xcode Command Line Tools (`xcode-select --install`)
- The build script downloads Sparkle 2.10.1 and verifies its pinned SHA-256 checksum.

## Why Accessibility permission?

macOS requires Accessibility access for any app that reads window state from other applications. This app uses it to detect and restore minimized windows and detect secondary clicks on the menu bar.

## How it works

The app reads minimized windows once when you open the picker. It queries up to three regular applications at a time and reads the titles of their minimized windows. For apps that lack that list, it checks each window's minimized flag. Choosing a window uses Accessibility to restore and raise it.

A single mouse-button event tap handles the opening gesture and repeated clicks. To remember minimize order, the app subscribes to minimize and restore notifications once per regular app that supports them. Each subscription keeps up to 256 recent window identities and ends when that app quits. It caches the trigger area until the display configuration changes. There is no timer for cursor position, window state, Accessibility permission, or login-item status. Sparkle checks the GitHub update feed at launch and periodically afterward. Window titles stay on your Mac.

## Updates

Starting with version 1.14, double-click the running app in Applications to check for updates. If an update is available, choose Install Update, then Install and Relaunch when the download is ready. Sparkle downloads the update, verifies its Ed25519 signature, replaces the app, and reopens it. A manual check also reports when you are up to date or when the check fails. Automatic checks run at launch and periodically while the app is open.

Version 1.13 and earlier need one final manual replacement to get this updater. Download the latest release, quit the old app, replace it in Applications, and open the new copy. Keep the app in Applications rather than running it from the download archive. macOS may request permission to replace the app or require Accessibility access again after an update.

If both macOS accounts open the copy in `/Applications`, installing the update once replaces the app for both. If the other account already has it running, quit and reopen it there to load the new version. Copies installed in separate home folders update independently. Each account manages its own launch-at-login setting.

The current download is for Apple silicon Macs. The app is ad-hoc signed and is not Apple-notarized. With ad-hoc signing, macOS identifies each build by its code hash and may require Accessibility approval again after an update. Update archives have separate Ed25519 signatures that Sparkle verifies before extraction. The private signing key stays in the release machine's Keychain, outside this repository.

### Publishing an update

When a Developer ID Application identity is available, set `MINIMIZED_WINDOWS_SIGN_IDENTITY` to that identity's certificate fingerprint before packaging. Use the same signing team and bundle identifier for subsequent releases. Moving from an ad-hoc build to Developer ID can require one more Accessibility approval. With the variable unset, the build script signs ad hoc.

Increase both `CFBundleShortVersionString` and `CFBundleVersion` in `Sources/Info.plist`. Run `bash scripts/package-release.sh` on the release Mac. It builds the app, verifies its code signature, creates the ZIP, and generates `build/releases/appcast.xml` with a signed download entry. Signing uses the `minimized-windows` Keychain account created by Sparkle's `generate_keys` tool. Do not generate a replacement key for future releases; existing installations trust the public key embedded in the app.

Commit and push the source changes. Publish a stable GitHub Release with a matching version tag and attach the ZIP from `build/releases`. Only after the download is available, copy `build/releases/appcast.xml` to the repository root and commit and push it. The feed must never advertise an archive that is not yet published. Both the GitHub release and this feed are required: version 1.13 uses GitHub's releases API, while version 1.14 and later use Sparkle's feed.

## Verification

The native fixture sends a quick top-edge Control-click, drag and release through the gesture handler, then sends pointer motion while the AppKit menu is tracking. It checks that the menu stays open, that selection and cancellation work, and that the menu content sits below the bar. The suite also covers middle-third boundaries, app headings, minimize order, repeated clicks and native selection feedback, display offsets, ordinary click passthrough, deliberate held gestures, empty lists, and setup windows. Physical notch behavior and cross-app restoration still need a check on a MacBook with Accessibility enabled.

The updater integration test uses disposable app bundles and a local HTTP feed. It verifies no-update handling, dismissal, rejection of a tampered archive, and a complete signed download, replacement, and relaunch. Run it on the release Mac with `python3 Tests/Updater/run.py`; it requires the signing key in Keychain and does not touch the installed app.

Run the menu fixture tests with `bash Tests/run.sh`. They briefly display a native test menu and dismiss it automatically.

Check these cases when testing a new build:

- Minimize two windows, right-click the center of the menu bar, then click each entry in turn. Only the chosen window should restore and activate.
- Try both right-click and Control-click once and release. The list should stay open until you choose a window, click outside, or press Escape.
- Hold the right button, slide into the menu, and release over a window. Repeat with Control and the left button, including releasing Control before the mouse button. Also check releasing outside the list.
- Cancel with Escape and by clicking outside the menu. Neither should restore a window.
- Test the empty list, ordinary desktop clicks, and right-clicks. Check that left-clicks and drags on app menus and status icons retain their normal behavior and do not open the window list.
- Open from both ends of the middle third. The picker should stay centered on the display. With the picker closed, secondary clicks outside that band should reach the app underneath.
- Test each connected display, including one above or to the left of the main display, and a revealed auto-hidden menu bar.
- Revoke Accessibility access and reopen the app. Restore access in Settings and choose Try Again.

## License

MIT. See [LICENSE](LICENSE).
