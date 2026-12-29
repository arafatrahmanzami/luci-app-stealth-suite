#!/bin/sh
# Token-bound timed rollback for bridge network/UCI transactions.
SS_BN_PENDING=${STEALTH_SUITE_BRIDGE_NETWORK_PENDING:-/etc/stealth-suite/bridge-network/pending}
SS_BN_TMP=${STEALTH_SUITE_BRIDGE_NETWORK_TMP:-/tmp/stealth-suite-bridge-network}
SS_BN_CLI=${STEALTH_SUITE_CLI_BIN:-/usr/sbin/stealth-suite}
_token=$1
_timeout=$2
_ready=$3
case "$_token" in ''|*[!A-Za-z0-9_-]*) exit 2 ;; esac
case "$_timeout" in ''|*[!0-9]*) exit 2 ;; esac
[ "$_timeout" -ge 30 ] && [ "$_timeout" -le 600 ] || exit 2
[ ! -L "$SS_BN_PENDING" ] || exit 1
if [ -n "$_ready" ]; then
        case "$_ready" in "$SS_BN_TMP"/*) : ;; *) exit 1 ;; esac
        printf '%s\n' "$_token" > "$_ready" || exit 1
fi
if ! sleep "$_timeout"; then
        logger -t stealth-suite "bridge-network watchdog timer failed; attempting immediate rollback for token $_token"
fi
_attempt=0
while [ "$_attempt" -lt 10 ]; do
        [ -r "$SS_BN_PENDING" ] || exit 0
        IFS='|' read -r _pending_token _rest < "$SS_BN_PENDING"
        [ "$_pending_token" = "$_token" ] || exit 0
        "$SS_BN_CLI" bridge-network rollback "$_token" && exit 0
        _attempt=$((_attempt + 1))
        [ "$_attempt" -lt 10 ] || break
        sleep 1 || logger -t stealth-suite "bridge-network watchdog retry delay failed for token $_token; retrying immediately"
done
logger -t stealth-suite "bridge-network watchdog could not roll back token $_token; manual recovery required"
exit 1
