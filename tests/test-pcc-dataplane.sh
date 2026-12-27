#!/bin/sh
set -eux
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d)
mkdir -p "$TMP/system/etc/iproute2/rt_tables.d"
export STEALTH_SUITE_SYSTEM_ROOT="$TMP/system"
: > "$TMP/system/etc/iproute2/rt_tables"
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
export STEALTH_SUITE_PCC_STATE_DIR="$TMP/state"
export STEALTH_SUITE_PCC_TMP="$TMP/runtime"
export STEALTH_SUITE_PCC_DISABLE_LOCK=1
export STEALTH_SUITE_PCC_DISABLE_WATCHDOG=1
export SS_TEST_UCI="$TMP/uci.db"
export SS_TEST_IP="$TMP/ip.db"
export SS_TEST_NFT="$TMP/nft.db"
SS_TEST_NATIVE_NFT_BIN=${STEALTH_SUITE_REAL_NFT_BIN:-}
[ -n "$SS_TEST_NATIVE_NFT_BIN" ] || SS_TEST_NATIVE_NFT_BIN=$(command -v nft 2>/dev/null || :)
cat > "$SS_TEST_UCI" <<'UCI'
stealth-suite.pcc_mark_allocation=mark_allocation
stealth-suite.pcc_mark_allocation.enabled=1
stealth-suite.pcc_mark_allocation.mark_mask=0x0f000000
stealth-suite.pcc_mark_allocation.table_base=200
stealth-suite.pcc_mark_allocation.priority_base=30100
stealth-suite.pcc_mark_allocation.lanes=2
stealth-suite.pcc=pcc
stealth-suite.pcc.enabled=1
stealth-suite.pcc.client_group=clients
stealth-suite.pcc.router_output_enabled=0
stealth-suite.pcc.confirm_timeout=90
stealth-suite.pcc.ipv6_enabled=0
stealth-suite.pcc.weight_mode=manual
stealth-suite.pcc.health_monitor_enabled=0
stealth-suite.pcc.health_monitor_interval=60
stealth-suite.clients=interface_group
stealth-suite.clients.enabled=1
stealth-suite.uplink_a=pcc_uplink
stealth-suite.uplink_a.enabled=1
stealth-suite.uplink_a.network=wan
stealth-suite.uplink_a.weight=2
stealth-suite.uplink_a.health_check_enabled=0
stealth-suite.uplink_a.health_target=
stealth-suite.uplink_a.health_target2=
stealth-suite.uplink_a.health_timeout=2
stealth-suite.uplink_a.health_ipv6_enabled=0
stealth-suite.uplink_a.health_ipv6_target=
stealth-suite.uplink_a.health_ipv6_target2=
stealth-suite.uplink_a.health_ipv6_timeout=2
stealth-suite.uplink_b=pcc_uplink
stealth-suite.uplink_b.enabled=1
stealth-suite.uplink_b.network=wwan
stealth-suite.uplink_b.weight=1
stealth-suite.uplink_b.health_check_enabled=0
stealth-suite.uplink_b.health_target=
stealth-suite.uplink_b.health_target2=
stealth-suite.uplink_b.health_timeout=2
stealth-suite.uplink_b.health_ipv6_enabled=0
stealth-suite.uplink_b.health_ipv6_target=
stealth-suite.uplink_b.health_ipv6_target2=
stealth-suite.uplink_b.health_ipv6_timeout=2
stealth-suite.device_pin_a=pcc_policy
stealth-suite.device_pin_a.enabled=0
stealth-suite.device_pin_a.source_mac=02:00:00:00:00:20
stealth-suite.device_pin_a.uplink=uplink_a
stealth-suite.device_pin_a.family=both
stealth-suite.device_pin_b=pcc_policy
stealth-suite.device_pin_b.enabled=0
stealth-suite.device_pin_b.source_mac=02:00:00:00:00:21
stealth-suite.device_pin_b.uplink=uplink_b
stealth-suite.device_pin_b.family=ipv4
network.wan=interface
network.wwan=interface
sqm.queue_wan=queue
sqm.queue_wan.enabled=1
sqm.queue_wan.interface=eth0.2
sqm.queue_wan.upload=30000
sqm.queue_wan.download=90000
sqm.queue_wwan=queue
sqm.queue_wwan.enabled=1
sqm.queue_wwan.interface=eth1
sqm.queue_wwan.upload=10000
sqm.queue_wwan.download=30000
sqm.@queue[0]=queue
sqm.@queue[0].enabled=1
sqm.@queue[0].interface=eth9
sqm.@queue[0].upload=5000
sqm.@queue[0].download=5000
UCI
: > "$SS_TEST_IP"
: > "$SS_TEST_NFT"

. "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/routing.sh"
. "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/pcc-mark.sh"

ss_has() {
        case "$1" in ip|nft|uci) return 0 ;; *) command -v "$1" >/dev/null 2>&1 ;; esac
}
ss_package_installed() { return 1; } # Test fixture has no external PBR/multi-WAN packages.
ss_pcc_manager_guard() { return 0; }
ss_pcc_external_mask_audit() { return 0; }
ss_pcc_runtime_ip_rule_audit() { return 0; }
ss_pcc_runtime_nft_audit() { return 0; }
ss_pcc_runtime_legacy_audit() { return 0; }
ss_fw_find_interface_group() { [ "$1" = clients ]; }
ss_fw_resolved_group_members() { [ "$1" = clients ] || return 1; printf 'br-lan\n'; }
ss_fw_valid_ifname() { case "$1" in ''|*[!A-Za-z0-9_.:-]*) return 1 ;; esac; }
ss_fw_valid_id() { case "$1" in ''|*[!A-Za-z0-9_]*) return 1 ;; esac; }
ss_fw_valid_ipv4_cidr() { case "$1" in *.*) return 0 ;; *) return 1 ;; esac; }
ss_fw_logical_l3_device() {
        case "$1" in
                wan) printf 'eth0.2\n' ;;
                wwan) printf 'eth1\n' ;;
                *) return 1 ;;
        esac
}

uci_test_set() {
        _key=$1; _value=$2
        awk -F= -v key="$_key" -v value="$_value" '
                BEGIN { found=0 }
                $1 == key { print key "=" value; found=1; next }
                { print }
                END { if (!found) print key "=" value }
        ' "$SS_TEST_UCI" > "$SS_TEST_UCI.tmp" &&
                mv "$SS_TEST_UCI.tmp" "$SS_TEST_UCI"
}

uci() {
        [ "$1" = -q ] && shift
        _cmd=$1; shift
        case "$_cmd" in
                get)
                        _key=$1
                        awk -v key="$_key" 'index($0,key"=")==1 {print substr($0,length(key)+2); found=1; exit} END{if(!found)exit 1}' "$SS_TEST_UCI"
                        ;;
                show|export) cat "$SS_TEST_UCI" ;;
                *) return 2 ;;
        esac
}

ip() {
        _family=4
        case "$1" in
                -4) shift ;;
                -6) _family=6; shift ;;
        esac
        case "$1" in
                route)
                        shift
                        case "$1" in
                                show)
                                        shift
                                        case "$1" in
                                                default)
                                                        shift
                                                        [ "$1" = dev ] || return 2
                                                        case "$2" in
                                                                eth0.2)
                                                                        if [ "$_family" = 4 ]; then
                                                                                _up=${SS_TEST_WAN_A_UP:-1}
                                                                                [ "$_up" = 1 ] || return 0
                                                                                _gw=${SS_TEST_WAN_A_GATEWAY:-192.0.2.1}
                                                                                printf 'default via %s dev eth0.2 proto static src 192.0.2.2 metric 10\n' "$_gw"
                                                                        else
                                                                                _up=${SS_TEST_WAN_A_V6_UP:-1}
                                                                                [ "$_up" = 1 ] || return 0
                                                                                _gw=${SS_TEST_WAN_A_V6_GATEWAY:-2001:db8:0:1::1}
                                                                                printf 'default via %s dev eth0.2 proto static src 2001:db8:0:1::2 metric 10\n' "$_gw"
                                                                        fi
                                                                        ;;
                                                                eth1)
                                                                        if [ "$_family" = 4 ]; then
                                                                                _up=${SS_TEST_WAN_B_UP:-1}
                                                                                [ "$_up" = 1 ] || return 0
                                                                                _gw=${SS_TEST_WAN_B_GATEWAY:-198.51.100.1}
                                                                                printf 'default via %s dev eth1 proto static src 198.51.100.2 metric 20\n' "$_gw"
                                                                        else
                                                                                _up=${SS_TEST_WAN_B_V6_UP:-1}
                                                                                [ "$_up" = 1 ] || return 0
                                                                                _gw=${SS_TEST_WAN_B_V6_GATEWAY:-2001:db8:0:2::1}
                                                                                printf 'default via %s dev eth1 proto static src 2001:db8:0:2::2 metric 20\n' "$_gw"
                                                                        fi
                                                                        ;;
                                                                *) return 1 ;;
                                                        esac
                                                        ;;
                                                table)
                                                        _table=$2
                                                        if [ "$_table" = main ]; then
                                                                if [ "$_family" = 4 ]; then
                                                                        printf '192.168.1.0/24 dev br-lan proto kernel scope link src 192.168.1.1\n'
                                                                else
                                                                        printf '2001:db8:100::/64 dev br-lan proto kernel metric 256 pref medium\n'
                                                                fi
                                                        elif [ "$_family" = 4 ]; then
                                                                awk -F'|' -v t="$_table" '$1=="route" && $2==t {print $3}' "$SS_TEST_IP"
                                                        else
                                                                awk -F'|' -v t="$_table" '$1=="route6" && $2==t {print $3}' "$SS_TEST_IP"
                                                        fi
                                                        ;;
                                                *) return 2 ;;
                                        esac
                                        ;;
                                replace)
                                        shift
                                        [ "$1" = default ] || return 2
                                        shift
                                        _gw=; _dev=; _src=; _metric=; _table=
                                        while [ "$#" -gt 0 ]; do
                                                case "$1" in
                                                        via) _gw=$2; shift 2 ;;
                                                        dev) _dev=$2; shift 2 ;;
                                                        src) _src=$2; shift 2 ;;
                                                        metric) _metric=$2; shift 2 ;;
                                                        table) _table=$2; shift 2 ;;
                                                        *) return 2 ;;
                                                esac
                                        done
                                        _line=default
                                        [ -z "$_gw" ] || _line="$_line via $_gw"
                                        _line="$_line dev $_dev"
                                        [ -z "$_src" ] || _line="$_line src $_src"
                                        [ -z "$_metric" ] || _line="$_line metric $_metric"
                                        if [ "$_family" = 4 ]; then _kind=route; else _kind=route6; fi
                                        awk -F'|' -v t="$_table" -v k="$_kind" '$1!=k || $2!=t' "$SS_TEST_IP" > "$SS_TEST_IP.tmp"
                                        printf '%s|%s|%s\n' "$_kind" "$_table" "$_line" >> "$SS_TEST_IP.tmp"
                                        mv "$SS_TEST_IP.tmp" "$SS_TEST_IP"
                                        ;;
                                del)
                                        shift
                                        [ "$1" = default ] || return 2
                                        shift
                                        [ "$1" = table ] || return 2
                                        _table=$2
                                        if [ "$_family" = 4 ]; then _kind=route; else _kind=route6; fi
                                        awk -F'|' -v t="$_table" -v k="$_kind" '$1!=k || $2!=t' "$SS_TEST_IP" > "$SS_TEST_IP.tmp"
                                        mv "$SS_TEST_IP.tmp" "$SS_TEST_IP"
                                        ;;
                                *) return 2 ;;
                        esac
                        ;;
                rule)
                        shift
                        case "$1" in
                                show)
                                        if [ "$_family" = 4 ]; then _kind=rule; else _kind=rule6; fi
                                        awk -F'|' -v k="$_kind" '$1==k {print $3}' "$SS_TEST_IP"
                                        printf '0: from all lookup local\n32766: from all lookup main\n32767: from all lookup default\n'
                                        ;;
                                add)
                                        shift
                                        [ "$1" = priority ] || return 2; _priority=$2; shift 2
                                        [ "$1" = fwmark ] || return 2; _mark=$2; shift 2
                                        [ "$1" = lookup ] || return 2; _table=$2
                                        if [ "$_family" = 6 ]; then
                                                _fail=$(printenv SS_TEST_FAIL_V6_RULE_PRIORITY)
                                                [ -z "$_fail" ] || [ "$_priority" != "$_fail" ] || return 1
                                                _kind=rule6
                                        else
                                                _kind=rule
                                        fi
                                        awk -F'|' -v p="$_priority" -v k="$_kind" '$1!=k || $2!=p' "$SS_TEST_IP" > "$SS_TEST_IP.tmp"
                                        printf '%s|%s|%s: from all fwmark %s lookup %s\n' "$_kind" "$_priority" "$_priority" "$_mark" "$_table" >> "$SS_TEST_IP.tmp"
                                        mv "$SS_TEST_IP.tmp" "$SS_TEST_IP"
                                        ;;
                                del)
                                        shift
                                        [ "$1" = priority ] || return 2; _priority=$2
                                        if [ "$_family" = 4 ]; then _kind=rule; else _kind=rule6; fi
                                        awk -F'|' -v p="$_priority" -v k="$_kind" '$1!=k || $2!=p' "$SS_TEST_IP" > "$SS_TEST_IP.tmp"
                                        mv "$SS_TEST_IP.tmp" "$SS_TEST_IP"
                                        ;;
                                *) return 2 ;;
                        esac
                        ;;
                *) return 2 ;;
        esac
}
SS_TEST_PING_FAILS=
export SS_TEST_PING_FAILS
ping() {
        [ "$1" = -I ] || return 2
        _probe_dev=$2; shift 2
        [ "$1" = -c ] && [ "$2" = 1 ] || return 2
        shift 2
        [ "$1" = -W ] || return 2
        _probe_timeout=$2; shift 2
        [ "$#" -eq 1 ] || return 2
        _probe_target=$1
        printf '%s|%s\n' "$_probe_dev" "$_probe_target" >> "$TMP/ping.log"
        case ",$SS_TEST_PING_FAILS," in *,"$_probe_dev|$_probe_target",*) return 1 ;; esac
        return 0
}

SS_TEST_PING6_FAILS=
export SS_TEST_PING6_FAILS
ping6() {
        [ "$1" = -I ] || return 2
        _probe_dev=$2; shift 2
        [ "$1" = -c ] && [ "$2" = 1 ] || return 2
        shift 2
        [ "$1" = -W ] || return 2
        _probe_timeout=$2; shift 2
        [ "$#" -eq 1 ] || return 2
        _probe_target=$1
        printf '%s|%s\n' "$_probe_dev" "$_probe_target" >> "$TMP/ping6.log"
        case ",$SS_TEST_PING6_FAILS," in *,"$_probe_dev|$_probe_target",*) return 1 ;; esac
        return 0
}
nft() {
        case "$1" in
                list)
                        [ "$2" = table ] && [ "$3" = inet ] && [ "$4" = stealth_suite_pcc ] || return 1
                        [ -s "$SS_TEST_NFT" ] || return 1
                        cat "$SS_TEST_NFT"
                        ;;
                -a)
                        [ "$2" = list ] && [ "$3" = table ] && [ "$4" = inet ] && [ "$5" = stealth_suite_pcc ] || return 1
                        [ -s "$SS_TEST_NFT" ] || return 1
                        cat "$SS_TEST_NFT"
                        ;;
                -c) [ "$2" = -f ] && [ -r "$3" ] ;;
                -f)
                        [ -r "$2" ] || return 1
                        if grep -q '^delete table inet stealth_suite_pcc' "$2"; then
                                : > "$SS_TEST_NFT"
                        else
                                cp "$2" "$SS_TEST_NFT"
                        fi
                        ;;
                *) return 2 ;;
        esac
}

. "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/pcc.sh"

# Generate a weighted 2:1 map and verify it with the system nft parser when available.
ss_pcc_reservation
ss_pcc_build
ss_pcc_preflight
ss_pcc_render "$TMP/render.nft"
grep -F 'numgen random mod 3 map { 0-1 : 0x01000000, 2-2 : 0x02000000 }' "$TMP/render.nft" >/dev/null
grep -F 'ct mark set (ct mark & 0xf0ffffff) | numgen random mod 3 map {' "$TMP/render.nft" >/dev/null
! grep -F 'ct mark set (ct mark & 0xf0ffffff) | (numgen random mod' "$TMP/render.nft" >/dev/null

grep -F 'ct mark set' "$TMP/render.nft" >/dev/null
grep -F 'set ss_pcc_local_v4' "$TMP/render.nft" >/dev/null
grep -F 'ip daddr != @ss_pcc_local_v4' "$TMP/render.nft" >/dev/null

# Rate-derived mode follows the unique enabled SQM queue on each live WAN device.
uci_test_set stealth-suite.pcc.weight_mode sqm_upload
ss_pcc_build >/dev/null
[ "$SS_PCC_TOTAL_WEIGHT" -eq 255 ]
[ "$(wc -l < "$SS_PCC_TMP/weights4.spec")" -eq 2 ]
grep -Fx '1|191' "$SS_PCC_TMP/weights4.spec" >/dev/null
grep -Fx '2|64' "$SS_PCC_TMP/weights4.spec" >/dev/null
case "$SS_PCC_MAP_EXPR" in "numgen random mod 255 map {"*) ;; *) echo 'PCC did not use normalized SQM upload rates' >&2; exit 1 ;; esac

# Download shaping rates are selected independently from upload rates.
uci_test_set sqm.queue_wan.download 60000
uci_test_set sqm.queue_wwan.download 60000
uci_test_set stealth-suite.pcc.weight_mode sqm_download
ss_pcc_build >/dev/null
grep -Fx '1|128' "$SS_PCC_TMP/weights4.spec" >/dev/null
grep -Fx '2|127' "$SS_PCC_TMP/weights4.spec" >/dev/null

# Family weights use only active, healthy routes in that address family.
uci_test_set stealth-suite.pcc.ipv6_enabled 1
SS_TEST_WAN_B_V6_UP=0
export SS_TEST_WAN_B_V6_UP
ss_pcc_build >/dev/null
[ "$SS_PCC_TOTAL_WEIGHT" -eq 255 ]
[ "$SS_PCC_TOTAL_WEIGHT6" -eq 255 ]
[ "$(wc -l < "$SS_PCC_TMP/weights6.spec")" -eq 1 ]
grep -Fx '1|255' "$SS_PCC_TMP/weights6.spec" >/dev/null
unset SS_TEST_WAN_B_V6_UP
uci_test_set stealth-suite.pcc.ipv6_enabled 0

# Missing, duplicate and zero-rate SQM matches fail closed.
uci_test_set sqm.queue_wwan.enabled 0
if ss_pcc_build >/dev/null 2>&1; then echo 'PCC accepted a WAN without an enabled SQM queue' >&2; exit 1; fi
uci_test_set sqm.queue_wwan.enabled 1
uci_test_set sqm.queue_duplicate queue
uci_test_set sqm.queue_duplicate.enabled 1
uci_test_set sqm.queue_duplicate.interface eth0.2
uci_test_set sqm.queue_duplicate.upload 20000
uci_test_set sqm.queue_duplicate.download 20000
if ss_pcc_build >/dev/null 2>&1; then echo 'PCC accepted duplicate enabled SQM queues' >&2; exit 1; fi
uci_test_set sqm.queue_duplicate.enabled 0
uci_test_set sqm.queue_wan.upload 0
uci_test_set stealth-suite.pcc.weight_mode sqm_upload
if ss_pcc_build >/dev/null 2>&1; then echo 'PCC accepted a zero SQM upload rate' >&2; exit 1; fi
uci_test_set sqm.queue_wan.upload 8000001
if ss_pcc_build >/dev/null 2>&1; then echo 'PCC accepted an SQM rate above the supported bound' >&2; exit 1; fi
uci_test_set sqm.queue_wan.upload 30000
uci_test_set stealth-suite.pcc.weight_mode manual
uci_test_set sqm.queue_wan.enabled 0
uci_test_set sqm.queue_wwan.enabled 0
ss_pcc_build >/dev/null
uci_test_set sqm.queue_wan.enabled 1
uci_test_set sqm.queue_wwan.enabled 1
uci_test_set stealth-suite.pcc.ipv6_enabled 0

# Probes are opt-in, numeric-IPv4 and interface-bound. No probe runs when disabled.
: > "$TMP/ping.log"
ss_pcc_build >/dev/null 2>&1
[ ! -s "$TMP/ping.log" ]
uci_test_set stealth-suite.uplink_a.health_check_enabled 1
uci_test_set stealth-suite.uplink_a.health_target 203.0.113.10
uci_test_set stealth-suite.uplink_a.health_target2 203.0.113.11
uci_test_set stealth-suite.uplink_a.health_timeout 2
uci_test_set stealth-suite.uplink_b.health_check_enabled 1
uci_test_set stealth-suite.uplink_b.health_target 198.51.100.10
SS_TEST_PING_FAILS='eth0.2|203.0.113.10'
export SS_TEST_PING_FAILS
: > "$TMP/ping.log"
ss_pcc_build >/dev/null
[ "$(wc -l < "$TMP/ping.log")" -eq 3 ]
grep -F '1|200|eth0.2|192.0.2.1|192.0.2.2|10' "$STEALTH_SUITE_PCC_TMP/routes.spec" >/dev/null
grep -F '2|201|eth1|198.51.100.1|198.51.100.2|20' "$STEALTH_SUITE_PCC_TMP/routes.spec" >/dev/null

SS_TEST_PING_FAILS='eth0.2|203.0.113.10,eth0.2|203.0.113.11'
export SS_TEST_PING_FAILS
ss_pcc_build >/dev/null 2>&1
[ "$(wc -l < "$STEALTH_SUITE_PCC_TMP/routes.spec")" -eq 1 ]
grep -F '2|201|eth1|198.51.100.1|198.51.100.2|20' "$STEALTH_SUITE_PCC_TMP/routes.spec" >/dev/null
! grep -F '|200|' "$STEALTH_SUITE_PCC_TMP/routes.spec" >/dev/null

SS_TEST_PING_FAILS='eth0.2|203.0.113.10,eth0.2|203.0.113.11,eth1|198.51.100.10'
export SS_TEST_PING_FAILS
if ss_pcc_build >"$TMP/all-probes-failed.log" 2>&1; then
        echo 'PCC accepted an all-unreachable WAN set' >&2
        exit 1
fi
[ "$SS_PCC_NO_ACTIVE_ROUTES" = 1 ]
[ ! -s "$STEALTH_SUITE_PCC_TMP/routes.spec" ]

uci_test_set stealth-suite.uplink_a.health_target 203.0.113.10/24
if ss_pcc_build >/dev/null 2>&1; then
        echo 'PCC accepted a CIDR probe target' >&2
        exit 1
fi
uci_test_set stealth-suite.uplink_a.health_target 203.0.113.10
uci_test_set stealth-suite.uplink_a.health_timeout 0
if ss_pcc_build >/dev/null 2>&1; then
        echo 'PCC accepted an invalid health timeout' >&2
        exit 1
fi
uci_test_set stealth-suite.uplink_a.health_timeout 2
SS_PCC_PING=stealth-suite-test-missing-ping
if ss_pcc_build >/dev/null 2>&1; then
        echo 'PCC accepted enabled probes without ping' >&2
        exit 1
fi
SS_PCC_PING=ping
unset SS_TEST_PING_FAILS
uci_test_set stealth-suite.uplink_a.health_check_enabled 0
uci_test_set stealth-suite.uplink_b.health_check_enabled 0
_status=$(ss_pcc_status)
printf '%s\n' "$_status" | grep -Fx 'pcc_active_health_probes=disabled' >/dev/null
printf '%s\n' "$_status" | grep -Fx 'pcc_periodic_health_monitor=disabled' >/dev/null
uci_test_set stealth-suite.uplink_a.health_check_enabled 1
_status=$(ss_pcc_status)
printf '%s\n' "$_status" | grep -Fx 'pcc_active_health_probes=event_driven_only' >/dev/null
uci_test_set stealth-suite.uplink_a.health_check_enabled 0



# IPv6 health checks are disabled by default and use independent probe state.
: > "$TMP/ping6.log"
uci_test_set stealth-suite.pcc.ipv6_enabled 1
ss_pcc_build >/dev/null
[ ! -s "$TMP/ping6.log" ]
uci_test_set stealth-suite.uplink_a.health_ipv6_enabled 1
uci_test_set stealth-suite.uplink_a.health_ipv6_target 2001:db8:0:1::10
uci_test_set stealth-suite.uplink_a.health_ipv6_target2 2001:db8:0:1::11
uci_test_set stealth-suite.uplink_a.health_ipv6_timeout 2
uci_test_set stealth-suite.uplink_b.health_ipv6_enabled 1
uci_test_set stealth-suite.uplink_b.health_ipv6_target 2001:db8:0:2::10
uci_test_set stealth-suite.uplink_b.health_ipv6_timeout 2
SS_TEST_PING6_FAILS='eth0.2|2001:db8:0:1::10'
export SS_TEST_PING6_FAILS
: > "$TMP/ping6.log"
ss_pcc_build >/dev/null
[ "$(wc -l < "$TMP/ping6.log")" -eq 3 ]
[ "$(wc -l < "$SS_PCC_TMP/routes.spec")" -eq 2 ]
[ "$(wc -l < "$SS_PCC_TMP/routes6.spec")" -eq 2 ]

# IPv6 A fails all targets: only its IPv6 lane disappears; IPv4 remains intact.
SS_TEST_PING6_FAILS='eth0.2|2001:db8:0:1::10,eth0.2|2001:db8:0:1::11'
export SS_TEST_PING6_FAILS
ss_pcc_build >/dev/null
[ "$(wc -l < "$SS_PCC_TMP/routes.spec")" -eq 2 ]
[ "$(wc -l < "$SS_PCC_TMP/routes6.spec")" -eq 1 ]
! grep -F '|200|' "$SS_PCC_TMP/routes6.spec" >/dev/null
grep -F '|200|' "$SS_PCC_TMP/routes.spec" >/dev/null
grep -F '|201|' "$SS_PCC_TMP/routes6.spec" >/dev/null

# Conversely, IPv4 A health failure leaves its healthy IPv6 lane active.
uci_test_set stealth-suite.uplink_a.health_check_enabled 1
SS_TEST_PING_FAILS='eth0.2|203.0.113.10,eth0.2|203.0.113.11'
export SS_TEST_PING_FAILS
SS_TEST_PING6_FAILS=
export SS_TEST_PING6_FAILS
ss_pcc_build >/dev/null
[ "$(wc -l < "$SS_PCC_TMP/routes.spec")" -eq 1 ]
[ "$(wc -l < "$SS_PCC_TMP/routes6.spec")" -eq 2 ]
uci_test_set stealth-suite.uplink_a.health_check_enabled 0

# When every IPv6 probe fails, retain and apply healthy IPv4-only PCC.
SS_TEST_PING6_FAILS='eth0.2|2001:db8:0:1::10,eth0.2|2001:db8:0:1::11,eth1|2001:db8:0:2::10'
export SS_TEST_PING6_FAILS
ss_pcc_build >/dev/null 2>&1
[ "$(wc -l < "$SS_PCC_TMP/routes.spec")" -eq 2 ]
[ ! -s "$SS_PCC_TMP/routes6.spec" ]
[ "$SS_PCC_ACTIVE_LANES6" -eq 0 ]
ss_pcc_render "$TMP/render-v4-fallback.nft"
! grep -F 'ss_pcc_local_v6' "$TMP/render-v4-fallback.nft" >/dev/null
ss_pcc_apply >/dev/null
ss_pcc_confirm >/dev/null
ss_pcc_disable >/dev/null
[ -z "$(awk -F'|' '$1=="route" || $1=="rule" || $1=="route6" || $1=="rule6" {print}' "$SS_TEST_IP")" ]
SS_TEST_PING6_FAILS=
export SS_TEST_PING6_FAILS

# Invalid IPv6 targets, duplicate targets, timeout and missing ping6 fail closed.
uci_test_set stealth-suite.uplink_a.health_ipv6_target 2001:db8::1/64
if ss_pcc_build >/dev/null 2>&1; then echo 'PCC accepted an IPv6 CIDR health target' >&2; exit 1; fi
uci_test_set stealth-suite.uplink_a.health_ipv6_target 2001:db8:0:1::10
uci_test_set stealth-suite.uplink_a.health_ipv6_timeout 0
if ss_pcc_build >/dev/null 2>&1; then echo 'PCC accepted invalid IPv6 health timeout' >&2; exit 1; fi
uci_test_set stealth-suite.uplink_a.health_ipv6_timeout 2
uci_test_set stealth-suite.uplink_a.health_ipv6_target2 2001:db8:0:1::10
if ss_pcc_build >/dev/null 2>&1; then echo 'PCC accepted duplicate IPv6 health targets' >&2; exit 1; fi
uci_test_set stealth-suite.uplink_a.health_ipv6_target2 2001:db8:0:1::11
SS_PCC_PING6=stealth-suite-test-missing-ping6
if ss_pcc_build >/dev/null 2>&1; then echo 'PCC accepted enabled IPv6 probes without ping6' >&2; exit 1; fi
SS_PCC_PING6=ping6
SS_TEST_PING_FAILS=
SS_TEST_PING6_FAILS=
export SS_TEST_PING_FAILS SS_TEST_PING6_FAILS
uci_test_set stealth-suite.uplink_a.health_ipv6_enabled 0
uci_test_set stealth-suite.uplink_b.health_ipv6_enabled 0
_status=$(ss_pcc_status)
printf '%s\n' "$_status" | grep -Fx 'pcc_ipv6_active_health_probes=disabled' >/dev/null
uci_test_set stealth-suite.uplink_a.health_ipv6_enabled 1
_status=$(ss_pcc_status)
printf '%s\n' "$_status" | grep -Fx 'pcc_ipv6_active_health_probes=event_driven_only' >/dev/null
uci_test_set stealth-suite.uplink_a.health_ipv6_enabled 0
uci_test_set stealth-suite.pcc.ipv6_enabled 0

# The default profile remains IPv4-only and must not create IPv6 route state.
uci_test_set stealth-suite.pcc.ipv6_enabled 0
ss_pcc_build >/dev/null
[ ! -s "$SS_PCC_TMP/routes6.spec" ]
[ ! -s "$SS_PCC_TMP/rules6.spec" ]

# IPv6 route parsing rejects malformed and multipath defaults.
if ss_pcc_parse_route6 'default via 2001:db8:::1 dev eth0.2' eth0.2; then
        echo 'PCC accepted malformed IPv6 gateway' >&2
        exit 1
fi
if ss_pcc_parse_route6 'default nexthop via 2001:db8::1 dev eth0.2 nexthop via 2001:db8::2 dev eth1' eth0.2; then
        echo 'PCC accepted IPv6 multipath default' >&2
        exit 1
fi

# Dual-stack mode uses separate IPv6 route/rule sets and a separate weighted map.
uci_test_set stealth-suite.pcc.ipv6_enabled 1
ss_pcc_build >/dev/null
[ "$(wc -l < "$SS_PCC_TMP/routes6.spec")" -eq 2 ]
[ "$(wc -l < "$SS_PCC_TMP/rules6.spec")" -eq 2 ]
case "$SS_PCC_LOCAL_DESTS6" in *"fe80::/10"*) ;; *) echo 'Missing IPv6 link-local bypass prefix' >&2; exit 1 ;; esac
case "$SS_PCC_LOCAL_DESTS6" in *"ff00::/8"*) ;; *) echo 'Missing IPv6 multicast bypass prefix' >&2; exit 1 ;; esac
grep -F '1|200|eth0.2|2001:db8:0:1::1|2001:db8:0:1::2|10' "$SS_PCC_TMP/routes6.spec" >/dev/null
grep -F '2|201|eth1|2001:db8:0:2::1|2001:db8:0:2::2|20' "$SS_PCC_TMP/routes6.spec" >/dev/null
ss_pcc_render "$TMP/render-dual.nft"
grep -F 'set ss_pcc_local_v6' "$TMP/render-dual.nft" >/dev/null
grep -F 'ip6 daddr != @ss_pcc_local_v6' "$TMP/render-dual.nft" >/dev/null
grep -F 'meta nfproto ipv6 iifname @ss_pcc_clients' "$TMP/render-dual.nft" >/dev/null
grep -F 'numgen random mod 3 map { 0-1 : 0x01000000, 2-2 : 0x02000000 }' "$TMP/render-dual.nft" >/dev/null
if [ -n "$SS_TEST_NATIVE_NFT_BIN" ] && [ -x "$SS_TEST_NATIVE_NFT_BIN" ]; then
        "$SS_TEST_NATIVE_NFT_BIN" -c -f "$TMP/render-dual.nft" >"$TMP/native-v6-nft.log" 2>&1 || {
                if ! grep -Eqi 'operation not permitted|permission denied|netlink.*not permitted' "$TMP/native-v6-nft.log"; then
                        cat "$TMP/native-v6-nft.log" >&2
                        exit 1
                fi
        }
fi

# A partially created IPv6 rule set must roll back both families on failure.
SS_TEST_FAIL_V6_RULE_PRIORITY=30101
export SS_TEST_FAIL_V6_RULE_PRIORITY
if ss_pcc_apply >"$TMP/v6-partial-rollback.log" 2>&1; then
        echo 'PCC apply unexpectedly survived injected partial IPv6 RPDB failure' >&2
        exit 1
fi
unset SS_TEST_FAIL_V6_RULE_PRIORITY
[ -z "$(awk -F'|' '$1=="route" || $1=="rule" || $1=="route6" || $1=="rule6" {print}' "$SS_TEST_IP")" ]
[ ! -s "$SS_TEST_NFT" ]

# Confirm and disable own the IPv4 and IPv6 snapshots independently.
ss_pcc_apply >/dev/null
[ -n "$(ip -6 route show table 200)" ]
ip -6 rule show | grep -F '30100: from all fwmark 0x01000000/0x0f000000 lookup 200' >/dev/null
ss_pcc_confirm >/dev/null
ss_pcc_disable >/dev/null
[ -z "$(awk -F'|' '$1=="route" || $1=="rule" || $1=="route6" || $1=="rule6" {print}' "$SS_TEST_IP")" ]
[ ! -s "$SS_TEST_NFT" ]


# IPv6-only routed WANs remain usable when IPv6 PCC is explicitly enabled.
SS_TEST_WAN_A_UP=0
SS_TEST_WAN_B_UP=0
export SS_TEST_WAN_A_UP SS_TEST_WAN_B_UP
uci_test_set stealth-suite.pcc.ipv6_enabled 1
ss_pcc_build >/dev/null
[ ! -s "$SS_PCC_TMP/routes.spec" ]
[ ! -s "$SS_PCC_TMP/rules.spec" ]
[ "$(wc -l < "$SS_PCC_TMP/routes6.spec")" -eq 2 ]
ss_pcc_render "$TMP/render-v6-only.nft"
! grep -F 'ss_pcc_local_v4' "$TMP/render-v6-only.nft" >/dev/null
grep -F 'ss_pcc_local_v6' "$TMP/render-v6-only.nft" >/dev/null
grep -F 'meta nfproto ipv6 iifname @ss_pcc_clients' "$TMP/render-v6-only.nft" >/dev/null
if [ -n "$SS_TEST_NATIVE_NFT_BIN" ] && [ -x "$SS_TEST_NATIVE_NFT_BIN" ]; then
        "$SS_TEST_NATIVE_NFT_BIN" -c -f "$TMP/render-v6-only.nft" >"$TMP/native-v6-only.log" 2>&1 || {
                if ! grep -Eqi 'operation not permitted|permission denied|netlink.*not permitted' "$TMP/native-v6-only.log"; then
                        cat "$TMP/native-v6-only.log" >&2
                        exit 1
                fi
        }
fi
ss_pcc_apply >/dev/null
ss_pcc_confirm >/dev/null
ss_pcc_disable >/dev/null
[ -z "$(awk -F'|' '$1=="route" || $1=="rule" || $1=="route6" || $1=="rule6" {print}' "$SS_TEST_IP")" ]
SS_TEST_WAN_A_UP=1
SS_TEST_WAN_B_UP=1
export SS_TEST_WAN_A_UP SS_TEST_WAN_B_UP
uci_test_set stealth-suite.pcc.ipv6_enabled 0

# A WAN without IPv6 is excluded only from the IPv6 map.
uci_test_set stealth-suite.pcc.ipv6_enabled 1
SS_TEST_WAN_B_V6_UP=0
export SS_TEST_WAN_B_V6_UP
ss_pcc_build >/dev/null
[ "$(wc -l < "$SS_PCC_TMP/routes6.spec")" -eq 1 ]
[ "$(wc -l < "$SS_PCC_TMP/routes.spec")" -eq 2 ]
unset SS_TEST_WAN_B_V6_UP
uci_test_set stealth-suite.pcc.ipv6_enabled 0

if [ -n "$SS_TEST_NATIVE_NFT_BIN" ] && [ -x "$SS_TEST_NATIVE_NFT_BIN" ]; then
        _native_rc=0
        if [ "$(id -u)" -eq 0 ]; then
                "$SS_TEST_NATIVE_NFT_BIN" -c -f "$TMP/render.nft" >"$TMP/native-nft.log" 2>&1 || _native_rc=$?
        elif command -v sudo >/dev/null 2>&1; then
                sudo "$SS_TEST_NATIVE_NFT_BIN" -c -f "$TMP/render.nft" >"$TMP/native-nft.log" 2>&1 || _native_rc=$?
        else
                _native_rc=1
                echo 'native nft check skipped: root/sudo unavailable' >"$TMP/native-nft.log"
        fi
        if [ "$_native_rc" -eq 0 ]; then
                echo 'native PCC nftables parser/check: PASS'
        elif grep -Eqi 'operation not permitted|permission denied|netlink.*not permitted' "$TMP/native-nft.log"; then
                echo 'native PCC nftables parser/check: SKIP (runner lacks netlink capability)'
        else
                cat "$TMP/native-nft.log" >&2
                echo 'native PCC nftables parser/check: FAIL' >&2
                exit 1
        fi
else
        echo 'native PCC nftables parser/check: SKIP (real nft binary unavailable)'
fi

# Apply, confirm, then disable: both route tables, rules and PCC table are owned and cleaned.
ss_pcc_apply >/dev/null
_status=$(ss_pcc_status)
printf '%s\n' "$_status" | grep -F 'pcc_state=pending_confirmation' >/dev/null
ss_pcc_confirm >/dev/null
_status=$(ss_pcc_status)
printf '%s\n' "$_status" | grep -F 'pcc_state=confirmed' >/dev/null
ss_pcc_disable >/dev/null
[ ! -s "$SS_TEST_NFT" ]
[ -z "$(awk -F'|' '$1=="route" || $1=="rule" || $1=="route6" || $1=="rule6" {print}' "$SS_TEST_IP")" ]

# A second apply can be rolled back without leaving routing state.
ss_pcc_apply >/dev/null
ss_pcc_rollback >/dev/null
[ ! -s "$SS_TEST_NFT" ]
[ -z "$(awk -F'|' '$1=="route" || $1=="rule" || $1=="route6" || $1=="rule6" {print}' "$SS_TEST_IP")" ]

# A WAN event must not cancel an administrator's pending Apply/Confirm window.
ss_pcc_apply >/dev/null
cp "$SS_PCC_PENDING" "$TMP/pending.before-refresh"
if ss_pcc_refresh >"$TMP/pending-refresh.log" 2>&1; then
        echo 'PCC refresh unexpectedly accepted a pending transaction' >&2
        exit 1
fi
cmp -s "$TMP/pending.before-refresh" "$SS_PCC_PENDING"
grep -F 'awaiting confirmation' "$TMP/pending-refresh.log" >/dev/null
ss_pcc_rollback >/dev/null
[ ! -s "$SS_TEST_NFT" ]
[ -z "$(awk -F'|' '$1=="route" || $1=="rule" || $1=="route6" || $1=="rule6" {print}' "$SS_TEST_IP")" ]

# Confirmed profiles are restored at boot and reconciled only on selected WAN events.
HOOK="$ROOT/packages/stealth-suite-core/files/etc/hotplug.d/iface/97-stealth-suite-pcc"
INIT="$ROOT/packages/stealth-suite-core/files/etc/init.d/stealth-suite"
grep -F 'ifup|ifdown|ifupdate' "$HOOK" >/dev/null
grep -F 'multiwan pcc refresh' "$HOOK" >/dev/null
grep -F 'multiwan pcc rollback' "$INIT" >/dev/null
grep -F 'multiwan pcc refresh' "$INIT" >/dev/null
if grep -Eq 'while[[:space:]].*sleep|cron' "$HOOK"; then
        echo "PCC hook must not create a polling loop or cron job" >&2
        exit 1
fi

# Confirmed profile refresh follows changed gateways and safely waits when every WAN is down.
ss_pcc_apply >/dev/null
ss_pcc_confirm >/dev/null
# Exercise refresh with the optional lock/watchdog overrides absent (set -e safe).
unset STEALTH_SUITE_PCC_DISABLE_LOCK STEALTH_SUITE_PCC_DISABLE_WATCHDOG
SS_TEST_WAN_A_GATEWAY=203.0.113.1
ss_pcc_refresh >/dev/null
ip -4 route show table 200 | grep -F 'via 203.0.113.1' >/dev/null
SS_TEST_WAN_A_UP=0
SS_TEST_WAN_B_UP=0
ss_pcc_refresh >/dev/null
_status=$(ss_pcc_status)
printf '%s\n' "$_status" | grep -F 'pcc_state=confirmed_waiting_for_route' >/dev/null
[ ! -s "$SS_TEST_NFT" ]
[ -z "$(awk -F'|' '$1=="route" || $1=="rule" || $1=="route6" || $1=="rule6" {print}' "$SS_TEST_IP")" ]
SS_TEST_WAN_A_UP=1
ss_pcc_refresh >/dev/null
_status=$(ss_pcc_status)
printf '%s\n' "$_status" | grep -F 'pcc_state=confirmed' >/dev/null
ip -4 route show table 200 | grep -F 'via 203.0.113.1' >/dev/null
ss_pcc_disable >/dev/null

# The opt-in monitor detects upstream loss while netifd keeps the interface up,
# reconciles only the affected family route set, and restores it on recovery.
# Reset the simulated link state after the previous all-WANs-down recovery case.
SS_TEST_WAN_A_UP=1
SS_TEST_WAN_B_UP=1
SS_TEST_WAN_A_V6_UP=1
SS_TEST_WAN_B_V6_UP=1
export SS_TEST_WAN_A_UP SS_TEST_WAN_B_UP SS_TEST_WAN_A_V6_UP SS_TEST_WAN_B_V6_UP
uci_test_set stealth-suite.pcc.ipv6_enabled 1
uci_test_set stealth-suite.pcc.health_monitor_enabled 1
uci_test_set stealth-suite.pcc.health_monitor_interval 30
uci_test_set stealth-suite.uplink_a.health_check_enabled 1
uci_test_set stealth-suite.uplink_a.health_target 203.0.113.10
uci_test_set stealth-suite.uplink_a.health_target2 203.0.113.11
uci_test_set stealth-suite.uplink_b.health_check_enabled 1
uci_test_set stealth-suite.uplink_b.health_target 198.51.100.10
uci_test_set stealth-suite.uplink_a.health_ipv6_enabled 1
uci_test_set stealth-suite.uplink_a.health_ipv6_target 2001:db8:0:1::10
uci_test_set stealth-suite.uplink_a.health_ipv6_target2 2001:db8:0:1::11
uci_test_set stealth-suite.uplink_b.health_ipv6_enabled 1
uci_test_set stealth-suite.uplink_b.health_ipv6_target 2001:db8:0:2::10
# The one-shot rollback watchdog is exercised with its stub earlier in this
# test. Keep this monitor-specific transaction on the direct test path.
STEALTH_SUITE_PCC_DISABLE_WATCHDOG=1
export STEALTH_SUITE_PCC_DISABLE_WATCHDOG
SS_TEST_PING_FAILS=
SS_TEST_PING6_FAILS=
export SS_TEST_PING_FAILS SS_TEST_PING6_FAILS
ss_pcc_apply >/dev/null
ss_pcc_confirm >/dev/null
[ "$(wc -l < "$STEALTH_SUITE_PCC_STATE_DIR/active.routes")" -eq 2 ]
[ "$(wc -l < "$STEALTH_SUITE_PCC_STATE_DIR/active.routes6")" -eq 2 ]
_status=$(ss_pcc_status)
printf '%s
' "$_status" | grep -Fx 'pcc_periodic_health_monitor=enabled' >/dev/null

# Loss on WAN A's IPv6 probe removes only its IPv6 lane.
SS_TEST_PING6_FAILS='eth0.2|2001:db8:0:1::10,eth0.2|2001:db8:0:1::11'
export SS_TEST_PING6_FAILS
ss_pcc_health_check >"$TMP/health-v6-down.log"
[ "$(wc -l < "$STEALTH_SUITE_PCC_STATE_DIR/active.routes")" -eq 2 ]
[ "$(wc -l < "$STEALTH_SUITE_PCC_STATE_DIR/active.routes6")" -eq 1 ]
ss_pcc_health_check >"$TMP/health-v6-stable.log"
grep -F 'unchanged; active dataplane left untouched' "$TMP/health-v6-stable.log" >/dev/null

# Restore IPv6, then independently fail and restore IPv4 on WAN A.
SS_TEST_PING6_FAILS=
export SS_TEST_PING6_FAILS
ss_pcc_health_check >"$TMP/health-v6-recovered.log"
[ "$(wc -l < "$STEALTH_SUITE_PCC_STATE_DIR/active.routes6")" -eq 2 ]
SS_TEST_PING_FAILS='eth0.2|203.0.113.10,eth0.2|203.0.113.11'
export SS_TEST_PING_FAILS
ss_pcc_health_check >"$TMP/health-v4-down.log"
[ "$(wc -l < "$STEALTH_SUITE_PCC_STATE_DIR/active.routes")" -eq 1 ]
[ "$(wc -l < "$STEALTH_SUITE_PCC_STATE_DIR/active.routes6")" -eq 2 ]
SS_TEST_PING_FAILS=
export SS_TEST_PING_FAILS
ss_pcc_health_check >"$TMP/health-v4-recovered.log"
[ "$(wc -l < "$STEALTH_SUITE_PCC_STATE_DIR/active.routes")" -eq 2 ]
ss_pcc_disable >/dev/null

# Per-device PCC policies pin only new forwarded connections to a selected,
# enabled uplink. Existing conntrack affinity and unrelated mark bits persist.
uci_test_set stealth-suite.device_pin_a.enabled 1
uci_test_set stealth-suite.device_pin_a.source_mac 02:00:00:00:00:20
uci_test_set stealth-suite.device_pin_a.uplink uplink_a
uci_test_set stealth-suite.device_pin_a.family both
ss_pcc_build >/dev/null
ss_pcc_render "$TMP/render-device-policy.nft"
grep -F 'meta nfproto ipv4 iifname @ss_pcc_clients ether saddr 02:00:00:00:00:20 ip daddr != @ss_pcc_local_v4 ct state new ct direction original ct mark & 0x0f000000 == 0 ct mark set (ct mark & 0xf0ffffff) | 0x01000000' "$TMP/render-device-policy.nft" >/dev/null
grep -F 'meta nfproto ipv6 iifname @ss_pcc_clients ether saddr 02:00:00:00:00:20 ip6 daddr != @ss_pcc_local_v6 ct state new ct direction original ct mark & 0x0f000000 == 0 ct mark set (ct mark & 0xf0ffffff) | 0x01000000' "$TMP/render-device-policy.nft" >/dev/null
grep -F 'meta nfproto ipv4 iifname @ss_pcc_clients ip daddr != @ss_pcc_local_v4 ct state new ct direction original ct mark & 0x0f000000 == 0 ct mark set (ct mark & 0xf0ffffff) | numgen random' "$TMP/render-device-policy.nft" >/dev/null

# The actual nft parser validates explicit MAC rules in both address families.
if [ -n "$SS_TEST_NATIVE_NFT_BIN" ] && [ -x "$SS_TEST_NATIVE_NFT_BIN" ]; then
        "$SS_TEST_NATIVE_NFT_BIN" -c -f "$TMP/render-device-policy.nft" >"$TMP/native-device-policy.log" 2>&1 || {
                if ! grep -Eqi 'operation not permitted|permission denied|netlink.*not permitted' "$TMP/native-device-policy.log"; then
                        cat "$TMP/native-device-policy.log" >&2
                        exit 1
                fi
        }
fi

# Selecting another WAN writes that lane's reserved mark; invalid and disabled
# references fail closed before any nftables operation.
uci_test_set stealth-suite.device_pin_a.family ipv4
uci_test_set stealth-suite.device_pin_a.uplink uplink_b
ss_pcc_build >/dev/null
ss_pcc_render "$TMP/render-device-policy-b.nft"
grep -F 'ether saddr 02:00:00:00:00:20 ip daddr != @ss_pcc_local_v4 ct state new ct direction original ct mark & 0x0f000000 == 0 ct mark set (ct mark & 0xf0ffffff) | 0x02000000' "$TMP/render-device-policy-b.nft" >/dev/null

uci_test_set stealth-suite.device_pin_a.source_mac 02:00:00:00:00:zz
if ss_pcc_build >"$TMP/bad-device-policy-mac.log" 2>&1; then
        echo 'PCC accepted an invalid device-policy source MAC' >&2
        exit 1
fi
grep -F 'requires a valid unicast source MAC' "$TMP/bad-device-policy-mac.log" >/dev/null
uci_test_set stealth-suite.device_pin_a.source_mac 02:00:00:00:00:20

for _bad_mac in 01:00:5e:00:00:01 ff:ff:ff:ff:ff:ff 00:00:00:00:00:00; do
        uci_test_set stealth-suite.device_pin_a.source_mac "$_bad_mac"
        if ss_pcc_build >"$TMP/bad-device-policy-unicast.log" 2>&1; then
                echo "PCC accepted a non-unicast device-policy MAC ($_bad_mac)" >&2
                exit 1
        fi
        grep -F 'requires a valid unicast source MAC' "$TMP/bad-device-policy-unicast.log" >/dev/null
done
uci_test_set stealth-suite.device_pin_a.source_mac 02:00:00:00:00:20

uci_test_set stealth-suite.device_pin_a.uplink missing_uplink
if ss_pcc_build >"$TMP/bad-device-policy-uplink.log" 2>&1; then
        echo 'PCC accepted an unknown device-policy uplink' >&2
        exit 1
fi
grep -F 'must reference an enabled PCC uplink section' "$TMP/bad-device-policy-uplink.log" >/dev/null
uci_test_set stealth-suite.device_pin_a.uplink uplink_b
uci_test_set stealth-suite.uplink_b.enabled 0
if ss_pcc_build >"$TMP/disabled-device-policy-uplink.log" 2>&1; then
        echo 'PCC accepted a disabled pinned uplink' >&2
        exit 1
fi
grep -F 'must reference an enabled PCC uplink section' "$TMP/disabled-device-policy-uplink.log" >/dev/null
uci_test_set stealth-suite.uplink_b.enabled 1

# Duplicate MAC policies in the same family are rejected rather than relying
# on undefined rule order.
uci_test_set stealth-suite.device_pin_a.family ipv4
uci_test_set stealth-suite.device_pin_b.enabled 1
uci_test_set stealth-suite.device_pin_b.source_mac 02:00:00:00:00:20
if ss_pcc_build >"$TMP/duplicate-device-policy.log" 2>&1; then
        echo 'PCC accepted duplicate source MAC policies' >&2
        exit 1
fi
grep -F 'Duplicate PCC source MAC policy' "$TMP/duplicate-device-policy.log" >/dev/null
uci_test_set stealth-suite.device_pin_b.enabled 0

# A temporarily unavailable pinned uplink falls back to the normal healthy
# weighted lane instead of leaving a policy pointed at a missing route.
SS_TEST_WAN_B_UP=0
export SS_TEST_WAN_B_UP
ss_pcc_build >"$TMP/device-policy-wan-down.log" 2>&1
ss_pcc_render "$TMP/render-device-policy-fallback.nft"
! grep -F 'ether saddr 02:00:00:00:00:20' "$TMP/render-device-policy-fallback.nft" >/dev/null
grep -F 'temporarily falls back to weighted IPv4 lanes' "$TMP/device-policy-wan-down.log" >/dev/null
SS_TEST_WAN_B_UP=1
export SS_TEST_WAN_B_UP

# IPv6-only policy selection cannot be enabled while the IPv6 PCC dataplane is off.
uci_test_set stealth-suite.pcc.ipv6_enabled 0
uci_test_set stealth-suite.device_pin_a.family ipv6
if ss_pcc_build >"$TMP/device-policy-ipv6-disabled.log" 2>&1; then
        echo 'PCC accepted IPv6-only device policy while IPv6 PCC was disabled' >&2
        exit 1
fi
grep -F 'selects IPv6 while IPv6 PCC is disabled' "$TMP/device-policy-ipv6-disabled.log" >/dev/null
uci_test_set stealth-suite.device_pin_a.enabled 0
uci_test_set stealth-suite.pcc.ipv6_enabled 1

PCC_UI="$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/luci/model/cbi/stealth-suite/multiwan.lua"
grep -F 'weight_mode' "$PCC_UI" >/dev/null
grep -F 'sqm_upload' "$PCC_UI" >/dev/null
grep -F 'sqm_download' "$PCC_UI" >/dev/null
grep -F 'health_check_enabled' "$PCC_UI" >/dev/null
grep -F 'health_target2' "$PCC_UI" >/dev/null
grep -F 'health_timeout' "$PCC_UI" >/dev/null
grep -F 'health_ipv6_enabled' "$PCC_UI" >/dev/null
grep -F 'health_ipv6_target2' "$PCC_UI" >/dev/null
grep -F 'health_ipv6_timeout' "$PCC_UI" >/dev/null
grep -F 'ipv6_enabled' "$PCC_UI" >/dev/null
grep -F 'Enable IPv6 PCC' "$PCC_UI" >/dev/null
grep -F 'health_monitor_enabled' "$PCC_UI" >/dev/null
grep -F 'health_monitor_interval' "$PCC_UI" >/dev/null
grep -F 'TypedSection, "pcc_policy"' "$PCC_UI" >/dev/null
grep -F 'source_mac' "$PCC_UI" >/dev/null
grep -F 'Pinned PCC uplink' "$PCC_UI" >/dev/null
grep -F 'Use a non-zero unicast MAC address' "$PCC_UI" >/dev/null
HEALTHD="$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/pcc-healthd.sh"
HEALTH_INIT="$ROOT/packages/stealth-suite-core/files/etc/init.d/stealth-suite-pcc-health"
grep -F 'procd_add_reload_trigger' "$HEALTH_INIT" >/dev/null
grep -F 'pcc health-check' "$HEALTHD" >/dev/null
echo 'PCC IPv4/IPv6 weighted dataplane, independent probes, transactional refresh and opt-in periodic health failover/recovery: PASS'
