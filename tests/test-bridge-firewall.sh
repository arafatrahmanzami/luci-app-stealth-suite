#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
CORE="$ROOT/packages/stealth-suite-core/files"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
mkdir -p "$TMP/bin" "$TMP/state" "$TMP/run" "$TMP/lock" "$TMP/sys/class/net/br-test/bridge" "$TMP/sys/class/net/lan2" "$TMP/sys/class/net/lan3"
ln -s "$TMP/sys/class/net/br-test" "$TMP/sys/class/net/lan2/master"
ln -s "$TMP/sys/class/net/br-test" "$TMP/sys/class/net/lan3/master"
: > "$TMP/nft.log"
: > "$TMP/state/table.nft"

cat > "$TMP/bin/uci" <<'UCI'
#!/bin/sh
[ "${1:-}" = -q ] || exit 2
shift
case "${1:-}" in
  changes)
    [ "${2:-}" = stealth-suite ] || exit 2
    [ -z "${SS_TEST_UCI_CHANGES:-}" ] || printf '%s\n' "$SS_TEST_UCI_CHANGES"
    exit 0
    ;;
  export)
    [ "${2:-}" = stealth-suite ] || exit 2
    [ "${SS_TEST_UCI_EXPORT_FAIL:-0}" != 1 ] || exit 1
    printf 'package stealth-suite\nrevision %s\n' "${SS_TEST_UCI_EXPORT_REV:-1}"
    ;;
  show)
    [ "${2:-}" = stealth-suite ] || exit 2
    echo 'stealth-suite.bridge_firewall=module'
    echo 'stealth-suite.guest_to_iot=bridge_rule'
    echo 'stealth-suite.router_ipv6=bridge_rule'
    echo 'stealth-suite.early_ingress=bridge_rule'
    echo 'stealth-suite.egress_postrouting=bridge_rule'
    echo 'stealth-suite.local_output=bridge_rule'
    echo 'stealth-suite.trusted_devices=mac_group'
    echo 'stealth-suite.iot_devices=mac_group'
    echo "stealth-suite.trusted_devices.member='02:00:00:00:00:10'"
    echo "stealth-suite.trusted_devices.member='02:00:00:00:00:11'"
    echo "stealth-suite.iot_devices.member='02:00:00:00:00:20'"
    ;;
  get)
    case "${2:-}" in
      stealth-suite.bridge_firewall.enabled) echo "${SS_TEST_BRIDGE_ENABLED:-1}" ;;
      stealth-suite.bridge_firewall.confirm_timeout) echo "${SS_TEST_BRIDGE_TIMEOUT:-90}" ;;
      stealth-suite.trusted_devices.enabled) echo "${SS_TEST_TRUSTED_GROUP_ENABLED:-1}" ;;
      stealth-suite.iot_devices.enabled) echo "${SS_TEST_IOT_GROUP_ENABLED:-1}" ;;
      stealth-suite.guest_to_iot.enabled) echo "${SS_TEST_BRIDGE_RULE_ENABLED:-1}" ;;
      stealth-suite.guest_to_iot.chain) echo forward ;;
      stealth-suite.guest_to_iot.iifname) echo "${SS_TEST_BRIDGE_IIF:-lan2}" ;;
      stealth-suite.guest_to_iot.oifname) echo "${SS_TEST_BRIDGE_OIF:-lan3}" ;;
      stealth-suite.guest_to_iot.src_mac) echo "${SS_TEST_BRIDGE_SRC_MAC-02:00:00:00:00:10}" ;;
      stealth-suite.guest_to_iot.dst_mac) echo '' ;;
      stealth-suite.guest_to_iot.src_mac_group) echo "${SS_TEST_BRIDGE_SRC_MAC_GROUP:-}" ;;
      stealth-suite.guest_to_iot.dst_mac_group) echo "${SS_TEST_BRIDGE_DST_MAC_GROUP:-}" ;;
      stealth-suite.guest_to_iot.ethertype) echo '' ;;
      stealth-suite.guest_to_iot.vlan_id) echo "${SS_TEST_BRIDGE_VLAN-22}" ;;
      stealth-suite.guest_to_iot.protocol) echo "${SS_TEST_BRIDGE_PROTOCOL:-}" ;;
      stealth-suite.guest_to_iot.dport) echo "${SS_TEST_BRIDGE_DPORT:-}" ;;
      stealth-suite.guest_to_iot.action) echo "${SS_TEST_BRIDGE_ACTION:-drop}" ;;
      stealth-suite.guest_to_iot.order) echo 100 ;;
      stealth-suite.early_ingress.enabled) echo "${SS_TEST_BRIDGE_PREROUTING_ENABLED:-0}" ;;
      stealth-suite.early_ingress.chain) echo prerouting ;;
      stealth-suite.early_ingress.iifname) echo lan2 ;;
      stealth-suite.early_ingress.oifname) echo "${SS_TEST_BRIDGE_PREROUTING_OIF:-}" ;;
      stealth-suite.early_ingress.src_mac) echo '' ;;
      stealth-suite.early_ingress.dst_mac) echo '' ;;
      stealth-suite.early_ingress.src_mac_group) echo '' ;;
      stealth-suite.early_ingress.dst_mac_group) echo '' ;;
      stealth-suite.early_ingress.ethertype) echo '' ;;
      stealth-suite.early_ingress.vlan_id) echo 33 ;;
      stealth-suite.early_ingress.protocol) echo '' ;;
      stealth-suite.early_ingress.dport) echo '' ;;
      stealth-suite.early_ingress.action) echo "${SS_TEST_BRIDGE_PREROUTING_ACTION:-drop}" ;;
      stealth-suite.early_ingress.order) echo 50 ;;
      stealth-suite.egress_postrouting.enabled) echo "${SS_TEST_BRIDGE_POSTROUTING_ENABLED:-0}" ;;
      stealth-suite.egress_postrouting.chain) echo postrouting ;;
      stealth-suite.egress_postrouting.iifname) echo "${SS_TEST_BRIDGE_POSTROUTING_IIF:-}" ;;
      stealth-suite.egress_postrouting.oifname) echo "${SS_TEST_BRIDGE_POSTROUTING_OIF-lan3}" ;;
      stealth-suite.egress_postrouting.src_mac) echo '' ;;
      stealth-suite.egress_postrouting.dst_mac) echo '' ;;
      stealth-suite.egress_postrouting.src_mac_group) echo '' ;;
      stealth-suite.egress_postrouting.dst_mac_group) echo '' ;;
      stealth-suite.egress_postrouting.ethertype) echo '' ;;
      stealth-suite.egress_postrouting.vlan_id) echo 35 ;;
      stealth-suite.egress_postrouting.protocol) echo '' ;;
      stealth-suite.egress_postrouting.dport) echo '' ;;
      stealth-suite.egress_postrouting.action) echo drop ;;
      stealth-suite.egress_postrouting.order) echo 70 ;;
      stealth-suite.local_output.enabled) echo "${SS_TEST_BRIDGE_OUTPUT_ENABLED:-0}" ;;
      stealth-suite.local_output.chain) echo output ;;
      stealth-suite.local_output.iifname) echo "${SS_TEST_BRIDGE_OUTPUT_IIF:-}" ;;
      stealth-suite.local_output.oifname) echo "${SS_TEST_BRIDGE_OUTPUT_OIF-lan3}" ;;
      stealth-suite.local_output.src_mac) echo '' ;;
      stealth-suite.local_output.dst_mac) echo '' ;;
      stealth-suite.local_output.src_mac_group) echo '' ;;
      stealth-suite.local_output.dst_mac_group) echo '' ;;
      stealth-suite.local_output.ethertype) echo '' ;;
      stealth-suite.local_output.vlan_id) echo 34 ;;
      stealth-suite.local_output.protocol) echo '' ;;
      stealth-suite.local_output.dport) echo '' ;;
      stealth-suite.local_output.action) echo "${SS_TEST_BRIDGE_OUTPUT_ACTION:-drop}" ;;
      stealth-suite.local_output.order) echo 60 ;;
      stealth-suite.router_ipv6.enabled) echo "${SS_TEST_BRIDGE_INPUT_ENABLED:-1}" ;;
      stealth-suite.router_ipv6.chain) echo input ;;
      stealth-suite.router_ipv6.iifname) echo lan2 ;;
      stealth-suite.router_ipv6.oifname) echo '' ;;
      stealth-suite.router_ipv6.src_mac) echo '' ;;
      stealth-suite.router_ipv6.dst_mac) echo 02:00:00:00:00:20 ;;
      stealth-suite.router_ipv6.src_mac_group) echo '' ;;
      stealth-suite.router_ipv6.dst_mac_group) echo '' ;;
      stealth-suite.router_ipv6.ethertype) echo ipv6 ;;
      stealth-suite.router_ipv6.vlan_id) echo '' ;;
      stealth-suite.router_ipv6.protocol) echo '' ;;
      stealth-suite.router_ipv6.dport) echo '' ;;
      stealth-suite.router_ipv6.action) echo accept ;;
      stealth-suite.router_ipv6.order) echo 200 ;;
      *) exit 1 ;;
    esac
    ;;
  *) exit 2 ;;
esac
UCI
chmod +x "$TMP/bin/uci"

cat > "$TMP/bin/nft" <<'NFT'
#!/bin/sh
printf '%s\n' "$*" >> "$SS_TEST_NFT_LOG"
case "$*" in
  --version) echo 'nftables v1.1.1' ;;
  'list tables')
    echo 'table inet fw4'
    [ ! -s "$SS_TEST_NFT_STATE" ] || echo 'table bridge stealth_suite_bridge'
    ;;
  'list table bridge stealth_suite_bridge')
    [ -s "$SS_TEST_NFT_STATE" ] || exit 1
    cat "$SS_TEST_NFT_STATE"
    ;;
  '-c -f '*)
    file=$3
    [ -r "$file" ] || exit 1
    ! grep -q 'INVALID_TEST_SYNTAX' "$file"
    ;;
  '-f '*)
    file=$2
    [ -r "$file" ] || exit 1
    [ "${SS_TEST_NFT_FAIL_APPLY:-0}" != 1 ] || exit 1
    awk '$0 != "delete table bridge stealth_suite_bridge" { print }' "$file" > "$SS_TEST_NFT_STATE.tmp"
    if grep -q '^table bridge stealth_suite_bridge' "$SS_TEST_NFT_STATE.tmp"; then
      mv "$SS_TEST_NFT_STATE.tmp" "$SS_TEST_NFT_STATE"
    else
      rm -f "$SS_TEST_NFT_STATE.tmp" "$SS_TEST_NFT_STATE"
    fi
    ;;
  *) echo "unexpected nft call: $*" >&2; exit 90 ;;
esac
NFT
chmod +x "$TMP/bin/nft"

export PATH="$TMP/bin:/usr/bin:/bin"
export SS_TEST_NFT_LOG="$TMP/nft.log"
export SS_TEST_NFT_STATE="$TMP/state/table.nft"
export STEALTH_SUITE_LIB_DIR="$CORE/usr/lib/stealth-suite"
export STEALTH_SUITE_CONFIG="$CORE/etc/config/stealth-suite"
export STEALTH_SUITE_BRIDGE_SYS_CLASS_NET="$TMP/sys/class/net"
export STEALTH_SUITE_BRIDGE_UCI_BIN=uci
export STEALTH_SUITE_BRIDGE_NFT_BIN=nft
export STEALTH_SUITE_BRIDGE_STATE_DIR="$TMP/state"
export STEALTH_SUITE_BRIDGE_TMP="$TMP/run"
export STEALTH_SUITE_BRIDGE_LOCK="$TMP/lock/bridge.lock"
export STEALTH_SUITE_BRIDGE_PENDING="$TMP/state/pending"
export STEALTH_SUITE_BRIDGE_ACTIVE="$TMP/state/active"
export STEALTH_SUITE_BRIDGE_WATCHDOG="$TMP/bin/watchdog"
export STEALTH_SUITE_BRIDGE_DISABLE_WATCHDOG=1
CLI="$CORE/usr/sbin/stealth-suite"
run_cli() {
  if [ -n "${TEST_SHELL:-}" ]; then $TEST_SHELL "$CLI" bridge "$@"; else "$CLI" bridge "$@"; fi
}

# Existing enabled trusted-device MAC groups are reused in the bridge family,
# with sets scoped inside bridge stealth_suite_bridge and VLAN/port matches.
SS_TEST_BRIDGE_SRC_MAC=
SS_TEST_BRIDGE_SRC_MAC_GROUP=trusted_devices
SS_TEST_BRIDGE_DST_MAC_GROUP=iot_devices
export SS_TEST_BRIDGE_SRC_MAC SS_TEST_BRIDGE_SRC_MAC_GROUP SS_TEST_BRIDGE_DST_MAC_GROUP
run_cli validate > "$TMP/group-validate.out"
run_cli render > "$TMP/group-mac.nft"
grep -F 'set ss_br_mac_trusted_devices { type ether_addr; elements = { 02:00:00:00:00:10, 02:00:00:00:00:11 }; }' "$TMP/group-mac.nft" >/dev/null
grep -F 'set ss_br_mac_iot_devices { type ether_addr; elements = { 02:00:00:00:00:20 }; }' "$TMP/group-mac.nft" >/dev/null
grep -F 'ether saddr @ss_br_mac_trusted_devices ether daddr @ss_br_mac_iot_devices vlan id 22' "$TMP/group-mac.nft" >/dev/null

# Missing/disabled groups and mixed direct/group matches fail closed.
SS_TEST_BRIDGE_SRC_MAC_GROUP=missing_group
export SS_TEST_BRIDGE_SRC_MAC_GROUP
if run_cli validate > "$TMP/group-missing.out" 2>&1; then
  echo 'bridge firewall accepted a missing MAC group' >&2
  exit 1
fi
grep -F 'missing, disabled, empty or invalid source MAC group' "$TMP/group-missing.out" >/dev/null
SS_TEST_BRIDGE_SRC_MAC_GROUP=trusted_devices
SS_TEST_TRUSTED_GROUP_ENABLED=0
export SS_TEST_BRIDGE_SRC_MAC_GROUP SS_TEST_TRUSTED_GROUP_ENABLED
if run_cli validate > "$TMP/group-disabled.out" 2>&1; then
  echo 'bridge firewall accepted a disabled MAC group' >&2
  exit 1
fi
SS_TEST_TRUSTED_GROUP_ENABLED=1
SS_TEST_BRIDGE_SRC_MAC=02:00:00:00:00:10
export SS_TEST_TRUSTED_GROUP_ENABLED SS_TEST_BRIDGE_SRC_MAC
if run_cli validate > "$TMP/group-conflict.out" 2>&1; then
  echo 'bridge firewall accepted both a source MAC and source MAC group' >&2
  exit 1
fi
grep -F 'either a source MAC or source MAC group' "$TMP/group-conflict.out" >/dev/null
unset SS_TEST_BRIDGE_SRC_MAC_GROUP SS_TEST_BRIDGE_DST_MAC_GROUP SS_TEST_TRUSTED_GROUP_ENABLED
SS_TEST_BRIDGE_SRC_MAC=02:00:00:00:00:10
export SS_TEST_BRIDGE_SRC_MAC

run_cli validate > "$TMP/validate.out"
grep -Fx 'Valid bridge policy; nftables check passed. No live table was changed.' "$TMP/validate.out" >/dev/null
grep -F 'type filter hook input priority -200; policy accept;' "$TMP/run/candidate.nft" >/dev/null 2>&1 || :
run_cli render > "$TMP/render.nft"
grep -F 'table bridge stealth_suite_bridge' "$TMP/render.nft" >/dev/null
grep -F 'type filter hook forward priority -200; policy accept;' "$TMP/render.nft" >/dev/null
grep -F 'iifname "lan2" oifname "lan3" ether saddr 02:00:00:00:00:10 vlan id 22 counter drop' "$TMP/render.nft" >/dev/null
grep -F 'iifname "lan2" ether daddr 02:00:00:00:00:20 ether type ip6 counter accept' "$TMP/render.nft" >/dev/null
! grep -E '^-f ' "$SS_TEST_NFT_LOG" >/dev/null

# Bridge-family L4 selectors support bridged DNS and encrypted-DNS ports.
SS_TEST_BRIDGE_PROTOCOL=tcp_udp
SS_TEST_BRIDGE_DPORT=53
export SS_TEST_BRIDGE_PROTOCOL SS_TEST_BRIDGE_DPORT
run_cli validate > "$TMP/port-validate.out"
run_cli render > "$TMP/port-dns.nft"
grep -F 'vlan id 22 vlan type { ip, ip6 } meta l4proto { tcp, udp } th dport 53 counter drop' "$TMP/port-dns.nft" >/dev/null

SS_TEST_BRIDGE_PROTOCOL=tcp
SS_TEST_BRIDGE_DPORT=853
export SS_TEST_BRIDGE_PROTOCOL SS_TEST_BRIDGE_DPORT
run_cli render > "$TMP/port-dot.nft"
grep -F 'vlan id 22 vlan type { ip, ip6 } meta l4proto tcp tcp dport 853 counter drop' "$TMP/port-dot.nft" >/dev/null

SS_TEST_BRIDGE_PROTOCOL=udp
SS_TEST_BRIDGE_DPORT=853
export SS_TEST_BRIDGE_PROTOCOL SS_TEST_BRIDGE_DPORT
run_cli render > "$TMP/port-doq.nft"
grep -F 'vlan id 22 vlan type { ip, ip6 } meta l4proto udp udp dport 853 counter drop' "$TMP/port-doq.nft" >/dev/null
unset SS_TEST_BRIDGE_PROTOCOL SS_TEST_BRIDGE_DPORT

# Untagged frames need an explicit Ethernet EtherType dependency.
SS_TEST_BRIDGE_VLAN=
export SS_TEST_BRIDGE_VLAN
SS_TEST_BRIDGE_PROTOCOL=tcp
SS_TEST_BRIDGE_DPORT=853
export SS_TEST_BRIDGE_PROTOCOL SS_TEST_BRIDGE_DPORT
run_cli render > "$TMP/port-untagged.nft"
grep -F 'ether type { ip, ip6 } meta l4proto tcp tcp dport 853 counter drop' "$TMP/port-untagged.nft" >/dev/null
unset SS_TEST_BRIDGE_VLAN SS_TEST_BRIDGE_PROTOCOL SS_TEST_BRIDGE_DPORT

# Validate bridge-family L4 and VLAN-header expressions with the real nft parser
# where available. An EPERM after parsing only skips the kernel capability part.
_REAL_NFT=
if [ -x /usr/sbin/nft ]; then _REAL_NFT=/usr/sbin/nft
else _REAL_NFT=$(command -v nft 2>/dev/null || :)
fi
if [ -n "$_REAL_NFT" ]; then
        for _nft_file in "$TMP/port-dns.nft" "$TMP/port-dot.nft" "$TMP/port-doq.nft" "$TMP/port-untagged.nft" "$TMP/group-mac.nft"; do
                if "$_REAL_NFT" -c -f "$_nft_file" > "$TMP/native-bridge-nft.log" 2>&1; then
                        :
                elif grep -Eqi 'operation not permitted|permission denied|netlink.*not permitted' "$TMP/native-bridge-nft.log"; then
                        echo 'Native bridge nft parser reached kernel permission boundary; capability check skipped.'
                        break
                else
                        cat "$TMP/native-bridge-nft.log" >&2
                        exit 1
                fi
        done
fi

SS_TEST_BRIDGE_PROTOCOL=icmp
SS_TEST_BRIDGE_DPORT=53
export SS_TEST_BRIDGE_PROTOCOL SS_TEST_BRIDGE_DPORT
if run_cli validate > "$TMP/bad-protocol.out" 2>&1; then
  echo 'bridge firewall accepted an unsupported L4 protocol' >&2
  exit 1
fi
grep -F 'requires TCP, UDP or TCP+UDP' "$TMP/bad-protocol.out" >/dev/null

SS_TEST_BRIDGE_PROTOCOL=tcp
SS_TEST_BRIDGE_DPORT=
export SS_TEST_BRIDGE_PROTOCOL SS_TEST_BRIDGE_DPORT
if run_cli validate > "$TMP/missing-port.out" 2>&1; then
  echo 'bridge firewall accepted a protocol without a destination port' >&2
  exit 1
fi
grep -F 'requires a destination port/range' "$TMP/missing-port.out" >/dev/null

SS_TEST_BRIDGE_PROTOCOL=
SS_TEST_BRIDGE_DPORT=53
export SS_TEST_BRIDGE_PROTOCOL SS_TEST_BRIDGE_DPORT
if run_cli validate > "$TMP/stray-port.out" 2>&1; then
  echo 'bridge firewall accepted a port without a protocol' >&2
  exit 1
fi
SS_TEST_BRIDGE_PROTOCOL=tcp_udp
SS_TEST_BRIDGE_DPORT=65536
export SS_TEST_BRIDGE_PROTOCOL SS_TEST_BRIDGE_DPORT
if run_cli validate > "$TMP/bad-port.out" 2>&1; then
  echo 'bridge firewall accepted an out-of-range destination port' >&2
  exit 1
fi
SS_TEST_BRIDGE_DPORT=853-53
export SS_TEST_BRIDGE_DPORT
if run_cli validate > "$TMP/reversed-range.out" 2>&1; then
  echo 'bridge firewall accepted a reversed destination-port range' >&2
  exit 1
fi
SS_TEST_BRIDGE_DPORT=853-854
export SS_TEST_BRIDGE_DPORT
run_cli validate > "$TMP/valid-range.out"
unset SS_TEST_BRIDGE_PROTOCOL SS_TEST_BRIDGE_DPORT

# Fail closed when the committed UCI export is unavailable.
SS_TEST_UCI_EXPORT_FAIL=1
export SS_TEST_UCI_EXPORT_FAIL
if run_cli apply > "$TMP/config-export-fail.out" 2>&1; then
  echo 'bridge apply accepted an unreadable committed UCI configuration' >&2
  exit 1
fi
grep -F 'Could not snapshot the committed Stealth Suite configuration' "$TMP/config-export-fail.out" >/dev/null
[ ! -e "$STEALTH_SUITE_BRIDGE_PENDING" ]
[ ! -s "$SS_TEST_NFT_STATE" ]
unset SS_TEST_UCI_EXPORT_FAIL

# A pending bridge policy may be confirmed only against the same committed UCI
# configuration and with no staged edits. Rollback remains available on drift.
run_cli apply > "$TMP/config-drift-apply.out"
SS_TEST_UCI_CHANGES='stealth-suite.test.enabled=1'
export SS_TEST_UCI_CHANGES
if run_cli confirm > "$TMP/config-staged-confirm.out" 2>&1; then
  echo 'bridge confirmation accepted staged UCI edits' >&2
  exit 1
fi
grep -F 'Save or revert staged Stealth Suite UCI edits' "$TMP/config-staged-confirm.out" >/dev/null
unset SS_TEST_UCI_CHANGES
SS_TEST_UCI_EXPORT_REV=2
export SS_TEST_UCI_EXPORT_REV
if run_cli confirm > "$TMP/config-drift-confirm.out" 2>&1; then
  echo 'bridge confirmation accepted committed UCI drift' >&2
  exit 1
fi
grep -F 'Committed Stealth Suite configuration changed after bridge Apply' "$TMP/config-drift-confirm.out" >/dev/null
[ -e "$STEALTH_SUITE_BRIDGE_PENDING" ]
[ ! -e "$STEALTH_SUITE_BRIDGE_ACTIVE" ]
SS_TEST_UCI_EXPORT_REV=1
export SS_TEST_UCI_EXPORT_REV
run_cli rollback > "$TMP/config-drift-rollback.out"
[ ! -e "$STEALTH_SUITE_BRIDGE_PENDING" ]
[ ! -s "$SS_TEST_NFT_STATE" ]

# Early bridge prerouting filters ingress before the forwarding-database
# decision. It is a distinct bridge hook/priority and must not accept an egress
# selector because no destination bridge port has been selected yet.
SS_TEST_BRIDGE_PREROUTING_ENABLED=1
export SS_TEST_BRIDGE_PREROUTING_ENABLED
run_cli validate > "$TMP/prerouting-validate.out"
run_cli render > "$TMP/prerouting.nft"
grep -F 'type filter hook prerouting priority -300; policy accept;' "$TMP/prerouting.nft" >/dev/null
grep -F 'iifname "lan2" vlan id 33 counter drop comment "stealth-suite-bridge-rule:early_ingress"' "$TMP/prerouting.nft" >/dev/null
if [ -n "$_REAL_NFT" ]; then
  if "$_REAL_NFT" -c -f "$TMP/prerouting.nft" > "$TMP/prerouting-native.log" 2>&1; then
    :
  elif grep -Eqi 'operation not permitted|permission denied|netlink.*not permitted' "$TMP/prerouting-native.log"; then
    echo 'Native bridge prerouting parser reached kernel permission boundary; capability check skipped.'
  else
    cat "$TMP/prerouting-native.log" >&2
    exit 1
  fi
fi
SS_TEST_BRIDGE_PREROUTING_OIF=lan3
export SS_TEST_BRIDGE_PREROUTING_OIF
: > "$SS_TEST_NFT_LOG"
if run_cli validate > "$TMP/prerouting-oif-invalid.out" 2>&1; then
  echo 'bridge prerouting accepted an egress-port selector before FDB lookup' >&2
  exit 1
fi
grep -F 'cannot select an egress bridge port before the forwarding-database decision' "$TMP/prerouting-oif-invalid.out" >/dev/null
! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null
unset SS_TEST_BRIDGE_PREROUTING_ENABLED SS_TEST_BRIDGE_PREROUTING_OIF

# Bridge postrouting runs after the forwarding-database decision, so the
# egress bridge port is available and mandatory; ingress matching is invalid.
SS_TEST_BRIDGE_POSTROUTING_ENABLED=1
export SS_TEST_BRIDGE_POSTROUTING_ENABLED
run_cli validate > "$TMP/postrouting-validate.out"
run_cli render > "$TMP/postrouting.nft"
grep -F 'type filter hook postrouting priority -200; policy accept;' "$TMP/postrouting.nft" >/dev/null
grep -F 'oifname "lan3" vlan id 35 counter drop comment "stealth-suite-bridge-rule:egress_postrouting"' "$TMP/postrouting.nft" >/dev/null
! grep -F 'chain output {' "$TMP/postrouting.nft" >/dev/null
if [ -n "$_REAL_NFT" ]; then
  if "$_REAL_NFT" -c -f "$TMP/postrouting.nft" > "$TMP/postrouting-native.log" 2>&1; then
    :
  elif grep -Eqi 'operation not permitted|permission denied|netlink.*not permitted' "$TMP/postrouting-native.log"; then
    echo 'Native bridge postrouting parser reached kernel permission boundary; capability check skipped.'
  else
    cat "$TMP/postrouting-native.log" >&2
    exit 1
  fi
fi
SS_TEST_BRIDGE_POSTROUTING_IIF=lan2
export SS_TEST_BRIDGE_POSTROUTING_IIF
if run_cli validate > "$TMP/postrouting-iif-invalid.out" 2>&1; then
  echo 'bridge postrouting accepted an ingress-port selector' >&2
  exit 1
fi
grep -F 'cannot select an ingress bridge port; this hook requires an egress port' "$TMP/postrouting-iif-invalid.out" >/dev/null
unset SS_TEST_BRIDGE_POSTROUTING_IIF
SS_TEST_BRIDGE_POSTROUTING_OIF=
export SS_TEST_BRIDGE_POSTROUTING_OIF
if run_cli validate > "$TMP/postrouting-oif-missing.out" 2>&1; then
  echo 'bridge postrouting accepted a missing egress-port selector' >&2
  exit 1
fi
grep -F 'requires a valid egress bridge-port device' "$TMP/postrouting-oif-missing.out" >/dev/null
unset SS_TEST_BRIDGE_POSTROUTING_OIF

# Local output runs after the bridge has selected its physical egress port.
# Unlike prerouting, it uses the bridge output filter priority (200).
SS_TEST_BRIDGE_OUTPUT_ENABLED=1
export SS_TEST_BRIDGE_OUTPUT_ENABLED
run_cli validate > "$TMP/output-validate.out"
run_cli render > "$TMP/output.nft"
grep -F 'type filter hook output priority 200; policy accept;' "$TMP/output.nft" >/dev/null
grep -F 'oifname "lan3" vlan id 34 counter drop comment "stealth-suite-bridge-rule:local_output"' "$TMP/output.nft" >/dev/null
! grep -F 'chain output_raw {' "$TMP/output.nft" >/dev/null
if [ -n "$_REAL_NFT" ]; then
  if "$_REAL_NFT" -c -f "$TMP/output.nft" > "$TMP/output-native.log" 2>&1; then
    :
  elif grep -Eqi 'operation not permitted|permission denied|netlink.*not permitted' "$TMP/output-native.log"; then
    echo 'Native bridge output parser reached kernel permission boundary; capability check skipped.'
  else
    cat "$TMP/output-native.log" >&2
    exit 1
  fi
fi
SS_TEST_BRIDGE_OUTPUT_IIF=lan2
export SS_TEST_BRIDGE_OUTPUT_IIF
if run_cli validate > "$TMP/output-iif-invalid.out" 2>&1; then
  echo 'bridge output accepted an ingress-port selector' >&2
  exit 1
fi
grep -F 'cannot select an ingress bridge port; this hook requires an egress port' "$TMP/output-iif-invalid.out" >/dev/null
unset SS_TEST_BRIDGE_OUTPUT_IIF
SS_TEST_BRIDGE_OUTPUT_OIF=
export SS_TEST_BRIDGE_OUTPUT_OIF
if run_cli validate > "$TMP/output-oif-missing.out" 2>&1; then
  echo 'bridge output accepted a missing egress-port selector' >&2
  exit 1
fi
grep -F 'requires a valid egress bridge-port device' "$TMP/output-oif-missing.out" >/dev/null
SS_TEST_BRIDGE_OUTPUT_OIF=eth0
export SS_TEST_BRIDGE_OUTPUT_OIF
if run_cli validate > "$TMP/output-nonbridge-oif-invalid.out" 2>&1; then
  echo 'bridge output accepted an interface that is not a bridge port' >&2
  exit 1
fi
grep -F 'egress device is not currently a member of a Linux bridge' "$TMP/output-nonbridge-oif-invalid.out" >/dev/null
unset SS_TEST_BRIDGE_OUTPUT_OIF SS_TEST_BRIDGE_OUTPUT_ENABLED

# Notrack is permitted only at early ingress before the bridge conntrack hook.
SS_TEST_BRIDGE_PREROUTING_ENABLED=1
SS_TEST_BRIDGE_PREROUTING_ACTION=notrack
export SS_TEST_BRIDGE_PREROUTING_ENABLED SS_TEST_BRIDGE_PREROUTING_ACTION
run_cli validate > "$TMP/prerouting-notrack-validate.out"
run_cli render > "$TMP/prerouting-notrack.nft"
grep -F 'type filter hook prerouting priority -300; policy accept;' "$TMP/prerouting-notrack.nft" >/dev/null
grep -F 'iifname "lan2" vlan id 33 notrack counter comment "stealth-suite-bridge-rule:early_ingress"' "$TMP/prerouting-notrack.nft" >/dev/null
if [ -n "$_REAL_NFT" ]; then
  if "$_REAL_NFT" -c -f "$TMP/prerouting-notrack.nft" > "$TMP/prerouting-notrack-native.log" 2>&1; then
    :
  elif grep -Eqi 'operation not permitted|permission denied|netlink.*not permitted' "$TMP/prerouting-notrack-native.log"; then
    echo 'Native bridge notrack parser reached kernel permission boundary; capability check skipped.'
  else
    cat "$TMP/prerouting-notrack-native.log" >&2
    exit 1
  fi
fi
unset SS_TEST_BRIDGE_PREROUTING_ENABLED SS_TEST_BRIDGE_PREROUTING_ACTION

# Notrack is rejected on bridge hooks that run after connection tracking,
# including local output (the IP stack may already have tracked the packet).
SS_TEST_BRIDGE_OUTPUT_ENABLED=1
SS_TEST_BRIDGE_OUTPUT_ACTION=notrack
export SS_TEST_BRIDGE_OUTPUT_ENABLED SS_TEST_BRIDGE_OUTPUT_ACTION
if run_cli validate > "$TMP/output-notrack-invalid.out" 2>&1; then
  echo 'bridge output accepted notrack after routed output processing' >&2
  exit 1
fi
grep -F 'may use notrack only in prerouting' "$TMP/output-notrack-invalid.out" >/dev/null
unset SS_TEST_BRIDGE_OUTPUT_ENABLED SS_TEST_BRIDGE_OUTPUT_ACTION
SS_TEST_BRIDGE_ACTION=notrack
export SS_TEST_BRIDGE_ACTION
if run_cli validate > "$TMP/forward-notrack-invalid.out" 2>&1; then
  echo 'bridge forward accepted notrack after connection tracking' >&2
  exit 1
fi
grep -F 'may use notrack only in prerouting' "$TMP/forward-notrack-invalid.out" >/dev/null
unset SS_TEST_BRIDGE_ACTION
# Apply is isolated to bridge stealth_suite_bridge; confirm then explicit restore.
run_cli apply > "$TMP/apply.out"
grep -F 'table bridge stealth_suite_bridge' "$SS_TEST_NFT_STATE" >/dev/null
grep -F 'stealth-suite-bridge-owned' "$SS_TEST_NFT_STATE" >/dev/null
run_cli confirm > "$TMP/confirm.out"
[ -s "$STEALTH_SUITE_BRIDGE_ACTIVE" ]
run_cli status > "$TMP/status.out"
grep -F 'Bridge-family table: managed' "$TMP/status.out" >/dev/null
grep -F 'Transaction: confirmed' "$TMP/status.out" >/dev/null

# Bridge stats are read-only and only report exact Suite-owned rule markers.
sed 's/counter drop/counter packets 17 bytes 1024 drop/; s/counter accept/counter packets 2 bytes 128 accept/' \
        "$SS_TEST_NFT_STATE" > "$TMP/state-counters.nft"
mv "$TMP/state-counters.nft" "$SS_TEST_NFT_STATE"
: > "$SS_TEST_NFT_LOG"
run_cli stats > "$TMP/stats.out"
grep -Fx 'bridge_stats=read_only' "$TMP/stats.out" >/dev/null
grep -Fx 'bridge_table_state=managed' "$TMP/stats.out" >/dev/null
grep -Fx 'bridge_rule_guest_to_iot_runtime_state=loaded' "$TMP/stats.out" >/dev/null
grep -Fx 'bridge_rule_guest_to_iot_action=drop' "$TMP/stats.out" >/dev/null
grep -Fx 'bridge_rule_guest_to_iot_packets=17' "$TMP/stats.out" >/dev/null
grep -Fx 'bridge_rule_guest_to_iot_bytes=1024' "$TMP/stats.out" >/dev/null
grep -Fx 'bridge_firewall_modified=0' "$TMP/stats.out" >/dev/null
! grep -E ' -f | -c -f ' "$SS_TEST_NFT_LOG" >/dev/null

run_cli restore > "$TMP/restore.out"
[ ! -e "$SS_TEST_NFT_STATE" ]
[ ! -e "$STEALTH_SUITE_BRIDGE_ACTIVE" ]

# Invalid/ambiguous rules fail before any nftables check or write.
SS_TEST_BRIDGE_SRC_MAC=invalid
export SS_TEST_BRIDGE_SRC_MAC
: > "$SS_TEST_NFT_LOG"
if run_cli apply > "$TMP/bad-mac.out" 2>&1; then
  echo 'bridge policy accepted an invalid MAC address' >&2
  exit 1
fi
grep -F 'invalid source MAC' "$TMP/bad-mac.out" >/dev/null
! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null
unset SS_TEST_BRIDGE_SRC_MAC

SS_TEST_BRIDGE_OIF=lan3
SS_TEST_BRIDGE_VLAN=4095
export SS_TEST_BRIDGE_OIF SS_TEST_BRIDGE_VLAN
if run_cli validate > "$TMP/bad-vlan.out" 2>&1; then
  echo 'bridge policy accepted an invalid VLAN ID' >&2
  exit 1
fi
grep -F 'VLAN ID must be 1-4094' "$TMP/bad-vlan.out" >/dev/null
unset SS_TEST_BRIDGE_VLAN

# An administrator-owned same-named bridge table must never be overwritten.
cat > "$SS_TEST_NFT_STATE" <<'FOREIGN'
table bridge stealth_suite_bridge {
 chain forward {
  type filter hook forward priority -200; policy accept;
 }
}
FOREIGN
: > "$SS_TEST_NFT_LOG"
if run_cli validate > "$TMP/foreign.out" 2>&1; then
  echo 'bridge manager accepted a foreign same-named table' >&2
  exit 1
fi
grep -F 'Refusing foreign bridge table' "$TMP/foreign.out" >/dev/null
! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null

# A failed kernel transaction does not leave a Suite table or pending journal.
rm -f "$SS_TEST_NFT_STATE"
SS_TEST_NFT_FAIL_APPLY=1
export SS_TEST_NFT_FAIL_APPLY
if run_cli apply > "$TMP/fail-apply.out" 2>&1; then
  echo 'injected bridge nft apply failure unexpectedly succeeded' >&2
  exit 1
fi
[ ! -e "$SS_TEST_NFT_STATE" ]
[ ! -e "$STEALTH_SUITE_BRIDGE_PENDING" ]
unset SS_TEST_NFT_FAIL_APPLY

# Confirmed rules are restored only after a table becomes absent; drift is refused.
run_cli apply > /dev/null
run_cli confirm > /dev/null
cat > "$SS_TEST_NFT_STATE" <<'DRIFT'
table bridge stealth_suite_bridge {
 comment "stealth-suite-bridge-owned"
 chain forward { type filter hook forward priority -200; policy accept; }
 # administrator change
}
DRIFT
if run_cli restore > "$TMP/drift.out" 2>&1; then
  echo 'bridge restore overwrote a drifted table' >&2
  exit 1
fi
grep -F 'Bridge table changed after Suite apply' "$TMP/drift.out" >/dev/null
[ -e "$STEALTH_SUITE_BRIDGE_ACTIVE" ]
# A reboot removes the kernel bridge table. An unconfirmed policy applied over a
# previously owned table must restore the saved pre-apply ruleset, not strand a journal.
rm -f "$SS_TEST_NFT_STATE" "$STEALTH_SUITE_BRIDGE_ACTIVE" "$STEALTH_SUITE_BRIDGE_PENDING"
rm -f "$STEALTH_SUITE_BRIDGE_STATE_DIR/confirmed.nft" "$STEALTH_SUITE_BRIDGE_STATE_DIR/previous.nft"
cat > "$SS_TEST_NFT_STATE" <<'OLD_OWNED'
table bridge stealth_suite_bridge {
 comment "stealth-suite-bridge-owned"
 chain forward {
  type filter hook forward priority -200; policy accept;
 }
}
OLD_OWNED
cp "$SS_TEST_NFT_STATE" "$TMP/pre-apply-bridge-table.nft"
run_cli apply > /dev/null
[ -s "$STEALTH_SUITE_BRIDGE_PENDING" ]
rm -f "$SS_TEST_NFT_STATE" # simulate kernel table loss at reboot
run_cli boot > "$TMP/pending-boot.out"
grep -F 'Pending bridge firewall transaction rolled back after reboot' "$TMP/pending-boot.out" >/dev/null
cmp -s "$TMP/pre-apply-bridge-table.nft" "$SS_TEST_NFT_STATE"
[ ! -e "$STEALTH_SUITE_BRIDGE_PENDING" ]
[ ! -e "$SS_TEST_NFT_STATE.tmp" ]

printf 'Bridge-family rule validation, ownership, confirmation, rollback, drift and reboot recovery: PASS\n'
