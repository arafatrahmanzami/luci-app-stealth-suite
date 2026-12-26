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
  '-q get stealth-adblock.main.statistics_include_device_identity')
    case "$TEST_DNSMASQ_DEVICE_IDENTITY" in 1) echo 1;; *) echo 0;; esac
    ;;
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
export STEALTH_ADBLOCK_DHCP_LEASE_FILE="$tmp/log/dhcp.leases"
export STEALTH_ADBLOCK_IPV6_NEIGHBOR_FILE="$tmp/log/ipv6-neighbors"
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
run_cli stats snapshot > "$tmp/snapshot-one.out"
history_file="$tmp/data/dnsmasq-client-statistics.tsv"
[ -s "$history_file" ]
[ "$(wc -l < "$history_file" | tr -d ' ')" = 4 ]
! grep -E 'ads[.]example|tracker[.]example|example[.]net|ipv6-client' "$history_file" >/dev/null
run_cli stats snapshot > "$tmp/snapshot-repeat.out"
[ "$(wc -l < "$history_file" | tr -d ' ')" = 4 ]
printf '%s\n' 'Dec 25 10:00:04 router dnsmasq[123]: 21 192.168.1.10/43122 query[A] new-domain.example from 192.168.1.10' >> "$TEST_DNSMASQ_LOG"
run_cli stats snapshot > "$tmp/snapshot-two.out"
[ "$(wc -l < "$history_file" | tr -d ' ')" = 5 ]
! grep -F 'new-domain.example' "$history_file" >/dev/null
run_cli stats > "$tmp/persistent-stats.out"
grep -Fx 'statistics_adapter=dnsmasq-logread-extra-persistent' "$tmp/persistent-stats.out" >/dev/null
grep -Fx 'queries_observed=5' "$tmp/persistent-stats.out" >/dev/null
grep -Fx 'client[192.168.1.10].queries=3' "$tmp/persistent-stats.out" >/dev/null
grep -Fx 'client[192.168.1.11].queries=1' "$tmp/persistent-stats.out" >/dev/null
grep -Fx 'client[fd01::5].queries=1' "$tmp/persistent-stats.out" >/dev/null
grep -Fx 'blocked_query_counts=unavailable' "$tmp/persistent-stats.out" >/dev/null
run_cli history stats > "$tmp/persistent-history.out"
grep -F '192.168.1.10' "$tmp/persistent-history.out" >/dev/null
grep -F 'domain names are not stored' "$tmp/persistent-history.out" >/dev/null


# Device attribution is a separate opt-in data set. IPv4 uses unexpired DHCPv4
# leases; IPv6 uses current neighbor entries with a valid link-layer MAC.
cat > "$STEALTH_ADBLOCK_DHCP_LEASE_FILE" <<'LEASES'
4000000000 02:00:00:00:00:10 192.168.1.10 tablet-1 *
4000000000 02:00:00:00:00:11 192.168.1.11 laptop-1 *
1 02:00:00:00:00:12 192.168.1.12 expired-device *
4000000000 invalid-mac 192.168.1.13 invalid-device *
LEASES
cat > "$STEALTH_ADBLOCK_IPV6_NEIGHBOR_FILE" <<'NEIGHBORS'
fd01::5 dev br-voucher lladdr 02:00:00:00:00:10 REACHABLE
fd01::6 dev br-voucher lladdr invalid-mac REACHABLE
ff02::1 dev br-voucher lladdr 02:00:00:00:00:11 REACHABLE
NEIGHBORS
TEST_DNSMASQ_DEVICE_IDENTITY=1
export TEST_DNSMASQ_DEVICE_IDENTITY
printf '%s\n' 'Dec 25 10:00:05 router dnsmasq[123]: 22 192.168.1.10/43123 query[A] private-new.example from 192.168.1.10' >> "$TEST_DNSMASQ_LOG"
printf '%s\n' 'Dec 25 10:00:06 router dnsmasq[123]: 23 192.168.1.11/43211 query[AAAA] private-new.example from 192.168.1.11' >> "$TEST_DNSMASQ_LOG"
printf '%s\n' 'Dec 25 10:00:07 router dnsmasq[123]: 24 192.168.1.12/43212 query[A] private-new.example from 192.168.1.12' >> "$TEST_DNSMASQ_LOG"
printf '%s\n' 'Dec 25 10:00:07 router dnsmasq[123]: 27 fd01::5/54322 query[AAAA] private-new.example from fd01::5' >> "$TEST_DNSMASQ_LOG"
run_cli stats snapshot > "$tmp/snapshot-device-one.out"
identity_file="$tmp/data/dnsmasq-client-devices.tsv"
[ -s "$identity_file" ]
[ "$(wc -l < "$identity_file" | tr -d ' ')" = 3 ]
! grep -E 'private-new[.]example|ads[.]example|tracker[.]example' "$identity_file" >/dev/null
grep -F '02:00:00:00:00:10' "$identity_file" >/dev/null
grep -F 'tablet-1' "$identity_file" >/dev/null
! grep -F 'expired-device' "$identity_file" >/dev/null
! grep -E 'fd01::6|ff02::1' "$identity_file" >/dev/null
run_cli stats > "$tmp/device-stats-one.out"
grep -Fx 'device_identity=dhcpv4_lease_or_ipv6_neighbor_mac_best_effort_not_authentication' "$tmp/device-stats-one.out" >/dev/null
grep -Fx 'client_device[02:00:00:00:00:10].hostname=tablet-1' "$tmp/device-stats-one.out" >/dev/null
grep -Fx 'client_device[02:00:00:00:00:10].queries=2' "$tmp/device-stats-one.out" >/dev/null
grep -Fx 'client_device[02:00:00:00:00:11].hostname=laptop-1' "$tmp/device-stats-one.out" >/dev/null
! grep -F '02:00:00:00:00:12' "$tmp/device-stats-one.out" >/dev/null
! grep -E 'private-new[.]example|ads[.]example|tracker[.]example' "$tmp/device-stats-one.out" >/dev/null

printf '%s\n' 'Dec 25 10:00:08 router dnsmasq[123]: 25 192.168.1.10/43124 query[A] next-private.example from 192.168.1.10' >> "$TEST_DNSMASQ_LOG"
run_cli stats snapshot > "$tmp/snapshot-device-two.out"
run_cli stats > "$tmp/device-stats-two.out"
grep -Fx 'client_device[02:00:00:00:00:10].queries=3' "$tmp/device-stats-two.out" >/dev/null
[ "$(wc -l < "$identity_file" | tr -d ' ')" = 4 ]

# Missing DHCP lease data is a soft identity-attribution miss. The regular
# per-IP statistics snapshot must still succeed and retain its history.
STEALTH_ADBLOCK_DHCP_LEASE_FILE="$tmp/log/missing.leases"
export STEALTH_ADBLOCK_DHCP_LEASE_FILE
printf '%s\n' 'Dec 25 10:00:09 router dnsmasq[123]: 26 192.168.1.10/43125 query[A] no-lease.example from 192.168.1.10' >> "$TEST_DNSMASQ_LOG"
run_cli stats snapshot > "$tmp/snapshot-no-lease-file.out"
run_cli stats > "$tmp/stats-no-lease-file.out"
grep -Fx 'statistics_status=available' "$tmp/stats-no-lease-file.out" >/dev/null
grep -Fx 'client_device[02:00:00:00:00:10].queries=3' "$tmp/stats-no-lease-file.out" >/dev/null
! grep -F 'no-lease.example' "$identity_file" >/dev/null
[ "$(wc -l < "$identity_file" | tr -d ' ')" = 4 ]

STEALTH_ADBLOCK_DHCP_LEASE_FILE="$tmp/log/dhcp.leases"
export STEALTH_ADBLOCK_DHCP_LEASE_FILE
# Missing IPv6 neighbor data is a soft attribution miss. Client-IP statistics
# still include the observation, while no IPv6 device row is fabricated.
STEALTH_ADBLOCK_IPV6_NEIGHBOR_FILE="$tmp/log/missing-neighbors"
export STEALTH_ADBLOCK_IPV6_NEIGHBOR_FILE
printf '%s\n' 'Dec 25 10:00:10 router dnsmasq[123]: 28 fd01::5/54323 query[AAAA] missing-neighbor.example from fd01::5' >> "$TEST_DNSMASQ_LOG"
run_cli stats snapshot > "$tmp/snapshot-no-neighbor.out"
run_cli stats > "$tmp/stats-no-neighbor.out"
grep -Fx 'statistics_status=available' "$tmp/stats-no-neighbor.out" >/dev/null
grep -Fx 'client[fd01::5].queries=3' "$tmp/stats-no-neighbor.out" >/dev/null
! grep -F 'missing-neighbor.example' "$identity_file" >/dev/null
[ "$(wc -l < "$identity_file" | tr -d ' ')" = 4 ]
TEST_DNSMASQ_DEVICE_IDENTITY=0
export TEST_DNSMASQ_DEVICE_IDENTITY
run_cli stats snapshot > "$tmp/snapshot-device-disabled.out"
[ ! -e "$identity_file" ]
run_cli stats > "$tmp/device-stats-disabled.out"
grep -Fx 'device_identity=client_ip_only_not_authentication' "$tmp/device-stats-disabled.out" >/dev/null
grep -Fx 'device_identity_collection=disabled' "$tmp/device-stats-disabled.out" >/dev/null

printf 'dnsmasq extra-query per-client IP aggregation, privacy and opt-in checks: PASS\n'
