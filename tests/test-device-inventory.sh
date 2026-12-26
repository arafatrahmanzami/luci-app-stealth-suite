#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
CORE="$ROOT/packages/stealth-suite-core/files"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
mkdir -p "$tmp/bin" "$tmp/etc/config" "$tmp/run"
: > "$tmp/etc/config/stealth-suite"

cat > "$tmp/bin/ip" <<'IP'
#!/bin/sh
[ "${1:-}" = neigh ] && [ "${2:-}" = show ] || exit 2
[ "${TEST_IP_NO_NEIGH:-0}" = 0 ] || exit 1
cat "$TEST_IP_NEIGH_FILE"
IP
chmod +x "$tmp/bin/ip"

cat > "$tmp/bin/iw" <<'IW'
#!/bin/sh
case "$*" in
  dev) cat "$TEST_IW_DEV_FILE";;
  "dev wlan0 station dump") cat "$TEST_IW_STATION_FILE";;
  *) exit 2;;
esac
IW
chmod +x "$tmp/bin/iw"

cat > "$tmp/bin/uci" <<'UCI'
#!/bin/sh
printf '%s\n' "$*" >> "$TEST_UCI_LOG"
case "$*" in
  "-q show stealth-suite")
    printf '%s\n' 'stealth-suite.phone=device_label' 'stealth-suite.printer=device_label'
    ;;
  "-q get stealth-suite.phone.mac") printf 'AA:BB:CC:DD:EE:01\n';;
  "-q get stealth-suite.phone.label") printf 'Family Phone\n';;
  "-q get stealth-suite.printer.mac") printf 'CC:DD:EE:FF:00:02\n';;
  "-q get stealth-suite.printer.label") printf 'Office Printer\n';;
  *) echo "unexpected or mutating UCI call: $*" >&2; exit 2;;
esac
UCI
chmod +x "$tmp/bin/uci"

now=$(date +%s)
printf '%s\n' \
  "$((now + 600)) aa:bb:cc:dd:ee:01 192.0.2.10 phone *" \
  "$((now - 600)) aa:bb:cc:dd:ee:99 192.0.2.99 expired *" > "$tmp/dhcp.leases"
cat > "$tmp/ip.neigh" <<'NEIGH'
192.0.2.10 dev br-lan lladdr aa:bb:cc:dd:ee:01 REACHABLE
2001:db8::10 dev br-lan lladdr aa:bb:cc:dd:ee:01 STALE
192.0.2.20 dev br-guest lladdr bb:cc:dd:ee:ff:02 DELAY
NEIGH
cat > "$tmp/iw.dev" <<'IWDEV'
phy#0
	Interface wlan0
		type AP
IWDEV
cat > "$tmp/iw.stations" <<'STATIONS'
Station aa:bb:cc:dd:ee:01 (on wlan0)
	inactive time: 10 ms
STATIONS
cat > "$tmp/arp" <<'ARP'
IP address       HW type     Flags       HW address            Mask     Device
192.0.2.30       0x1         0x2         dd:ee:ff:00:11:22     *        br-lan
ARP

export PATH="$tmp/bin:$PATH"
export STEALTH_SUITE_LIB_DIR="$CORE/usr/lib/stealth-suite"
export STEALTH_SUITE_CONFIG="$tmp/etc/config/stealth-suite"
export STEALTH_SUITE_IP_BIN="$tmp/bin/ip"
export STEALTH_SUITE_IW_BIN="$tmp/bin/iw"
export STEALTH_SUITE_UCI_BIN="$tmp/bin/uci"
export STEALTH_SUITE_DHCP_LEASES="$tmp/dhcp.leases"
export STEALTH_SUITE_ARP_TABLE="$tmp/arp"
export TEST_IP_NEIGH_FILE="$tmp/ip.neigh"
export TEST_IW_DEV_FILE="$tmp/iw.dev"
export TEST_IW_STATION_FILE="$tmp/iw.stations"
export TEST_UCI_LOG="$tmp/uci.log"

CLI="$CORE/usr/sbin/stealth-suite"
run_cli() {
  if [ "${STEALTH_SUITE_TEST_BUSYBOX:-0}" = 1 ]; then busybox ash "$CLI" "$@"; else "$CLI" "$@"; fi
}

run_cli devices > "$tmp/devices.out"
grep -F '192.0.2.10,2001:db8::10' "$tmp/devices.out" >/dev/null
grep -F 'Family Phone' "$tmp/devices.out" >/dev/null
grep -F 'wifi-associated' "$tmp/devices.out" >/dev/null
grep -F 'associated (Wi-Fi)' "$tmp/devices.out" >/dev/null
grep -F '192.0.2.20' "$tmp/devices.out" >/dev/null
grep -F 'Office Printer' "$tmp/devices.out" >/dev/null
if grep -F '192.0.2.99' "$tmp/devices.out" >/dev/null; then
  echo 'expired DHCP lease unexpectedly appeared in inventory' >&2; exit 1
fi
# The same MAC observed via DHCP, IPv4/IPv6 NDP, Wi-Fi and label is shown once.
[ "$(grep -c '^aa:bb:cc:dd:ee:01[[:space:]]' "$tmp/devices.out")" -eq 1 ]
if grep -E '(^|[[:space:]])(set|commit|delete)([[:space:]]|$)' "$tmp/uci.log" >/dev/null; then
  echo 'device inventory unexpectedly attempted a UCI mutation' >&2; exit 1
fi

# BusyBox ip applets without neigh support fall back to /proc/net/arp.
TEST_IP_NO_NEIGH=1
export TEST_IP_NO_NEIGH
run_cli devices > "$tmp/fallback.out" 2> "$tmp/fallback.err"
grep -F 'dd:ee:ff:00:11:22' "$tmp/fallback.out" >/dev/null
grep -F 'arp-cache' "$tmp/fallback.out" >/dev/null
grep -F '/proc/net/arp fallback' "$tmp/fallback.err" >/dev/null

# Bound the joined result set on low-memory devices.
awk -v expiry="$((now + 600))" 'BEGIN {
  for (i = 1; i <= 1025; i++) {
    h = sprintf("%012x", i)
    mac = substr(h,1,2) ":" substr(h,3,2) ":" substr(h,5,2) ":" substr(h,7,2) ":" substr(h,9,2) ":" substr(h,11,2)
    printf "%d %s 198.51.100.%d device%d *\n", expiry, mac, (i % 250) + 1, i
  }
}' > "$tmp/many.leases"
STEALTH_SUITE_DHCP_LEASES="$tmp/many.leases" run_cli devices > "$tmp/capped.out"
grep -F 'Inventory capped at 1024 unique MAC addresses' "$tmp/capped.out" >/dev/null
[ "$(grep -c -E '^[0-9a-f]{2}(:[0-9a-f]{2}){5}[[:space:]]' "$tmp/capped.out")" -eq 1024 ]

printf 'read-only device inventory, DHCP expiry, IPv4/IPv6 neighbors, Wi-Fi merge, labels, ARP fallback and output bounds: PASS\n'
