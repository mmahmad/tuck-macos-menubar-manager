# Notes for coding agents

Tuck is a macOS menu bar manager in Swift, with no dependencies. `README.md` says what it does and how it works. This
file has only what is easy to get wrong.

## Build and test

- `swift test` runs the unit tests. `./build.sh` makes `build/Tuck.app`. Both need macOS with Xcode.
- `./build.sh run` and `./build.sh install` quit the Tuck that is running, and `install` also replaces the one in
  `/Applications`. Ask before you run either on someone's Mac.
- On Linux nothing here builds, because the app needs AppKit. `swiftc -frontend -parse Sources/Tuck/*.swift` still
  catches syntax errors, and files that import nothing, such as `HomeOrder.swift`, compile on their own. For the rest,
  open a pull request and let the Build workflow check it.
- The Build workflow runs the tests, builds the universal app and tests its signing with a throwaway key. It never
  launches Tuck. Nothing automatic covers the menu bar, moving icons, the panel or Accessibility access, so list in the
  pull request what a person should try on a Mac, and don't say that it works until someone has.
- The workflows use Intel machines on purpose: Apple Silicon ones were often not available. A job that was cancelled
  before its first step got no machine; the code is not at fault.
- Without `TUCK_SIGNED_APP`, the signature tests in `UpdateInstallerTests` are skipped, not passed.

## Releases, signing and updates

- **Most pull requests are not releases.** Leave the version in `Resources/Info.plist` alone. If people who use Tuck will
  notice the change, add a line for them under `## Unreleased` at the top of `CHANGELOG.md`, and add that heading if it
  is missing.
- **Cut a release only when the maintainer asks for one**, for example with "cut a release". Then open a pull request
  that raises `CFBundleShortVersionString` and `CFBundleVersion` in `Resources/Info.plist`, and renames `## Unreleased`
  to `## <version>`. Merging it publishes to every installed copy with no further step, so say that in the pull request.
  "Making a release" in `README.md` has the details.
- Every release has two zips of the same app. `Tuck-<version>.zip` is signed with "Tuck Release Signing", for copies
  installed from 0.5.0 or earlier. `Tuck-<version>-notarized.zip` is signed with a Developer ID, for new users. `Edition`
  in `Release.swift` picks the one that matches the running copy.
- Installed copies accept an update only if it has the same bundle identifier and the same signer: that exact certificate
  for the first kind, the same Apple developer team for the second. So keep making both zips, under exactly those names.
  Dropping one, or losing the "Tuck Release Signing" key, cuts the copies of that kind off from updates.
- `rehearse=true` on the Release workflow signs and notarizes without publishing. Use it after changing that workflow or
  `build.sh`, because the Build workflow has no Developer ID and tests nothing about notarization.
- Never publish the zip from the Build workflow, or one signed with an Apple Development certificate. Installed copies
  refuse the first, and the second makes a developer's name and email public.
- Never commit a key or its backup (`*.p12`).

## Traps

- **Accessibility access belongs to a signature.** After a build with a different signature, System Settings can still
  show Tuck as switched on while macOS refuses it. Tuck then shows only its access window and no menu bar icon. To fix
  it, quit Tuck, run `tccutil reset Accessibility com.mmahmad.tuck` and open it again.
- **`Mover` relies on undocumented behavior.** It replays a ⌘-drag, and sets event field `0x33` (the window ID), which
  Apple does not document. The event order, the delays and the far-off starting point matter too. Test any change there
  on a real Mac, with icons that are hidden.
- **Moves can fail without an error.** `Mover.move` returning true only means that the events were sent. `relocate` in
  `StatusBarController` checks where the icon ended up and retries, so go through it.
- **Moves must not overlap.** They run on `moveQueue`, which calls back to the main thread with `DispatchQueue.main.sync`.
  Blocking the main thread on that queue is a deadlock.
- **Frames come in two coordinate systems.** Accessibility, `CGEvent` and window list frames start at the top left, AppKit
  ones at the bottom left. The code compares only their x values; y values need converting first.
- **Other apps can hang.** Accessibility calls to them block, so give calls in a scan a short timeout, as
  `MenuBarScanner` does.
- **Icons that are out must go back.** Quitting and updating both call `returnShownItemsNow`. Keep that for any new way
  to exit.

## Conventions

- Keep logic that needs no menu bar in plain functions or types, as in `HomeOrder` and `Fuzzy`, and unit test it.
- Support macOS 14 and later, on both Apple Silicon and Intel.
- When you change what people see, update `README.md` too.
- The repository is public: keep personal details out of code, commits and logs.
