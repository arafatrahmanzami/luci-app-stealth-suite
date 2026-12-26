#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
mkdir -p "$tmp/bin" "$tmp/data" "$tmp/cache" "$tmp/run" "$tmp/log"
printf 'dnsmasq\n' > "$tmp/data/active-resolver"

cat > "$tmp/bin/uci" <<'UCI'
#!/bin/sh
case "$*" in
  '-q get stealth-adblock.main.statistics_enabled') echo 1;;
  '-q get stealth-adblock.main.statistics_retention_days') echo 7;;
  '-q show dhcp')
    cat <<EOF
dhcp.cfg001=dnsmasq
dhcp.cfg001.logqueries='${TEST_DNSMASQ_LOGQUERIES:-1}'
EOF
    ;;
  *) exit 2 ;;
esac
UCI

cat > "$tmp/bin/logread" <<'LOGREAD'
#!/bin/sh
[ "${1:-}" = -e ] && [ "${2:-}" = dnsmasq ] || exit 2
cat "$TEST_DNSMASQ_LOG"
LOGREAD
chmod +x "$tmp/bin/uci" "$tmp/bin/logread"

cat > "$tmp/log/dnsmasq.log" <<'LOGS'
Dec 25 10:00:00 router dnsmasq[123]: 17 192.168.1.10/43120 query[A] ads.example from 192.168.1.10
Dec 25 10:00:00 router dnsmasq[123]: 17 192.168.1.10/43120 forwarded ads.example to 192.0.2.53
Dec 25 10:00:01 router dnsmasq[123]: 18 192.168.1.10/43121 query[AAAA] example.net from 192.168.1.10
Dec 25 10:00:02 router dnsmasq[123]: 19 192.168.1.11/43210 query[A] tracker.example from 192.168.1.11
Dec 25 10:00:03 router dnsmasq[123]: 20 fd01::5/54321 query[A] ipv6-client.example from fd01::5
LOGS

export PATH="$tmp/bin:$PATH"
export TEST_DNSMASQ_LOG="$tmp/log/dnsmasq.log"
export STEALTH_ADBLOCK_LIB_DIR="$ROOT/packages/stealth-adblock/files/usr/lib/stealth-adblock"
export STEALTH_ADBLOCK_DATA_DIR="$tmp/data"
export STEALTH_ADBLOCK_CACHE_DIR="$tmp/cache"
export STEALTH_ADBLOCK_RUNTIME_DIR="$tmp/run"
CLI="$ROOT/packages/stealth-adblock/files/usr/sbin/stealth-adblock"
run_cli() {
  if [ -n "${TEST_SHELL:-}" ]; then $TEST_SHELL "$CLI" "$@"; else "$CLI" "$@"; fi
}

run_cli stats > "$tmp/stats.out"
grep -Fx 'statistics_status=available' "$tmp/stats.out" >/dev/null
grep -Fx 'statistics_adapter=dnsmasq-logread-extra' "$tmp/stats.out" >/dev/null
grep -Fx 'dnsmasq_query_logging=enabled_by_administrator' "$tmp/stats.out" >/dev/null
grep -Fx 'query_window=current_syslog_ring_buffer_only' "$tmp/stats.out" >/dev/null
grep -Fx 'queries_observed=4' "$tmp/stats.out" >/dev/null
grep -Fx 'client[192.168.1.10].queries=2' "$tmp/stats.out" >/dev/null
grep -Fx 'client[192.168.1.11].queries=1' "$tmp/stats.out" >/dev/null
grep -Fx 'client[fd01::5].queries=1' "$tmp/stats.out" >/dev/null
grep -Fx 'per_device_queries=client_ip_scoped_observations' "$tmp/stats.out" >/dev/null
grep -Fx 'device_identity=client_ip_only_not_authentication' "$tmp/stats.out" >/dev/null
grep -Fx 'domain_names_emitted=0' "$tmp/stats.out" >/dev/null
grep -Fx 'domain_names_persisted=0' "$tmp/stats.out" >/dev/null
! grep -E 'ads[.]example|tracker[.]example|example[.]net|ipv6-client' "$tmp/stats.out" >/dev/null

# The adapter must not turn on dnsmasq logging or fabricate counts when it is off.
TEST_DNSMASQ_LOGQUERIES=0
export TEST_DNSMASQ_LOGQUERIES
run_cli stats > "$tmp/disabled.out"
grep -Fx 'statistics_status=unavailable' "$tmp/disabled.out" >/dev/null
grep -Fx 'dnsmasq_query_logging=not_verified_or_disabled' "$tmp/disabled.out" >/dev/null
grep -Fx 'per_device_queries=unavailable' "$tmp/disabled.out" >/dev/null
! grep -F 'client[' "$tmp/disabled.out" >/dev/null

# Periodic snapshots retain only client-IP aggregates and opaque event IDs.
unset TEST_DNSMASQ_LOGQUERIES
"$CLI" stats snapshot > "$tmp/snapshot-one.out"
history_file="$tmp/data/dnsmasq-client-statistics.tsv"
[ -s "$history_file" ]
[ "$(wc -l < "$history_file" | tr -d ' ')" = 4 ]
! grep -E 'ads[.]example|tracker[.]example|example[.]net|ipv6-client' "$history_file" >/dev/null
"$CLI" stats snapshot > "$tmp/snapshot-repeat.out"
[ "$(wc -l < "$history_file" | tr -d ' ')" = 4 ]
printf '%s\n' 'Dec 25 10:00:04 router dnsmasq[123]: 21 192.168.1.10/43122 query[A] new-domain.example from 192.168.1.10' >> "$TEST_DNSMASQ_LOG"
"$CLI" stats snapshot > "$tmp/snapshot-two.out"
[ "$(wc -l < "$history_file" | tr -d ' ')" = 5 ]
! grep -F 'new-domain.example' "$history_file" >/dev/null
"$CLI" stats > "$tmp/persistent-stats.out"
grep -Fx 'statistics_adapter=dnsmasq-logread-extra-persistent' "$tmp/persistent-stats.out" >/dev/null
grep -Fx 'queries_observed=5' "$tmp/persistent-stats.out" >/dev/null
grep -Fx 'client[192.168.1.10].queries=3' "$tmp/persistent-stats.out" >/dev/null
grep -Fx 'client[192.168.1.11].queries=1' "$tmp/persistent-stats.out" >/dev/null
grep -Fx 'client[fd01::5].queries=1' "$tmp/persistent-stats.out" >/dev/null
grep -Fx 'blocked_query_counts=unavailable' "$tmp/persistent-stats.out" >/dev/null
"$CLI" history stats > "$tmp/persistent-history.out"
grep -F '192.168.1.10' "$tmp/persistent-history.out" >/dev/null
grep -F 'domain names are not stored' "$tmp/persistent-history.out" >/dev/null


printf 'dnsmasq extra-query per-client IP aggregation, privacy and opt-in checks: PASS\n'
