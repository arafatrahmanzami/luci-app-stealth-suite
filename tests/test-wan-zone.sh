#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
BIN="$TMP/bin"
mkdir -p "$BIN" "$TMP/state" "$TMP/runtime"
cat > "$TMP/uci-state" <<'UCI'
firewall.@zone[0]=zone
firewall.@zone[0].name='wan'
firewall.@zone[0].input='ACCEPT'
firewall.@zone[1]=zone
firewall.@zone[1].name='lan'
firewall.@zone[1].input='ACCEPT'
UCI
cat > "$BIN/uci" <<'UCI_STUB'
#!/bin/sh
[ "$1" = "-q" ] && shift
command=$1
shift
case "$command" in
  show)
    [ "$1" = firewall ] || exit 2
    cat "$SS_TEST_UCI_STATE"
    ;;
  get)
    key=$1
    case "$key" in
      stealth-suite.wan_zone.enabled) printf '%s\n' "$SS_TEST_ENABLED" ;;
      stealth-suite.wan_zone.zone) printf '%s\n' "$SS_TEST_ZONE" ;;
      stealth-suite.wan_zone.input_policy) printf '%s\n' "$SS_TEST_POLICY" ;;
      stealth-suite.wan_zone.confirm_timeout) printf '%s\n' "$SS_TEST_TIMEOUT" ;;
      firewall.*)
        value=$(awk -v key="$key" 'index($0,key"=")==1 { print substr($0,length(key)+2); found=1; exit } END { if (!found) exit 1 }' "$SS_TEST_UCI_STATE") || exit 1
        printf '%s\n' "$value" | sed "s/^'//;s/'$//"
        ;;
      *) exit 1 ;;
    esac
    ;;
  set)
    key=$(printf '%s\n' "$1" | sed 's/=.*//')
    value=$(printf '%s\n' "$1" | sed 's/^[^=]*=//')
    awk -v key="$key" -v value="$value" '
      BEGIN { q=sprintf("%c",39) }
      {
        if (index($0,key"=")==1) { print key"="q value q; found=1 }
        else print
      }
      END { if (!found) print key"="q value q }
    ' "$SS_TEST_UCI_STATE" > "$SS_TEST_UCI_STATE.tmp"
    mv "$SS_TEST_UCI_STATE.tmp" "$SS_TEST_UCI_STATE"
    ;;
  delete)
    key=$1
    awk -v key="$key" 'index($0,key"=")!=1 { print }' "$SS_TEST_UCI_STATE" > "$SS_TEST_UCI_STATE.tmp"
    mv "$SS_TEST_UCI_STATE.tmp" "$SS_TEST_UCI_STATE"
    ;;
  changes)
    [ "$1" = firewall ] || exit 2
    if [ "$SS_TEST_UCI_DIRTY" = 1 ]; then
      printf '%s\n' 'firewall.@zone[1].input=DROP'
    fi
    ;;
  commit)
    [ "$1" = firewall ] || exit 2
    echo commit >> "$SS_TEST_UCI_LOG"
    ;;
  *) exit 2 ;;
esac
UCI_STUB
chmod 755 "$BIN/uci"
cat > "$BIN/fw4" <<'FW4_STUB'
#!/bin/sh
case "$1" in
  check)
    echo check >> "$SS_TEST_FW4_LOG"
    [ "$SS_TEST_FW4_FAIL_CHECK" = 0 ]
    ;;
  reload)
    echo reload >> "$SS_TEST_FW4_LOG"
    [ "$SS_TEST_FW4_FAIL_RELOAD" = 0 ]
    ;;
  *) exit 2 ;;
esac
FW4_STUB
chmod 755 "$BIN/fw4"

export PATH="$BIN:$PATH"
export SS_TEST_UCI_STATE="$TMP/uci-state"
export SS_TEST_UCI_LOG="$TMP/uci.log"
export SS_TEST_FW4_LOG="$TMP/fw4.log"
export SS_TEST_ENABLED=1
export SS_TEST_ZONE=wan
export SS_TEST_POLICY=DROP
export SS_TEST_TIMEOUT=90
export SS_TEST_FW4_FAIL_CHECK=0
export SS_TEST_FW4_FAIL_RELOAD=0
export SS_TEST_UCI_DIRTY=0
export STEALTH_SUITE_WAN_ZONE_UCI_BIN="$BIN/uci"
export STEALTH_SUITE_WAN_ZONE_FW4_BIN="$BIN/fw4"
export STEALTH_SUITE_WAN_ZONE_STATE_DIR="$TMP/state"
export STEALTH_SUITE_WAN_ZONE_TMP="$TMP/runtime"
export STEALTH_SUITE_WAN_ZONE_LOCK="$TMP/lock"
export STEALTH_SUITE_WZ_DISABLE_WATCHDOG=1

. "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/wan-zone.sh"

ss_wz_valid_zone_name wan
ss_wz_valid_section_id '@zone[0]'
! ss_wz_valid_zone_name '123wan'
! ss_wz_valid_policy ACCEPT
ss_wz_validate_config >/dev/null
before_lan=$(uci -q get 'firewall.@zone[1].input')

# Apply is scoped to one named fw4 zone and creates a rollback record.
ss_wz_apply >/dev/null
[ "$(uci -q get 'firewall.@zone[0].input')" = DROP ]
[ "$(uci -q get 'firewall.@zone[1].input')" = "$before_lan" ]
[ -s "$STEALTH_SUITE_WAN_ZONE_STATE_DIR/pending" ]

# Confirmation preserves the original value for a later explicit restore.
ss_wz_confirm "" >/dev/null
[ ! -e "$STEALTH_SUITE_WAN_ZONE_STATE_DIR/pending" ]
[ -s "$STEALTH_SUITE_WAN_ZONE_STATE_DIR/active" ]
ss_wz_restore "" >/dev/null
[ "$(uci -q get 'firewall.@zone[0].input')" = ACCEPT ]
[ ! -e "$STEALTH_SUITE_WAN_ZONE_STATE_DIR/active" ]

# Timed rollback restores the exact previous setting.
SS_TEST_POLICY=REJECT
ss_wz_apply >/dev/null
[ "$(uci -q get 'firewall.@zone[0].input')" = REJECT ]
ss_wz_rollback "" >/dev/null
[ "$(uci -q get 'firewall.@zone[0].input')" = ACCEPT ]

# An administrator's intervening edit is preserved; the journal is retained.
SS_TEST_POLICY=DROP
ss_wz_apply >/dev/null
uci -q set 'firewall.@zone[0].input=REJECT'
if ss_wz_rollback "" >/dev/null 2>&1; then
  echo "WAN-zone rollback overwrote an administrator edit" >&2
  exit 1
fi
[ "$(uci -q get 'firewall.@zone[0].input')" = REJECT ]
[ -s "$STEALTH_SUITE_WAN_ZONE_STATE_DIR/pending" ]
rm -f "$STEALTH_SUITE_WAN_ZONE_STATE_DIR/pending"
uci -q set 'firewall.@zone[0].input=ACCEPT'

# An unset original input option is restored as unset, not converted to ACCEPT.
uci -q delete 'firewall.@zone[0].input'
ss_wz_apply >/dev/null
ss_wz_rollback "" >/dev/null
if uci -q get 'firewall.@zone[0].input' >/dev/null 2>&1; then
  echo "WAN-zone restore did not preserve the unset original option" >&2
  exit 1
fi
uci -q set 'firewall.@zone[0].input=ACCEPT'

# Ambiguous zone names, unsupported ACCEPT policy and missing zones are refused.
cat >> "$SS_TEST_UCI_STATE" <<'DUP'
firewall.admin=zone
firewall.admin.name='wan'
firewall.admin.input='ACCEPT'
DUP
if ss_wz_validate_config >/dev/null 2>&1; then
  echo "Duplicate fw4 zone names were accepted" >&2
  exit 1
fi
sed '/^firewall.admin=/d;/^firewall.admin\./d' "$SS_TEST_UCI_STATE" > "$SS_TEST_UCI_STATE.tmp"
mv "$SS_TEST_UCI_STATE.tmp" "$SS_TEST_UCI_STATE"
SS_TEST_POLICY=ACCEPT
if ss_wz_validate_config >/dev/null 2>&1; then
  echo "WAN-zone hardening allowed ACCEPT" >&2
  exit 1
fi
SS_TEST_POLICY=DROP
SS_TEST_ZONE=guest
if ss_wz_validate_config >/dev/null 2>&1; then
  echo "Missing fw4 zone was accepted" >&2
  exit 1
fi

# Pre-existing staged firewall UCI edits are never committed by this module.
SS_TEST_UCI_DIRTY=1
if ss_wz_apply >/dev/null 2>&1; then
  echo "WAN-zone apply accepted unrelated pending firewall UCI edits" >&2
  exit 1
fi
[ "$(uci -q get 'firewall.@zone[0].input')" = ACCEPT ]
[ ! -e "$STEALTH_SUITE_WAN_ZONE_STATE_DIR/pending" ]
SS_TEST_UCI_DIRTY=0

# fw4 preflight failure makes no change and creates no journal.
SS_TEST_ZONE=wan
SS_TEST_FW4_FAIL_CHECK=1
if ss_wz_apply >/dev/null 2>&1; then
  echo "WAN-zone apply ignored fw4 check failure" >&2
  exit 1
fi
[ "$(uci -q get 'firewall.@zone[0].input')" = ACCEPT ]
[ ! -e "$STEALTH_SUITE_WAN_ZONE_STATE_DIR/pending" ]

echo "fw4 WAN-zone policy validation, scoped apply, confirmation, restore and drift tests: PASS"
