#!/bin/sh
# Token-bound timed rollback for Suite-owned fw4 UCI manager transactions.
SS_FM_PENDING=${STEALTH_SUITE_FW4_MANAGER_PENDING:-/etc/stealth-suite/fw4-manager/pending}
SS_FM_TMP=${STEALTH_SUITE_FW4_MANAGER_TMP:-/tmp/stealth-suite-fw4-manager}
SS_FM_CLI=${STEALTH_SUITE_CLI_BIN:-/usr/sbin/stealth-suite}
_token=$1
_timeout=$2
_ready=$3
case "$_token" in ''|*[!A-Za-z0-9_-]*) exit 2 ;; esac
case "$_timeout" in ''|*[!0-9]*) exit 2 ;; esac
[ "$_timeout" -ge 30 ] && [ "$_timeout" -le 600 ] || exit 2
[ ! -L "$SS_FM_PENDING" ] || exit 1
if [ -n "$_ready" ]; then
        case "$_ready" in "$SS_FM_TMP"/*) : ;; *) exit 1 ;; esac
        printf '%s\n' "$_token" > "$_ready" || exit 1
fi
sleep "$_timeout" || exit 0
[ -r "$SS_FM_PENDING" ] || exit 0
IFS='|' read -r _pending_token _rest < "$SS_FM_PENDING"
[ "$_pending_token" = "$_token" ] || exit 0
exec "$SS_FM_CLI" fw4-manager rollback "$_token"
