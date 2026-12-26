#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
export SS_TEST_SQM_UCI="$TMP/uci.db"
export SS_TEST_SQM_TC="$TMP/tc.calls"
cat > "$SS_TEST_SQM_UCI" <<'UCI'
sqm.@queue[0]=queue
sqm.@queue[0].enabled='1'
sqm.@queue[0].interface='wan0'
sqm.@queue[0].qdisc='cake'
sqm.@queue[1]=queue
sqm.@queue[1].enabled='0'
sqm.@queue[1].interface='lan0'
sqm.queue_invalid=queue
sqm.queue_invalid.enabled='1'
sqm.queue_invalid.interface='bad;dev'
UCI
: > "$SS_TEST_SQM_TC"

ss_has() {
        case "$1" in uci|tc) return 0 ;; *) return 1 ;; esac
}
uci() {
        [ "${1:-}" = -q ] && shift
        case "${1:-}" in
                show)
                        [ "${2:-}" = sqm ] || return 1
                        cat "$SS_TEST_SQM_UCI"
                        ;;
                get)
                        _key=$2
                        _line=$(awk -F= -v key="$_key" '$1 == key { print substr($0, index($0, "=") + 1); found=1; exit } END { if (!found) exit 1 }' "$SS_TEST_SQM_UCI") || return 1
                        _line=${_line#\'}
                        _line=${_line%\'}
                        printf '%s\\n' "$_line"
                        ;;
                *) return 1 ;;
        esac
}
tc() {
        printf '%s\\n' "$*" >> "$SS_TEST_SQM_TC"
        case "$*" in
                "-s qdisc show dev wan0")
                        printf 'qdisc cake 8001: root bandwidth 10Mbit diffserv4\\n'
                        printf ' Sent 123456 bytes 321 pkt (dropped 2, overlimits 7 requeues 0)\\n'
                        printf ' backlog 0b 0p requeues 0\\n'
                        ;;
                "-s class show dev wan0")
                        printf 'class htb 1:1 root rate 10Mbit\\n'
                        printf ' Sent 100000 bytes 250 pkt (dropped 1, overlimits 3 requeues 0)\\n'
                        ;;
                "-s filter show dev wan0")
                        printf 'filter protocol ip pref 10 flower chain 0\\n'
                        printf '  eth_type ipv4 ip_proto tcp dst_port 443\\n'
                        ;;
                *) return 1 ;;
        esac
}

. "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/sqm-runtime.sh"
status=$(ss_sqm_status)
printf '%s\\n' "$status" | grep -F 'Queue owner: upstream sqm-scripts' >/dev/null
printf '%s\\n' "$status" | grep -F 'Queue section=@queue[0] interface=wan0 enabled=1' >/dev/null
printf '%s\\n' "$status" | grep -F 'qdisc cake 8001: root bandwidth 10Mbit diffserv4' >/dev/null
printf '%s\\n' "$status" | grep -F 'Sent 123456 bytes 321 pkt (dropped 2, overlimits 7 requeues 0)' >/dev/null
printf '%s\\n' "$status" | grep -F 'class htb 1:1 root rate 10Mbit' >/dev/null
printf '%s\\n' "$status" | grep -F 'filter protocol ip pref 10 flower chain 0' >/dev/null
printf '%s\\n' "$status" | grep -F 'configured=3 enabled=2 live_interfaces_reported=1' >/dev/null
grep -F 'show dev wan0' "$SS_TEST_SQM_TC" >/dev/null
! grep -F 'show dev lan0' "$SS_TEST_SQM_TC" >/dev/null
! grep -F 'bad;dev' "$SS_TEST_SQM_TC" >/dev/null
! grep -E ' (add|del|change|replace) ' "$SS_TEST_SQM_TC" >/dev/null

ss_has() { [ "$1" = uci ]; }
status=$(ss_sqm_status)
printf '%s\\n' "$status" | grep -F 'tc statistics unavailable' >/dev/null

uci() { return 1; }
status=$(ss_sqm_status)
printf '%s\\n' "$status" | grep -F 'SQM configuration: not present or unavailable' >/dev/null
echo 'SQM read-only qdisc/class/filter telemetry and ownership boundary: PASS'
