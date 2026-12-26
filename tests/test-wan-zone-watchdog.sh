#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
WATCHDOG="$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/wan-zone-watchdog.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
cat > "$TMP/cli" <<'CLI'
#!/bin/sh
printf '%s\n' "$*" >> "$SS_TEST_WATCHDOG_CALLS"
CLI
chmod 755 "$TMP/cli"
mkdir -p "$TMP/runtime"
cat > "$TMP/sleep" <<'SLEEP'
#!/bin/sh
exit 0
SLEEP
chmod 755 "$TMP/sleep"
export PATH="$TMP:$PATH"
export SS_TEST_WATCHDOG_CALLS="$TMP/calls"
export STEALTH_SUITE_CLI_BIN="$TMP/cli"
export STEALTH_SUITE_WAN_ZONE_PENDING="$TMP/pending"
export STEALTH_SUITE_WAN_ZONE_TMP="$TMP/runtime"
printf 'abc123|wan|@zone[0]|ACCEPT|DROP|30|1\n' > "$STEALTH_SUITE_WAN_ZONE_PENDING"
"$WATCHDOG" abc123 30 "$TMP/runtime/ready"
[ "$(cat "$TMP/runtime/ready")" = abc123 ]
[ "$(cat "$SS_TEST_WATCHDOG_CALLS")" = 'wan-zone rollback abc123' ]
: > "$SS_TEST_WATCHDOG_CALLS"
printf 'def456|wan|@zone[0]|ACCEPT|DROP|30|1\n' > "$STEALTH_SUITE_WAN_ZONE_PENDING"
"$WATCHDOG" abc123 30 "$TMP/runtime/replaced-ready"
[ ! -s "$SS_TEST_WATCHDOG_CALLS" ]
echo "WAN-zone watchdog token isolation: PASS"
