#!/usr/bin/env bash
# Uploads the APK signing key, the Supabase settings and the App Store Connect key to this repo's
# GitHub Actions secrets.
# Run from the repo root in Git Bash:  bash scripts/set-github-secrets.sh
# Nothing is printed; values are read from files outside the repo.
set -euo pipefail

REPO="kylediaslobo/ReceiptScanner"
SIGNING_DIR="$HOME/.receipt-scanner-signing"
PROPS="local.properties"
# For TestFlight: the AuthKey_XXXXXXXXXX.p8 file from App Store Connect goes in this folder,
# next to an appstore.properties file holding ASC_ISSUER_ID and APPLE_TEAM_ID.
APPSTORE_DIR="$HOME/.sliphappens-appstore"

prop() { grep "^$1=" "$2" | head -n1 | cut -d= -f2- | tr -d '\r\n'; }

if [ -f "$SIGNING_DIR/release.jks" ]; then
  base64 -w0 "$SIGNING_DIR/release.jks" | gh secret set RELEASE_KEYSTORE_BASE64 -R "$REPO"
  prop RELEASE_KEYSTORE_PASSWORD "$SIGNING_DIR/signing.properties" | gh secret set RELEASE_KEYSTORE_PASSWORD -R "$REPO"
  prop RELEASE_KEY_PASSWORD "$SIGNING_DIR/signing.properties" | gh secret set RELEASE_KEY_PASSWORD -R "$REPO"
  prop RELEASE_KEY_ALIAS "$SIGNING_DIR/signing.properties" | gh secret set RELEASE_KEY_ALIAS -R "$REPO"
  echo "Signing secrets set."
else
  echo "No keystore at $SIGNING_DIR/release.jks; skipping signing secrets." >&2
fi

url="$( [ -f "$PROPS" ] && prop SUPABASE_URL "$PROPS" || true )"
if [ -n "$url" ] && [[ "$url" != *YOUR* ]]; then
  prop SUPABASE_URL "$PROPS" | gh secret set SUPABASE_URL -R "$REPO"
  prop SUPABASE_ANON_KEY "$PROPS" | gh secret set SUPABASE_ANON_KEY -R "$REPO"
  echo "Supabase secrets set."
else
  echo "Fill in SUPABASE_URL and SUPABASE_ANON_KEY in local.properties first, then run this again." >&2
fi

key_file="$(ls "$APPSTORE_DIR"/AuthKey_*.p8 2>/dev/null | head -n1 || true)"
if [ -n "$key_file" ] && [ -f "$APPSTORE_DIR/appstore.properties" ]; then
  issuer="$(prop ASC_ISSUER_ID "$APPSTORE_DIR/appstore.properties" || true)"
  team="$(prop APPLE_TEAM_ID "$APPSTORE_DIR/appstore.properties" || true)"
  if [ -n "$issuer" ] && [ -n "$team" ]; then
    # The key ID is in the file name Apple gives the download: AuthKey_<key ID>.p8
    key_id="$(basename "$key_file" .p8)"
    printf '%s' "${key_id#AuthKey_}" | gh secret set ASC_KEY_ID -R "$REPO"
    printf '%s' "$issuer" | gh secret set ASC_ISSUER_ID -R "$REPO"
    printf '%s' "$team" | gh secret set APPLE_TEAM_ID -R "$REPO"
    gh secret set ASC_PRIVATE_KEY -R "$REPO" < "$key_file"
    echo "App Store Connect secrets set."
  else
    echo "Fill in ASC_ISSUER_ID and APPLE_TEAM_ID in $APPSTORE_DIR/appstore.properties, then run this again." >&2
  fi
else
  mkdir -p "$APPSTORE_DIR"
  if [ ! -f "$APPSTORE_DIR/appstore.properties" ]; then
    printf 'ASC_ISSUER_ID=\nAPPLE_TEAM_ID=\n' > "$APPSTORE_DIR/appstore.properties"
  fi
  echo "For TestFlight: put the AuthKey_XXXXXXXXXX.p8 file in $APPSTORE_DIR and fill in appstore.properties there; skipping App Store Connect secrets." >&2
fi

gh secret list -R "$REPO"
