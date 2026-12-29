#!/bin/bash
# For GitHub's machines only: puts the release signing key in a new default keychain that codesign can use unattended.
# Takes the backup file as base64 in TUCK_SIGNING_KEY and its password in TUCK_SIGNING_KEY_PASSWORD.
set -euo pipefail
[ -n "${RUNNER_TEMP:-}" ] || { echo "This is only meant to run on GitHub Actions." >&2; exit 1; }
[ -n "${TUCK_SIGNING_KEY:-}" ] || { echo "TUCK_SIGNING_KEY is empty. See \"Making a release\" in the README." >&2; exit 1; }

umask 077
KEYCHAIN="$RUNNER_TEMP/tuck-release.keychain-db"
FILE=$(mktemp)
trap 'rm -f "$FILE"' EXIT
printf %s "$TUCK_SIGNING_KEY" | base64 --decode > "$FILE"

KEYCHAIN_PASSWORD=$(/usr/bin/openssl rand -hex 16)
security create-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
security set-keychain-settings "$KEYCHAIN"
security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
security list-keychains -d user -s "$KEYCHAIN"
security default-keychain -d user -s "$KEYCHAIN"
security import "$FILE" -f pkcs12 -k "$KEYCHAIN" -P "$TUCK_SIGNING_KEY_PASSWORD" -T /usr/bin/codesign
security set-key-partition-list -S apple-tool:,apple: -s -k "$KEYCHAIN_PASSWORD" "$KEYCHAIN" >/dev/null
