# Changelog

What is new in each version, for people who use Tuck. The section for a version becomes the notes of its release, so
every change that raises the version needs one. Keep each item on one line: GitHub shows line breaks in release notes.

Changes that are not released yet go under **Unreleased**. Cutting a release renames that heading to the new version.

## Unreleased

- New downloads are notarized by Apple, so macOS opens Tuck without the `xattr` command. If you already use Tuck, nothing changes: keep updating from the panel.

## 0.5.0

- Pin an item to keep it on the menu bar: click the pin beside it in the panel, or select it and press ⌘P. Do the same again to unpin and hide it.
- New **Roll Back to Previous Version…** in the gear menu, for when an update causes trouble. Tuck does not offer the version you left again, only newer ones.
- If you roll back from this version to an older one, that older version does not know this yet, so it will offer the version you left again.
- **Update** always installs the latest version, even if a newer one came out after Tuck told you about an update.

## 0.4.0

- The gear menu shows which version is running. **About Tuck** opens a window with the version and a link to the project.

## 0.3.1

- When Tuck has no Accessibility access, it now says so and helps you fix it, instead of seeming to do nothing.

## 0.3.0

- Tuck updates itself: it checks for a new version once a day and installs it when you click **Update**. The gear menu has **Check for Updates…** and a switch for the daily check.

## 0.2.0

- New optional keyboard shortcut that opens and closes the panel from any app. Set it in the gear menu.
- An icon opened from the panel goes back to its original place in the hidden section, not next to the divider.

## 0.1.0

- First release.
