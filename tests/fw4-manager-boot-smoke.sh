#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
mkdir -p "$TMP/bin"
cat > "$TMP/bin/cli" <<'CLI'
#!/bin/sh
printf '%s\n' "$*" >> "$SS_TEST_CALLS"
CLI
cat > "$TMP/bin/uci" <<'UCI'
#!/bin/sh
exit 0
UCI
cat > "$TMP/bin/logger" <<'LOGGER'
#!/bin/sh
exit 0
LOGGER
chmod 755 "$TMP/bin/cli" "$TMP/bin/uci" "$TMP/bin/logger"
export PATH="$TMP/bin:$PATH"
export SS_TEST_CALLS="$TMP/calls"
export STEALTH_SUITE_CLI_BIN="$TMP/bin/cli"
export STEALTH_SUITE_PCC_STATE_DIR="$TMP/pcc-state"
export STEALTH_SUITE_FW4_MANAGER_PENDING="$TMP/pending"
: > "$STEALTH_SUITE_FW4_MANAGER_PENDING"
. "$ROOT/packages/stealth-suite-core/files/etc/init.d/stealth-suite"
start
[ "$(cat "$SS_TEST_CALLS")" = 'fw4-manager boot' ]
rm -f "$STEALTH_SUITE_FW4_MANAGER_PENDING" "$SS_TEST_CALLS"
start
[ ! -s "$SS_TEST_CALLS" ]
echo 'fw4 manager boot recovery hook: PASS'
