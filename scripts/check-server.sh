#!/usr/bin/env bash
# Checks whether a Linux server can host the SlipHappens backend next to what it already runs:
# a small API service, the PostgreSQL that is already on the server, and a folder of receipt photos.
#
# Copy this file to the server and run:   bash check-server.sh
# To check the disk where photos would live, give its folder:   bash check-server.sh /srv
#
# It only reads. It changes nothing, needs no sudo, asks for no passwords and contacts no other
# machine. Paste the whole output back and it says what is needed.
#
# What the backend needs is small: about 150 MB of memory for the API, a few megabytes of database
# per person, and roughly 16 MB of photos per person (40 receipts a month, kept one month).
set -u

PHOTO_DIR="${1:-/var}"

MIN_RAM_MB=256;  GOOD_RAM_MB=1024
MIN_DISK_GB=5;   GOOD_DISK_GB=20
MIN_CORES=1;     GOOD_CORES=2
MIN_PG_MAJOR=13                 # the first version with built-in random ids
PHOTO_MB_PER_PERSON=16          # 40 receipts a month at about 400 KB each, kept one month
RESERVE_GB=5                    # left free for the system and the database

fails=0
warns=0
pass() { printf '  OK    %s\n' "$1"; }
warn() { printf '  CHECK %s\n' "$1"; warns=$((warns + 1)); }
fail() { printf '  FAIL  %s\n' "$1"; fails=$((fails + 1)); }
note() { printf '        %s\n' "$1"; }
have() { command -v "$1" >/dev/null 2>&1; }
running() { pgrep -x "$1" >/dev/null 2>&1; }

# Grades a measured value against the minimum and the comfortable figure.
grade() { # label value unit minimum comfortable
  if [ "$2" -ge "$5" ]; then pass "$1: $2 $3 (comfortable is $5)"
  elif [ "$2" -ge "$4" ]; then warn "$1: $2 $3 (enough to run, below the comfortable $5)"
  else fail "$1: $2 $3 (minimum is $4)"
  fi
}

echo "Server check for hosting the SlipHappens backend"
os=""
[ -r /etc/os-release ] && os=$(. /etc/os-release 2>/dev/null && echo "${PRETTY_NAME:-}")
echo "System: ${os:-unknown}   $(uname -srm 2>/dev/null)"
[ "$(uname -s 2>/dev/null)" = "Linux" ] || echo "Note: this isn't Linux, so some figures may be missing."
have uptime && echo "Uptime:$(uptime 2>/dev/null | sed 's/,  *[0-9]* user.*//')"
echo

echo "Processor"
cores=$(nproc 2>/dev/null || getconf _NPROCESSORS_ONLN 2>/dev/null || echo 0)
grade "Cores" "$cores" "cores" "$MIN_CORES" "$GOOD_CORES"
if [ -r /proc/loadavg ] && [ "$cores" -gt 0 ]; then
  load=$(cut -d' ' -f1-3 /proc/loadavg)
  load15=$(cut -d' ' -f3 /proc/loadavg)
  # The 15-minute figure shows the usual workload, not a momentary spike.
  busy=$(awk -v l="$load15" -v c="$cores" 'BEGIN { print (l > c) ? 2 : (l > c * 0.7) ? 1 : 0 }')
  case "$busy" in
    2) fail "Load: $load (1, 5 and 15 minutes) on $cores cores: the processor is already overloaded" ;;
    1) warn "Load: $load (1, 5 and 15 minutes) on $cores cores: the processor is already busy" ;;
    *) pass "Load: $load (1, 5 and 15 minutes) on $cores cores" ;;
  esac
fi
echo

echo "Memory"
if [ -r /proc/meminfo ]; then
  mem_kb() { awk -v k="$1:" '$1 == k { print $2; found = 1 } END { if (!found) print 0 }' /proc/meminfo; }
  total_mb=$(( $(mem_kb MemTotal) / 1024 ))
  avail_mb=$(( $(mem_kb MemAvailable) / 1024 ))
  [ "$avail_mb" -gt 0 ] || avail_mb=$(( $(mem_kb MemFree) / 1024 ))
  swap_total_mb=$(( $(mem_kb SwapTotal) / 1024 ))
  swap_free_mb=$(( $(mem_kb SwapFree) / 1024 ))
  note "Installed: $total_mb MB. In use by what already runs: $(( total_mb - avail_mb )) MB."
  grade "Free memory" "$avail_mb" "MB" "$MIN_RAM_MB" "$GOOD_RAM_MB"
  if [ "$swap_total_mb" -gt 0 ]; then
    note "Swap: $swap_free_mb MB free of $swap_total_mb MB"
    # Swap in heavy use means the server has already run short of memory.
    if [ "$swap_free_mb" -lt $(( swap_total_mb / 2 )) ]; then
      warn "More than half the swap is in use, so memory is already tight at times"
    fi
  else
    note "No swap, so running out of memory stops a process instead of slowing it down"
  fi
else
  fail "Can't read /proc/meminfo, so memory wasn't checked"
fi
echo

echo "Disk"
[ -d "$PHOTO_DIR" ] || PHOTO_DIR="/"
# Counted from the end of the line, because a filesystem name can contain spaces.
disk_line=$(df -Pk "$PHOTO_DIR" 2>/dev/null | awk 'NR == 2')
if [ -n "$disk_line" ]; then
  free_gb=$(echo "$disk_line" | awk '{ printf "%d", $(NF - 2) / 1024 / 1024 }')
  used_pct=$(echo "$disk_line" | awk '{ print $(NF - 1) }')
  note "Checked $PHOTO_DIR (that disk is $used_pct full)"
  grade "Free disk" "$free_gb" "GB" "$MIN_DISK_GB" "$GOOD_DISK_GB"
  if [ "$free_gb" -gt "$RESERVE_GB" ]; then
    people=$(( (free_gb - RESERVE_GB) * 1024 / PHOTO_MB_PER_PERSON ))
    note "Room for the photos of roughly $people people, keeping $RESERVE_GB GB spare"
    note "(40 receipts a month each, about 400 KB a photo, photos kept one month)"
  fi
  inode_pct=$(df -Pi "$PHOTO_DIR" 2>/dev/null | awk 'NR == 2 { print $(NF - 1) }' | tr -d '%')
  case "$inode_pct" in
    ''|*[!0-9]*) ;;
    *) [ "$inode_pct" -ge 90 ] && warn "The disk is nearly out of file slots (inodes $inode_pct% used), which limits how many photos fit" ;;
  esac
else
  fail "Couldn't measure free space on $PHOTO_DIR"
fi
echo

echo "PostgreSQL"
pg_found=0
if have psql; then
  pg_found=1
  version=$(psql --version 2>/dev/null | sed 's/[^0-9]*\([0-9][0-9.]*\).*/\1/')
  major=${version%%.*}
  case "$major" in
    ''|*[!0-9]*) note "psql is installed, but its version couldn't be read" ;;
    *)
      if [ "$major" -ge "$MIN_PG_MAJOR" ]; then pass "psql client version $version"
      else warn "psql client version $version: the backend wants PostgreSQL $MIN_PG_MAJOR or newer"
      fi ;;
  esac
fi
if have pg_lsclusters; then
  clusters=$(pg_lsclusters --no-header 2>/dev/null | awk '{ print "version " $1 ", cluster " $2 ", port " $3 ", " $4 }')
  [ -n "$clusters" ] && { pg_found=1; echo "$clusters" | while IFS= read -r line; do note "Cluster: $line"; done; }
fi
if running postgres || running postmaster; then
  pg_found=1
  pass "A PostgreSQL server process is running on this machine"
elif have docker && docker ps --format '{{.Image}}' 2>/dev/null | grep -qi postgres; then
  pg_found=1
  pass "PostgreSQL is running in Docker: $(docker ps --format '{{.Image}} ({{.Names}})' 2>/dev/null | grep -i postgres | head -n 3 | tr '\n' ' ')"
else
  warn "No PostgreSQL server process was found here (it may be on another machine, or hidden from this user)"
fi
if have pg_isready; then
  if pg_isready -q 2>/dev/null; then pass "PostgreSQL is accepting connections on the default port"
  else warn "PostgreSQL isn't answering on the default local port (it may use another port or address)"
  fi
fi
[ "$pg_found" -eq 1 ] || fail "No sign of PostgreSQL at all. The backend needs a database to connect to."
note "The backend would get its own database and its own login, separate from your other projects."
echo

echo "Web access"
if have ss; then listening=$(ss -ltnH 2>/dev/null | awk '{ print $4 }')
elif have netstat; then listening=$(netstat -ltn 2>/dev/null | awk 'NR > 2 { print $4 }')
else listening=""
fi
proxies=""
for name in nginx caddy apache2 httpd traefik haproxy; do
  if running "$name" || have "$name"; then proxies="$proxies $name"; fi
done
if [ -n "$proxies" ]; then pass "Web server found:$proxies. The API can sit behind it."
else note "No web server (nginx, Caddy, Apache) found. One would be added to serve HTTPS."
fi
if [ -n "$listening" ]; then
  for port in 80 443; do
    if echo "$listening" | grep -Eq "[:.]$port\$"; then note "Port $port is in use, so something already serves the web here"
    else note "Port $port is free"
    fi
  done
else
  note "Couldn't list the ports in use (needs ss or netstat)"
fi
if have certbot || [ -d /etc/letsencrypt/live ] || running caddy; then pass "HTTPS certificates are already managed here"
else note "No certificate tool found. An iPhone app only talks to HTTPS, so one would be set up."
fi
note "Not checked here: the server needs a domain name pointing at it, reachable from the internet."
echo

echo "What the API could run on"
found_runtime=0
if have docker && docker info >/dev/null 2>&1; then
  found_runtime=1
  pass "Docker is running ($(docker --version 2>/dev/null | cut -d, -f1)), $(docker ps -q 2>/dev/null | wc -l | tr -d ' ') containers up"
  docker compose version >/dev/null 2>&1 && note "Docker Compose is available"
elif have docker; then
  note "Docker is installed, but this user can't reach it (needs sudo or the docker group)"
fi
if have node; then found_runtime=1; pass "Node.js $(node --version 2>/dev/null)"; fi
if have python3; then note "Python $(python3 --version 2>/dev/null | cut -d' ' -f2)"; fi
if have systemctl; then note "systemd is available, so the API can run as a service that restarts itself"; fi
[ "$found_runtime" -eq 1 ] || note "Neither Docker nor Node.js found. One of them would need installing."
echo

top_users=$(ps -eo rss=,comm= --sort=-rss 2>/dev/null | head -n 8 | awk '{ printf "        %6d MB  %s\n", $1 / 1024, $2 }')
if [ -n "$top_users" ]; then
  echo "Biggest memory users right now"
  echo "$top_users"
  echo
fi

echo "Result"
if [ "$fails" -gt 0 ]; then
  echo "  Not ready: $fails check(s) failed and $warns need a look."
  exit 1
elif [ "$warns" -gt 0 ]; then
  echo "  It would fit, with $warns thing(s) to look at first."
  exit 0
else
  echo "  Enough room to host the backend next to what already runs."
  exit 0
fi
