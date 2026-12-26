#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
mkdir -p "$tmp/bin" "$tmp/data" "$tmp/cache" "$tmp/run" "$tmp/crontabs" "$tmp/var/lib/unbound"
printf 'unbound\n' > "$tmp/data/active-resolver"
printf 'server:\n  port: 53\n' > "$tmp/var/lib/unbound/unbound.conf"

cat > "$tmp/bin/uci" <<'MOCK_UCI'
#!/bin/sh
case "$*" in
  *stealth-adblock.main.statistics_enabled*) printf '%s\n' "${TEST_STATS_ENABLED:-0}";;
  *stealth-adblock.main.statistics_retention_days*) printf '%s\n' "${TEST_STATS_DAYS:-7}";;
  *) exit 1;;
esac
MOCK_UCI
chmod +x "$tmp/bin/uci"

cat > "$tmp/bin/unbound-control" <<'MOCK_CONTROL'
#!/bin/sh
[ "$1" = -c ] && [ -r "$2" ] || exit 2
[ "${3:-}" = stats_noreset ] || exit 2
cat <<'COUNTERS'
thread0.num.queries=12345
thread0.num.cachehits=100
thread0.num.cachemiss=200
total.num.queries=12345
total.num.cachehits=100
total.num.cachemiss=200
num.answer.rcode.NXDOMAIN=55
num.rpz.action.nxdomain=4
num.rpz.action.nodata=2
num.rpz.action.drop=1
num.rpz.action.passthru=3
num.rpz.action.tcp-only=5
num.rpz.action.local-data=6
num.rpz.action.disabled=0
num.rpz.action.cname-override=0
time.up=300.25
COUNTERS
MOCK_CONTROL
chmod +x "$tmp/bin/unbound-control"

export PATH="$tmp/bin:$PATH"
export TEST_STATS_ENABLED=0
export TEST_STATS_DAYS=7
export STEALTH_ADBLOCK_DATA_DIR="$tmp/data"
export STEALTH_ADBLOCK_CACHE_DIR="$tmp/cache"
export STEALTH_ADBLOCK_RUNTIME_DIR="$tmp/run"
export STEALTH_ADBLOCK_CRONTAB="$tmp/crontabs/root"
export STEALTH_ADBLOCK_LIB_DIR="$ROOT/packages/stealth-adblock/files/usr/lib/stealth-adblock"
export STEALTH_ADBLOCK_UNBOUND_ACTIVE_CONF="$tmp/var/lib/unbound/unbound.conf"
export STEALTH_ADBLOCK_UNBOUND_CONTROL=unbound-control
CLI="$ROOT/packages/stealth-adblock/files/usr/sbin/stealth-adblock"
run_cli() {
  if [ -n "${TEST_SHELL:-}" ]; then $TEST_SHELL "$CLI" "$@"; else "$CLI" "$@"; fi
}

run_cli stats > "$tmp/live-stats.out"
grep -Fx 'statistics_status=available' "$tmp/live-stats.out" >/dev/null
grep -Fx 'total_queries=12345' "$tmp/live-stats.out" >/dev/null
grep -Fx 'cache_hits=100' "$tmp/live-stats.out" >/dev/null
grep -Fx 'cache_misses=200' "$tmp/live-stats.out" >/dev/null
grep -Fx 'nxdomain_responses=55' "$tmp/live-stats.out" >/dev/null
grep -Fx 'unbound_uptime_seconds=300.25' "$tmp/live-stats.out" >/dev/null
grep -Fx 'rpz_counters_status=available' "$tmp/live-stats.out" >/dev/null
grep -Fx 'rpz_nxdomain_actions=4' "$tmp/live-stats.out" >/dev/null
grep -Fx 'rpz_nodata_actions=2' "$tmp/live-stats.out" >/dev/null
grep -Fx 'rpz_drop_actions=1' "$tmp/live-stats.out" >/dev/null
grep -Fx 'rpz_passthru_actions=3' "$tmp/live-stats.out" >/dev/null
grep -Fx 'rpz_tcp_only_actions=5' "$tmp/live-stats.out" >/dev/null
grep -Fx 'rpz_local_data_actions=6' "$tmp/live-stats.out" >/dev/null
grep -Fx 'rpz_disabled_actions=0' "$tmp/live-stats.out" >/dev/null
grep -Fx 'rpz_cname_override_actions=0' "$tmp/live-stats.out" >/dev/null
grep -Fx 'blocked_queries=7' "$tmp/live-stats.out" >/dev/null
grep -F 'Sum of authoritative Unbound RPZ' "$tmp/live-stats.out" >/dev/null
grep -Fx 'per_device_queries=unavailable' "$tmp/live-stats.out" >/dev/null
! grep -E '(^|[. ])(blocked|visited|queried_domain)=[^u]' "$tmp/live-stats.out" >/dev/null
! grep -F 'example.' "$tmp/live-stats.out" >/dev/null

# Missing any of the three blocking action counters must not fabricate a total.
cat > "$tmp/bin/unbound-control" <<'PARTIAL_CONTROL'
#!/bin/sh
cat <<'COUNTERS'
total.num.queries=12345
num.rpz.action.nxdomain=4
num.rpz.action.drop=1
COUNTERS
PARTIAL_CONTROL
chmod +x "$tmp/bin/unbound-control"
run_cli stats > "$tmp/partial-rpz.out"
grep -Fx 'rpz_counters_status=available' "$tmp/partial-rpz.out" >/dev/null
grep -Fx 'blocked_queries=unavailable' "$tmp/partial-rpz.out" >/dev/null
grep -F 'did not expose all RPZ NXDOMAIN, NODATA and DROP' "$tmp/partial-rpz.out" >/dev/null
cat > "$tmp/bin/unbound-control" <<'MOCK_CONTROL'
#!/bin/sh
[ "$1" = -c ] && [ -r "$2" ] || exit 2
[ "${3:-}" = stats_noreset ] || exit 2
cat <<'COUNTERS'
thread0.num.queries=12345
thread0.num.cachehits=100
thread0.num.cachemiss=200
total.num.queries=12345
total.num.cachehits=100
total.num.cachemiss=200
num.answer.rcode.NXDOMAIN=55
num.rpz.action.nxdomain=4
num.rpz.action.nodata=2
num.rpz.action.drop=1
num.rpz.action.passthru=3
num.rpz.action.tcp-only=5
num.rpz.action.local-data=6
num.rpz.action.disabled=0
num.rpz.action.cname-override=0
time.up=300.25
COUNTERS
MOCK_CONTROL
chmod +x "$tmp/bin/unbound-control"
if run_cli stats snapshot > "$tmp/disabled-snapshot.out" 2>&1; then
  echo 'stats snapshot unexpectedly ran while statistics were disabled' >&2
  exit 1
fi
TEST_STATS_ENABLED=1
export TEST_STATS_ENABLED
# An expired row is pruned; retained rows contain aggregate counters only.
# A simultaneous feed refresh must not suppress this independent counter job.
now=$(date +%s)
printf '%s\t1\t1\t0\t0\t1\n' "$((now - 8 * 86400))" > "$tmp/data/statistics.tsv"
mkdir "$tmp/run/refresh.lock"
printf '%s\n' "$$" > "$tmp/run/refresh.lock/pid"
run_cli stats snapshot > "$tmp/snapshot.out"
[ ! -d "$tmp/run/statistics.lock" ]
rm -rf "$tmp/run/refresh.lock"
grep -F 'Statistics snapshot stored' "$tmp/snapshot.out" >/dev/null
[ "$(wc -l < "$tmp/data/statistics.tsv" | tr -d ' ')" = 1 ]
[ "$(awk -F '\t' 'NF == 6 && $2 == 12345 && $6 == 300.25 { print "ok" }' "$tmp/data/statistics.tsv")" = ok ]
! grep -E 'example\\.|https?://' "$tmp/data/statistics.tsv" >/dev/null
run_cli history stats > "$tmp/history.out"
grep -F 'total_queries' "$tmp/history.out" >/dev/null
grep -F '12345' "$tmp/history.out" >/dev/null
mkdir "$tmp/run/statistics.lock"
printf '%s\n' "$$" > "$tmp/run/statistics.lock/pid"
if run_cli stats snapshot > "$tmp/locked-snapshot.out" 2>&1; then
  echo 'concurrent statistics snapshot unexpectedly acquired the stats lock' >&2
  exit 1
fi
rm -rf "$tmp/run/statistics.lock"

# If the control socket or command is not usable, the UI gets an honest
# unavailable result rather than fabricated counters.
cat > "$tmp/bin/unbound-control" <<'FAIL_CONTROL'
#!/bin/sh
exit 1
FAIL_CONTROL
chmod +x "$tmp/bin/unbound-control"
run_cli stats > "$tmp/unavailable.out"
grep -Fx 'statistics_status=unavailable' "$tmp/unavailable.out" >/dev/null
grep -Fx 'blocked_queries=unavailable' "$tmp/unavailable.out" >/dev/null
printf 'Unbound privacy-preserving counters and opt-in snapshot history: PASS\n'
