#!/bin/sh
# Optional, low-frequency PCC health worker. It delegates all state changes
# to the CLI, which reconciles only when an eligible family route set changes.
SS_PCC_HEALTH_CLI=${STEALTH_SUITE_CLI_BIN:-/usr/sbin/stealth-suite}
SS_PCC_HEALTH_UCI=${STEALTH_SUITE_UCI_BIN:-uci}

while :; do
        [ "$("$SS_PCC_HEALTH_UCI" -q get stealth-suite.pcc.health_monitor_enabled 2>/dev/null)" = 1 ] || exit 0
        "$SS_PCC_HEALTH_CLI" multiwan pcc health-check >/dev/null 2>&1 || :
        _interval=$("$SS_PCC_HEALTH_UCI" -q get stealth-suite.pcc.health_monitor_interval 2>/dev/null) || _interval=
        case "$_interval" in ''|*[!0-9]*) _interval=60 ;; esac
        [ "$_interval" -ge 15 ] && [ "$_interval" -le 3600 ] || _interval=60
        # Sleep after the full cycle, preventing overlapping probe rounds.
        sleep "$_interval" || exit 1
done
