#!/bin/bash
# Gives GitHub the release signing key, so that the Release workflow can sign. Run it once, after
# create-signing-key.sh. Needs the GitHub CLI (`brew install gh`, then `gh auth login`).
#   ./scripts/upload-signing-key.sh [backup file]
#
# The key goes into an environment that only the main branch can use, so a workflow on another branch cannot read it.
set -euo pipefail
cd "$(dirname "$0")/.."

BACKUP=${1:-$HOME/Tuck-release-signing.p12}
[ -f "$BACKUP" ] || { echo "$BACKUP not found. Run scripts/create-signing-key.sh first." >&2; exit 1; }
REPO=$(gh repo view --json nameWithOwner --jq .nameWithOwner)

read -rsp "Password of $BACKUP: " PASSWORD; echo
export PASSWORD
/usr/bin/openssl pkcs12 -in "$BACKUP" -passin env:PASSWORD -noout 2>/dev/null || { echo "Wrong password." >&2; exit 1; }

gh api --silent -X PUT "repos/$REPO/environments/release" --input - <<'JSON'
{"deployment_branch_policy": {"protected_branches": false, "custom_branch_policies": true}}
JSON
branches=$(gh api "repos/$REPO/environments/release/deployment-branch-policies" --jq '.branch_policies[].name')
if [ -z "$branches" ]; then
    gh api --silent -X POST "repos/$REPO/environments/release/deployment-branch-policies" -f name=main
elif [ "$branches" != main ]; then
    echo "The release environment of $REPO allows more than the main branch. Fix that in its settings first." >&2
    exit 1
fi

base64 < "$BACKUP" | gh secret set TUCK_SIGNING_KEY --repo "$REPO" --env release
printf %s "$PASSWORD" | gh secret set TUCK_SIGNING_KEY_PASSWORD --repo "$REPO" --env release
echo "Done. The Release workflow of $REPO can now sign."
