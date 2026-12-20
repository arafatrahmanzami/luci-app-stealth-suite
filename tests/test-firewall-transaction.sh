#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
CORE="$ROOT/packages/stealth-suite-core/files"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
mkdir -p "$TMP/bin" "$TMP/state" "$TMP/run" "$TMP/lock"
: > "$TMP/nft.log"

cat > "$TMP/bin/uci" <<'STUB'
#!/bin/sh
[ "${1:-}" = -q ] || exit 2
shift
case "${1:-}" in
  show)
    [ "${2:-}" = stealth-suite ] || exit 2
    cat <<'CONFIG'
stealth-suite.firewall=module
stealth-suite.blocked_v4=address_list
stealth-suite.blocked_entry=address_entry
stealth-suite.drop_guest_ssh=filter_rule
stealth-suite.allow_lan_dns=filter_rule
stealth-suite.masq_wan=masquerade_rule
stealth-suite.dnat_https=nat_rule
stealth-suite.snat_static=nat_rule
stealth-suite.redirect_dns=nat_rule
stealth-suite.raw_drop_telnet=raw_rule
stealth-suite.lan_devices=interface_group
stealth-suite.wan_devices=interface_group
CONFIG
    if [ "${SS_TEST_COLLIDE_GROUP:-0}" = 1 ]; then
      echo 'stealth-suite.if_lan_devices=address_list'
    fi
    case "${SS_TEST_BAD_LAN_GROUP:-}" in
      duplicate) printf "%s\n" \
        "stealth-suite.lan_devices.member='br-lan'" \
        "stealth-suite.lan_devices.member='br-lan'" ;;
      invalid) printf "%s\n" "stealth-suite.lan_devices.member='br-lan;delete'" ;;
      equals) printf "%s\n" "stealth-suite.lan_devices.member='br-lan=delete'" ;;
      empty) : ;;
      *) printf "%s\n" \
        "stealth-suite.lan_devices.member='br-lan'" \
        "stealth-suite.lan_devices.member='br-guest'" ;;
    esac
    printf "%s\n" \
      "stealth-suite.wan_devices.member='eth0.2'" \
      "stealth-suite.wan_devices.member='pppoe-wan'"
    ;;
  get)
    case "${2:-}" in
      stealth-suite.firewall.enabled)
        if [ -r "$SS_TEST_UCI_ENABLED_FILE" ]; then cat "$SS_TEST_UCI_ENABLED_FILE"; else echo "${SS_TEST_FIREWALL_ENABLED:-1}"; fi
        ;;
      stealth-suite.firewall.confirm_timeout) echo 90 ;;
      stealth-suite.blocked_v4.enabled) echo 1 ;;
      stealth-suite.blocked_v4.family) echo ipv4 ;;
      stealth-suite.blocked_entry.enabled) echo 1 ;;
      stealth-suite.blocked_entry.list) echo blocked_v4 ;;
      stealth-suite.blocked_entry.address) echo 203.0.113.0/24 ;;
      stealth-suite.lan_devices.enabled) echo "${SS_TEST_DISABLE_LAN_GROUP:-1}" ;;
      stealth-suite.wan_devices.enabled) echo 1 ;;
      stealth-suite.drop_guest_ssh.enabled) echo 1 ;;
      stealth-suite.drop_guest_ssh.chain) echo forward ;;
      stealth-suite.drop_guest_ssh.family) echo ipv4 ;;
      stealth-suite.drop_guest_ssh.iifname) echo "${SS_TEST_FILTER_DIRECT_IIF:-}" ;;
      stealth-suite.drop_guest_ssh.iif_group) echo lan_devices ;;
      stealth-suite.drop_guest_ssh.oifname) echo '' ;;
      stealth-suite.drop_guest_ssh.src_addr) echo '' ;;
      stealth-suite.drop_guest_ssh.dst_addr) echo '' ;;
      stealth-suite.drop_guest_ssh.src_list) echo blocked_v4 ;;
      stealth-suite.drop_guest_ssh.dst_list) echo '' ;;
      stealth-suite.drop_guest_ssh.protocol) echo tcp ;;
      stealth-suite.drop_guest_ssh.sport) echo '' ;;
      stealth-suite.drop_guest_ssh.dport) echo "${SS_TEST_DPORT:-22}" ;;
      stealth-suite.drop_guest_ssh.ct_state) echo established,related ;;
      stealth-suite.drop_guest_ssh.action) echo "${SS_TEST_ACTION:-drop}" ;;
      stealth-suite.drop_guest_ssh.log) echo 1 ;;
      stealth-suite.drop_guest_ssh.log_rate) echo 5 ;;
      stealth-suite.drop_guest_ssh.log_burst) echo 10 ;;
      stealth-suite.allow_lan_dns.enabled) echo 1 ;;
      stealth-suite.allow_lan_dns.chain) echo input ;;
      stealth-suite.allow_lan_dns.family) echo ipv4 ;;
      stealth-suite.allow_lan_dns.iifname) echo br-lan ;;
      stealth-suite.allow_lan_dns.oifname) echo '' ;;
      stealth-suite.allow_lan_dns.src_addr) echo 192.0.2.0/24 ;;
      stealth-suite.allow_lan_dns.dst_addr) echo '' ;;
      stealth-suite.allow_lan_dns.src_list) echo '' ;;
      stealth-suite.allow_lan_dns.dst_list) echo '' ;;
      stealth-suite.allow_lan_dns.protocol) echo udp ;;
      stealth-suite.allow_lan_dns.sport) echo '' ;;
      stealth-suite.allow_lan_dns.dport) echo 53 ;;
      stealth-suite.allow_lan_dns.ct_state) echo '' ;;
      stealth-suite.allow_lan_dns.action) echo accept ;;
      stealth-suite.allow_lan_dns.log) echo 0 ;;
      stealth-suite.masq_wan.enabled) echo 1 ;;
      stealth-suite.masq_wan.oifname) echo '' ;;
      stealth-suite.masq_wan.oif_group) echo wan_devices ;;
      stealth-suite.masq_wan.iifname) echo '' ;;
      stealth-suite.masq_wan.iif_group) echo lan_devices ;;
      stealth-suite.masq_wan.src_addr) echo 192.0.2.0/24 ;;
      stealth-suite.masq_wan.src_list) echo blocked_v4 ;;
      stealth-suite.dnat_https.enabled) echo 1 ;;
      stealth-suite.dnat_https.family) echo ipv4 ;;
      stealth-suite.dnat_https.action) echo dnat ;;
      stealth-suite.dnat_https.iifname) echo '' ;;
      stealth-suite.dnat_https.iif_group) echo wan_devices ;;
      stealth-suite.dnat_https.oifname) echo '' ;;
      stealth-suite.dnat_https.oif_group) echo '' ;;
      stealth-suite.dnat_https.src_addr) echo '' ;;
      stealth-suite.dnat_https.dst_addr) echo '' ;;
      stealth-suite.dnat_https.src_list) echo '' ;;
      stealth-suite.dnat_https.dst_list) echo '' ;;
      stealth-suite.dnat_https.protocol) echo tcp ;;
      stealth-suite.dnat_https.sport) echo '' ;;
      stealth-suite.dnat_https.dport) echo 443 ;;
      stealth-suite.dnat_https.ct_state) echo '' ;;
      stealth-suite.dnat_https.to_addr) echo "${SS_TEST_DNAT_TARGET:-192.0.2.10}" ;;
      stealth-suite.dnat_https.to_port) echo 8443 ;;
      stealth-suite.snat_static.enabled) echo 1 ;;
      stealth-suite.snat_static.family) echo ipv4 ;;
      stealth-suite.snat_static.action) echo snat ;;
      stealth-suite.snat_static.iifname) echo '' ;;
      stealth-suite.snat_static.oifname) echo '' ;;
      stealth-suite.snat_static.oif_group) echo wan_devices ;;
      stealth-suite.snat_static.iif_group) echo '' ;;
      stealth-suite.snat_static.src_addr) echo 192.0.2.0/24 ;;
      stealth-suite.snat_static.dst_addr) echo '' ;;
      stealth-suite.snat_static.src_list) echo '' ;;
      stealth-suite.snat_static.dst_list) echo '' ;;
      stealth-suite.snat_static.protocol) echo all ;;
      stealth-suite.snat_static.sport) echo '' ;;
      stealth-suite.snat_static.dport) echo '' ;;
      stealth-suite.snat_static.ct_state) echo '' ;;
      stealth-suite.snat_static.to_addr) echo 198.51.100.10 ;;
      stealth-suite.snat_static.to_port) echo '' ;;
      stealth-suite.redirect_dns.enabled) echo 1 ;;
      stealth-suite.redirect_dns.family) echo ipv4 ;;
      stealth-suite.redirect_dns.action) echo redirect ;;
      stealth-suite.redirect_dns.iifname) echo '' ;;
      stealth-suite.redirect_dns.iif_group) echo lan_devices ;;
      stealth-suite.redirect_dns.oifname) echo '' ;;
      stealth-suite.redirect_dns.oif_group) echo '' ;;
      stealth-suite.redirect_dns.src_addr) echo '' ;;
      stealth-suite.redirect_dns.dst_addr) echo '' ;;
      stealth-suite.redirect_dns.src_list) echo '' ;;
      stealth-suite.redirect_dns.dst_list) echo '' ;;
      stealth-suite.redirect_dns.protocol) echo udp ;;
      stealth-suite.redirect_dns.sport) echo '' ;;
      stealth-suite.redirect_dns.dport) echo 53 ;;
      stealth-suite.redirect_dns.ct_state) echo '' ;;
      stealth-suite.redirect_dns.to_addr) echo '' ;;
      stealth-suite.redirect_dns.to_port) echo 1053 ;;
      stealth-suite.raw_drop_telnet.enabled) echo 1 ;;
      stealth-suite.raw_drop_telnet.chain) echo prerouting ;;
      stealth-suite.raw_drop_telnet.family) echo ipv4 ;;
      stealth-suite.raw_drop_telnet.iifname) echo '' ;;
      stealth-suite.raw_drop_telnet.iif_group) echo wan_devices ;;
      stealth-suite.raw_drop_telnet.oifname) echo '' ;;
      stealth-suite.raw_drop_telnet.src_addr) echo '' ;;
      stealth-suite.raw_drop_telnet.dst_addr) echo '' ;;
      stealth-suite.raw_drop_telnet.src_list) echo '' ;;
      stealth-suite.raw_drop_telnet.dst_list) echo '' ;;
      stealth-suite.raw_drop_telnet.protocol) echo tcp ;;
      stealth-suite.raw_drop_telnet.sport) echo '' ;;
      stealth-suite.raw_drop_telnet.dport) echo 23 ;;
      stealth-suite.raw_drop_telnet.ct_state) echo "${SS_TEST_RAW_CT_STATE:-}" ;;
      stealth-suite.raw_drop_telnet.action) echo drop ;;
      stealth-suite.raw_drop_telnet.log) echo 0 ;;
      stealth-suite.raw_drop_telnet.log_rate) echo 5 ;;
      stealth-suite.raw_drop_telnet.log_burst) echo 10 ;;
      *) exit 1 ;;
    esac
    ;;
  set)
    case "${2:-}" in
      stealth-suite.firewall.enabled=0) echo 0 > "$SS_TEST_UCI_ENABLED_FILE" ;;
      stealth-suite.firewall.enabled=1) echo 1 > "$SS_TEST_UCI_ENABLED_FILE" ;;
      *) exit 2 ;;
    esac
    ;;
  commit)
    [ "${2:-}" = stealth-suite ] || exit 2
    ;;
  *) exit 2 ;;
esac
STUB

cat > "$TMP/bin/nft" <<'STUB'
#!/bin/sh
printf '%s\n' "$*" >> "$SS_TEST_NFT_LOG"
case "$*" in
  --version) echo 'nftables v1.1.1' ;;
  'list tables')
    echo 'table inet fw4'
    [ ! -s "$SS_TEST_NFT_STATE" ] || echo 'table inet stealth_suite'
    ;;
  'list table inet stealth_suite')
    [ -s "$SS_TEST_NFT_STATE" ] || exit 1
    cat "$SS_TEST_NFT_STATE"
    ;;
  '-c -f '* )
    file=${3}
    [ -r "$file" ] || exit 1
    grep -q 'INVALID_TEST_SYNTAX' "$file" && exit 1
    # A real check-only operation must replace an existing owned table before
    # adding it; a bare add would fail with EEXIST on a live ruleset.
    if [ -s "$SS_TEST_NFT_STATE" ] && grep -q '^table inet stealth_suite' "$file" && ! grep -q '^delete table inet stealth_suite$' "$file"; then
      exit 1
    fi
    [ "${SS_TEST_NFT_FAIL_CHECK:-0}" != 1 ] || exit 1
    exit 0
    ;;
  '-f '* )
    file=${2}
    [ -r "$file" ] || exit 1
    [ "${SS_TEST_NFT_FAIL_APPLY:-0}" != 1 ] || exit 1
    awk '$0 != "delete table inet stealth_suite" && $0 !~ /^# STEALTH-SUITE-CONFIRMED-CHECKSUM=/ { print }' "$file" > "$SS_TEST_NFT_STATE.tmp"
    if grep -q '^table inet stealth_suite' "$SS_TEST_NFT_STATE.tmp"; then
      mv "$SS_TEST_NFT_STATE.tmp" "$SS_TEST_NFT_STATE"
    elif [ -s "$SS_TEST_NFT_STATE.tmp" ]; then
      rm -f "$SS_TEST_NFT_STATE.tmp"
      exit 1
    else
      rm -f "$SS_TEST_NFT_STATE.tmp" "$SS_TEST_NFT_STATE"
    fi
    ;;
  *) echo "unexpected nft invocation: $*" >&2; exit 90 ;;
esac
STUB
cat > "$TMP/bin/mv" <<'STUB'
#!/bin/sh
_target=${2:-}
if [ "${SS_TEST_FAIL_PENDING_UPDATE:-0}" = 1 ] && [ "$_target" = "${SS_TEST_UCI_PENDING_TARGET:-}" ]; then
  exit 1
fi
case "$_target" in
  */completed-*) [ "${SS_TEST_FAIL_RETIRE:-0}" != 1 ] || exit 1 ;;
esac
exec /bin/mv "$@"
STUB
chmod +x "$TMP/bin/uci" "$TMP/bin/nft" "$TMP/bin/mv"

export PATH="$TMP/bin:/usr/bin:/bin"
export SS_TEST_NFT_LOG="$TMP/nft.log"
export SS_TEST_UCI_ENABLED_FILE="$TMP/state/firewall-enabled"
export SS_TEST_NFT_STATE="$TMP/state/table.nft"
export STEALTH_SUITE_LIB_DIR="$CORE/usr/lib/stealth-suite"
export STEALTH_SUITE_CONFIG="$CORE/etc/config/stealth-suite"
export STEALTH_SUITE_NFT_BIN=nft
export STEALTH_SUITE_UCI_BIN=uci
export STEALTH_SUITE_FW_STATE_DIR="$TMP/state"
export STEALTH_SUITE_FW_TMP="$TMP/run"
export STEALTH_SUITE_FW_LOCK="$TMP/lock/transaction.lock"
export STEALTH_SUITE_FW_DISABLE_WATCHDOG=1
CLI="$CORE/usr/sbin/stealth-suite"
run_cli() {
  if [ "${STEALTH_SUITE_TEST_BUSYBOX:-0}" = 1 ]; then busybox ash "$CLI" "$@"; else "$CLI" "$@"; fi
}

run_cli firewall render > "$TMP/render.nft"
grep -F 'table inet stealth_suite' "$TMP/render.nft" >/dev/null
grep -F 'set ss_blocked_v4 { type ipv4_addr; flags interval; elements = { 203.0.113.0/24 }; }' "$TMP/render.nft" >/dev/null
grep -F 'set ss_if_lan_devices { type ifname; elements = { "br-lan", "br-guest" }; }' "$TMP/render.nft" >/dev/null
grep -F 'set ss_if_wan_devices { type ifname; elements = { "eth0.2", "pppoe-wan" }; }' "$TMP/render.nft" >/dev/null
grep -F 'iifname @ss_if_lan_devices' "$TMP/render.nft" >/dev/null
grep -F 'ip saddr @ss_blocked_v4' "$TMP/render.nft" >/dev/null
grep -F 'limit rate 5/second burst 10 packets log prefix "StealthSuite: " level info' "$TMP/render.nft" >/dev/null
grep -F 'ip saddr @ss_blocked_v4 ip saddr 192.0.2.0/24 iifname @ss_if_lan_devices meta nfproto ipv4 oifname @ss_if_wan_devices counter masquerade' "$TMP/render.nft" >/dev/null
grep -F 'chain raw_prerouting { type filter hook prerouting priority raw; policy accept;' "$TMP/render.nft" >/dev/null
grep -F 'meta nfproto ipv4 iifname @ss_if_wan_devices meta l4proto tcp tcp dport 23 counter drop' "$TMP/render.nft" >/dev/null
grep -F 'meta nfproto ipv4 iifname @ss_if_wan_devices meta l4proto tcp tcp dport 443 counter dnat ip to 192.0.2.10:8443' "$TMP/render.nft" >/dev/null
grep -F 'meta nfproto ipv4 oifname @ss_if_wan_devices ip saddr 192.0.2.0/24 counter snat ip to 198.51.100.10' "$TMP/render.nft" >/dev/null
grep -F 'meta nfproto ipv4 iifname @ss_if_lan_devices meta l4proto udp udp dport 53 counter redirect to :1053' "$TMP/render.nft" >/dev/null
grep -F 'udp dport 53' "$TMP/render.nft" >/dev/null
! grep -F 'delete table inet fw4' "$TMP/render.nft" >/dev/null

# Interface-group validation fails closed before invoking nftables: duplicate
# members, malformed values, disabled references and ambiguous selectors.
for _bad_group in duplicate invalid equals empty; do
  SS_TEST_BAD_LAN_GROUP=$_bad_group
  export SS_TEST_BAD_LAN_GROUP
  : > "$SS_TEST_NFT_LOG"
  if run_cli firewall render > "$TMP/group-$_bad_group.log" 2>&1; then
    echo "invalid interface group ($_bad_group) was unexpectedly accepted" >&2
    exit 1
  fi
  ! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null
  unset SS_TEST_BAD_LAN_GROUP
 done
SS_TEST_DISABLE_LAN_GROUP=0
export SS_TEST_DISABLE_LAN_GROUP
: > "$SS_TEST_NFT_LOG"
if run_cli firewall render > "$TMP/group-disabled.log" 2>&1; then
  echo 'disabled interface group was unexpectedly accepted' >&2
  exit 1
fi
! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null
unset SS_TEST_DISABLE_LAN_GROUP
SS_TEST_FILTER_DIRECT_IIF=br-guest
export SS_TEST_FILTER_DIRECT_IIF
: > "$SS_TEST_NFT_LOG"
if run_cli firewall render > "$TMP/group-ambiguous.log" 2>&1; then
  echo 'ambiguous direct and group selector was unexpectedly accepted' >&2
  exit 1
fi
grep -F 'selects both an input device and an input interface group' "$TMP/group-ambiguous.log" >/dev/null
! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null
unset SS_TEST_FILTER_DIRECT_IIF
SS_TEST_COLLIDE_GROUP=1
export SS_TEST_COLLIDE_GROUP
: > "$SS_TEST_NFT_LOG"
if run_cli firewall render > "$TMP/group-collision.log" 2>&1; then
  echo 'interface group/address-list set-name collision was unexpectedly accepted' >&2
  exit 1
fi
grep -F 'collides with address-list set name' "$TMP/group-collision.log" >/dev/null
! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null
unset SS_TEST_COLLIDE_GROUP
run_cli firewall status > "$TMP/firewall-status.log"
grep -F 'Configured interface groups (Linux device names):' "$TMP/firewall-status.log" >/dev/null
grep -F 'br-lan: not currently present (pending)' "$TMP/firewall-status.log" >/dev/null

# NAT translation targets are single literal IPv4 addresses, not networks or
# shell/nft fragments. Invalid targets fail before any nft command is issued.
SS_TEST_DNAT_TARGET='192.0.2.0/24'
export SS_TEST_DNAT_TARGET
: > "$SS_TEST_NFT_LOG"
if run_cli firewall render > "$TMP/invalid-dnat.log" 2>&1; then
  echo 'DNAT prefix target was unexpectedly accepted' >&2
  exit 1
fi
grep -F 'not a prefix' "$TMP/invalid-dnat.log" >/dev/null
! grep -E '^-f ' "$SS_TEST_NFT_LOG" >/dev/null
unset SS_TEST_DNAT_TARGET

# Conntrack matches are unavailable at the raw hook because it precedes
# connection tracking; reject a configured ct_state before touching nft.
SS_TEST_RAW_CT_STATE=established
export SS_TEST_RAW_CT_STATE
: > "$SS_TEST_NFT_LOG"
if run_cli firewall render > "$TMP/invalid-raw.log" 2>&1; then
  echo 'conntrack state was unexpectedly accepted in a raw rule' >&2
  exit 1
fi
grep -F 'Conntrack state cannot be matched' "$TMP/invalid-raw.log" >/dev/null
! grep -E '^-f ' "$SS_TEST_NFT_LOG" >/dev/null
unset SS_TEST_RAW_CT_STATE

# CI may provide the real nft binary separately from this test's stateful stub.
# nft -c performs check-only validation; if the runner lacks netlink capability,
# report that limitation rather than misclassifying it as a syntax success.
if [ -n "${STEALTH_SUITE_REAL_NFT_BIN:-}" ] && [ -x "$STEALTH_SUITE_REAL_NFT_BIN" ]; then
  if [ "$(id -u)" -eq 0 ]; then
    "$STEALTH_SUITE_REAL_NFT_BIN" -c -f "$TMP/render.nft" >"$TMP/native-nft.log" 2>&1 || _native_rc=$?
  elif command -v sudo >/dev/null 2>&1; then
    sudo "$STEALTH_SUITE_REAL_NFT_BIN" -c -f "$TMP/render.nft" >"$TMP/native-nft.log" 2>&1 || _native_rc=$?
  else
    _native_rc=1
    echo 'native nft check skipped: root/sudo unavailable' >"$TMP/native-nft.log"
  fi
  if [ "${_native_rc:-0}" -eq 0 ]; then
    echo 'native nftables parser/check: PASS'
  elif grep -Eqi 'operation not permitted|permission denied|netlink.*not permitted' "$TMP/native-nft.log"; then
    echo 'native nftables parser/check: SKIP (runner lacks netlink capability)'
  else
    cat "$TMP/native-nft.log" >&2
    echo 'native nftables parser/check: FAIL' >&2
    exit 1
  fi
else
  echo 'native nftables parser/check: SKIP (real nft binary not supplied)'
fi

# Validation uses nft's check-only mode and must never call the mutating -f path.
: > "$SS_TEST_NFT_LOG"
run_cli firewall validate > "$TMP/validate.log"
grep -F 'validated by nftables' "$TMP/validate.log" >/dev/null
! grep -E '^-f ' "$SS_TEST_NFT_LOG" >/dev/null

# First application creates the owned table and a pending rollback snapshot.
run_cli firewall apply > "$TMP/apply.log"
grep -F 'only to inet stealth_suite' "$TMP/apply.log" >/dev/null
[ -s "$SS_TEST_NFT_STATE" ]
[ -r "$STEALTH_SUITE_FW_STATE_DIR/pending" ]
run_cli firewall status | grep -F 'Pending confirmation: yes' >/dev/null

# A pending policy can be rolled back to an absent-table state.
run_cli firewall rollback > "$TMP/rollback-absent.log"
[ ! -e "$SS_TEST_NFT_STATE" ]
[ ! -e "$STEALTH_SUITE_FW_STATE_DIR/pending" ]

# A late confirmation is rejected and causes rollback even if the watchdog
# process has not yet been scheduled.
run_cli firewall apply > "$TMP/apply-expired.log"
awk -F '|' 'BEGIN { OFS="|" } { $6=1; print }' "$STEALTH_SUITE_FW_STATE_DIR/pending" > "$TMP/pending-expired"
mv "$TMP/pending-expired" "$STEALTH_SUITE_FW_STATE_DIR/pending"
if run_cli firewall confirm > "$TMP/confirm-expired.log" 2>&1; then
  echo 'late firewall confirmation was unexpectedly accepted' >&2
  exit 1
fi
grep -F 'deadline has expired' "$TMP/confirm-expired.log" >/dev/null
[ ! -e "$SS_TEST_NFT_STATE" ]
[ ! -e "$STEALTH_SUITE_FW_STATE_DIR/pending" ]

# Apply and confirm stores a canonical policy for reboot restoration.
run_cli firewall apply > "$TMP/apply-confirm.log"
run_cli firewall confirm > "$TMP/confirm.log"
[ -r "$STEALTH_SUITE_FW_STATE_DIR/active.nft" ]
grep -F -- "-c -f $TMP/run/confirm-manifest.nft" "$SS_TEST_NFT_LOG" >/dev/null
[ ! -e "$STEALTH_SUITE_FW_STATE_DIR/pending" ]
grep -F 'transaction confirmed' "$TMP/confirm.log" >/dev/null
run_cli firewall boot > "$TMP/boot.log"
grep -F 'policy loaded' "$TMP/boot.log" >/dev/null

# Packet counters are volatile runtime state and must not be mistaken for an
# administrator changing the policy while a rollback window is open.
cp "$SS_TEST_NFT_STATE" "$TMP/counter-snapshot.nft"
run_cli firewall apply > "$TMP/apply-counter-change.log"
sed 's/ counter / counter packets 999 bytes 123456 /g' "$SS_TEST_NFT_STATE" > "$TMP/counter-state.nft"
mv "$TMP/counter-state.nft" "$SS_TEST_NFT_STATE"
run_cli firewall rollback > "$TMP/rollback-counter-change.log"
cmp -s "$TMP/counter-snapshot.nft" "$SS_TEST_NFT_STATE"

# Edits to an already-confirmed owned table are preserved and block a later
# suite apply rather than being silently overwritten.
cp "$SS_TEST_NFT_STATE" "$TMP/confirmed-table.nft"
printf '\n# later administrator edit\n' >> "$SS_TEST_NFT_STATE"
cp "$SS_TEST_NFT_STATE" "$TMP/confirmed-admin-edit.nft"
if run_cli firewall apply > "$TMP/apply-after-confirmed-edit.log" 2>&1; then
  echo 'apply overwrote a later edit to the confirmed table' >&2
  exit 1
fi
cmp -s "$TMP/confirmed-admin-edit.nft" "$SS_TEST_NFT_STATE"
cp "$TMP/confirmed-table.nft" "$SS_TEST_NFT_STATE"

# Disable removes only the suite-owned table and keeps the confirmed policy.
run_cli firewall disable > "$TMP/disable.log"
[ ! -e "$SS_TEST_NFT_STATE" ]
[ -r "$STEALTH_SUITE_FW_STATE_DIR/active.nft" ]
grep -F 'only inet stealth_suite was removed' "$TMP/disable.log" >/dev/null
[ "$(cat "$SS_TEST_UCI_ENABLED_FILE")" = 0 ]
run_cli firewall boot > "$TMP/boot-disabled.log"
[ ! -e "$SS_TEST_NFT_STATE" ]
grep -F 'module is disabled' "$TMP/boot-disabled.log" >/dev/null
# An enabled module restores its saved policy on explicit apply/confirmation.
uci -q set stealth-suite.firewall.enabled=1
uci -q commit stealth-suite
run_cli firewall apply > "$TMP/re-enable-apply.log"
run_cli firewall confirm > "$TMP/re-enable-confirm.log"
[ -s "$SS_TEST_NFT_STATE" ]

# Replacing an existing owned table is reversible to its exact previous state.
cp "$SS_TEST_NFT_STATE" "$TMP/previous-table.nft"
SS_TEST_DPORT=2222
export SS_TEST_DPORT
run_cli firewall apply > "$TMP/reapply.log"
run_cli firewall rollback > "$TMP/rollback-previous.log"
cmp -s "$TMP/previous-table.nft" "$SS_TEST_NFT_STATE"
grep -F 'exact previous owned-table state' "$TMP/rollback-previous.log" >/dev/null
unset SS_TEST_DPORT

# If the post-apply pending-record update fails, use the observed applied
# checksum for a safe rollback instead of treating the live table as unknown.
cp "$SS_TEST_NFT_STATE" "$TMP/pre-write-failure-table.nft"
SS_TEST_DPORT=2224
export SS_TEST_DPORT
SS_TEST_UCI_PENDING_TARGET="$STEALTH_SUITE_FW_STATE_DIR/pending"
SS_TEST_FAIL_PENDING_UPDATE=1
export SS_TEST_UCI_PENDING_TARGET SS_TEST_FAIL_PENDING_UPDATE
if run_cli firewall apply > "$TMP/pending-write-failure.log" 2>&1; then
  echo 'pending record write failure was unexpectedly ignored' >&2
  exit 1
fi
cmp -s "$TMP/pre-write-failure-table.nft" "$SS_TEST_NFT_STATE"
[ ! -e "$STEALTH_SUITE_FW_STATE_DIR/pending" ]
unset SS_TEST_FAIL_PENDING_UPDATE SS_TEST_UCI_PENDING_TARGET SS_TEST_DPORT

# If pending-token retirement fails during confirmation, the previous active
# manifest is restored and the still-armed transaction can be rolled back.
cp "$SS_TEST_NFT_STATE" "$TMP/pre-retire-failure-table.nft"
cp "$STEALTH_SUITE_FW_STATE_DIR/active.nft" "$TMP/pre-retire-failure-active.nft"
run_cli firewall apply > "$TMP/apply-retire-failure.log"
SS_TEST_FAIL_RETIRE=1
export SS_TEST_FAIL_RETIRE
if run_cli firewall confirm > "$TMP/confirm-retire-failure.log" 2>&1; then
  echo 'confirmation succeeded without retiring the watchdog token' >&2
  exit 1
fi
cmp -s "$TMP/pre-retire-failure-active.nft" "$STEALTH_SUITE_FW_STATE_DIR/active.nft"
[ -r "$STEALTH_SUITE_FW_STATE_DIR/pending" ]
unset SS_TEST_FAIL_RETIRE
run_cli firewall rollback > "$TMP/rollback-retire-failure.log"
cmp -s "$TMP/pre-retire-failure-table.nft" "$SS_TEST_NFT_STATE"
[ ! -e "$STEALTH_SUITE_FW_STATE_DIR/pending" ]

# A later administrator edit is not overwritten by a pending rollback.
SS_TEST_DPORT=2223
export SS_TEST_DPORT
run_cli firewall apply > "$TMP/apply-admin-edit.log"
printf '\n# later administrator edit\n' >> "$SS_TEST_NFT_STATE"
cp "$SS_TEST_NFT_STATE" "$TMP/admin-edited-table.nft"
if run_cli firewall rollback > "$TMP/rollback-admin-edit.log" 2>&1; then
  echo 'rollback overwrote a later administrator edit' >&2
  exit 1
fi
cmp -s "$TMP/admin-edited-table.nft" "$SS_TEST_NFT_STATE"
rm -f "$STEALTH_SUITE_FW_STATE_DIR/pending" "$STEALTH_SUITE_FW_STATE_DIR"/snapshot-*.nft "$STEALTH_SUITE_FW_STATE_DIR"/applied-*.nft
unset SS_TEST_DPORT
# Restore the last confirmed fixture after proving that a later unconfirmed
# administrator edit is preserved on rollback.
cp "$TMP/previous-table.nft" "$SS_TEST_NFT_STATE"

# The production apply path launches the detached watchdog with the exact
# transaction token. Use a sleeping stub here and terminate it after verify.
cat > "$TMP/bin/watchdog" <<'WATCHDOG'
#!/bin/sh
printf '%s|%s\n' "$1" "$2" > "$SS_TEST_WATCHDOG_ARGS"
[ -z "${3:-}" ] || printf '%s\n' "$1" > "$3"
echo "$$" > "$SS_TEST_WATCHDOG_PID"
exec sleep 30
WATCHDOG
chmod +x "$TMP/bin/watchdog"
export SS_TEST_WATCHDOG_ARGS="$TMP/watchdog.args"
export SS_TEST_WATCHDOG_PID="$TMP/watchdog.pid"
export STEALTH_SUITE_FW_WATCHDOG="$TMP/bin/watchdog"
STEALTH_SUITE_FW_DISABLE_WATCHDOG=0
export STEALTH_SUITE_FW_DISABLE_WATCHDOG
run_cli firewall apply > "$TMP/apply-watchdog.log"
[ -s "$SS_TEST_WATCHDOG_ARGS" ]
grep -E '^[a-f0-9]+\|90$' "$SS_TEST_WATCHDOG_ARGS" >/dev/null
run_cli firewall rollback > "$TMP/rollback-watchdog.log"
kill "$(cat "$SS_TEST_WATCHDOG_PID")" 2>/dev/null || :
unset STEALTH_SUITE_FW_DISABLE_WATCHDOG STEALTH_SUITE_FW_WATCHDOG

# A foreign table with the reserved name is never replaced.
printf 'table inet stealth_suite {\n comment "administrator-owned"\n}\n' > "$SS_TEST_NFT_STATE"
cp "$SS_TEST_NFT_STATE" "$TMP/foreign-table.nft"
if run_cli firewall apply > "$TMP/foreign.log" 2>&1; then
  echo 'foreign table was unexpectedly accepted' >&2
  exit 1
fi
cmp -s "$TMP/foreign-table.nft" "$SS_TEST_NFT_STATE"
! grep -E '^-f ' "$SS_TEST_NFT_LOG" >/dev/null

# Unsafe values are rejected before nft validation or mutation.
rm -f "$SS_TEST_NFT_STATE"
SS_TEST_DPORT='22; delete table inet fw4'
export SS_TEST_DPORT
: > "$SS_TEST_NFT_LOG"
if run_cli firewall apply > "$TMP/invalid.log" 2>&1; then
  echo 'invalid port was unexpectedly accepted' >&2
  exit 1
fi
! grep -E '^-f ' "$SS_TEST_NFT_LOG" >/dev/null
! grep -F 'delete table inet fw4' "$TMP/run/apply.nft" >/dev/null 2>&1
unset SS_TEST_DPORT

# A rejected atomic nft batch leaves the current ruleset unchanged and clears pending state.
SS_TEST_NFT_FAIL_APPLY=1
export SS_TEST_NFT_FAIL_APPLY
if run_cli firewall apply > "$TMP/fail-apply.log" 2>&1; then
  echo 'injected nft apply failure unexpectedly succeeded' >&2
  exit 1
fi
[ ! -e "$STEALTH_SUITE_FW_STATE_DIR/pending" ]
[ ! -e "$SS_TEST_NFT_STATE" ]
unset SS_TEST_NFT_FAIL_APPLY

# The only table touched by the generated transaction is the dedicated table.
! grep -F 'delete table inet fw4' "$SS_TEST_NFT_LOG" >/dev/null

printf 'typed Raw/Filter validation, address sets, interface selectors, rate-limited logs, IPv4 NAT actions, ownership and rollback tests: PASS\n'
