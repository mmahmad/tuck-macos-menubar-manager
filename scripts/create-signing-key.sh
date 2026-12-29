#!/bin/bash
# Creates the certificate that release builds are signed with. Run this once, on the Mac that makes releases.
#   ./scripts/create-signing-key.sh [backup file]
#
# The certificate is self-signed and carries only the name below, so a public download gives nothing away. Installed
# copies of Tuck accept an update only if it is signed with this same certificate. If it is lost, or replaced with a
# new one, everyone has to download the next version by hand.
set -euo pipefail

NAME="Tuck Release Signing" # UpdateInstaller.certificateName and build.sh look for this name.
BACKUP=${1:-$HOME/Tuck-release-signing.p12}

if security find-certificate -c "$NAME" >/dev/null 2>&1; then
    echo "\"$NAME\" is already in your keychain. Nothing to do."
    exit 0
fi
if [ -e "$BACKUP" ]; then
    echo "$BACKUP already exists. If it is your backup, open it to put the key back in your keychain." >&2
    exit 1
fi

if [ -z "${TUCK_BACKUP_PASSWORD:-}" ]; then
    read -rsp "Choose a password for the backup file: " TUCK_BACKUP_PASSWORD; echo
    read -rsp "Type it again: " again; echo
    [ -n "$TUCK_BACKUP_PASSWORD" ] && [ "$TUCK_BACKUP_PASSWORD" = "$again" ] || { echo "The passwords do not match." >&2; exit 1; }
fi
export TUCK_BACKUP_PASSWORD

umask 077
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

cat > "$WORK/config" <<CONFIG
[req]
distinguished_name = name
x509_extensions = extensions
prompt = no
[name]
CN = $NAME
[extensions]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
CONFIG
# The openssl that comes with macOS writes a format that `security import` can read; newer ones may not.
/usr/bin/openssl req -x509 -newkey rsa:3072 -nodes -sha256 -days 9125 \
    -config "$WORK/config" -keyout "$WORK/key.pem" -out "$WORK/cert.pem" 2>/dev/null
/usr/bin/openssl pkcs12 -export -name "$NAME" -inkey "$WORK/key.pem" -in "$WORK/cert.pem" \
    -passout env:TUCK_BACKUP_PASSWORD -out "$WORK/backup.p12"

# Imported through a second file with a throwaway password, because this one is visible to other processes.
THROWAWAY=$(/usr/bin/openssl rand -hex 16)
export THROWAWAY
/usr/bin/openssl pkcs12 -export -name "$NAME" -inkey "$WORK/key.pem" -in "$WORK/cert.pem" \
    -passout env:THROWAWAY -out "$WORK/import.p12"
cp "$WORK/backup.p12" "$BACKUP"
security import "$WORK/import.p12" -P "$THROWAWAY" -T /usr/bin/codesign

echo
echo "Done. ./build.sh release now signs with \"$NAME\"."
echo "Keep $BACKUP and its password somewhere safe, such as a password manager, and never commit it."
