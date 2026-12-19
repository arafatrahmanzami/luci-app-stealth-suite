#!/bin/sh
# Timed rollback helper. It only invokes rollback for its exact pending token.

SS_FW_PENDING=${STEALTH_SUITE_FW_PENDING:-/etc/stealth-suite/firewall/pending}
SS_FW_CLI=${STEALTH_SUITE_CLI_BIN:-/usr/sbin/stealth-suite}
_token=${1:-}
_timeout=${2:-}
_ready=${3:-}

case "$_token" in ''|*[!a-fA-F0-9]*) exit 2 ;; esac
case "$_timeout" in ''|*[!0-9]*) exit 2 ;; esac
[ "$_timeout" -ge 1 ] 2>/dev/null && [ "$_timeout" -le 600 ] 2>/dev/null || exit 2

if [ -n "$_ready" ]; then
        case "$_ready" in /*) ;; *) exit 2 ;; esac
        [ ! -L "$_ready" ] || exit 2
        (umask 077; printf '%s\n' "$_token" > "$_ready") || exit 1
fi
sleep "$_timeout" || exit 0
[ -r "$SS_FW_PENDING" ] || exit 0
IFS='|' read -r _pending_token _rest < "$SS_FW_PENDING"
[ "$_pending_token" = "$_token" ] || exit 0
exec "$SS_FW_CLI" firewall rollback "$_token"
