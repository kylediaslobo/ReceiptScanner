#!/usr/bin/env bash
# Checks whether a Linux server has room to self-host this app's backend (Supabase in Docker)
# next to whatever it already runs.
#
# You only need this if you move the backend off Supabase's hosted free tier. The iPhone and Android
# apps run on the phone, and the hosted backend needs no server of yours at all.
#
# Copy this file to the server and run:  bash check-server.sh
# It only reads; it changes nothing and doesn't need sudo.
#
# Thresholds are Supabase's own self-hosting figures: 4 GB RAM, 2 cores and 40 GB of SSD as the
# minimum, 8 GB, 4 cores and 80 GB recommended. Because the server is shared, the script measures
# what is FREE right now, not what is installed.
set -u

MIN_RAM_MB=4096;  GOOD_RAM_MB=8192
MIN_DISK_GB=40;   GOOD_DISK_GB=80
MIN_CORES=2;      GOOD_CORES=4
PORTS="8000 8443 5432 6543"   # API gateway (http, https), Postgres, connection pooler

fails=0
warns=0
pass() { printf '  OK    %s\n' "$1"; }
warn() { printf '  TIGHT %s\n' "$1"; warns=$((warns + 1)); }
fail() { printf '  FAIL  %s\n' "$1"; fails=$((fails + 1)); }
note() { printf '        %s\n' "$1"; }
have() { command -v "$1" >/dev/null 2>&1; }

# Grades a measured value against the minimum and the recommended figure.
grade() { # label value unit minimum recommended
  if [ "$2" -ge "$5" ]; then pass "$1: $2 $3 (recommended is $5)"
  elif [ "$2" -ge "$4" ]; then warn "$1: $2 $3 (meets the minimum of $4, below the recommended $5)"
  else fail "$1: $2 $3 (minimum is $4)"
  fi
}

echo "Server check for self-hosting the Receipt Scanner backend"
echo "Host: $(hostname 2>/dev/null || echo unknown)   $(uname -srm 2>/dev/null)"
[ "$(uname -s 2>/dev/null)" = "Linux" ] || echo "Note: this isn't Linux, so some figures may be missing."
echo

echo "Processor"
cores=$(nproc 2>/dev/null || getconf _NPROCESSORS_ONLN 2>/dev/null || echo 0)
grade "Cores" "$cores" "cores" "$MIN_CORES" "$GOOD_CORES"
if [ -r /proc/loadavg ] && [ "$cores" -gt 0 ]; then
  load=$(cut -d' ' -f1 /proc/loadavg)
  # Load above the core count means the other projects already keep every core busy.
  busy=$(awk -v l="$load" -v c="$cores" 'BEGIN { print (l > c) ? 2 : (l > c * 0.7) ? 1 : 0 }')
  case "$busy" in
    2) fail "Load: $load over the last minute on $cores cores, so the processor is already overloaded" ;;
    1) warn "Load: $load over the last minute on $cores cores, so the processor is already busy" ;;
    *) pass "Load: $load over the last minute on $cores cores" ;;
  esac
fi
echo

echo "Memory"
if [ -r /proc/meminfo ]; then
  mem_kb() { awk -v k="$1:" '$1 == k { print $2; found = 1 } END { if (!found) print 0 }' /proc/meminfo; }
  total_mb=$(( $(mem_kb MemTotal) / 1024 ))
  avail_mb=$(( $(mem_kb MemAvailable) / 1024 ))
  [ "$avail_mb" -gt 0 ] || avail_mb=$(( $(mem_kb MemFree) / 1024 ))
  swap_mb=$(( $(mem_kb SwapFree) / 1024 ))
  note "Installed: $total_mb MB. In use by what already runs: $(( total_mb - avail_mb )) MB."
  grade "Free memory" "$avail_mb" "MB" "$MIN_RAM_MB" "$GOOD_RAM_MB"
  if [ "$swap_mb" -gt 0 ]; then note "Free swap: $swap_mb MB (a safety net, not a substitute for memory)"
  else note "No free swap, so running out of memory kills a process instead of slowing down"
  fi
else
  fail "Can't read /proc/meminfo, so memory wasn't checked"
fi
echo

echo "Disk"
docker_root=""
if have docker; then docker_root=$(docker info --format '{{.DockerRootDir}}' 2>/dev/null || true); fi
[ -n "$docker_root" ] && [ -d "$docker_root" ] || docker_root="/var/lib/docker"
[ -d "$docker_root" ] || docker_root="/"
# Docker keeps images, the database and the receipt photos under its data folder.
disk_line=$(df -Pk "$docker_root" 2>/dev/null | awk 'NR == 2')
if [ -n "$disk_line" ]; then
  # Counted from the end of the line, because a filesystem name can contain spaces.
  free_gb=$(echo "$disk_line" | awk '{ printf "%d", $(NF - 2) / 1024 / 1024 }')
  used_pct=$(echo "$disk_line" | awk '{ print $(NF - 1) }')
  note "Checked $docker_root (the filesystem is $used_pct full)"
  grade "Free disk" "$free_gb" "GB" "$MIN_DISK_GB" "$GOOD_DISK_GB"
else
  fail "Couldn't measure free space on $docker_root"
fi
echo

echo "Docker"
if have docker; then
  if docker info >/dev/null 2>&1; then
    pass "Docker is running ($(docker --version 2>/dev/null | cut -d, -f1))"
    running=$(docker ps -q 2>/dev/null | wc -l | tr -d ' ')
    note "$running containers running now. Supabase adds about a dozen."
  else
    warn "Docker is installed, but this user can't reach it (not running, or needs sudo or the docker group)"
  fi
  if docker compose version >/dev/null 2>&1; then pass "Docker Compose is available"
  else fail "Docker Compose (the 'docker compose' command) is missing"
  fi
else
  fail "Docker isn't installed. Supabase self-hosting runs in Docker."
fi
echo

echo "Ports"
if have ss; then listening=$(ss -ltnH 2>/dev/null | awk '{ print $4 }')
elif have netstat; then listening=$(netstat -ltn 2>/dev/null | awk 'NR > 2 { print $4 }')
else listening=""
fi
if [ -z "$listening" ]; then
  note "Couldn't list the ports in use (needs ss or netstat), so ports weren't checked"
else
  for port in $PORTS; do
    if echo "$listening" | grep -Eq "[:.]$port\$"; then
      warn "Port $port is already in use. Supabase can be moved to another port in its .env file."
    else
      pass "Port $port is free"
    fi
  done
fi
echo

top_users=$(ps -eo rss=,comm= --sort=-rss 2>/dev/null | head -n 5 | awk '{ printf "        %6d MB  %s\n", $1 / 1024, $2 }')
if [ -n "$top_users" ]; then
  echo "Biggest memory users right now"
  echo "$top_users"
  echo
fi

echo "Result"
if [ "$fails" -gt 0 ]; then
  echo "  Not enough room: $fails check(s) failed, $warns tight. Stay on hosted Supabase or free up resources."
  exit 1
elif [ "$warns" -gt 0 ]; then
  echo "  It would fit, but $warns check(s) are tight. Expect slowdowns when your other projects are busy."
  exit 0
else
  echo "  Enough room to self-host next to what already runs."
  exit 0
fi
