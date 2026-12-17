#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)

TEST_ENABLED=1
TEST_PAUSED=0
TEST_REFRESH_ON_BOOT=1
TEST_DELAY=25
OPEN_COUNT=0
CLOSE_COUNT=0
COMMAND_COUNT=0
COMMAND=''

uci() {
        case "$*" in
                '-q get stealth-adblock.main.enabled') printf '%s\n' "$TEST_ENABLED";;
                '-q get stealth-adblock.main.paused') printf '%s\n' "$TEST_PAUSED";;
                '-q get stealth-adblock.main.refresh_on_boot') printf '%s\n' "$TEST_REFRESH_ON_BOOT";;
                '-q get stealth-adblock.main.boot_delay') printf '%s\n' "$TEST_DELAY";;
                *) return 1;;
        esac
}
procd_open_instance() { OPEN_COUNT=$((OPEN_COUNT + 1)); }
procd_set_param() {
        case "$1" in
                command) shift; COMMAND="$*"; COMMAND_COUNT=$((COMMAND_COUNT + 1));;
                term_timeout) :;;
                *) echo "unexpected procd parameter: $*" >&2; exit 1;;
        esac
}
procd_close_instance() { CLOSE_COUNT=$((CLOSE_COUNT + 1)); }

# shellcheck disable=SC1090
. "$ROOT/packages/stealth-adblock/files/etc/init.d/stealth-adblock"
start_service
[ "$OPEN_COUNT" -eq 1 ] && [ "$CLOSE_COUNT" -eq 1 ] && [ "$COMMAND_COUNT" -eq 1 ]
printf '%s\n' "$COMMAND" | grep -F '/usr/sbin/stealth-adblock apply' >/dev/null
printf '%s\n' "$COMMAND" | grep -F 'sleep 25' >/dev/null
printf '%s\n' "$COMMAND" | grep -F 'exec /usr/sbin/stealth-adblock refresh' >/dev/null
apply_pos=$(printf '%s\n' "$COMMAND" | awk '{ for (i=1;i<=NF;i++) if ($i=="apply") { print i; exit } }')
refresh_pos=$(printf '%s\n' "$COMMAND" | awk '{ for (i=1;i<=NF;i++) if ($i=="refresh") { print i; exit } }')
[ -n "$apply_pos" ] && [ -n "$refresh_pos" ] && [ "$apply_pos" -lt "$refresh_pos" ]
printf 'boot init sequence: one instance, cached apply before delayed refresh: PASS\n'

# A paused scheduler must still re-apply cached protection but must not refresh.
OPEN_COUNT=0; CLOSE_COUNT=0; COMMAND_COUNT=0; COMMAND=''
TEST_PAUSED=1
start_service
[ "$OPEN_COUNT" -eq 1 ] && [ "$CLOSE_COUNT" -eq 1 ] && [ "$COMMAND_COUNT" -eq 1 ]
printf '%s\n' "$COMMAND" | grep -F '/usr/sbin/stealth-adblock apply' >/dev/null
! printf '%s\n' "$COMMAND" | grep -F 'refresh' >/dev/null
printf 'paused boot behavior: cached policy only: PASS\n'

# Disabled protection must not register any procd process.
OPEN_COUNT=0; CLOSE_COUNT=0; COMMAND_COUNT=0; COMMAND=''
TEST_ENABLED=0
start_service
[ "$OPEN_COUNT" -eq 0 ] && [ "$CLOSE_COUNT" -eq 0 ] && [ "$COMMAND_COUNT" -eq 0 ]
printf 'disabled boot behavior: no service instance: PASS\n'
