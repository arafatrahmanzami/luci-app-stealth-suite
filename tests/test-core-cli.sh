#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
CORE="$ROOT/packages/stealth-suite-core/files"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
mkdir -p "$TMP/bin"
: > "$TMP/mutations"
cat > "$TMP/bin/apk" <<'STUB'
#!/bin/sh
case "$1:$2" in
  info:-e) case "$3" in pbr|mwan3|mwan4|dnsmasq) exit 0;; *) exit 1;; esac ;;
  info:-v) printf '%s\n' "$3-9.9-r1" ;;
  *) exit 1 ;;
esac
STUB
cat > "$TMP/bin/ip" <<'STUB'
#!/bin/sh
case "$*" in
  '-4 rule show') echo '0: from all lookup local' ;;
  '-6 rule show') echo '0: from all lookup local' ;;
  '-4 route show table all') echo 'default via 192.0.2.1 dev eth0' ;;
  '-6 route show table all') echo 'default via 2001:db8::1 dev eth0' ;;
  '-o link show') echo '2: eth0: <UP>' ;;
  '-o -4 addr show') echo '2: eth0 inet 192.0.2.2/24' ;;
  '-o -6 addr show') echo '2: eth0 inet6 2001:db8::2/64' ;;
  'neigh show') echo '192.0.2.1 dev eth0 lladdr 02:00:00:00:00:01 REACHABLE' ;;
  *) echo "unexpected ip call: $*" >> "$SS_TEST_MUTATIONS"; exit 90 ;;
esac
STUB
cat > "$TMP/bin/nft" <<'STUB'
#!/bin/sh
case "$*" in
  --version) echo 'nftables v1.1.1' ;;
  'list tables') echo 'table inet fw4' ;;
  *) echo "unexpected nft mutation/probe: $*" >> "$SS_TEST_MUTATIONS"; exit 90 ;;
esac
STUB
cat > "$TMP/bin/fw4" <<'STUB'
#!/bin/sh
[ "$1" = '-V' ] && { echo 'fw4 2026.1'; exit 0; }
echo "unexpected fw4 call: $*" >> "$SS_TEST_MUTATIONS"; exit 90
STUB
cat > "$TMP/bin/sysctl" <<'STUB'
#!/bin/sh
[ "$1" = '-n' ] || { echo "unexpected sysctl write/list: $*" >> "$SS_TEST_MUTATIONS"; exit 90; }
case "$2" in
 net.ipv4.tcp_syncookies) echo 1 ;;
 net.ipv4.conf.all.accept_redirects|net.ipv6.conf.all.accept_redirects) echo 0 ;;
 net.ipv4.icmp_ratelimit) echo 1000 ;;
 net.core.rmem_max|net.core.wmem_max) echo 212992 ;;
 *) exit 1 ;;
esac
STUB
cat > "$TMP/bin/ubus" <<'STUB'
#!/bin/sh
[ "$1" = call ] && [ "$2" = network.interface ] && [ "$3" = dump ] && {
  printf '{"interface":[{"interface":"wan","device":"eth0","up":true}]}'
  exit 0
}
exit 1
STUB
cat > "$TMP/bin/uci" <<'STUB'
#!/bin/sh
[ "$1" = -q ] && [ "$2" = get ] || exit 1
case "$3" in
 firewall.@defaults[0].flow_offloading) echo 1 ;;
 firewall.@defaults[0].flow_offloading_hw) echo 0 ;;
 stealth-suite.main.enabled) echo 0 ;;
 stealth-suite.main.safe_mode) echo 1 ;;
 *) exit 1 ;;
esac
STUB
cat > "$TMP/bin/iw" <<'STUB'
#!/bin/sh
case "$*" in 'dev') echo 'phy#0'; echo 'Interface wlan0' ;;
 'dev wlan0 station dump') echo 'Station 02:00:00:00:00:02 (on wlan0)' ;;
 *) exit 0 ;;
esac
STUB
cat > "$TMP/bin/tc" <<'STUB'
#!/bin/sh
exit 0
STUB
chmod +x "$TMP/bin/"*
export PATH="$TMP/bin:/usr/bin:/bin"
export SS_TEST_MUTATIONS="$TMP/mutations"
export STEALTH_SUITE_LIB_DIR="$CORE/usr/lib/stealth-suite"
export STEALTH_SUITE_CONFIG="$CORE/etc/config/stealth-suite"
export STEALTH_SUITE_SYSCTL_BIN=sysctl
CLI="$CORE/usr/sbin/stealth-suite"
run_cli() {
  if [ "${STEALTH_SUITE_TEST_BUSYBOX:-0}" = 1 ]; then busybox ash "$CLI" "$@"; else "$CLI" "$@"; fi
}

run_cli --help | grep -F 'stealth-suite multiwan inspect' >/dev/null
run_cli capabilities --json > "$TMP/capabilities.json"
grep -F '"pbr":true' "$TMP/capabilities.json" >/dev/null
grep -F '"mwan3":true' "$TMP/capabilities.json" >/dev/null
grep -F '"mwan4":true' "$TMP/capabilities.json" >/dev/null
run_cli interfaces > "$TMP/interfaces.json"
grep -F '"interface":"wan"' "$TMP/interfaces.json" >/dev/null
run_cli multiwan inspect > "$TMP/multiwan"
grep -F 'CONFLICT: mwan3 and mwan4' "$TMP/multiwan" >/dev/null
run_cli firewall inspect > "$TMP/firewall"
grep -F 'table inet fw4' "$TMP/firewall" >/dev/null
run_cli tunables list > "$TMP/tunables"
grep -F 'net.ipv4.tcp_syncookies' "$TMP/tunables" >/dev/null
run_cli presence inspect > "$TMP/presence"
grep -F 'not identity proof' "$TMP/presence" >/dev/null
run_cli status > "$TMP/status"
grep -F '6-key managed subset' "$TMP/status" >/dev/null
[ ! -s "$TMP/mutations" ] || { cat "$TMP/mutations" >&2; exit 1; }

# Every installed core module must be in the package manifest.
for module in lib capabilities inventory routing tunables; do
  [ -r "$CORE/usr/lib/stealth-suite/$module.sh" ]
  grep -F "files/usr/lib/stealth-suite/$module.sh" "$ROOT/packages/stealth-suite-core/Makefile" >/dev/null
done
printf 'core capability, inventory, conflict detection and read-only guard tests: PASS\n'
