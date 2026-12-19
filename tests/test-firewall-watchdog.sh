#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
WATCHDOG="$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/firewall-watchdog.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
cat > "$TMP/cli" <<'CLI'
#!/bin/sh
printf '%s\n' "$*" >> "$SS_TEST_WATCHDOG_CALLS"
CLI
chmod +x "$TMP/cli"
export SS_TEST_WATCHDOG_CALLS="$TMP/calls"
export STEALTH_SUITE_CLI_BIN="$TMP/cli"
export STEALTH_SUITE_FW_PENDING="$TMP/pending"

# If the same transaction remains pending until the deadline, invoke only its token.
printf 'abc123|0|none|pending|1\n' > "$STEALTH_SUITE_FW_PENDING"
"$WATCHDOG" abc123 1 "$TMP/ready"
[ "$(cat "$TMP/ready")" = abc123 ]
[ "$(cat "$SS_TEST_WATCHDOG_CALLS")" = 'firewall rollback abc123' ]

# A confirmed/replaced transaction must not be rolled back by an old watchdog.
: > "$SS_TEST_WATCHDOG_CALLS"
printf 'def456|0|none|pending|1\n' > "$STEALTH_SUITE_FW_PENDING"
"$WATCHDOG" abc123 1 "$TMP/replaced-ready"
[ "$(cat "$TMP/replaced-ready")" = abc123 ]
[ ! -s "$SS_TEST_WATCHDOG_CALLS" ]

# No pending transaction is also a normal exit (confirmation won the race).
rm -f "$STEALTH_SUITE_FW_PENDING"
"$WATCHDOG" abc123 1
[ ! -s "$SS_TEST_WATCHDOG_CALLS" ]
printf 'firewall timed rollback token/deadline tests: PASS\n'
