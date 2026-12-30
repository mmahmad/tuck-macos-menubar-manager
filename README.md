# Tuck

A small macOS menu bar manager. Tuck hides third-party menu bar icons behind a single icon, so the
ones you care about stop disappearing behind the notch, and gives you a searchable list of
everything in the menu bar.

<img src="docs/panel.png" width="349" alt="Tuck's panel open below the macOS menu bar: a search field above a list of hidden menu bar items such as Amphetamine, Google Chrome and Maccy, with a Show Hidden Items button and a settings gear at the bottom.">

- **Hides third-party icons** to the left of a thin divider; system items (Wi-Fi, Sound, Battery, …) stay visible.
- **Searchable panel** listing every menu bar item, grouped into Hidden, Behind the Notch, Visible and System. Fuzzy search, ↑/↓ to select, Return to open, Esc to close.
- **Opens hidden items in place**: choosing a hidden item puts just that icon on the menu bar, opens it, and tucks it away again where it was after a configurable delay (30 seconds by default).
- **Pin an item** to keep it on the menu bar: click the pin beside it in the panel, or select it and press ⌘P. Do the same again to unpin and hide it.
- **Optional keyboard shortcut** that opens and closes the panel from any app.
- **Updates itself** from GitHub releases with one click, and can go back to the previous version.
- ⌘-drag icons across the divider to choose what is hidden; click the divider to show or hide everything.

Requires macOS 14 or later. Developed and tested on macOS 26.

## Install

### From a release

1. Download `Tuck-<version>-notarized.zip` from [Releases](../../releases), unzip it, and move `Tuck.app` to
   `/Applications`. The other zip there is only for Tuck's own updater.
2. Launch Tuck and grant it **Accessibility** access (System Settings → Privacy & Security → Accessibility). Tuck shows a window until it has access, then appears in the menu bar. If Tuck is already switched on there but the window stays, the entry is from an older copy: click **Reset Access and Reopen**.

Releases up to 0.5.0 have only one zip and are not notarized, so macOS refuses to open them the first time. For those,
run `xattr -dr com.apple.quarantine /Applications/Tuck.app`, or try to open Tuck once and then click **Open Anyway** in
System Settings → Privacy & Security.

### Updates

Tuck asks GitHub once a day whether there is a newer release. When there is, the panel shows it with an
**Update** button, which downloads the latest release, replaces the app and reopens it. The gear menu has **Check for
Updates…** and a switch for the daily check. The request contains nothing about you or your Mac beyond
what any web request does.

Tuck installs a download only if it is signed by the same signer as the copy that is running. Because the
signer stays the same, macOS should also keep Tuck's Accessibility access across updates.

That is why each release has two downloads of the same app. Copies installed from 0.5.0 or earlier are signed with
Tuck's own key and keep updating to `Tuck-<version>.zip`, which is signed with it too. Copies that started out
notarized update to the notarized one. Nobody needs to switch. If you do, by replacing the app by hand, macOS treats it
as a different app and you have to grant Accessibility access again.

A copy you built from source is signed differently, so its **Update** button opens the release page instead.
Tuck can also only replace itself where your account may change it. If an administrator installed it for a
standard account, it says so and links to the download.

Versions 0.1.0 and 0.2.0 have no updater: replace them by hand once, and grant Accessibility access again.

### Going back to the previous version

If an update causes trouble, choose **Roll Back to Previous Version…** in the gear menu. Tuck looks up the newest
release older than the one you are running, asks you to confirm, and then downloads, checks and installs it the same
way as an update. This also works if the release you are running has been removed from GitHub. Your settings stay.

Tuck does not offer the version you left again, only newer ones. If you want it back after all, choose **Check for
Updates…**. Versions before 0.5.0 don't know about this, so after going back to one of those, Tuck does offer the
version you left. Versions before 0.3.0 cannot be rolled back to, because they are not signed with Tuck's key. A notarized
copy can only go back to releases that have a notarized download.

### From source

Needs Xcode (or the Swift toolchain it ships).

```bash
./build.sh install
```

This builds `build/Tuck.app`, copies it to `/Applications` and launches it. If a code-signing identity is
in your keychain it is used, which keeps the Accessibility grant valid across rebuilds.

## How it works

- **Hiding** uses the same trick as Hidden Bar: the divider is a status item that grows to 10,000 points wide, pushing everything on its left off screen.
- **Listing and opening** items goes through the Accessibility API (`AXExtrasMenuBar` of each running app).
- **Moving** a single icon across the divider replays a ⌘-drag as synthetic mouse events addressed to the icon's window. This relies on undocumented event fields and could break in a future macOS release; if a move fails, Tuck falls back to revealing the whole hidden section.
- **Returning** an icon puts it back beside the nearest of its old neighbours that is still hidden, or next to the divider if none is.
- **Pinning** moves the icon to the right of the divider and leaves it there, exactly as if you had ⌘-dragged it. Tuck keeps no list of pins: macOS remembers each icon's place, and an icon you drag back by hand is simply no longer pinned. An unpinned icon goes next to the divider.
- **Updating** checks the download against the running copy's own code-signing requirement, so a release that was not signed by the same signer is refused even if it is on the releases page.

## Making a release

Once per project, on a Mac:

1. Run `./scripts/create-signing-key.sh`. It puts a self-signed certificate named "Tuck Release Signing" in your
   keychain and writes a password-protected backup. Keep the backup: without that key, installed copies cannot
   update themselves to anything you publish. The certificate contains no personal details.
2. Run `./scripts/upload-signing-key.sh`. It stores the key as a GitHub secret that only workflows on `main` can read.
3. Run `./scripts/setup-notarization.sh`. It needs a paid Apple Developer Program membership, and walks you through making
   a Developer ID certificate and a notary key and storing them the same way. Every notarized download contains the name
   on that membership.
4. Run `gh workflow run release.yml --ref main -f rehearse=true`. This does everything a release does except publishing
   it, and shows whether the keys work.

Most changes are merged without a release. They leave the version alone and describe what is new under `## Unreleased` in
`CHANGELOG.md`.

To release what has been merged, raise `CFBundleShortVersionString` and `CFBundleVersion` in `Resources/Info.plist`,
rename `## Unreleased` to `## <version>`, and merge both into `main`. **That publishes it**: the **Release** workflow
builds, tests, signs, notarizes and checks the app, then publishes a release with those notes, and installed copies are
offered the update. Merges that leave the version alone publish nothing, and a version that already has a release or
draft is never touched.

If the workflow fails before publishing, installed copies notice nothing. Delete the draft if it left one, and run the
workflow again from the Actions tab.

The Developer ID certificate can be replaced, for example when it expires: run `setup-notarization.sh` again. Copies in
use accept any certificate of the same developer team. Never revoke the old one, because macOS then refuses to open the
releases signed with it. If you ever replace Tuck's own signing key, also change `CERTIFICATE` in
`.github/workflows/release.yml`.

`./build.sh release` and `./build.sh notarized` make the same two zips on a Mac that has the keys. If you publish them
yourself, tag the release `v<version>` and attach `Tuck-<version>.zip` and `Tuck-<version>-notarized.zip`: the updater looks for exactly those names. The zip kept by the Build
workflow is not signed with the key, so installed copies refuse it.

## Settings

In the panel's gear menu: how long an opened item stays on the menu bar, whether system items are kept
visible, launch at login, the keyboard shortcut, update checks, and going back to the previous version. **About Tuck** there names the version you are running.

Launching with `-debug YES` logs what Tuck sees in the menu bar to `~/Library/Logs/Tuck.log`.

### Keyboard shortcut

Choose **Set Keyboard Shortcut…** in the gear menu and type the keys you want; Esc cancels. The same menu
then lets you change or clear it. The shortcut must include ⌃ or ⌥, or be a function key.

No shortcut is set by default. A system-wide shortcut stops working in every other app while Tuck is
running, so Tuck leaves the choice to you. It needs no permission beyond the Accessibility access Tuck
already uses. A combination macOS already uses, such as ⌘Space, cannot be recorded until you turn it off in
System Settings → Keyboard → Keyboard Shortcuts.
