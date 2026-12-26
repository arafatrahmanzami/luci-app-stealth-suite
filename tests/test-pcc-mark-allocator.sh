#!/bin/sh
set -eux
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
export STEALTH_SUITE_SYSTEM_ROOT="$TMP/sys"
mkdir -p "$STEALTH_SUITE_SYSTEM_ROOT/etc/iproute2"
: > "$STEALTH_SUITE_SYSTEM_ROOT/etc/iproute2/rt_tables"
export SS_TEST_UCI_DB="$TMP/uci.db"
export SS_TEST_NFT_RULES="$TMP/nft.rules"
: > "$SS_TEST_UCI_DB"
: > "$SS_TEST_NFT_RULES"
export SS_TEST_PCC_TABLE_ACTIVE=0
export SS_TEST_RULES4='0: from all lookup local
32766: from all lookup main
32767: from all lookup default'
export SS_TEST_RULES6="$SS_TEST_RULES4"

. "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/routing.sh"
. "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/pcc-mark.sh"

ss_has() {
        case "$1" in ip|nft|uci) return 0 ;; *) return 1 ;; esac
}
ss_package_installed() {
        case "$1" in
                pbr) [ "${SS_TEST_PBR:-0}" = 1 ] ;;
                mwan3|mwan3-nft|mwan4|isp-split) [ "${SS_TEST_EXTERNAL_MWAN:-0}" = 1 ] ;;
                *) return 1 ;;
        esac
}
ss_mark_read_setting() {
        case "$1" in
                pbr.config.fw_mask) printf '%s\n' "${SS_TEST_PBR_MASK:-00ff0000}" ;;
                *) printf '%s\n' "$2" ;;
        esac
}
ip() {
        case "$1:$2:$3" in
                -4:rule:show) printf '%s\n' "$SS_TEST_RULES4" ;;
                -6:rule:show) printf '%s\n' "$SS_TEST_RULES6" ;;
                -4:route:show|-6:route:show)
                        if [ "${SS_TEST_ROUTE_TABLE_USED:-}" = "${5:-}" ]; then
                                printf 'default dev eth0\\n'
                        fi
                        return 0
                        ;;
                *) return 2 ;;
        esac
}
nft() {
        case "$1:$2:$3" in
                -a:list:ruleset) cat "$SS_TEST_NFT_RULES" ;;
                list:table:inet)
                        case "${4:-}" in
                                stealth_suite_pcc) [ "$SS_TEST_PCC_TABLE_ACTIVE" = 1 ] ;;
                                mwan3) [ "${SS_TEST_MWAN3_TABLE_ACTIVE:-0}" = 1 ] ;;
                                *) return 1 ;;
                        esac
                        ;;
                *) return 1 ;;
        esac
}
uci() {
        [ "${1:-}" = -q ] && shift
        _cmd=${1:-}; shift 2>/dev/null || :
        case "$_cmd" in
                show) cat "$SS_TEST_UCI_DB" ;;
                get)
                        _key=$1
                        awk -v key="$_key" '
                                index($0, key "=") == 1 {
                                        print substr($0, length(key) + 2)
                                        found=1
                                        exit
                                }
                                END { if (!found) exit 1 }
                        ' "$SS_TEST_UCI_DB"
                        ;;
                set)
                        _assignment=$1
                        _key=${_assignment%%=*}
                        _value=${_assignment#*=}
                        awk -v key="$_key" 'index($0, key "=") != 1 { print }' "$SS_TEST_UCI_DB" > "$SS_TEST_UCI_DB.tmp"
                        printf '%s=%s\n' "$_key" "$_value" >> "$SS_TEST_UCI_DB.tmp"
                        mv "$SS_TEST_UCI_DB.tmp" "$SS_TEST_UCI_DB"
                        ;;
                delete)
                        _key=$1
                        awk -v key="$_key" 'index($0, key "=") != 1 && index($0, key ".") != 1 { print }' "$SS_TEST_UCI_DB" > "$SS_TEST_UCI_DB.tmp"
                        mv "$SS_TEST_UCI_DB.tmp" "$SS_TEST_UCI_DB"
                        ;;
                commit|revert) : ;;
                *) return 2 ;;
        esac
}

# A clean system gets a deterministic, bounded allocation plan.
plan=$(ss_pcc_mark_plan 2)
printf '%s\n' "$plan" | grep -Fx 'Mark mask: 0x0f000000' >/dev/null
printf '%s\n' "$plan" | grep -Fx 'Route-table base: 200' >/dev/null
printf '%s\n' "$plan" | grep -Fx 'RPDB priority base: 1' >/dev/null
printf '%s\n' "$plan" | grep -F 'lane 1: mark=0x01000000 table=200 priority=1' >/dev/null
printf '%s\n' "$plan" | grep -F 'lane 2: mark=0x02000000 table=201 priority=2' >/dev/null

# PBR can coexist when its effective mark mask is disjoint.
SS_TEST_PBR=1
SS_TEST_PBR_MASK=0x00ff0000
ss_pcc_mark_plan 2 >/dev/null
SS_TEST_PBR_MASK=0x0f000000
! ss_pcc_mark_plan 2 >/dev/null 2>&1
unset SS_TEST_PBR SS_TEST_PBR_MASK

# External multi-WAN managers remain the sole owner of multi-WAN dataplane.
SS_TEST_EXTERNAL_MWAN=1
! ss_pcc_mark_plan 2 >/dev/null 2>&1
unset SS_TEST_EXTERNAL_MWAN
mkdir -p "$STEALTH_SUITE_SYSTEM_ROOT/etc/config"
: > "$STEALTH_SUITE_SYSTEM_ROOT/etc/config/mwan3"
! ss_pcc_mark_plan 2 >/dev/null 2>&1
rm -f "$STEALTH_SUITE_SYSTEM_ROOT/etc/config/mwan3"
SS_TEST_MWAN3_TABLE_ACTIVE=1
! ss_pcc_mark_plan 2 >/dev/null 2>&1
unset SS_TEST_MWAN3_TABLE_ACTIVE

# Declared external ownership entries reserve route tables, priorities and masks.
cat > "$SS_TEST_UCI_DB" <<'UCI'
stealth-suite.external_table=backend_ownership
stealth-suite.external_table.enabled=1
stealth-suite.external_table.resource=routing_table
stealth-suite.external_table.value=200
stealth-suite.external_priority=backend_ownership
stealth-suite.external_priority.enabled=1
stealth-suite.external_priority.resource=rule_priority
stealth-suite.external_priority.value=1
UCI
plan=$(ss_pcc_mark_plan 2)
printf '%s\\n' "$plan" | grep -Fx 'Route-table base: 201' >/dev/null
printf '%s\\n' "$plan" | grep -Fx 'RPDB priority base: 2' >/dev/null
cat >> "$SS_TEST_UCI_DB" <<'UCI'
stealth-suite.external_mark=backend_ownership
stealth-suite.external_mark.enabled=1
stealth-suite.external_mark.resource=fwmark_mask
stealth-suite.external_mark.value=0x0f000000
UCI
! ss_pcc_mark_plan 2 >/dev/null 2>&1
: > "$SS_TEST_UCI_DB"

# Live policy-rule selectors are checked with their effective masks.
SS_TEST_RULES4='100: from all fwmark 0x1/0x00ff0000 lookup 100
32766: from all lookup main
32767: from all lookup default'
ss_pcc_mark_plan 2 >/dev/null
SS_TEST_RULES4='100: from all fwmark 0x1/0x0f000000 lookup 100
32766: from all lookup main
32767: from all lookup default'
! ss_pcc_mark_plan 2 >/dev/null 2>&1
SS_TEST_RULES4="$SS_TEST_RULES6"

# nftables expressions are accepted only with an explicit disjoint mask.
printf 'table inet pbr { chain prerouting { ct mark & 0x00ff0000 == 0x00010000 } }\n' > "$SS_TEST_NFT_RULES"
ss_pcc_mark_plan 2 >/dev/null
printf 'table inet pbr { chain prerouting { ct mark & 0x0f000000 == 0x01000000 } }\n' > "$SS_TEST_NFT_RULES"
! ss_pcc_mark_plan 2 >/dev/null 2>&1
printf 'table inet pbr { chain prerouting { meta mark set 0x00000002 } }\n' > "$SS_TEST_NFT_RULES"
! ss_pcc_mark_plan 2 >/dev/null 2>&1
: > "$SS_TEST_NFT_RULES"

# Reserve and release persist only the Suite-owned UCI allocation record.
ss_pcc_mark_reserve 2 >/dev/null
[ "$(uci -q get stealth-suite.pcc_mark_allocation)" = mark_allocation ]
[ "$(uci -q get stealth-suite.pcc_mark_allocation.mark_mask)" = 0x0f000000 ]
[ "$(uci -q get stealth-suite.pcc_mark_allocation.lanes)" = 2 ]
ss_pcc_mark_status | grep -F 'profile_record_state=inactive' >/dev/null
mkdir -p "$TMP/state"
export STEALTH_SUITE_PCC_STATE_DIR="$TMP/state"
printf 'confirmed\\n' > "$TMP/state/active"
ss_pcc_mark_status | grep -F 'profile_record_state=confirmed_record' >/dev/null
! ss_pcc_mark_release >/dev/null 2>&1
rm -f "$TMP/state/active"
: > "$TMP/state/pending"
ss_pcc_mark_status | grep -F 'profile_record_state=pending_confirmation' >/dev/null
rm -f "$TMP/state/pending"
: > "$TMP/state/active.waiting"
ss_pcc_mark_status | grep -F 'profile_record_state=confirmed_waiting_for_route' >/dev/null
rm -f "$TMP/state/active.waiting"
unset STEALTH_SUITE_PCC_STATE_DIR
! ss_pcc_mark_reserve 2 >/dev/null 2>&1
SS_TEST_PCC_TABLE_ACTIVE=1
! ss_pcc_mark_release >/dev/null 2>&1
SS_TEST_PCC_TABLE_ACTIVE=0
SS_TEST_ROUTE_TABLE_USED=200
! ss_pcc_mark_release >/dev/null 2>&1
unset SS_TEST_ROUTE_TABLE_USED
SS_TEST_RULES4='1: from all lookup main
32766: from all lookup main
32767: from all lookup default'
! ss_pcc_mark_release >/dev/null 2>&1
SS_TEST_RULES4='100: from all fwmark 0x01000000/0x0f000000 lookup 200
32766: from all lookup main
32767: from all lookup default'
! ss_pcc_mark_release >/dev/null 2>&1
SS_TEST_RULES4="$SS_TEST_RULES6"
printf 'table inet foreign { chain forward { ct mark & 0x0f000000 == 0x01000000 } }\\n' > "$SS_TEST_NFT_RULES"
! ss_pcc_mark_release >/dev/null 2>&1
: > "$SS_TEST_NFT_RULES"
ss_pcc_mark_release >/dev/null
[ -z "$(uci -q get stealth-suite.pcc_mark_allocation 2>/dev/null || :)" ]

trap - EXIT HUP INT TERM
rm -rf "$TMP"
echo 'PCC mark allocator collision, external-owner, reservation and release tests: PASS'
exit 0
