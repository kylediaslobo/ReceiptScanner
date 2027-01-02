#!/usr/bin/env bash
# Sets up a new Supabase project as the SlipHappens backend, in one go.
#
# First create the project at supabase.com (you choose its database password). Then, from the repo
# root in Git Bash:
#
#   bash scripts/setup-supabase.sh YOUR-PROJECT-REF
#
# The project ref is the 20 letters in the project's dashboard address:
#   https://supabase.com/dashboard/project/<project ref>
#
# It signs the Supabase CLI in (a browser window opens), applies the database migrations, pushes
# the sign-up and rate-limit settings, deploys the two functions the iPhone app uses, and writes
# the project's address and public key into local.properties. No key is printed.
set -euo pipefail

cd "$(dirname "$0")/.."
SB="npx --yes supabase@2.122.0"
PROPS="local.properties"

ref="${1:-}"
if ! [[ "$ref" =~ ^[a-z]{20}$ ]]; then
  echo "Usage: bash scripts/setup-supabase.sh YOUR-PROJECT-REF" >&2
  echo "The project ref is the 20 lowercase letters in https://supabase.com/dashboard/project/<project ref>" >&2
  exit 1
fi

# supabase/config.toml stores this in Vault as 'project_url', for the nightly photo clean-up.
export SUPABASE_PROJECT_URL="https://$ref.supabase.co"

echo "1/6  Signing in to Supabase"
if ! $SB projects list >/dev/null 2>&1; then
  $SB login
fi

echo "2/6  Linking this folder to the project (it may ask for the database password)"
$SB link --project-ref "$ref"

echo "3/6  Creating the tables, the photo bucket and the nightly clean-up jobs"
$SB db push

echo "4/6  Pushing the settings: open sign-ups, 8-character passwords, rate limits"
echo "     It shows each change and asks first. Say y to the auth changes."
$SB config push

# extract-receipt is left out on purpose. With sign-ups open, any account could call it and
# spend the Anthropic key. The iPhone app doesn't use it.
echo "5/6  Deploying the cleanup-images and delete-account functions"
$SB functions deploy cleanup-images delete-account register-plan

echo "6/6  Writing the project's address and public key into $PROPS"
[ -f "$PROPS" ] || cp local.properties.example "$PROPS"
# Secret keys come back masked from this command; only the public one is used.
SUPABASE_ANON_KEY="$($SB projects api-keys --project-ref "$ref" --output json 2>/dev/null | node -e '
  let text = "";
  process.stdin.on("data", (chunk) => (text += chunk)).on("end", () => {
    let keys = [];
    try {
      const parsed = JSON.parse(text);
      keys = Array.isArray(parsed) ? parsed : parsed.keys || parsed.api_keys || [];
    } catch {}
    const pick = keys.find((key) => key.name === "anon") || keys.find((key) => key.type === "publishable");
    process.stdout.write((pick && pick.api_key) || "");
  });
' || true)"
export SUPABASE_ANON_KEY

node -e '
  const fs = require("fs");
  const [file] = process.argv.slice(1);
  const values = { SUPABASE_URL: process.env.SUPABASE_PROJECT_URL, SUPABASE_ANON_KEY: process.env.SUPABASE_ANON_KEY };
  let lines = fs.readFileSync(file, "utf8").split(/\r?\n/);
  for (const [name, value] of Object.entries(values)) {
    if (!value) continue;
    const index = lines.findIndex((line) => line.startsWith(name + "="));
    if (index >= 0) lines[index] = name + "=" + value;
    else lines.push(name + "=" + value);
  }
  fs.writeFileSync(file, lines.join("\n"));
' "$PROPS"

if [ -n "$SUPABASE_ANON_KEY" ]; then
  echo
  echo "Done. $PROPS now points at $SUPABASE_PROJECT_URL."
  echo "Next, for GitHub builds:  bash scripts/set-github-secrets.sh"
else
  echo
  echo "Everything is set up except the public key, which couldn't be read." >&2
  echo "Copy it from the dashboard (Project Settings > API keys) into SUPABASE_ANON_KEY in $PROPS." >&2
  exit 1
fi
