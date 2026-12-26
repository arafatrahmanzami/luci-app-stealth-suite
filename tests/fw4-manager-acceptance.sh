#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
BIN="$TMP/bin"
mkdir -p "$BIN" "$TMP/state" "$TMP/runtime"
cat > "$TMP/firewall" <<'UCI'
firewall.lan=zone
firewall.lan.name='lan'
firewall.lan.network='lan'
firewall.lan.input='ACCEPT'
firewall.lan.output='ACCEPT'
firewall.lan.forward='ACCEPT'
firewall.wan=zone
firewall.wan.name='wan'
firewall.wan.network='wan'
firewall.wan.input='REJECT'
firewall.wan.output='ACCEPT'
firewall.wan.forward='REJECT'
firewall.@zone[0]=zone
firewall.@zone[0].name='guest'
firewall.@zone[0].network='guest'
firewall.@zone[0].input='DROP'
firewall.@zone[0].output='ACCEPT'
firewall.@zone[0].forward='DROP'
UCI
cat > "$BIN/uci" <<'UCI_STUB'
#!/bin/sh
[ "${1:-}" = -q ] && shift
cmd=${1:-}; shift || :
case "$cmd" in
 show) [ "${1:-}" = firewall ] || exit 2; cat "$SS_TEST_FIREWALL" ;;
 get)
  key=$1
  awk -v key="$key" 'index($0,key"=")==1 { v=substr($0,length(key)+2); gsub(/^\047|\047$/,"",v); print v; found=1; exit } END { if (!found) exit 1 }' "$SS_TEST_FIREWALL"
  ;;
 set)
  assignment=$1; key=${assignment%%=*}; value=${assignment#*=}
  awk -v key="$key" 'index($0,key"=")!=1 { print }' "$SS_TEST_FIREWALL" > "$SS_TEST_FIREWALL.tmp"
  case "$key" in firewall.*) case "$value" in zone|forwarding|rule|redirect|include) :;; *) value="'$value'";; esac;; esac
  printf '%s=%s\n' "$key" "$value" >> "$SS_TEST_FIREWALL.tmp"
  mv "$SS_TEST_FIREWALL.tmp" "$SS_TEST_FIREWALL"
  ;;
 add_list)
  assignment=$1; key=${assignment%%=*}; value=${assignment#*=}
  printf "%s='%s'\n" "$key" "$value" >> "$SS_TEST_FIREWALL"
  ;;
 delete)
  key=$1
  awk -v key="$key" 'index($0,key"=")!=1 && index($0,key".")!=1 { print }' "$SS_TEST_FIREWALL" > "$SS_TEST_FIREWALL.tmp"
  mv "$SS_TEST_FIREWALL.tmp" "$SS_TEST_FIREWALL"
  ;;
 changes) [ "${1:-}" = firewall ] || exit 2 ;;
 commit|revert) : ;;
 *) exit 2 ;;
esac
UCI_STUB
cat > "$BIN/fw4" <<'FW4_STUB'
#!/bin/sh
case "$1" in
 check) [ "${SS_TEST_FAIL_CHECK:-0}" = 0 ] ;;
 reload) [ "${SS_TEST_FAIL_RELOAD:-0}" = 0 ] ;;
 *) exit 2 ;;
esac
FW4_STUB
chmod 755 "$BIN/uci" "$BIN/fw4"
export PATH="$BIN:$PATH"
export SS_TEST_FIREWALL="$TMP/firewall"
export STEALTH_SUITE_FW4_MANAGER_UCI_BIN="$BIN/uci"
export STEALTH_SUITE_FW4_MANAGER_FW4_BIN="$BIN/fw4"
export STEALTH_SUITE_FW4_MANAGER_CONFIG="$TMP/firewall"
export STEALTH_SUITE_FW4_MANAGER_STATE_DIR="$TMP/state"
export STEALTH_SUITE_FW4_MANAGER_TMP="$TMP/runtime"
export STEALTH_SUITE_FW4_MANAGER_LOCK="$TMP/lock"
export STEALTH_SUITE_FM_DISABLE_WATCHDOG=1
. "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/fw4-manager.sh"
before=$(cksum "$TMP/firewall")
ss_fm_valid_zone_name guest
! ss_fm_valid_zone_name 'bad.name'
! ss_fm_valid_network_csv 'lan,,wan'
! ss_fm_valid_network_csv 'lan,lan'
ss_fm_valid_network_csv 'lan.10,wwan'
! ss_fm_valid_policy ACCEPTED
! ss_fm_valid_bool yes
# Existing unnamed UCI zone sections such as @zone[0] must remain addressable.
[ "$(ss_fm_zone_section guest)" = '@zone[0]' ]
# Network ownership prevents stealing lan from its existing zone.
! ss_fm_apply zone set guest network=lan >/dev/null 2>&1
# Zone updates are typed, scoped, preflighted and reversible.
ss_fm_apply zone set guest input=REJECT network=guest >/dev/null
[ "$(uci -q get "firewall.@zone[0].input")" = REJECT ]
[ -s "$SS_FM_PENDING" ]
ss_fm_rollback ''
[ "$(uci -q get firewall.@zone[0].input)" = DROP ]
[ "$(cksum "$TMP/firewall")" = "$before" ]
# Zone delete protects built-in zones and can restore a deleted custom zone.
! ss_fm_apply zone delete lan >/dev/null 2>&1
ss_fm_apply zone delete guest >/dev/null
! ss_fm_zone_exists guest
ss_fm_rollback ''
ss_fm_zone_exists guest
# Invalid input and preflight failure must preserve a prior confirmed restore point.
ss_fm_apply zone set guest input=REJECT >/dev/null
ss_fm_confirm ''
active_record_before=$(cksum "$SS_FM_ACTIVE")
active_backup_before=$(cksum "$SS_FM_BACKUP")
! ss_fm_apply zone set guest unexpected=value >/dev/null 2>&1
[ "$(cksum "$SS_FM_ACTIVE")" = "$active_record_before" ]
[ "$(cksum "$SS_FM_BACKUP")" = "$active_backup_before" ]
export SS_TEST_FAIL_CHECK=1
! ss_fm_apply zone set guest input=DROP >/dev/null 2>&1
export SS_TEST_FAIL_CHECK=0
[ "$(cksum "$SS_FM_ACTIVE")" = "$active_record_before" ]
[ "$(cksum "$SS_FM_BACKUP")" = "$active_backup_before" ]
ss_fm_restore ''
# A named forwarding accepts only distinct existing zones.
ss_fm_apply forwarding create guest_to_wan src=guest dest=wan >/dev/null
ss_fm_section_exists ssf_guest_to_wan forwarding
ss_fm_confirm ''
ss_fm_restore ''
! ss_fm_section_exists ssf_guest_to_wan forwarding
# Validation and fw4 failures do not leave partial UCI changes.
before=$(cksum "$TMP/firewall")
! ss_fm_apply zone set guest invalid=value >/dev/null 2>&1
[ "$(cksum "$TMP/firewall")" = "$before" ]
export SS_TEST_FAIL_CHECK=1
! ss_fm_apply zone set guest input=REJECT >/dev/null 2>&1
export SS_TEST_FAIL_CHECK=0
[ "$(cksum "$TMP/firewall")" = "$before" ]
# A failed reload followed by a failed restore reload keeps a retryable journal.
export SS_TEST_FAIL_RELOAD=1
! ss_fm_apply zone set guest input=REJECT >/dev/null 2>&1
export SS_TEST_FAIL_RELOAD=0
[ -s "$SS_FM_PENDING" ] && [ -s "$SS_FM_BACKUP" ]
ss_fm_rollback ''
[ ! -e "$SS_FM_PENDING" ] && [ ! -e "$SS_FM_BACKUP" ]
# An administrator edit after apply is preserved; the journal is retained.
ss_fm_apply zone set guest input=REJECT >/dev/null
printf "firewall.admin_note='manual-change'\n" >> "$TMP/firewall"
! ss_fm_rollback '' >/dev/null 2>&1
grep -F "firewall.admin_note='manual-change'" "$TMP/firewall" >/dev/null
[ -s "$SS_FM_PENDING" ] && [ -s "$SS_FM_BACKUP" ]
echo 'fw4 manager zone/forwarding transaction, validation, rollback and drift tests: PASS'
