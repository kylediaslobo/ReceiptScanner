#!/usr/bin/env bash
# Writes ios/Config.xcconfig (git-ignored) with the Supabase project the app talks to.
# Values come from the SUPABASE_URL and SUPABASE_ANON_KEY environment variables, or failing that
# from the repo's local.properties, the same file the Android build reads.
# Run from anywhere:  bash ios/scripts/make-config.sh
# Nothing secret is printed.
set -euo pipefail

cd "$(dirname "$0")/.."
PROPS="../local.properties"

prop() {
  if [ -f "$PROPS" ]; then
    grep "^$1=" "$PROPS" | head -n1 | cut -d= -f2- | tr -d '\r\n' || true
  fi
}

url="${SUPABASE_URL:-$(prop SUPABASE_URL)}"
key="${SUPABASE_ANON_KEY:-$(prop SUPABASE_ANON_KEY)}"

# An xcconfig file treats // as the start of a comment, so only the host goes in.
host="${url#https://}"
host="${host%%/*}"

cat > Config.xcconfig <<EOF
// Written by scripts/make-config.sh. Not committed.
SUPABASE_HOST = $host
SUPABASE_ANON_KEY = $key
EOF

if [ -z "$host" ] || [ -z "$key" ] || [[ "$host" == *YOUR* ]]; then
  echo "Config.xcconfig written without a Supabase project; the app will say it isn't set up." >&2
else
  echo "Config.xcconfig written."
fi
