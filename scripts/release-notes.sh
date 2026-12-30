#!/bin/bash
# Prints the release notes of a version: its section of CHANGELOG.md and how to install it. Fails if there is none.
#   ./scripts/release-notes.sh 0.4.0
set -euo pipefail
cd "$(dirname "$0")/.."

NOTES=$(awk -v heading="## ${1:?version}" '/^## / { inside = ($0 == heading); next } inside' CHANGELOG.md)
if ! grep -q '[^[:space:]]' <<< "$NOTES"; then
    echo "CHANGELOG.md has nothing under \"## $1\". Say there what is new for people who use Tuck." >&2
    exit 1
fi

# $(…) drops the blank lines at the end, sed the ones at the start.
sed '/./,$!d' <<< "$NOTES"
cat <<'INSTALL'

**Updating from 0.3.0 or later:** choose **Check for Updates…** in Tuck's gear menu.

**Installing by hand:** quit Tuck if it is running, unzip, move `Tuck.app` to `/Applications`, then run

```bash
xattr -dr com.apple.quarantine /Applications/Tuck.app
```

because the app is not notarized. Open Tuck and grant it Accessibility access when it asks. Needs macOS 14 or later, on Apple Silicon or Intel.
INSTALL
