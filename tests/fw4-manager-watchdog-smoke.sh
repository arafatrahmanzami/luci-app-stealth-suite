#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
WATCHDOG="$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/fw4-manager-watchdog.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
mkdir -p "$TMP/bin" "$TMP/runtime"
cat > "$TMP/bin/cli" <<'CLI'
#!/bin/sh
printf '%s\n' "$*" >> "$SS_TEST_CALLS"
CLI
cat > "$TMP/bin/sleep" <<'SLEEP'
#!/bin/sh
exit 0
SLEEP
chmod 755 "$TMP/bin/cli" "$TMP/bin/sleep"
export PATH="$TMP/bin:$PATH"
export SS_TEST_CALLS="$TMP/calls"
export STEALTH_SUITE_CLI_BIN="$TMP/bin/cli"
export STEALTH_SUITE_FW4_MANAGER_PENDING="$TMP/pending"
export STEALTH_SUITE_FW4_MANAGER_TMP="$TMP/runtime"
printf 'abc123|123:456|30|1\n' > "$STEALTH_SUITE_FW4_MANAGER_PENDING"
sh "$WATCHDOG" abc123 30 "$TMP/runtime/ready"
[ "$(cat "$TMP/runtime/ready")" = abc123 ]
[ "$(cat "$SS_TEST_CALLS")" = 'fw4-manager rollback abc123' ]
: > "$SS_TEST_CALLS"
printf 'def456|123:456|30|1\n' > "$STEALTH_SUITE_FW4_MANAGER_PENDING"
sh "$WATCHDOG" abc123 30 "$TMP/runtime/replaced-ready"
[ ! -s "$SS_TEST_CALLS" ]
! sh "$WATCHDOG" '../bad' 30 "$TMP/runtime/bad-ready" >/dev/null 2>&1
echo 'fw4 manager watchdog token isolation: PASS'
