#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
PAGE="$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/luci/model/cbi/stealth-suite/firewall.lua"
grep -q 'nat_proto:value("tcp_udp", translate("TCP + UDP"))' "$PAGE"
grep -q 'Input device (DNAT / redirect)' "$PAGE"
printf 'firewall NAT TCP+UDP LuCI selector: PASS\n'
grep -q 'nat_proto.description = translate("For redirect rules choose TCP, UDP or TCP + UDP.' "$PAGE"

grep -q 'fw4 WAN-zone input policy' "$PAGE"
grep -q 'DROP/REJECT can interrupt remote administration' "$PAGE"
grep -q 'wan_zone_operation("apply"' "$PAGE"
grep -q 'stealth-suite wan-zone status' "$PAGE"
printf 'fw4 WAN-zone LuCI editor wiring: PASS\\n'

grep -F 'module:option(Flag, "encrypted_dns_enabled"' "$PAGE" >/dev/null
grep -F 'add_group_selector(module, "encrypted_dns_group"' "$PAGE" >/dev/null
grep -F 'encrypted_dns_block_dot' "$PAGE" >/dev/null
grep -F 'encrypted_dns_block_doq' "$PAGE" >/dev/null
grep -F 'encrypted_dns_block_tcp53' "$PAGE" >/dev/null
grep -F 'encrypted_dns_block_udp53' "$PAGE" >/dev/null
grep -F 'vpn_tunnel_egress_enabled' "$PAGE" >/dev/null
grep -F 'Block routed clients exiting through selected tunnel interfaces' "$PAGE" >/dev/null
grep -F 'vpn_tunnel_egress_client_group' "$PAGE" >/dev/null
grep -F 'vpn_tunnel_egress_tunnel_group' "$PAGE" >/dev/null
grep -F 'VPN applications running directly on client devices' "$PAGE" >/dev/null
grep -F 'vpn_tunnel_egress_enabled.default = "0"' "$PAGE" >/dev/null
grep -F 'DNS egress port guard' "$PAGE" >/dev/null
grep -F 'DNS addressed to this router uses the input path and is not blocked' "$PAGE" >/dev/null
grep -F 'encrypted_dns_action' "$PAGE" >/dev/null
grep -F 'does not block DoH over TCP/443' "$PAGE" >/dev/null
printf 'encrypted-DNS port guard LuCI wiring and scope disclosure: PASS\\n'

grep -F 'TypedSection, "portal_input_exception"' "$PAGE" >/dev/null
grep -F 'Captive-portal router-service exceptions' "$PAGE" >/dev/null
grep -F 'later fw4 rules may still reject them' "$PAGE" >/dev/null
grep -F 'portal_protocol:value("tcp_udp"' "$PAGE" >/dev/null
grep -F 'portal_port.validate' "$PAGE" >/dev/null
printf 'captive-portal input-exception LuCI wiring and scope disclosure: PASS\n'


grep -F 'mangle_rules:option(Value, "src_mac"' "$PAGE" >/dev/null
grep -F 'mangle_rules:option(Value, "src_mac_group"' "$PAGE" >/dev/null
grep -F 'TypedSection, "rate_limit_rule"' "$PAGE" >/dev/null
grep -F 'Routed per-host rate policers' "$PAGE" >/dev/null
grep -F 'rate_limit_enabled.default = "0"' "$PAGE" >/dev/null
grep -F 'Exact client IP address' "$PAGE" >/dev/null
grep -F 'not smooth shaping or fair sharing' "$PAGE" >/dev/null
grep -F 'rate_limit_rate.validate' "$PAGE" >/dev/null
grep -F 'rate_limit_burst.validate' "$PAGE" >/dev/null
grep -F 'rate_limit_rules:option(Value, "client_mac"' "$PAGE" >/dev/null
grep -F 'rate_limit_rules:option(ListValue, "client_mac_group"' "$PAGE" >/dev/null
grep -F 'rate_limit_mac:depends("direction", "upload")' "$PAGE" >/dev/null
grep -F 'rate_limit_mac_group:depends("direction", "upload")' "$PAGE" >/dev/null
grep -F 'rate_limit_mac_group = rate_limit_rules:option(ListValue, "client_mac_group"' "$PAGE" >/dev/null
grep -F 'uci:foreach("stealth-suite", "mac_group"' "$PAGE" >/dev/null
grep -F 'group.enabled == "1"' "$PAGE" >/dev/null
grep -F 'rate_limit_mac_group:value(section_id' "$PAGE" >/dev/null
grep -F 'type(group.name) == "string" and group.name ~= "" and group.name or section_id' "$PAGE" >/dev/null
grep -F 'MAC addresses can be spoofed or randomized and are not authenticated device identity' "$PAGE" >/dev/null
grep -F 'Client source MAC (forward DSCP only)' "$PAGE" >/dev/null
printf 'per-client forward-only DSCP MAC selector UI: PASS\\n'

grep -F '/usr/sbin/stealth-suite firewall counters' "$PAGE" >/dev/null
grep -F 'Live packet and byte counters' "$PAGE" >/dev/null
printf 'live firewall counter report UI wiring: PASS\\n'

grep -F 'encrypted_dns_block_quic' "$PAGE" >/dev/null
grep -F 'Block QUIC / HTTP/3 UDP destination port 443' "$PAGE" >/dev/null
grep -F 'Blocks all forwarded UDP/443' "$PAGE" >/dev/null
grep -F 'does not stop DoH over TCP/443' "$PAGE" >/dev/null

grep -F 'vpn_wan_egress_enabled' "$PAGE" >/dev/null
grep -F 'vpn_wan_egress_client_group' "$PAGE" >/dev/null
grep -F 'vpn_wan_egress_wan_group' "$PAGE" >/dev/null
grep -F 'every physical WAN/WWAN uplink' "$PAGE" >/dev/null

grep -F 'Do not also enable the separate tunnel-egress block' "$PAGE" >/dev/null

grep -F 'renderer refuses to apply this guard while software/hardware flow offload is enabled' "$PAGE" >/dev/null
