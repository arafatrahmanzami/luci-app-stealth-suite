#!/bin/sh
set -eux
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
. "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/firewall.sh"
SS_FW_TMP=$(mktemp -d)
trap 'rm -rf "$SS_FW_TMP"' EXIT HUP INT TERM

WAN_POLICIES=wan_input
WAN_ENABLED=0
WAN2_ENABLED=0
WAN_GROUP_ENABLED=1
WAN_ALIAS_ENABLED=0
WAN_GROUP=wan_devices
WAN_ALLOW_DHCP4=1
WAN_ALLOW_DHCP6=1
WAN_ALLOW_PING4=0
WAN_ALLOW_PING6=0
WAN_ACTION=drop
WAN_LOG=0
WAN_LOG_RATE=5
WAN_LOG_BURST=10

ss_fw_sections() {
        case "$1" in
                wan_input_policy) printf '%s\n' $WAN_POLICIES ;;
                *) : ;;
        esac
}

ss_fw_get() {
        _section=$1 _option=$2 _default=${3:-}
        case "$_section.$_option" in
                wan_input.enabled) printf '%s\n' "$WAN_ENABLED" ;;
                wan_input.iif_group) printf '%s\n' "$WAN_GROUP" ;;
                wan_input.allow_dhcp4) printf '%s\n' "$WAN_ALLOW_DHCP4" ;;
                wan_input.allow_dhcp6) printf '%s\n' "$WAN_ALLOW_DHCP6" ;;
                wan_input.allow_ping4) printf '%s\n' "$WAN_ALLOW_PING4" ;;
                wan_input.allow_ping6) printf '%s\n' "$WAN_ALLOW_PING6" ;;
                wan_input.action) printf '%s\n' "$WAN_ACTION" ;;
                wan_input.log) printf '%s\n' "$WAN_LOG" ;;
                wan_input.log_rate) printf '%s\n' "$WAN_LOG_RATE" ;;
                wan_input.log_burst) printf '%s\n' "$WAN_LOG_BURST" ;;
                wan_input_overlap.enabled) printf '%s\n' "$WAN2_ENABLED" ;;
                wan_input_overlap.iif_group) printf '%s\n' wan_alias ;;
                wan_input_overlap.allow_dhcp4|wan_input_overlap.allow_dhcp6) printf '1\n' ;;
                wan_input_overlap.allow_ping4|wan_input_overlap.allow_ping6|wan_input_overlap.log) printf '0\n' ;;
                wan_input_overlap.action) printf 'drop\n' ;;
                wan_input_overlap.log_rate) printf '5\n' ;;
                wan_input_overlap.log_burst) printf '10\n' ;;
                *) printf '%s\n' "$_default" ;;
        esac
}

ss_fw_group_members() {
        case "$1" in
                wan_devices) printf 'eth0.2 pppoe-wan\n' ;;
                wan_alias) printf 'eth0.2\n' ;;
                *) return 1 ;;
        esac
}

ss_fw_find_interface_group() {
        case "$1" in
                wan_devices) [ "$WAN_GROUP_ENABLED" = 1 ] ;;
                wan_alias) [ "$WAN_ALIAS_ENABLED" = 1 ] ;;
                *) return 1 ;;
        esac
}

# Disabled by default and no rules are emitted.
WAN_ENABLED=0
[ -z "$(ss_fw_render_wan_input_policies)" ]

# Enabled profile preserves stateful and control-plane essentials, then closes
# unmatched WAN-local traffic with a drop default.
WAN_ENABLED=1
out=$(ss_fw_render_wan_input_policies)
printf '%s\n' "$out" | grep -F 'iifname @ss_if_wan_devices ct state established,related counter accept' >/dev/null
printf '%s\n' "$out" | grep -F 'meta nfproto ipv4 udp sport 67 udp dport 68 counter accept' >/dev/null
printf '%s\n' "$out" | grep -F 'meta nfproto ipv6 udp sport 547 udp dport 546 counter accept' >/dev/null
printf '%s\n' "$out" | grep -F 'meta nfproto ipv4 icmp type { 3, 11, 12 } counter accept' >/dev/null
printf '%s\n' "$out" | grep -F 'meta nfproto ipv6 icmpv6 type { 1, 2, 3, 4, 130, 131, 132, 133, 134, 135, 136, 143 } counter accept' >/dev/null
printf '%s\n' "$out" | grep -F 'iifname @ss_if_wan_devices counter drop' >/dev/null
! printf '%s\n' "$out" | grep -E 'icmp type 8|icmpv6 type 128' >/dev/null

# Optional echo, reject and logging are individually rendered.
WAN_ALLOW_PING4=1 WAN_ALLOW_PING6=1 WAN_ACTION=reject WAN_LOG=1
out=$(ss_fw_render_wan_input_policies)
printf '%s\n' "$out" | grep -F 'icmp type 8 counter accept' >/dev/null
printf '%s\n' "$out" | grep -F 'icmpv6 type 128 counter accept' >/dev/null
printf '%s\n' "$out" | grep -F 'counter reject' >/dev/null
printf '%s\n' "$out" | grep -F 'limit rate 5/second burst 10 packets log prefix' >/dev/null

# Invalid values and ambiguous or missing groups fail before a ruleset can be
# rendered; separate active WAN guards cannot claim the same device.
WAN_GROUP=missing
if ss_fw_render_wan_input_policies >/dev/null 2>&1; then exit 1; fi
WAN_GROUP=wan_devices WAN_ALLOW_DHCP4=maybe
if ss_fw_render_wan_input_policies >/dev/null 2>&1; then exit 1; fi
WAN_ALLOW_DHCP4=1 WAN_ALLOW_DHCP6=maybe
if ss_fw_render_wan_input_policies >/dev/null 2>&1; then exit 1; fi
WAN_ALLOW_DHCP6=1 WAN_ALLOW_PING4=maybe
if ss_fw_render_wan_input_policies >/dev/null 2>&1; then exit 1; fi
WAN_ALLOW_PING4=0 WAN_ALLOW_PING6=maybe
if ss_fw_render_wan_input_policies >/dev/null 2>&1; then exit 1; fi
WAN_ALLOW_PING6=0 WAN_LOG=maybe
if ss_fw_render_wan_input_policies >/dev/null 2>&1; then exit 1; fi
WAN_ALLOW_DHCP4=1 WAN_ACTION=accept
if ss_fw_render_wan_input_policies >/dev/null 2>&1; then exit 1; fi
WAN_ACTION=drop WAN_LOG_RATE=1001
if ss_fw_render_wan_input_policies >/dev/null 2>&1; then exit 1; fi
WAN_POLICIES="wan_input wan_input_overlap" WAN_LOG_RATE=5 WAN2_ENABLED=1 WAN_ALIAS_ENABLED=1
if ss_fw_render_wan_input_policies >/dev/null 2>&1; then exit 1; fi

printf 'WAN input policy validation and renderer tests: PASS\n'
