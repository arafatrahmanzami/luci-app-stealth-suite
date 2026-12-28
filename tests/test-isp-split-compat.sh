#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
SYS="$TMP/root"
mkdir -p "$SYS/lib/mwan3" "$SYS/etc/init.d" "$SYS/usr/sbin"
cat > "$SYS/lib/mwan3/mwan3.sh" <<'MWAN3'
render_config_ipsets() { :; }
MWAN3
: > "$SYS/etc/isp-split.conf"
: > "$SYS/etc/init.d/isp-split"
: > "$SYS/etc/init.d/mwan3"
: > "$SYS/usr/sbin/isp-split"
export STEALTH_SUITE_SYSTEM_ROOT="$SYS"

. "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/routing.sh"

ss_has() { case "$1" in uci|nft|ip) return 0 ;; *) return 1 ;; esac; }
ss_package_installed() {
        case "$1" in
                pbr|isp-split) return 0 ;;
                mwan3-nft) [ "${SS_TEST_MWAN3_PACKAGE:-mwan3-nft}" = mwan3-nft ] ;;
                mwan3) [ "${SS_TEST_MWAN3_PACKAGE:-mwan3-nft}" = mwan3 ] ;;
                *) return 1 ;;
        esac
}
ss_package_version() {
        case "$1" in
                pbr) printf '1.2.0\n' ;;
                mwan3-nft|mwan3) _test_version=${SS_TEST_MWAN3_VERSION:-apk-3.6.12-r1}; case "$_test_version" in opkg-*) printf '%s\n' "${_test_version#opkg-}" ;; *) _test_version=${_test_version#apk-}; printf '%s-%s\n' "$1" "$_test_version" ;; esac ;;
                isp-split) printf '0.5.0\n' ;;
                *) printf 'unknown\n' ;;
        esac
}
ss_service_state() { printf 'running\n'; }
ss_mark_runtime_summary() { printf 'runtime mark summary stub\n'; }
ss_runtime_resource_inventory() { printf 'runtime resource inventory stub\n'; }

uci() {
        [ "$1" = "-q" ] && shift
        case "$1" in
                show)
                        case "$2" in
                                mwan3)
                                        cat <<'UCI'
mwan3.globals=globals
mwan3.wan=interface
mwan3.tel=ipset
mwan3.isp_tel=rule
mwan3.isp_tel.isp_split='1'
mwan3.isp_tel.ipset='isp_tel'
mwan3.isp_tel.use_policy='wan_only'
mwan3.customer_rule=rule
mwan3.customer_rule.use_policy='balanced'
UCI
                                        ;;
                                stealth-suite) return 0 ;;
                                *) return 1 ;;
                        esac
                        ;;
                get)
                        case "$2" in
                                mwan3.globals.mmx_mask) printf '0x3F00\n' ;;
                                mwan3.isp_tel.isp_split) printf '1\n' ;;
                                pbr.config.fw_mask) printf '00ff0000\n' ;;
                                *) return 1 ;;
                        esac
                        ;;
                *) return 1 ;;
        esac
}
nft() {
        [ "$1" = list ] || return 1
        case "$2" in
                table)
                        [ "$4" = mwan3 ] || return 1
                        [ "$3" = "${SS_TEST_MWAN3_TABLE_FAMILY:-inet}" ]
                        ;;
                chain)
                        [ "$3" = inet ] && [ "$4" = mwan3 ] && [ "$5" = mwan3_rules ] || return 1
                        [ "${SS_TEST_MWAN3_RULES_CHAIN:-present}" = present ]
                        ;;
                *) return 1 ;;
        esac
}
ip() { return 0; }

variant=$(ss_mwan3_variant)
printf '%s\n' "$variant" | grep -F 'mwan3-nft shell backend' >/dev/null
printf '%s\n' "$variant" | grep -F 'version checked separately' >/dev/null

output=$(ss_multiwan_inspect)
printf '%s\n' "$output" | grep -F 'mwan3 package: mwan3-nft' >/dev/null
printf '%s\n' "$output" | grep -F 'mwan3 implementation: mwan3-nft shell backend' >/dev/null
printf '%s\n' "$output" | grep -F 'ISP-Split: detected' >/dev/null
printf '%s\n' "$output" | grep -F 'Renderer marker: PASS' >/dev/null
printf '%s\n' "$output" | grep -F 'ISP-Split minimum mwan3 version: PASS (3.6.12 >= 3.6.0)' >/dev/null
printf '%s\n' "$output" | grep -F 'Runtime table: PASS (inet mwan3 present; required by kiddin9/openwrt-isp-split)' >/dev/null
printf '%s\n' "$output" | grep -F 'Runtime rules chain: PASS (inet mwan3 mwan3_rules present; required by ISP-Split preflight)' >/dev/null
SS_TEST_MWAN3_RULES_CHAIN=missing
output=$(ss_isp_split_inspect)
printf '%s\n' "$output" | grep -F 'Runtime rules chain: FAIL (inet mwan3 exists but mwan3_rules is missing/unavailable; required by ISP-Split preflight)' >/dev/null
unset SS_TEST_MWAN3_RULES_CHAIN

# The linked kiddin9 fork's need_nft() and router-preflight both require
# inet mwan3. A same-named table in ip/ip6 is inventory only and must fail.
SS_TEST_MWAN3_TABLE_FAMILY=ip
output=$(ss_isp_split_inspect)
printf '%s\n' "$output" | grep -F 'Runtime table: FAIL (found ip mwan3, but kiddin9/openwrt-isp-split requires inet mwan3)' >/dev/null
printf '%s\n' "$output" | grep -F 'Runtime rules chain: NOT ASSESSED (inet mwan3 is not present)' >/dev/null
SS_TEST_MWAN3_TABLE_FAMILY=ip6
output=$(ss_isp_split_inspect)
printf '%s\n' "$output" | grep -F 'Runtime table: FAIL (found ip6 mwan3, but kiddin9/openwrt-isp-split requires inet mwan3)' >/dev/null
SS_TEST_MWAN3_TABLE_FAMILY=none
output=$(ss_isp_split_inspect)
printf '%s\n' "$output" | grep -F 'Runtime table: FAIL/UNKNOWN (inet mwan3 absent/unavailable; current kiddin9/openwrt-isp-split preflight/CLI require it)' >/dev/null
unset SS_TEST_MWAN3_TABLE_FAMILY
printf '%s\n' "$output" | grep -F 'ISP-Split-owned mwan3 rule sections (isp_split=1): 1' >/dev/null
printf '%s\n' "$output" | grep -F 'PBR fw_mask overlap with mwan3/ISP-Split: disjoint' >/dev/null
printf '%s\n' "$output" | grep -F 'does not edit mwan3, its table, marks or ISP-Split files' >/dev/null

# The documented lower bound is inclusive: 3.6.0 passes; older or
# unparseable versions do not receive a compatibility pass.
SS_TEST_MWAN3_VERSION=opkg-3.6.12-1
output=$(ss_isp_split_inspect)
printf '%s\n' "$output" | grep -F 'ISP-Split minimum mwan3 version: PASS (3.6.12 >= 3.6.0)' >/dev/null

# The dl12345/mwan3 OpenWrt feed names its nftables replacement
# package "mwan3" (PKG_NAME), unlike Kwrt's "mwan3-nft" package.
SS_TEST_MWAN3_PACKAGE=mwan3
SS_TEST_MWAN3_VERSION=opkg-3.6.12-1
output=$(ss_isp_split_inspect)
printf '%s\n' "$output" | grep -F 'ISP-Split minimum mwan3 version: PASS (3.6.12 >= 3.6.0)' >/dev/null
unset SS_TEST_MWAN3_PACKAGE SS_TEST_MWAN3_VERSION

# The top-level routing inventory must report the package's actual feed name
# and preserve the nftables implementation classification as well.
SS_TEST_MWAN3_PACKAGE=mwan3
SS_TEST_MWAN3_VERSION=opkg-3.6.12-1
output=$(ss_multiwan_inspect)
printf '%s\n' "$output" | grep -F 'mwan3 package: mwan3 (version 3.6.12-1)' >/dev/null
printf '%s\n' "$output" | grep -F 'mwan3 implementation: mwan3-nft shell backend' >/dev/null
unset SS_TEST_MWAN3_PACKAGE SS_TEST_MWAN3_VERSION

SS_TEST_MWAN3_VERSION=3.6.0-r1
output=$(ss_isp_split_inspect)
printf '%s\n' "$output" | grep -F 'ISP-Split minimum mwan3 version: PASS (3.6.0 >= 3.6.0)' >/dev/null

SS_TEST_MWAN3_VERSION=3.5.9-r2
output=$(ss_isp_split_inspect)
printf '%s\n' "$output" | grep -F 'ISP-Split minimum mwan3 version: FAIL (3.5.9 < 3.6.0)' >/dev/null

SS_TEST_MWAN3_VERSION=unknown
output=$(ss_isp_split_inspect)
printf '%s\n' "$output" | grep -F 'ISP-Split minimum mwan3 version: UNKNOWN' >/dev/null
unset SS_TEST_MWAN3_VERSION

# An overlapping PBR mask is reported, and no Suite resource is claimed.
uci() {
        [ "$1" = "-q" ] && shift
        case "$1" in
                show) cat <<'UCI'
mwan3.globals=globals
mwan3.isp_tel=rule
mwan3.isp_tel.isp_split='1'
UCI
                      ;;
                get)
                        case "$2" in
                                mwan3.globals.mmx_mask) printf '0x3F00\n' ;;
                                pbr.config.fw_mask) printf '0x00003F00\n' ;;
                                *) return 1 ;;
                        esac
                        ;;
                *) return 1 ;;
        esac
}
output=$(ss_isp_split_inspect)
printf '%s\n' "$output" | grep -F 'PBR fw_mask overlap with mwan3/ISP-Split: OVERLAP' >/dev/null

# A legacy shell package without the required nft renderer marker is not
# reported as compatible, even if ISP-Split's own files are present.
printf '# legacy mwan3 shell\n' > "$SYS/lib/mwan3/mwan3.sh"
variant=$(ss_mwan3_variant)
printf '%s\n' "$variant" | grep -F 'legacy-or-custom' >/dev/null
output=$(ss_isp_split_inspect)
printf '%s\n' "$output" | grep -F 'Renderer marker: FAIL/UNKNOWN' >/dev/null

cat > "$SYS/lib/mwan3/mwan3.sh" <<'MWAN3'
render_config_ipsets() { :; }
MWAN3
output=$(ss_isp_split_inspect)
printf '%s\n' "$output" | grep -F 'Renderer marker: PASS' >/dev/null

# Guard the LuCI editor's ownership filter and the independent TTL policy path.
MWAN3_UI="$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/luci/model/cbi/stealth-suite/mwan3.lua"
FIREWALL_UI="$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/luci/model/cbi/stealth-suite/firewall.lua"
FIREWALL_ENGINE="$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/firewall.sh"

grep -F 'if (m.uci:get("mwan3", section, "isp_split") or "0") == "1" then' "$MWAN3_UI" >/dev/null
grep -F 'if (m.uci:get("mwan3", section, "isp_split") or "0") ~= "1" then' "$MWAN3_UI" >/dev/null
grep -F 'local ttl_rules = m:section(TypedSection, "ttl_rule"' "$FIREWALL_UI" >/dev/null
grep -F 'table inet stealth_suite' "$FIREWALL_ENGINE" >/dev/null
if grep -Eq 'nft[[:space:]]+delete[[:space:]]+table[[:space:]]+(ip|ip6)[[:space:]]+(mangle|nat)' "$FIREWALL_ENGINE"; then
        echo "Stealth Suite firewall must not delete shared ip/ip6 mangle or nat tables" >&2
        exit 1
fi

echo "mwan3-nft / ISP-Split detection, tagged-rule preservation and isolated TTL path: PASS"
