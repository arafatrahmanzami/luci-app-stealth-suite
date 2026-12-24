#!/bin/sh
set -eux
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
CORE="$ROOT/packages/stealth-suite-core/files"
TMP=$(mktemp -d)
cleanup() {
  rc=$?
  if [ "$rc" -ne 0 ]; then
    echo "per-interface tunables test failed; retained log files follow" >&2
    for logfile in "$TMP"/*.log; do
      [ -f "$logfile" ] || continue
      echo "===== $logfile =====" >&2
      cat "$logfile" >&2
    done
  fi
  rm -rf "$TMP"
}
trap cleanup EXIT HUP INT TERM
mkdir -p "$TMP/bin" "$TMP/state" "$TMP/sys/class/net/br-lan" "$TMP/sys/class/net/eth0.2" \
  "$TMP/proc/sys/net/ipv4/conf/br-lan" "$TMP/proc/sys/net/ipv4/conf/eth0.2" \
  "$TMP/proc/sys/net/ipv6/conf/br-lan" "$TMP/sysctl.d" "$TMP/tmp"
printf '2\n' > "$TMP/proc/sys/net/ipv4/conf/br-lan/rp_filter"
printf '0\n' > "$TMP/proc/sys/net/ipv4/conf/eth0.2/arp_announce"
printf '1\n' > "$TMP/proc/sys/net/ipv6/conf/br-lan/accept_ra"
cat > "$TMP/bin/uci" <<'STUB'
#!/bin/sh
[ "$1" = -q ] || exit 2
case "$2" in
  show)
    [ "$3" = stealth-suite ] || exit 2
    for section in ${SS_TEST_INTERFACE_SECTIONS:-}; do
      printf 'stealth-suite.%s=interface_tunable\n' "$section"
    done
    ;;
  changes)
    [ "$3" = stealth-suite ] || exit 2
    if [ "${SS_TEST_STAGED_CHANGES:-0}" = 1 ]; then
      printf '%s\n' 'stealth-suite.user_edit=1'
    fi
    exit 0
    ;;
  set)
    [ -n "${SS_TEST_UCI_WRITE_LOG:-}" ] && printf '%s\n' "$2" >> "$SS_TEST_UCI_WRITE_LOG"
    ;;
  commit|revert)
    [ -n "${SS_TEST_UCI_WRITE_LOG:-}" ] && printf '%s\n' "$2" >> "$SS_TEST_UCI_WRITE_LOG"
    ;;
  get)
    case "$3" in
      stealth-suite.tunables.enabled) echo "${SS_TEST_MODULE_ENABLED:-1}" ;;
      stealth-suite.lan_rp.interface) echo "${SS_TEST_LAN_RP_IFACE:-br-lan}" ;;
      stealth-suite.lan_rp.family) echo ipv4 ;;
      stealth-suite.lan_rp.parameter) echo "${SS_TEST_LAN_RP_PARAMETER:-rp_filter}" ;;
      stealth-suite.lan_rp.enabled) echo "${SS_TEST_LAN_RP_ENABLED:-1}" ;;
      stealth-suite.lan_rp.value) echo "${SS_TEST_LAN_RP_VALUE:-1}" ;;
      stealth-suite.vlan_arp.interface) echo eth0.2 ;;
      stealth-suite.vlan_arp.family) echo ipv4 ;;
      stealth-suite.vlan_arp.parameter) echo arp_announce ;;
      stealth-suite.vlan_arp.enabled) echo "${SS_TEST_VLAN_ENABLED:-1}" ;;
      stealth-suite.vlan_arp.value) echo 2 ;;
      stealth-suite.lan_ra.interface) echo br-lan ;;
      stealth-suite.lan_ra.family) echo ipv6 ;;
      stealth-suite.lan_ra.parameter) echo accept_ra ;;
      stealth-suite.lan_ra.enabled) echo 1 ;;
      stealth-suite.lan_ra.value) echo 2 ;;
      stealth-suite.*.enabled) echo 0 ;;
      stealth-suite.*.value) echo 0 ;;
      *) exit 1 ;;
    esac
    ;;
  *) exit 2 ;;
esac
STUB
cat > "$TMP/bin/sysctl" <<'STUB'
#!/bin/sh
exit 1
STUB
chmod +x "$TMP/bin/uci" "$TMP/bin/sysctl"
export PATH="$TMP/bin:/usr/bin:/bin"
export STEALTH_SUITE_LIB_DIR="$CORE/usr/lib/stealth-suite"
export STEALTH_SUITE_CONFIG="$CORE/etc/config/stealth-suite"
export STEALTH_SUITE_SYSCTL_BIN=sysctl
export STEALTH_SUITE_TUNABLE_STATE="$TMP/state/tunables.state"
export STEALTH_SUITE_TUNABLE_CONF="$TMP/sysctl.d/99-stealth-suite-managed.conf"
export STEALTH_SUITE_TUNABLE_TMP="$TMP/tmp"
export STEALTH_SUITE_TUNABLE_LOCK="$TMP/tunables.lock"
export STEALTH_SUITE_SYS_ROOT="$TMP/sys"
export STEALTH_SUITE_PROC_ROOT="$TMP/proc"
CLI="$CORE/usr/sbin/stealth-suite"
run_cli() {
  if [ "${STEALTH_SUITE_TEST_BUSYBOX:-0}" = 1 ]; then busybox ash "$CLI" "$@"; else "$CLI" "$@"; fi
}

# Apply three interface controls, including a dotted VLAN device name.
SS_TEST_INTERFACE_SECTIONS="lan_rp vlan_arp lan_ra"
export SS_TEST_INTERFACE_SECTIONS
run_cli tunables apply > "$TMP/initial.log"
[ "$(cat "$TMP/proc/sys/net/ipv4/conf/br-lan/rp_filter")" = 1 ]
[ "$(cat "$TMP/proc/sys/net/ipv4/conf/eth0.2/arp_announce")" = 2 ]
[ "$(cat "$TMP/proc/sys/net/ipv6/conf/br-lan/accept_ra")" = 2 ]
grep -F 'net/ipv4/conf/br-lan/rp_filter|2|1' "$STEALTH_SUITE_TUNABLE_STATE" >/dev/null
grep -F 'net/ipv4/conf/eth0.2/arp_announce|0|2' "$STEALTH_SUITE_TUNABLE_STATE" >/dev/null
grep -F 'net/ipv6/conf/br-lan/accept_ra|1|2' "$STEALTH_SUITE_TUNABLE_STATE" >/dev/null
grep -F 'net/ipv4/conf/eth0.2/arp_announce = 2' "$STEALTH_SUITE_TUNABLE_CONF" >/dev/null

# A later administrator value is preserved when the row is disabled.
printf '0\n' > "$TMP/proc/sys/net/ipv4/conf/br-lan/rp_filter"
SS_TEST_LAN_RP_ENABLED=0
export SS_TEST_LAN_RP_ENABLED
run_cli tunables apply > "$TMP/admin-change.log" 2>&1
[ "$(cat "$TMP/proc/sys/net/ipv4/conf/br-lan/rp_filter")" = 0 ]
! grep -F 'net/ipv4/conf/br-lan/rp_filter|' "$STEALTH_SUITE_TUNABLE_STATE" >/dev/null
unset SS_TEST_LAN_RP_ENABLED

# Removing a configured row restores the original value rather than losing state.
SS_TEST_INTERFACE_SECTIONS="lan_rp lan_ra"
export SS_TEST_INTERFACE_SECTIONS
run_cli tunables apply > "$TMP/removed-row.log"
[ "$(cat "$TMP/proc/sys/net/ipv4/conf/eth0.2/arp_announce")" = 0 ]
! grep -F 'net/ipv4/conf/eth0.2/arp_announce|' "$STEALTH_SUITE_TUNABLE_STATE" >/dev/null

# If an interface vanishes, state and active values remain untouched until it returns.
rm -rf "$TMP/sys/class/net/br-lan"
SS_TEST_INTERFACE_SECTIONS=""
export SS_TEST_INTERFACE_SECTIONS
run_cli tunables apply > "$TMP/missing-interface.log" 2>&1
# Missing interfaces do not block other settings or erase the ownership journal.
# IPv6 accept_ra still has Suite-owned state and must be retained for restore.
# IPv4 rp_filter was changed by the administrator before the interface vanished;
# it must remain at 0 and must not receive a fabricated Suite ownership record.
grep -F 'net/ipv6/conf/br-lan/accept_ra|' "$STEALTH_SUITE_TUNABLE_STATE" >/dev/null
! grep -F 'net/ipv4/conf/br-lan/rp_filter|' "$STEALTH_SUITE_TUNABLE_STATE" >/dev/null
[ "$(cat "$TMP/proc/sys/net/ipv6/conf/br-lan/accept_ra")" = 2 ]
[ "$(cat "$TMP/proc/sys/net/ipv4/conf/br-lan/rp_filter")" = 0 ]
mkdir -p "$TMP/sys/class/net/br-lan"
run_cli tunables apply > "$TMP/interface-returned.log"
[ "$(cat "$TMP/proc/sys/net/ipv6/conf/br-lan/accept_ra")" = 1 ]
[ "$(cat "$TMP/proc/sys/net/ipv4/conf/br-lan/rp_filter")" = 0 ]
[ ! -s "$STEALTH_SUITE_TUNABLE_STATE" ]

# The explicit restore command must disable per-interface rows as well as the
# global module, and restore only values still owned by Stealth Suite.
printf '2\n' > "$TMP/proc/sys/net/ipv4/conf/br-lan/rp_filter"
printf '0\n' > "$TMP/proc/sys/net/ipv4/conf/eth0.2/arp_announce"
printf '1\n' > "$TMP/proc/sys/net/ipv6/conf/br-lan/accept_ra"
SS_TEST_INTERFACE_SECTIONS="lan_rp vlan_arp lan_ra"
export SS_TEST_INTERFACE_SECTIONS
run_cli tunables apply > "$TMP/before-restore.log"
SS_TEST_UCI_WRITE_LOG="$TMP/uci-writes"
: > "$SS_TEST_UCI_WRITE_LOG"
export SS_TEST_UCI_WRITE_LOG

# Do not let the restore command sweep up another editor's staged UCI changes.
SS_TEST_STAGED_CHANGES=1
export SS_TEST_STAGED_CHANGES
if run_cli tunables restore > "$TMP/staged-restore.log" 2>&1; then
  echo 'tunables restore unexpectedly accepted staged UCI changes' >&2
  exit 1
fi
unset SS_TEST_STAGED_CHANGES
[ "$(cat "$TMP/proc/sys/net/ipv4/conf/br-lan/rp_filter")" = 1 ]
[ "$(cat "$TMP/proc/sys/net/ipv4/conf/eth0.2/arp_announce")" = 2 ]
[ "$(cat "$TMP/proc/sys/net/ipv6/conf/br-lan/accept_ra")" = 2 ]
[ ! -s "$SS_TEST_UCI_WRITE_LOG" ]

# Restore disables the individual rows so a later module re-enable cannot
# silently reactivate their old values.
SS_TEST_MODULE_ENABLED=0
export SS_TEST_MODULE_ENABLED
run_cli tunables restore > "$TMP/restore.log"
unset SS_TEST_MODULE_ENABLED
[ "$(cat "$TMP/proc/sys/net/ipv4/conf/br-lan/rp_filter")" = 2 ]
[ "$(cat "$TMP/proc/sys/net/ipv4/conf/eth0.2/arp_announce")" = 0 ]
[ "$(cat "$TMP/proc/sys/net/ipv6/conf/br-lan/accept_ra")" = 1 ]
[ ! -s "$STEALTH_SUITE_TUNABLE_STATE" ]
grep -Fx 'stealth-suite.lan_rp.enabled=0' "$SS_TEST_UCI_WRITE_LOG" >/dev/null
grep -Fx 'stealth-suite.vlan_arp.enabled=0' "$SS_TEST_UCI_WRITE_LOG" >/dev/null
grep -Fx 'stealth-suite.lan_ra.enabled=0' "$SS_TEST_UCI_WRITE_LOG" >/dev/null
grep -Fx 'stealth-suite.tunables.enabled=0' "$SS_TEST_UCI_WRITE_LOG" >/dev/null

# Arbitrary paths, unsupported knobs and out-of-range values fail closed.
SS_TEST_INTERFACE_SECTIONS="lan_rp"
SS_TEST_LAN_RP_IFACE="../../etc"
export SS_TEST_INTERFACE_SECTIONS SS_TEST_LAN_RP_IFACE
if run_cli tunables apply > "$TMP/bad-interface.log" 2>&1; then
  echo 'path-traversal interface name was unexpectedly accepted' >&2
  exit 1
fi
SS_TEST_LAN_RP_IFACE=br-lan
SS_TEST_LAN_RP_PARAMETER=forwarding
export SS_TEST_LAN_RP_IFACE SS_TEST_LAN_RP_PARAMETER
if run_cli tunables apply > "$TMP/bad-parameter.log" 2>&1; then
  echo 'unsupported per-interface forwarding knob was unexpectedly accepted' >&2
  exit 1
fi
SS_TEST_LAN_RP_PARAMETER=rp_filter
SS_TEST_LAN_RP_VALUE=3
export SS_TEST_LAN_RP_PARAMETER SS_TEST_LAN_RP_VALUE
if run_cli tunables apply > "$TMP/bad-value.log" 2>&1; then
  echo 'out-of-range rp_filter value was unexpectedly accepted' >&2
  exit 1
fi
[ ! -s "$STEALTH_SUITE_TUNABLE_STATE" ]

printf 'per-interface IPv4/IPv6 tunables, restore-state isolation, staged-UCI refusal, dotted VLAN keys, ownership restore, removal, missing-interface safety and validation: PASS\n'
