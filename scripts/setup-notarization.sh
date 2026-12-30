#!/bin/bash
# Sets up notarization, so that macOS opens a downloaded Tuck without a warning. Run it once, on a Mac with Xcode, after
# upload-signing-key.sh. Needs a paid Apple Developer Program membership and the GitHub CLI.
#   ./scripts/setup-notarization.sh
#
# It walks through making two things on Apple's websites, a Developer ID certificate and a notary key, and then stores
# them in your keychain and as GitHub secrets that only workflows on main can read.
#
# The certificate contains your name (or your organization's) and team ID, and is part of every download.
set -euo pipefail
cd "$(dirname "$0")/.."

fail() { echo "$1" >&2; exit 1; }
# Asks for a file, and offers the newest one that matches the pattern in Downloads. Sets FILE.
ask_for_file() {
    local newest
    # shellcheck disable=SC2012
    newest=$(ls -t "$HOME"/Downloads/$1 2>/dev/null | head -1 || true)
    read -rp "$2${newest:+ [$newest]}: " FILE
    FILE=${FILE:-$newest}
    FILE=${FILE/#\~/$HOME}
    [ -f "$FILE" ] || fail "There is no file \"$FILE\". Run this script again to continue."
}

xcrun --find notarytool >/dev/null 2>&1 || fail "This needs Xcode."
REPO=$(gh repo view --json nameWithOwner --jq .nameWithOwner)
branches=$(gh api "repos/$REPO/environments/release/deployment-branch-policies" --jq '.branch_policies[].name' 2>/dev/null || true)
[ "$branches" = main ] || fail "$REPO has no release environment that only main can use. Run scripts/upload-signing-key.sh first."

# Kept until the end, so that the script can be stopped and started again between the steps.
umask 077
WORK="$HOME/Tuck-notarization-setup"
mkdir -p "$WORK"
REQUEST="$WORK/Tuck.certSigningRequest"
if [ ! -f "$REQUEST" ]; then
    # Apple puts the account holder's name in the certificate, whatever the request says.
    /usr/bin/openssl req -new -newkey rsa:2048 -nodes -sha256 -subj "/CN=Tuck Developer ID" \
        -keyout "$WORK/key.pem" -out "$REQUEST" 2>/dev/null
fi

cat <<STEPS

Step 1 of 2: the Developer ID certificate
  1. Sign in at https://developer.apple.com/account/resources/certificates/add as the Account Holder.
  2. Under Software, choose "Developer ID Application" and click Continue.
     If it asks for a Profile Type, choose "G2 Sub-CA".
  3. Click Choose File and pick $REQUEST
     (in the file dialog, press Shift-Command-G and paste that path). Click Continue.
  4. Click Download.

STEPS
ask_for_file 'developerID_application*.cer' "Then press Return, or type the path of the downloaded .cer file"
/usr/bin/openssl x509 -inform DER -in "$FILE" -out "$WORK/cert.pem" || fail "$FILE is not a certificate."
[ "$(/usr/bin/openssl x509 -in "$WORK/cert.pem" -noout -pubkey)" = "$(/usr/bin/openssl pkey -in "$WORK/key.pem" -pubout)" ] ||
    fail "$FILE was not made from $REQUEST."
subject=$(/usr/bin/openssl x509 -in "$WORK/cert.pem" -noout -subject -nameopt multiline,utf8,-esc_msb)
NAME=$(sed -n 's/^ *commonName *= //p' <<< "$subject")
TEAM=$(sed -n 's/^ *organizationalUnitName *= //p' <<< "$subject")
case "$NAME" in
    "Developer ID Application: "*) ;;
    *) fail "This is a \"$NAME\" certificate, not a Developer ID Application one." ;;
esac
echo
echo "Everyone who downloads Tuck will be able to see this name: $NAME"
read -rp "Is that all right? [y/N] " answer
[ "$answer" = y ] || [ "$answer" = Y ] || fail "Nothing was stored. To undo everything, delete $WORK."

# codesign can only use the certificate together with the one from Apple that issued it.
issuer=$(/usr/bin/openssl x509 -in "$WORK/cert.pem" -noout -issuer)
case "$issuer" in
    *G2*) intermediate=DeveloperIDG2CA.cer ;;
    *) intermediate=DeveloperIDCA.cer ;;
esac
curl -fsS "https://www.apple.com/certificateauthority/$intermediate" -o "$WORK/issuer.cer"
/usr/bin/openssl x509 -inform DER -in "$WORK/issuer.cer" -out "$WORK/issuer.pem"

cat <<STEPS

Step 2 of 2: the notary key
  1. Sign in at https://appstoreconnect.apple.com/access/integrations/api
     (Users and Access > Integrations > App Store Connect API > Team Keys). Request access if it asks you to.
  2. Click + or Generate API Key. Name it "Tuck notarization", choose the Developer role and click Generate.
  3. Click Download next to the new key. Apple lets you do that only once.
  4. Copy the Issuer ID, shown above the list of keys.

STEPS
ask_for_file 'AuthKey_*.p8' "Then press Return, or type the path of the downloaded .p8 file"
NOTARY_KEY=$FILE
KEY_ID=$(basename "$NOTARY_KEY" .p8)
KEY_ID=${KEY_ID#AuthKey_}
read -rp "Issuer ID: " ISSUER
[ -n "$ISSUER" ] || fail "The Issuer ID is missing. Run this script again to continue."

# This also signs in to Apple with the key, and fails if one of the three is wrong.
xcrun notarytool store-credentials tuck-notary --key "$NOTARY_KEY" --key-id "$KEY_ID" --issuer "$ISSUER"

PASSWORD=$(/usr/bin/openssl rand -hex 24)
export PASSWORD
/usr/bin/openssl pkcs12 -export -name "$NAME" -inkey "$WORK/key.pem" -in "$WORK/cert.pem" -certfile "$WORK/issuer.pem" \
    -passout env:PASSWORD -out "$WORK/certificate.p12"
if ! security find-identity -p codesigning | grep -qF "$NAME"; then
    # The password is visible to other processes for a moment, but the file is readable only by you and deleted below.
    security import "$WORK/certificate.p12" -P "$PASSWORD" -T /usr/bin/codesign
fi

base64 < "$WORK/certificate.p12" | gh secret set TUCK_DEVELOPER_ID --repo "$REPO" --env release
printf %s "$PASSWORD" | gh secret set TUCK_DEVELOPER_ID_PASSWORD --repo "$REPO" --env release
gh secret set TUCK_NOTARY_KEY --repo "$REPO" --env release < "$NOTARY_KEY"
printf %s "$KEY_ID" | gh secret set TUCK_NOTARY_KEY_ID --repo "$REPO" --env release
printf %s "$ISSUER" | gh secret set TUCK_NOTARY_ISSUER --repo "$REPO" --env release
rm -rf "$WORK"

cat <<DONE

Done. The Release workflow of $REPO can now notarize Tuck (team $TEAM).
Move $NOTARY_KEY to somewhere safe, such as a password manager, or delete it: GitHub and your keychain have it.

To try it without publishing anything, run:
  gh workflow run release.yml --repo $REPO --ref main -f rehearse=true
DONE
