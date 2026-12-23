#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
mkdir -p "$tmp/bin" "$tmp/run" "$tmp/data" "$tmp/cache"
export STEALTH_ADBLOCK_LIB_DIR="$ROOT/packages/stealth-adblock/files/usr/lib/stealth-adblock"
export STEALTH_ADBLOCK_RUNTIME_DIR="$tmp/run"
export STEALTH_ADBLOCK_DATA_DIR="$tmp/data"
export STEALTH_ADBLOCK_CACHE_DIR="$tmp/cache"
export TEST_UCI_LOG="$tmp/uci.log"
: > "$TEST_UCI_LOG"
cat > "$tmp/bin/uci" <<'UCI'
#!/bin/sh
printf '%s\n' "$*" >> "$TEST_UCI_LOG"
case "$*" in
  '-q show network')
    [ "${TEST_EMPTY_NETWORK:-0}" = 1 ] && exit 0
    cat <<'OUT'
network.loopback=interface
network.loopback.proto='static'
network.loopback.device='lo'
network.lan=interface
network.lan.proto='static'
network.lan.device='br-lan'
network.lan.ipaddr='192.168.1.1'
network.lan.ip6addr='fd12:3456::1/64'
network.guest=interface
network.guest.proto='static'
network.guest.device='br-guest'
network.guest.ipaddr='192.168.20.1'
OUT
    ;;
  '-q show dhcp')
    cat <<'OUT'
dhcp.cfg001=dnsmasq
dhcp.lan=dhcp
dhcp.lan.interface='lan'
dhcp.lan.dhcpv4='server'
dhcp.lan.dhcpv6='server'
dhcp.lan.ra='server'
dhcp.lan.ra_dns='1'
dhcp.lan.dhcp_option='6,192.168.1.1'
dhcp.guest=dhcp
dhcp.guest.interface='guest'
dhcp.guest.dhcpv4='server'
dhcp.guest.dhcpv6='disabled'
dhcp.guest.ra='disabled'
OUT
    ;;
  '-q get network.loopback.proto') echo static;;
  '-q get network.loopback.device') echo lo;;
  '-q get network.loopback.ifname') :;;
  '-q get network.loopback.ipaddr') :;;
  '-q get network.loopback.ip6addr') :;;
  '-q get network.lan.proto') echo static;;
  '-q get network.lan.device') echo br-lan;;
  '-q get network.lan.ifname') :;;
  '-q get network.lan.ipaddr') echo 192.168.1.1;;
  '-q get network.lan.ip6addr') echo fd12:3456::1/64;;
  '-q get network.guest.proto') echo static;;
  '-q get network.guest.device') echo br-guest;;
  '-q get network.guest.ifname') :;;
  '-q get network.guest.ipaddr') echo 192.168.20.1;;
  '-q get network.guest.ip6addr') :;;
  '-q get dhcp.lan.interface') echo lan;;
  '-q get dhcp.lan.dhcpv4') echo server;;
  '-q get dhcp.lan.dhcpv6') echo server;;
  '-q get dhcp.lan.ra') echo server;;
  '-q get dhcp.lan.ra_dns') echo 1;;
  '-q get dhcp.lan.dns') :;;
  '-q get dhcp.guest.interface') echo guest;;
  '-q get dhcp.guest.dhcpv4') echo server;;
  '-q get dhcp.guest.dhcpv6') echo disabled;;
  '-q get dhcp.guest.ra') echo disabled;;
  '-q get dhcp.guest.ra_dns') :;;
  '-q get dhcp.guest.dns') :;;
  '-q get dhcp.cfg001.port') echo 53;;
  '-q get dhcp.cfg001.bind_interfaces') echo 1;;
  *) echo "unexpected UCI call: $*" >&2; exit 2;;
esac
UCI
chmod +x "$tmp/bin/uci"
export PATH="$tmp/bin:$PATH"
CLI="$ROOT/packages/stealth-adblock/files/usr/sbin/stealth-adblock"
"$CLI" network-policy inspect > "$tmp/audit.txt"
grep -Fx 'inspection=read-only' "$tmp/audit.txt" >/dev/null
grep -Fx 'network_interfaces=3' "$tmp/audit.txt" >/dev/null
grep -Fx 'dhcp_sections=2' "$tmp/audit.txt" >/dev/null
grep -Fx 'dnsmasq_instances=1' "$tmp/audit.txt" >/dev/null
grep -Fx 'interface_lan_ipv4=192.168.1.1' "$tmp/audit.txt" >/dev/null
grep -Fx 'interface_lan_ipv6=fd12:3456::1/64' "$tmp/audit.txt" >/dev/null
grep -Fx 'dhcp_lan_ipv4_dns_option6=explicit' "$tmp/audit.txt" >/dev/null
grep -Fx 'dhcp_lan_ra_mode=server' "$tmp/audit.txt" >/dev/null
grep -Fx 'dhcp_lan_ra_dns_mode=1' "$tmp/audit.txt" >/dev/null
grep -Fx 'dhcp_guest_ipv4_dns_option6=not_explicit' "$tmp/audit.txt" >/dev/null
grep -Fx 'dnsmasq_cfg001_port=53' "$tmp/audit.txt" >/dev/null
grep -Fx 'per_network_enforcement=not_implemented' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_enforcement=not_implemented' "$tmp/audit.txt" >/dev/null
grep -Fx 'firewall_modified=0' "$tmp/audit.txt" >/dev/null
grep -Fx 'dhcp_modified=0' "$tmp/audit.txt" >/dev/null
grep -Fx 'ra_modified=0' "$tmp/audit.txt" >/dev/null
# UCI was queried but no mutating UCI operation was attempted.
if grep -E '(^| )(set|add|delete|rename|commit|revert|import|export)( |$)' "$TEST_UCI_LOG" >/dev/null; then
  echo 'network policy inspection unexpectedly attempted a UCI mutation' >&2; exit 1
fi
# Per-run scratch inventory must be cleaned up after a normal scan.
[ -z "$(find "$tmp/run" -type f -print -quit)" ]

# An empty topology takes an early return but must still retire both scratch
# snapshots rather than leaking files in the persistent runtime directory.
TEST_EMPTY_NETWORK=1
export TEST_EMPTY_NETWORK
"$CLI" network-policy inspect > "$tmp/empty-audit.txt"
grep -Fx 'network_inventory=empty-or-unavailable' "$tmp/empty-audit.txt" >/dev/null
[ -z "$(find "$tmp/run" -type f -print -quit)" ]

echo 'network policy read-only audit, empty-topology cleanup and no-mutation checks: PASS'
