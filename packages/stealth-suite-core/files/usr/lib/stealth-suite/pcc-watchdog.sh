#!/bin/sh
# One-shot PCC confirmation watchdog. No resident polling service.
token=$1
timeout=$2
ready=$3
state=/etc/stealth-suite/pcc
[ -n "$STEALTH_SUITE_PCC_STATE_DIR" ] && state=$STEALTH_SUITE_PCC_STATE_DIR
case "$timeout" in ''|*[!0-9]*) exit 2 ;; esac
[ -n "$token" ] && [ -n "$ready" ] || exit 2
printf '%s\n' "$token" > "$ready" || exit 1
sleep "$timeout"
[ -r "$state/pending" ] || exit 0
IFS='|' read -r current_token phase ignored_timeout config_sum < "$state/pending"
[ "$current_token" = "$token" ] || exit 0
exec /usr/sbin/stealth-suite multiwan pcc rollback "$token"
