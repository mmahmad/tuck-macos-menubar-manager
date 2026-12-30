#!/bin/bash
# Builds build/Tuck.app as a universal (Apple Silicon + Intel) binary.
#   ./build.sh           build only
#   ./build.sh run       build and (re)launch from build/
#   ./build.sh install   build, copy to /Applications and launch
#   ./build.sh release   build build/Tuck-<version>.zip, the update for copies signed with the release key
#   ./build.sh notarized build build/Tuck-<version>-notarized.zip, the download for everyone else, signed with the
#                        Developer ID certificate and notarized by Apple (see scripts/setup-notarization.sh)
set -euo pipefail
cd "$(dirname "$0")"

ARCHS=(--arch arm64 --arch x86_64)
swift build -c release "${ARCHS[@]}"
APP=build/Tuck.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$(swift build -c release "${ARCHS[@]}" --show-bin-path)/Tuck" "$APP/Contents/MacOS/Tuck"
cp Resources/Info.plist "$APP/Contents/Info.plist"

# A stable signing identity keeps the Accessibility grant valid across rebuilds; ad-hoc signing does not.
# The Apple Development identity never signs a download, because its certificate would make an email address public.
IDENTITIES=$(security find-identity -v -p codesigning)
IDENTITY=$(awk '/"Apple Development/ {print $2; exit}' <<< "$IDENTITIES")
DEVELOPER_ID=$(awk '/"Developer ID Application/ {print $2; exit}' <<< "$IDENTITIES")
IDENTITY=${IDENTITY:-$DEVELOPER_ID}
OPTIONS=()
if [ "${1:-}" = notarized ]; then
    IDENTITY=$DEVELOPER_ID
    [ -n "$IDENTITY" ] || { echo "No Developer ID certificate. Run scripts/setup-notarization.sh once." >&2; exit 1; }
    # Notarization requires both. codesign's own requirement names the developer team, not the certificate, so copies
    # keep updating after the certificate is renewed.
    OPTIONS=(--options runtime --timestamp)
elif [ "${1:-}" = release ]; then
    # Copies that were installed before notarization accept only updates signed with this key.
    IDENTITY=$(security find-certificate -c "Tuck Release Signing" -Z 2>/dev/null | awk '/^SHA-1 hash:/ {print $3; exit}' || true)
    if [ -n "$IDENTITY" ]; then
        OPTIONS=(-r="designated => identifier \"com.mmahmad.tuck\" and certificate leaf = H\"$IDENTITY\"")
    else
        echo "warning: no release signing key, so installed copies of Tuck will refuse this build as an update." >&2
        echo "         Run scripts/create-signing-key.sh once, or import your backup of the key." >&2
    fi
fi
codesign --force --sign "${IDENTITY:--}" ${OPTIONS[@]+"${OPTIONS[@]}"} "$APP"
echo "Built $APP (signed with: ${IDENTITY:-ad-hoc})"

# Sends the app to Apple and attaches the ticket, so that macOS can open it without asking Apple.
notarize() {
    local work status id credentials
    work=$(mktemp -d)
    # The Release workflow passes a key. On a Mac, setup-notarization.sh has put it in the keychain.
    if [ -n "${TUCK_NOTARY_KEY_FILE:-}" ]; then
        credentials=(--key "$TUCK_NOTARY_KEY_FILE" --key-id "$TUCK_NOTARY_KEY_ID" --issuer "$TUCK_NOTARY_ISSUER")
    else
        credentials=(--keychain-profile tuck-notary)
    fi
    ditto -c -k --keepParent "$APP" "$work/Tuck.zip"
    echo "Waiting for Apple to notarize Tuck. This usually takes a few minutes."
    xcrun notarytool submit "$work/Tuck.zip" "${credentials[@]}" --wait --timeout 45m --output-format json \
        > "$work/result.json" || true
    status=$(plutil -extract status raw -o - "$work/result.json" 2>/dev/null || true)
    if [ "$status" != Accepted ]; then
        echo "Apple did not notarize this build:" >&2
        cat "$work/result.json" >&2
        id=$(plutil -extract id raw -o - "$work/result.json" 2>/dev/null || true)
        [ -z "$id" ] || xcrun notarytool log "$id" "${credentials[@]}" >&2 || true
        exit 1
    fi
    xcrun stapler staple "$APP"
    rm -rf "$work"
}

# Relaunching before the old instance has fully exited fails with LaunchServices error -600.
quit_running() {
    pkill -x Tuck 2>/dev/null || return 0
    while pgrep -x Tuck >/dev/null; do sleep 0.2; done
    sleep 0.5
}

case "${1:-}" in
    run)
        quit_running
        open "$APP" --args "${@:2}"
        ;;
    install)
        quit_running
        rm -rf /Applications/Tuck.app
        cp -R "$APP" /Applications/Tuck.app
        open /Applications/Tuck.app
        ;;
    release|notarized)
        VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)
        ZIP="build/Tuck-$VERSION.zip"
        if [ "$1" = notarized ]; then
            notarize
            ZIP="build/Tuck-$VERSION-notarized.zip"
        fi
        rm -f "$ZIP"
        ditto -c -k --keepParent "$APP" "$ZIP"
        echo "Packaged $ZIP"
        ;;
esac
