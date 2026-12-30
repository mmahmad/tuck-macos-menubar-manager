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
cat <<INSTALL

**Already using Tuck 0.3.0 or later?** Choose **Check for Updates…** in Tuck's gear menu. No download needed.

**New to Tuck?** Download \`Tuck-$1-notarized.zip\` below, unzip it, move \`Tuck.app\` to \`/Applications\` and open it. Tuck then asks for Accessibility access. Needs macOS 14 or later, on Apple Silicon or Intel.

\`Tuck-$1.zip\` is only for the built-in updater of copies first installed from 0.5.0 or earlier. macOS does not open it when you download it by hand.
INSTALL
