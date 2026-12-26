#!/bin/sh
# Token-bound timed rollback for the independently-owned bridge firewall table.
SS_BR_PENDING=${STEALTH_SUITE_BRIDGE_PENDING:-/etc/stealth-suite/bridge-firewall/pending}
SS_BR_TMP=${STEALTH_SUITE_BRIDGE_TMP:-/tmp/stealth-suite-bridge-firewall}
SS_BR_CLI=${STEALTH_SUITE_CLI_BIN:-/usr/sbin/stealth-suite}
_token=$1
_timeout=$2
_ready=$3
case "$_token" in ''|*[!A-Za-z0-9]*) exit 2 ;; esac
case "$_timeout" in ''|*[!0-9]*) exit 2 ;; esac
[ "$_timeout" -ge 30 ] && [ "$_timeout" -le 600 ] || exit 2
[ ! -L "$SS_BR_PENDING" ] || exit 1
if [ -n "$_ready" ]; then
        case "$_ready" in "$SS_BR_TMP"/*) : ;; *) exit 1 ;; esac
        printf '%s\n' "$_token" > "$_ready" || exit 1
fi
sleep "$_timeout" || exit 0
[ -r "$SS_BR_PENDING" ] || exit 0
_current=$(sed -n '1s/|.*//p' "$SS_BR_PENDING")
[ "$_current" = "$_token" ] || exit 0
"$SS_BR_CLI" bridge rollback "$_token" >/dev/null 2>&1 || \
        logger -t stealth-suite "bridge firewall timed rollback failed; manual recovery required"
