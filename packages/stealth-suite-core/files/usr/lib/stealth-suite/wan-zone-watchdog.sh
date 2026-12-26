#!/bin/sh
# Token-bound timed rollback for the explicit fw4 WAN-zone policy transaction.
SS_WZ_PENDING=${STEALTH_SUITE_WAN_ZONE_PENDING:-/etc/stealth-suite/wan-zone/pending}
SS_WZ_TMP=${STEALTH_SUITE_WAN_ZONE_TMP:-/tmp/stealth-suite-wan-zone}
SS_WZ_CLI=$STEALTH_SUITE_CLI_BIN
[ -n "$SS_WZ_CLI" ] || SS_WZ_CLI=/usr/sbin/stealth-suite
_token=$1
_timeout=$2
_ready=$3

case "$_token" in ''|*[!A-Za-z0-9_-]*) exit 2 ;; esac
case "$_timeout" in ''|*[!0-9]*) exit 2 ;; esac
[ "$_timeout" -ge 30 ] && [ "$_timeout" -le 600 ] || exit 2
[ ! -L "$SS_WZ_PENDING" ] || exit 1

if [ -n "$_ready" ]; then
        case "$_ready" in "$SS_WZ_TMP"/*) : ;; *) exit 1 ;; esac
        printf '%s\n' "$_token" > "$_ready" || exit 1
fi

sleep "$_timeout" || exit 0
[ -r "$SS_WZ_PENDING" ] || exit 0
IFS='|' read -r _pending_token _rest < "$SS_WZ_PENDING"
[ "$_pending_token" = "$_token" ] || exit 0
exec "$SS_WZ_CLI" wan-zone rollback "$_token"
