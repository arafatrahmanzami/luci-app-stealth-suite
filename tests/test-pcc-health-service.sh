#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
export STEALTH_SUITE_PCC_HEALTH_CLI="$TMP/stealth-suite"
: > "$TMP/cli.log"
cat > "$STEALTH_SUITE_PCC_HEALTH_CLI" <<'CLI'
#!/bin/sh
printf '%s\n' "$*" >> "$PCC_CLI_LOG"
[ "${PCC_CLI_FAIL:-0}" = 0 ] || exit 1
[ "$1" = multiwan ] && [ "$2" = pcc ] && [ "$3" = status ] || exit 2
printf 'pcc_active_health_probes=%s\n' "${PCC_PROBE_MODE:-disabled}"
CLI
chmod 755 "$STEALTH_SUITE_PCC_HEALTH_CLI"
PCC_CLI_LOG="$TMP/cli.log"
PCC_PROBE_MODE=disabled
PCC_CLI_FAIL=0
export PCC_CLI_LOG PCC_PROBE_MODE PCC_CLI_FAIL

uci() {
        [ "${1:-}" = -q ] && shift
        [ "${1:-}" = get ] && [ "${2:-}" = stealth-suite.pcc.health_monitor_enabled ] || return 1
        printf '%s\n' "${PCC_MONITOR_ENABLED:-0}"
}

PROCD_LOG="$TMP/procd.log"
export PROCD_LOG
PROCD_OPEN=0
procd_open_instance() { PROCD_OPEN=$((PROCD_OPEN + 1)); }
procd_close_instance() { printf 'close\n' >> "$PROCD_LOG"; }
procd_set_param() { printf '%s\n' "$*" >> "$PROCD_LOG"; }
procd_add_reload_trigger() { printf 'reload:%s\n' "$1" >> "$PROCD_LOG"; }

. "$ROOT/packages/stealth-suite-core/files/etc/init.d/stealth-suite-pcc-health"

# Disabled monitor does not invoke the CLI or create a procd instance.
PCC_MONITOR_ENABLED=0
PCC_PROBE_MODE=event_driven_only
start_service
[ "$PROCD_OPEN" = 0 ]
[ ! -s "$TMP/cli.log" ]

# Enabled monitor with no enabled family targets stays stopped.
PCC_MONITOR_ENABLED=1
PCC_PROBE_MODE=disabled
start_service
[ "$PROCD_OPEN" = 0 ]
grep -Fx 'multiwan pcc status' "$TMP/cli.log" >/dev/null

# A failed status query fails closed and does not start a background worker.
PCC_CLI_FAIL=1
PCC_PROBE_MODE=event_driven_only
start_service
[ "$PROCD_OPEN" = 0 ]
unset PCC_CLI_FAIL

# At least one enabled IPv4/IPv6 probe starts exactly one supervised worker.
start_service
[ "$PROCD_OPEN" = 1 ]
grep -Fx 'command /usr/lib/stealth-suite/pcc-healthd.sh' "$PROCD_LOG" >/dev/null
grep -Fx 'respawn 3600 5 0' "$PROCD_LOG" >/dev/null
grep -Fx 'stdout 0' "$PROCD_LOG" >/dev/null
grep -Fx 'stderr 0' "$PROCD_LOG" >/dev/null

: > "$PROCD_LOG"
service_triggers
grep -Fx 'reload:stealth-suite' "$PROCD_LOG" >/dev/null

printf 'PCC periodic health service gating, procd lifecycle and config reload trigger: PASS\n'
