#!/usr/bin/env bash
# Tells TestFlight testers that a new build is ready, so the app shows its "Update available"
# notice the next time they open it.
#
# Run it after the "iOS TestFlight" workflow has uploaded a build, from the repo root in Git Bash:
#
#   bash scripts/announce-build.sh BUILD [MINUTES]
#
# BUILD is the build number: the run number of that workflow, shown as "#8" in the Actions tab.
# MINUTES is how long to wait before the notice starts showing (default 30), because Apple takes
# a while to process an upload before testers can install it.
#
# Not needed for App Store releases: there the app asks Apple what the newest version is.
set -euo pipefail

cd "$(dirname "$0")/.."

build="${1:-}"
minutes="${2:-30}"
if ! [[ "$build" =~ ^[0-9]+$ && "$minutes" =~ ^[0-9]+$ ]] || [ "$build" -lt 1 ]; then
  echo "Usage: bash scripts/announce-build.sh BUILD [MINUTES]" >&2
  exit 1
fi

npx --yes supabase@2.122.0 db query --linked \
  "insert into public.app_builds (build, live_from) values ($build, now() + interval '$minutes minutes') on conflict (build) do update set live_from = excluded.live_from" >/dev/null

echo "Build $build is announced. Testers on an older build see the notice from $minutes minutes from now."
