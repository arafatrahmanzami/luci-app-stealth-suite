#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
mkdir -p "$tmp/bin" "$tmp/run" "$tmp/data" "$tmp/cache"
export STEALTH_ADBLOCK_LIB_DIR="$ROOT/packages/stealth-adblock/files/usr/lib/stealth-adblock"
export STEALTH_ADBLOCK_RUNTIME_DIR="$tmp/run"
export STEALTH_ADBLOCK_DATA_DIR="$tmp/data"
export STEALTH_ADBLOCK_CACHE_DIR="$tmp/cache"
export TEST_UCI_LOG="$tmp/uci.log"
export TEST_STEALTH_SUITE_UCI="$tmp/stealth-suite.uci"
: > "$TEST_UCI_LOG"
cat > "$TEST_STEALTH_SUITE_UCI" <<'STEALTH'
stealth-suite.firewall=module
stealth-suite.firewall.enabled='1'
stealth-suite.firewall.encrypted_dns_enabled='1'
stealth-suite.firewall.encrypted_dns_group='lan_devices'
stealth-suite.firewall.encrypted_dns_block_dot='1'
stealth-suite.firewall.encrypted_dns_block_doq='1'
stealth-suite.firewall.encrypted_dns_block_doq_alt='1'
stealth-suite.firewall.encrypted_dns_extra_tcp_ports='5443,443'
stealth-suite.firewall.encrypted_dns_extra_udp_ports='784,443'
stealth-suite.firewall.encrypted_dns_action='reject'
stealth-suite.firewall.encrypted_dns_router_output_enabled='1'
stealth-suite.firewall.encrypted_dns_router_output_group='wan_devices'
stealth-suite.firewall.encrypted_dns_forward_egress_enabled='1'
stealth-suite.firewall.encrypted_dns_forward_egress_group='vpn_devices'
stealth-suite.vpn_devices=interface_group
stealth-suite.vpn_devices.enabled='1'
stealth-suite.vpn_devices.member='wg0'
stealth-suite.vpn_devices.member='tun0'
stealth-suite.vpn_devices.member='eth0'
stealth-suite.vpn_devices.network='wan'
stealth-suite.redirect_dns=nat_rule
stealth-suite.redirect_dns.enabled='1'
stealth-suite.redirect_dns.action='redirect'
stealth-suite.redirect_dns.family='ipv4'
stealth-suite.redirect_dns.protocol='tcp_udp'
stealth-suite.redirect_dns.dport='53'
stealth-suite.redirect_dns.iif_group='lan_devices'
stealth-suite.redirect_dns.to_port='1053'
stealth-suite.bridge_firewall=module
stealth-suite.bridge_firewall.enabled='1'
stealth-suite.bridge_dot_doq=bridge_rule
stealth-suite.bridge_dot_doq.enabled='1'
stealth-suite.bridge_dot_doq.chain='forward'
stealth-suite.bridge_dot_doq.iifname='lan2'
stealth-suite.bridge_dot_doq.protocol='tcp_udp'
stealth-suite.bridge_dot_doq.dport='853'
stealth-suite.bridge_dot_doq.action='drop'
stealth-suite.bridge_https=bridge_rule
stealth-suite.bridge_https.enabled='1'
stealth-suite.bridge_https.chain='forward'
stealth-suite.bridge_https.iifname='lan3'
stealth-suite.bridge_https.protocol='tcp'
stealth-suite.bridge_https.dport='443'
stealth-suite.bridge_https.action='drop'
stealth-suite.bridge_quic=bridge_rule
stealth-suite.bridge_quic.enabled='1'
stealth-suite.bridge_quic.chain='forward'
stealth-suite.bridge_quic.iifname='lan3'
stealth-suite.bridge_quic.protocol='udp'
stealth-suite.bridge_quic.dport='443'
stealth-suite.bridge_quic.action='drop'
stealth-suite.bridge_alt=bridge_rule
stealth-suite.bridge_alt.enabled='1'
stealth-suite.bridge_alt.chain='forward'
stealth-suite.bridge_alt.iifname='lan3'
stealth-suite.bridge_alt.protocol='udp'
stealth-suite.bridge_alt.dport='784'
stealth-suite.bridge_alt.action='drop'
STEALTH
cat > "$tmp/bin/uci" <<'UCI'
#!/bin/sh
printf '%s\n' "$*" >> "$TEST_UCI_LOG"
case "$*" in
  '-q show network')
    [ "${TEST_EMPTY_NETWORK:-0}" = 1 ] && exit 0
    cat <<'OUT'
network.loopback=interface
network.loopback.proto='static'
network.loopback.device='lo'
network.lan=interface
network.lan.proto='static'
network.lan.device='br-lan'
network.lan.ipaddr='192.168.1.1'
network.lan.ip6addr='fd12:3456::1/64'
network.guest=interface
network.guest.proto='static'
network.guest.device='br-guest'
network.guest.ipaddr='192.168.20.1'
OUT
    ;;
  '-q show stealth-suite')
    [ "${TEST_STEALTH_SUITE_SHOW_FAIL:-0}" = 0 ] || exit 1
    cat "$TEST_STEALTH_SUITE_UCI"
    ;;
  '-q get stealth-suite.firewall.enabled') echo "${TEST_STEALTH_FIREWALL_ENABLED:-1}";;
  '-q get stealth-suite.firewall.encrypted_dns_enabled') echo "${TEST_STEALTH_ENCRYPTED_DNS_ENABLED:-1}";;
  '-q get stealth-suite.firewall.encrypted_dns_group') echo "${TEST_STEALTH_ENCRYPTED_DNS_GROUP:-lan_devices}";;
  '-q get stealth-suite.firewall.encrypted_dns_block_dot') echo "${TEST_STEALTH_ENCRYPTED_DNS_DOT:-1}";;
  '-q get stealth-suite.firewall.encrypted_dns_block_doq') echo "${TEST_STEALTH_ENCRYPTED_DNS_DOQ:-1}";;
  '-q get stealth-suite.firewall.encrypted_dns_block_doq_alt') echo "${TEST_STEALTH_ENCRYPTED_DNS_DOQ_ALT:-1}";;
  '-q get stealth-suite.firewall.encrypted_dns_extra_tcp_ports') echo "${TEST_STEALTH_ENCRYPTED_DNS_EXTRA_TCP_PORTS-5443,443}";;
  '-q get stealth-suite.firewall.encrypted_dns_extra_udp_ports') echo "${TEST_STEALTH_ENCRYPTED_DNS_EXTRA_UDP_PORTS-784,443}";;
  '-q get stealth-suite.firewall.encrypted_dns_action') echo "${TEST_STEALTH_ENCRYPTED_DNS_ACTION:-reject}";;
  '-q get stealth-suite.firewall.encrypted_dns_router_output_enabled') echo "${TEST_STEALTH_ROUTER_OUTPUT_ENABLED:-1}";;
  '-q get stealth-suite.firewall.encrypted_dns_router_output_group') echo "${TEST_STEALTH_ROUTER_OUTPUT_GROUP:-wan_devices}";;
  '-q get stealth-suite.firewall.encrypted_dns_forward_egress_enabled') echo "${TEST_STEALTH_FORWARD_EGRESS_ENABLED:-1}";;
  '-q get stealth-suite.firewall.encrypted_dns_forward_egress_group') echo "${TEST_STEALTH_FORWARD_EGRESS_GROUP:-vpn_devices}";;
  '-q get stealth-suite.vpn_devices.enabled') echo "${TEST_VPN_GROUP_ENABLED:-1}";;
  '-q get stealth-suite.redirect_dns.enabled') echo 1;;
  '-q get stealth-suite.redirect_dns.action') echo redirect;;
  '-q get stealth-suite.redirect_dns.dport') echo 53;;
  '-q get stealth-suite.redirect_dns.iifname') echo '';;
  '-q get stealth-suite.redirect_dns.iif_group') echo lan_devices;;
  '-q get stealth-suite.redirect_dns.family') echo ipv4;;
  '-q get stealth-suite.redirect_dns.protocol') echo "${TEST_STEALTH_REDIRECT_PROTOCOL:-tcp_udp}";;
  '-q get stealth-suite.redirect_dns.to_port') echo 1053;;
  '-q get stealth-suite.bridge_firewall.enabled') echo "${TEST_STEALTH_BRIDGE_FIREWALL_ENABLED:-1}";;
  '-q get stealth-suite.bridge_'*)
    _key=$3
    awk -F= -v key="$_key" '$1 == key { value=$2; gsub(/[\047"]/, "", value); print value; found=1; exit } END { if (!found) exit 1 }' "$TEST_STEALTH_SUITE_UCI"
    ;;
  '-q show dhcp')
    cat <<'OUT'
dhcp.cfg001=dnsmasq
dhcp.lan=dhcp
dhcp.lan.interface='lan'
dhcp.lan.dhcpv4='server'
dhcp.lan.dhcpv6='server'
dhcp.lan.ra='server'
dhcp.lan.ra_dns='1'
dhcp.lan.dhcp_option='6,192.168.1.1'
dhcp.guest=dhcp
dhcp.guest.interface='guest'
dhcp.guest.dhcpv4='server'
dhcp.guest.dhcpv6='disabled'
dhcp.guest.ra='disabled'
OUT
    ;;
  '-q get network.loopback.proto') echo static;;
  '-q get network.loopback.device') echo lo;;
  '-q get network.loopback.ifname') :;;
  '-q get network.loopback.ipaddr') :;;
  '-q get network.loopback.ip6addr') :;;
  '-q get network.lan.proto') echo static;;
  '-q get network.lan.device') echo br-lan;;
  '-q get network.lan.ifname') :;;
  '-q get network.lan.ipaddr') echo 192.168.1.1;;
  '-q get network.lan.ip6addr') echo fd12:3456::1/64;;
  '-q get network.guest.proto') echo static;;
  '-q get network.guest.device') echo br-guest;;
  '-q get network.guest.ifname') :;;
  '-q get network.guest.ipaddr') echo 192.168.20.1;;
  '-q get network.guest.ip6addr') :;;
  '-q get dhcp.lan.interface') echo lan;;
  '-q get dhcp.lan.dhcpv4') echo server;;
  '-q get dhcp.lan.dhcpv6') echo server;;
  '-q get dhcp.lan.ra') echo server;;
  '-q get dhcp.lan.ra_dns') echo 1;;
  '-q get dhcp.lan.dns') :;;
  '-q get dhcp.guest.interface') echo guest;;
  '-q get dhcp.guest.dhcpv4') echo server;;
  '-q get dhcp.guest.dhcpv6') echo disabled;;
  '-q get dhcp.guest.ra') echo disabled;;
  '-q get dhcp.guest.ra_dns') :;;
  '-q get dhcp.guest.dns') :;;
  '-q get dhcp.cfg001.port') echo 53;;
  '-q get dhcp.cfg001.bind_interfaces') echo 1;;
  *) echo "unexpected UCI call: $*" >&2; exit 2;;
esac
UCI
cat > "$tmp/bin/stealth-suite" <<'CORE'
#!/bin/sh
printf '%s\n' "$*" >> "$TEST_SUITE_CLI_LOG"
case "$*" in
  interfaces)
    cat <<'INTERFACES'
Stealth Suite network discovery (on-demand, read-only)
  name=wg0 kind=wireguard state=unknown master=-
  name=tun0 kind=tun state=unknown master=-
  name=gre0 kind=gre-tunnel state=up master=br-lan
  name=vxlan42 kind=vxlan state=up master=-
  name=eth0 kind=physical-netdev state=up master=br-lan
INTERFACES
    exit 0
    ;;
  "firewall stats"|"bridge stats") ;;
  *) exit 2 ;;
esac
if [ "$*" = "firewall stats" ]; then
cat <<'OUT'
firewall_stats=read_only
owned_table_state=managed
encrypted_dns_client_tcp_853_rules=1
encrypted_dns_client_tcp_853_packets=6
encrypted_dns_client_tcp_853_runtime=loaded
encrypted_dns_router_udp_853_rules=1
encrypted_dns_router_udp_853_packets=3
encrypted_dns_router_udp_853_runtime=loaded
OUT
else
printf 'bridge_stats=read_only\n'
printf 'bridge_table_state=%s\n' "${TEST_BRIDGE_TABLE_STATE:-managed}"
printf 'bridge_rules_enabled_count=%s\n' "${TEST_BRIDGE_RULES_ENABLED_COUNT:-4}"
printf 'bridge_rules_live_count=%s\n' "${TEST_BRIDGE_RULES_LIVE_COUNT:-4}"
cat <<'OUT'
bridge_rule_bridge_dot_doq_runtime_state=loaded
bridge_rule_bridge_dot_doq_action=drop
bridge_rule_bridge_dot_doq_packets=12
bridge_rule_bridge_dot_doq_bytes=720
bridge_rule_bridge_https_runtime_state=not_loaded
bridge_rule_bridge_https_action=unknown
bridge_rule_bridge_https_packets=unknown
bridge_rule_bridge_https_bytes=unknown
bridge_rule_bridge_quic_runtime_state=not_loaded
bridge_rule_bridge_quic_action=unknown
bridge_rule_bridge_quic_packets=unknown
bridge_rule_bridge_quic_bytes=unknown
bridge_rule_bridge_alt_runtime_state=not_loaded
bridge_rule_bridge_alt_action=unknown
bridge_rule_bridge_alt_packets=unknown
bridge_rule_bridge_alt_bytes=unknown
OUT
if [ "${TEST_BRIDGE_RULES_LIVE_COUNT:-4}" = 5 ]; then
cat <<'ALT'
bridge_rule_bridge_alt_8853_runtime_state=not_loaded
bridge_rule_bridge_alt_8853_action=unknown
bridge_rule_bridge_alt_8853_packets=unknown
bridge_rule_bridge_alt_8853_bytes=unknown
ALT
fi
fi
CORE
cat > "$tmp/bin/ubus" <<'UBUS'
#!/bin/sh
[ "$1" = call ] && [ "$3" = status ] || exit 2
[ "$2" = network.interface.wan ] || exit 1
[ "${TEST_NETIFD_FAIL:-0}" != 1 ] || exit 1
printf '{"up":%s,"l3_device":"%s"}\n' "${TEST_NETIFD_UP-true}" "${TEST_NETIFD_L3_DEVICE-gre0}"
UBUS
cat > "$tmp/bin/jsonfilter" <<'JSONFILTER'
#!/bin/sh
[ "$1" = -s ] && [ "$3" = -e ] || exit 2
case "$4" in
        '@.up')
                case "$2" in *'"up":true'*) printf 'true\n' ;; *'"up":1'*) printf '1\n' ;; *) printf 'false\n' ;; esac
                ;;
        '@.l3_device')
                printf '%s\n' "$2" | sed -n 's/.*"l3_device":"\([^"]*\)".*/\1/p'
                ;;
        *) exit 1 ;;
esac
JSONFILTER
chmod +x "$tmp/bin/uci" "$tmp/bin/stealth-suite" "$tmp/bin/ubus" "$tmp/bin/jsonfilter"
export TEST_SUITE_CLI_LOG="$tmp/stealth-suite.log"
: > "$TEST_SUITE_CLI_LOG"
export STEALTH_SUITE_CLI_BIN="$tmp/bin/stealth-suite"
export PATH="$tmp/bin:$PATH"
CLI="$ROOT/packages/stealth-adblock/files/usr/sbin/stealth-adblock"
"$CLI" network-policy inspect > "$tmp/audit.txt"
grep -Fx 'inspection=read-only' "$tmp/audit.txt" >/dev/null
grep -Fx 'network_interfaces=3' "$tmp/audit.txt" >/dev/null
grep -Fx 'dhcp_sections=2' "$tmp/audit.txt" >/dev/null
grep -Fx 'dnsmasq_instances=1' "$tmp/audit.txt" >/dev/null
grep -Fx 'interface_lan_ipv4=192.168.1.1' "$tmp/audit.txt" >/dev/null
grep -Fx 'interface_lan_ipv6=fd12:3456::1/64' "$tmp/audit.txt" >/dev/null
grep -Fx 'dhcp_lan_ipv4_dns_option6=explicit' "$tmp/audit.txt" >/dev/null
grep -Fx 'dhcp_lan_ra_mode=server' "$tmp/audit.txt" >/dev/null
grep -Fx 'dhcp_lan_ra_dns_mode=1' "$tmp/audit.txt" >/dev/null
grep -Fx 'dhcp_guest_ipv4_dns_option6=not_explicit' "$tmp/audit.txt" >/dev/null
grep -Fx 'dnsmasq_cfg001_port=53' "$tmp/audit.txt" >/dev/null
grep -Fx 'per_network_enforcement=not_implemented' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_guard_configured=1' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_guard_client_group=lan_devices' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_guard_tcp_853=1' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_guard_udp_853=1' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_guard_alternate_doq_udp_784_8853=1' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_guard_extra_tcp_ports=5443,443' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_guard_extra_udp_ports=784,443' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_extra_port_lists_configured=1' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_tcp_443_extra_port=configured' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_udp_443_extra_port=configured' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_https_doh_payload_detection=not_available' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_unlisted_alternate_ports=not_covered' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_guard_action=reject' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_router_output_configured=1' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_router_output_group=wan_devices' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_router_originated_traffic=selected_ports_configured' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_router_output_runtime_state=not_verified' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_forward_egress_configured=1' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_forward_egress_group=vpn_devices' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_forwarded_egress_traffic=selected_ports_configured' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_forward_egress_scope=forward_chain_selected_oifname_group' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_forward_egress_group_membership=contains_detected_tunnel_members' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_forward_egress_group_member_count=4' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_forward_egress_group_device_member_count=4' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_forward_egress_group_resolution_status=complete_netifd_resolution' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_forward_egress_group_network_member_count=1' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_forward_egress_group_static_member_count=3' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_forward_egress_group_network_resolved_count=1' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_forward_egress_group_network_unresolved_count=0' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_forward_egress_tunnel_member_3_name=gre0' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_forward_egress_tunnel_member_3_kind=gre-tunnel' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_forward_egress_tunnel_member_count=3' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_forward_egress_tunnel_member_1_name=wg0' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_forward_egress_tunnel_member_1_kind=wireguard' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_forward_egress_tunnel_member_2_name=tun0' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_forward_egress_tunnel_member_2_kind=tun' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_forward_egress_tunnel_inventory_crosscheck=complete' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_forward_egress_tunnel_policy_proof=0' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_forward_egress_runtime_state=not_verified' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_enforcement=selected_ports_configured' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_runtime_state=not_verified' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_doh_https_443=configured' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_quic_udp_443=configured' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_unlisted_alternate_ports=not_covered' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_vpn_tunnels=detected_tunnel_devices_listed_in_forward_egress_group' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_tunnel_inventory_status=available' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_tunnel_interfaces_detected=3' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_tunnel_interfaces_bridged=1' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_tunnel_interface_1_name=wg0' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_tunnel_interface_1_kind=wireguard' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_tunnel_interface_3_name=gre0' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_tunnel_interface_3_bridge_master=br-lan' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_overlay_interfaces_detected=1' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_overlay_interface_1_name=vxlan42' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_tunnel_policy_scope=not_assessed' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_tunnel_payload_detection=not_available' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_tunnel_inventory_is_policy_proof=0' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_bridge_firewall_enabled=1' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_bridge_port_rules_configured=4' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_bridge_port_rules_selected=4' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_bridge_tcp_853=configured' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_bridge_udp_853=configured' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_bridge_tcp_443=configured' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_bridge_udp_443=configured' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_bridge_udp_784=configured' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_bridge_udp_8853=not_selected' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_bridge_alt_doq=one_port_configured' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_bridge_doq_payload_detection=not_available' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_bridge_custom_port_rule_count=1' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_bridged_traffic=selected_bridge_port_guards' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_bridge_coverage_basis=UCI_configuration_and_per_rule_counters' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_bridge_runtime_loaded_drop_rules=1' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_bridge_runtime_not_loaded_rules=3' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_bridge_rule_bridge_dot_doq_action=drop' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_bridge_rule_bridge_dot_doq_bytes=720' "$tmp/audit.txt" >/dev/null
# A second explicit UDP/8853 rule completes alternate DoQ port coverage.
cp "$TEST_STEALTH_SUITE_UCI" "$tmp/bridge-full-alt-doq.uci"
cat >> "$tmp/bridge-full-alt-doq.uci" <<'BRIDGE'
stealth-suite.bridge_alt_8853=bridge_rule
stealth-suite.bridge_alt_8853.enabled='1'
stealth-suite.bridge_alt_8853.chain='forward'
stealth-suite.bridge_alt_8853.iifname='lan3'
stealth-suite.bridge_alt_8853.protocol='udp'
stealth-suite.bridge_alt_8853.dport='8853'
stealth-suite.bridge_alt_8853.action='drop'
BRIDGE
TEST_STEALTH_SUITE_UCI="$tmp/bridge-full-alt-doq.uci"
TEST_BRIDGE_RULES_ENABLED_COUNT=5
TEST_BRIDGE_RULES_LIVE_COUNT=5
export TEST_STEALTH_SUITE_UCI TEST_BRIDGE_RULES_ENABLED_COUNT TEST_BRIDGE_RULES_LIVE_COUNT
"$CLI" network-policy inspect > "$tmp/bridge-full-alt-doq.txt"
grep -Fx 'encrypted_dns_bridge_port_rules_configured=5' "$tmp/bridge-full-alt-doq.txt" >/dev/null
grep -Fx 'encrypted_dns_bridge_port_rules_selected=5' "$tmp/bridge-full-alt-doq.txt" >/dev/null
grep -Fx 'encrypted_dns_bridge_udp_784=configured' "$tmp/bridge-full-alt-doq.txt" >/dev/null
grep -Fx 'encrypted_dns_bridge_udp_8853=configured' "$tmp/bridge-full-alt-doq.txt" >/dev/null
grep -Fx 'encrypted_dns_bridge_alt_doq=both_ports_configured' "$tmp/bridge-full-alt-doq.txt" >/dev/null
grep -Fx 'encrypted_dns_bridge_doq_payload_detection=not_available' "$tmp/bridge-full-alt-doq.txt" >/dev/null
grep -Fx 'encrypted_dns_bridge_custom_port_rule_count=2' "$tmp/bridge-full-alt-doq.txt" >/dev/null
grep -Fx 'encrypted_dns_bridge_rule_bridge_alt_8853_runtime_state=not_loaded' "$tmp/bridge-full-alt-doq.txt" >/dev/null
TEST_STEALTH_SUITE_UCI="$tmp/stealth-suite.uci"
unset TEST_BRIDGE_RULES_ENABLED_COUNT TEST_BRIDGE_RULES_LIVE_COUNT
export TEST_STEALTH_SUITE_UCI

grep -Fx 'encrypted_dns_bridge_https_doh_payload_detection=not_available' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_bridge_vpn_tunnels=not_covered' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_bridge_runtime_table_state=managed' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_bridge_rule_bridge_dot_doq_runtime_state=loaded' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_bridge_rule_bridge_dot_doq_packets=12' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_bridge_runtime_audit_status=complete' "$tmp/audit.txt" >/dev/null
# A foreign same-name table is never accepted as Suite runtime evidence.
TEST_BRIDGE_TABLE_STATE=foreign
export TEST_BRIDGE_TABLE_STATE
"$CLI" network-policy inspect > "$tmp/bridge-foreign-audit.txt"
grep -Fx 'encrypted_dns_bridge_runtime_table_state=foreign' "$tmp/bridge-foreign-audit.txt" >/dev/null
grep -Fx 'encrypted_dns_bridge_runtime_audit_status=unavailable_or_refused' "$tmp/bridge-foreign-audit.txt" >/dev/null
grep -Fx 'encrypted_dns_bridge_coverage_basis=UCI_configuration_only' "$tmp/bridge-foreign-audit.txt" >/dev/null
grep -Fx 'encrypted_dns_bridge_runtime_not_checked_rules=4' "$tmp/bridge-foreign-audit.txt" >/dev/null
unset TEST_BRIDGE_TABLE_STATE
# Disabled or stale groups are never reported as VPN coverage.
TEST_VPN_GROUP_ENABLED=0
export TEST_VPN_GROUP_ENABLED
"$CLI" network-policy inspect > "$tmp/vpn-group-disabled.txt"
grep -Fx 'encrypted_dns_forward_egress_group_membership=group_disabled' "$tmp/vpn-group-disabled.txt" >/dev/null
grep -Fx 'encrypted_dns_vpn_tunnels=not_covered' "$tmp/vpn-group-disabled.txt" >/dev/null
unset TEST_VPN_GROUP_ENABLED
# Static physical members without a detected tunnel do not imply VPN coverage.
sed "s/stealth-suite.vpn_devices.member='wg0'/stealth-suite.vpn_devices.member='eth0'/; s/stealth-suite.vpn_devices.member='tun0'/stealth-suite.vpn_devices.member='eth1'/; /stealth-suite.vpn_devices.network='wan'/d" "$TEST_STEALTH_SUITE_UCI" > "$tmp/vpn-no-tunnel.uci"
TEST_STEALTH_SUITE_UCI="$tmp/vpn-no-tunnel.uci"
export TEST_STEALTH_SUITE_UCI
"$CLI" network-policy inspect > "$tmp/vpn-no-tunnel.txt"
grep -Fx 'encrypted_dns_forward_egress_group_membership=no_detected_tunnel_member' "$tmp/vpn-no-tunnel.txt" >/dev/null
grep -Fx 'encrypted_dns_forward_egress_tunnel_member_count=0' "$tmp/vpn-no-tunnel.txt" >/dev/null
grep -Fx 'encrypted_dns_vpn_tunnels=no_detected_tunnel_device_in_selected_group' "$tmp/vpn-no-tunnel.txt" >/dev/null
TEST_STEALTH_SUITE_UCI="$tmp/stealth-suite.uci"
export TEST_STEALTH_SUITE_UCI
# Logical interface-group members are reported unresolved rather than being
# guessed as VPN devices from a network name alone.
sed "/stealth-suite.vpn_devices.member=/d" "$TEST_STEALTH_SUITE_UCI" > "$tmp/vpn-logical-only.uci"
TEST_STEALTH_SUITE_UCI="$tmp/vpn-logical-only.uci"
export TEST_STEALTH_SUITE_UCI
"$CLI" network-policy inspect > "$tmp/vpn-logical-only.txt"
grep -Fx 'encrypted_dns_forward_egress_group_membership=contains_detected_tunnel_members' "$tmp/vpn-logical-only.txt" >/dev/null
grep -Fx 'encrypted_dns_forward_egress_group_network_member_count=1' "$tmp/vpn-logical-only.txt" >/dev/null
grep -Fx 'encrypted_dns_forward_egress_group_network_resolved_count=1' "$tmp/vpn-logical-only.txt" >/dev/null
grep -Fx 'encrypted_dns_forward_egress_group_network_unresolved_count=0' "$tmp/vpn-logical-only.txt" >/dev/null
grep -Fx 'encrypted_dns_forward_egress_tunnel_member_count=1' "$tmp/vpn-logical-only.txt" >/dev/null
grep -Fx 'encrypted_dns_forward_egress_tunnel_member_1_name=gre0' "$tmp/vpn-logical-only.txt" >/dev/null
TEST_NETIFD_FAIL=1 TEST_STEALTH_SUITE_UCI="$tmp/stealth-suite.uci" "$CLI" network-policy inspect > "$tmp/vpn-netifd-failed.txt"
grep -Fx 'encrypted_dns_forward_egress_group_membership=contains_detected_tunnel_members_with_unresolved_network_members' "$tmp/vpn-netifd-failed.txt" >/dev/null
grep -Fx 'encrypted_dns_forward_egress_group_network_unresolved_count=1' "$tmp/vpn-netifd-failed.txt" >/dev/null
TEST_NETIFD_UP=false "$CLI" network-policy inspect > "$tmp/vpn-netifd-down.txt"
grep -Fx 'encrypted_dns_forward_egress_group_membership=logical_network_members_not_resolved' "$tmp/vpn-netifd-down.txt" >/dev/null
grep -Fx 'encrypted_dns_forward_egress_group_network_unresolved_count=1' "$tmp/vpn-netifd-down.txt" >/dev/null
TEST_NETIFD_L3_DEVICE=pppoe-wan "$CLI" network-policy inspect > "$tmp/vpn-netifd-nontunnel.txt"
grep -Fx 'encrypted_dns_forward_egress_group_membership=no_detected_tunnel_member' "$tmp/vpn-netifd-nontunnel.txt" >/dev/null
grep -Fx 'encrypted_dns_forward_egress_group_network_resolved_count=1' "$tmp/vpn-netifd-nontunnel.txt" >/dev/null
grep -Fx 'encrypted_dns_forward_egress_tunnel_member_count=0' "$tmp/vpn-netifd-nontunnel.txt" >/dev/null
TEST_NETIFD_L3_DEVICE=../invalid "$CLI" network-policy inspect > "$tmp/vpn-netifd-invalid-device.txt"
grep -Fx 'encrypted_dns_forward_egress_group_network_unresolved_count=1' "$tmp/vpn-netifd-invalid-device.txt" >/dev/null
unset TEST_NETIFD_FAIL TEST_NETIFD_UP TEST_NETIFD_L3_DEVICE
TEST_STEALTH_SUITE_UCI="$tmp/stealth-suite.uci"
export TEST_STEALTH_SUITE_UCI
# Enabling the group alone is not enough when no destination-port rule is selected.
TEST_STEALTH_ENCRYPTED_DNS_DOT=0 TEST_STEALTH_ENCRYPTED_DNS_DOQ=0 TEST_STEALTH_ENCRYPTED_DNS_DOQ_ALT=0
TEST_STEALTH_ENCRYPTED_DNS_EXTRA_TCP_PORTS=
TEST_STEALTH_ENCRYPTED_DNS_EXTRA_UDP_PORTS=
export TEST_STEALTH_ENCRYPTED_DNS_DOT TEST_STEALTH_ENCRYPTED_DNS_DOQ TEST_STEALTH_ENCRYPTED_DNS_DOQ_ALT
export TEST_STEALTH_ENCRYPTED_DNS_EXTRA_TCP_PORTS TEST_STEALTH_ENCRYPTED_DNS_EXTRA_UDP_PORTS
"$CLI" network-policy inspect > "$tmp/vpn-no-ports.txt"
grep -Fx 'encrypted_dns_forward_egress_group_membership=no_port_selectors_configured' "$tmp/vpn-no-ports.txt" >/dev/null
grep -Fx 'encrypted_dns_vpn_tunnels=not_covered' "$tmp/vpn-no-ports.txt" >/dev/null
unset TEST_STEALTH_ENCRYPTED_DNS_DOT TEST_STEALTH_ENCRYPTED_DNS_DOQ TEST_STEALTH_ENCRYPTED_DNS_DOQ_ALT
unset TEST_STEALTH_ENCRYPTED_DNS_EXTRA_TCP_PORTS TEST_STEALTH_ENCRYPTED_DNS_EXTRA_UDP_PORTS
grep -Fx 'encrypted_dns_router_originated_doh_https_443=configured' "$tmp/audit.txt" >/dev/null
grep -Fx 'firewall_modified=0' "$tmp/audit.txt" >/dev/null
grep -Fx 'dhcp_modified=0' "$tmp/audit.txt" >/dev/null
grep -Fx 'ra_modified=0' "$tmp/audit.txt" >/dev/null
grep -Fx 'suite_firewall_config=present' "$tmp/audit.txt" >/dev/null
grep -Fx 'firewall_module_enabled=1' "$tmp/audit.txt" >/dev/null
grep -Fx 'dns_redirect_configured_count=1' "$tmp/audit.txt" >/dev/null
grep -Fx 'dns_redirect_redirect_dns_family=ipv4' "$tmp/audit.txt" >/dev/null
grep -Fx 'dns_redirect_redirect_dns_protocol=tcp_udp' "$tmp/audit.txt" >/dev/null
grep -Fx 'dns_redirect_redirect_dns_transport_coverage=both_tcp_udp' "$tmp/audit.txt" >/dev/null
grep -Fx 'dns_redirect_redirect_dns_input_scope=group:lan_devices' "$tmp/audit.txt" >/dev/null
grep -Fx 'dns_redirect_redirect_dns_target_port=1053' "$tmp/audit.txt" >/dev/null
grep -Fx 'dns_redirect_runtime_state=not_verified' "$tmp/audit.txt" >/dev/null
grep -Fx 'firewall_runtime_audit=available' "$tmp/audit.txt" >/dev/null
grep -Fx 'firewall_stats=read_only' "$tmp/audit.txt" >/dev/null
grep -Fx 'owned_table_state=managed' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_client_tcp_853_runtime=loaded' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_client_tcp_853_packets=6' "$tmp/audit.txt" >/dev/null
grep -Fx 'encrypted_dns_router_udp_853_runtime=loaded' "$tmp/audit.txt" >/dev/null
grep -Fx 'firewall_runtime_audit_status=complete' "$tmp/audit.txt" >/dev/null
grep -Fx 'firewall stats' "$TEST_SUITE_CLI_LOG" >/dev/null
grep -Fx 'bridge stats' "$TEST_SUITE_CLI_LOG" >/dev/null
grep -Fx 'interfaces' "$TEST_SUITE_CLI_LOG" >/dev/null
# A UDP-only rule is configuration evidence for one transport only.
TEST_STEALTH_REDIRECT_PROTOCOL=udp
export TEST_STEALTH_REDIRECT_PROTOCOL
"$CLI" network-policy inspect > "$tmp/udp-only-audit.txt"
grep -Fx 'dns_redirect_redirect_dns_transport_coverage=single_transport_only' "$tmp/udp-only-audit.txt" >/dev/null
unset TEST_STEALTH_REDIRECT_PROTOCOL

# A configured redirect with the firewall module disabled remains
# configuration evidence only; runtime state is still not verified.
TEST_STEALTH_FIREWALL_ENABLED=0
export TEST_STEALTH_FIREWALL_ENABLED
"$CLI" network-policy inspect > "$tmp/firewall-disabled-audit.txt"
grep -Fx 'firewall_module_enabled=0' "$tmp/firewall-disabled-audit.txt" >/dev/null
grep -Fx 'encrypted_dns_enforcement=disabled' "$tmp/firewall-disabled-audit.txt" >/dev/null
grep -Fx 'encrypted_dns_router_originated_traffic=disabled' "$tmp/firewall-disabled-audit.txt" >/dev/null
grep -Fx 'dns_redirect_runtime_state=not_verified' "$tmp/firewall-disabled-audit.txt" >/dev/null
unset TEST_STEALTH_FIREWALL_ENABLED

# Disabling the bridge feature must remove its configuration-only coverage claim.
TEST_STEALTH_BRIDGE_FIREWALL_ENABLED=0
export TEST_STEALTH_BRIDGE_FIREWALL_ENABLED
"$CLI" network-policy inspect > "$tmp/bridge-disabled-audit.txt"
grep -Fx 'encrypted_dns_bridge_firewall_enabled=0' "$tmp/bridge-disabled-audit.txt" >/dev/null
grep -Fx 'encrypted_dns_bridged_traffic=disabled' "$tmp/bridge-disabled-audit.txt" >/dev/null
unset TEST_STEALTH_BRIDGE_FIREWALL_ENABLED

# A missing Suite UCI snapshot must leave bridge coverage unknown, not abort.
TEST_STEALTH_SUITE_SHOW_FAIL=1
export TEST_STEALTH_SUITE_SHOW_FAIL
"$CLI" network-policy inspect > "$tmp/suite-uci-unavailable.txt"
grep -Fx 'suite_firewall_config=unavailable' "$tmp/suite-uci-unavailable.txt" >/dev/null
grep -Fx 'encrypted_dns_bridge_firewall_enabled=unknown' "$tmp/suite-uci-unavailable.txt" >/dev/null
grep -Fx 'encrypted_dns_bridge_port_rules_configured=0' "$tmp/suite-uci-unavailable.txt" >/dev/null
grep -Fx 'encrypted_dns_bridged_traffic=unknown' "$tmp/suite-uci-unavailable.txt" >/dev/null
grep -Fx 'encrypted_dns_bridge_coverage_basis=unknown' "$tmp/suite-uci-unavailable.txt" >/dev/null
unset TEST_STEALTH_SUITE_SHOW_FAIL

# A guard configured off is not reported as enforcement even with the module on.
TEST_STEALTH_ENCRYPTED_DNS_ENABLED=0
export TEST_STEALTH_ENCRYPTED_DNS_ENABLED
"$CLI" network-policy inspect > "$tmp/guard-disabled-audit.txt"
grep -Fx 'encrypted_dns_guard_configured=0' "$tmp/guard-disabled-audit.txt" >/dev/null
grep -Fx 'encrypted_dns_enforcement=disabled' "$tmp/guard-disabled-audit.txt" >/dev/null
unset TEST_STEALTH_ENCRYPTED_DNS_ENABLED

# UCI was queried but no mutating UCI operation was attempted.
if grep -E '(^| )(set|add|delete|rename|commit|revert|import|export)( |$)' "$TEST_UCI_LOG" >/dev/null; then
  echo 'network policy inspection unexpectedly attempted a UCI mutation' >&2; exit 1
fi
# Per-run scratch inventory must be cleaned up after a normal scan.
[ -z "$(find "$tmp/run" -type f -print -quit)" ]

# An empty topology takes an early return but must still retire both scratch
# snapshots rather than leaking files in the persistent runtime directory.
TEST_EMPTY_NETWORK=1
export TEST_EMPTY_NETWORK
"$CLI" network-policy inspect > "$tmp/empty-audit.txt"
grep -Fx 'network_inventory=empty-or-unavailable' "$tmp/empty-audit.txt" >/dev/null
[ -z "$(find "$tmp/run" -type f -print -quit)" ]

# The audit still works without the core binary and does not claim runtime verification.
STEALTH_SUITE_CLI_BIN="$tmp/bin/not-installed"
export STEALTH_SUITE_CLI_BIN
"$CLI" network-policy inspect > "$tmp/no-core-audit.txt"
grep -Fx 'firewall_runtime_audit=unavailable' "$tmp/no-core-audit.txt" >/dev/null
grep -Fx 'firewall_runtime_audit_reason=stealth_suite_core_cli_missing' "$tmp/no-core-audit.txt" >/dev/null
grep -Fx 'encrypted_dns_bridge_runtime_not_checked_rules=4' "$tmp/no-core-audit.txt" >/dev/null
grep -Fx 'encrypted_dns_bridge_coverage_basis=UCI_configuration_only' "$tmp/no-core-audit.txt" >/dev/null
grep -Fx 'encrypted_dns_tunnel_inventory_status=core_cli_missing' "$tmp/no-core-audit.txt" >/dev/null
grep -Fx 'encrypted_dns_tunnel_interfaces_detected=unknown' "$tmp/no-core-audit.txt" >/dev/null

echo 'network policy read-only audit, empty-topology cleanup and no-mutation checks: PASS'
