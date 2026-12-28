#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
PAGE="$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/luci/model/cbi/stealth-suite/firewall.lua"
CORE="$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/firewall.sh"
NETWORK_POLICY_VIEW="$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/luci/view/stealth-suite/network-policy.htm"
grep -q 'nat_proto:value("tcp_udp", translate("TCP + UDP"))' "$PAGE"
grep -F 'to_addr_end' "$PAGE" >/dev/null
grep -F 'to_port_end' "$PAGE" >/dev/null
grep -F 'Target address pool end' "$PAGE" >/dev/null
grep -F 'Target port range end' "$PAGE" >/dev/null
grep -F 'hairpin_enabled' "$PAGE" >/dev/null
grep -F 'Enable IPv4/IPv6 DNAT hairpin / loopback SNAT' "$PAGE" >/dev/null
grep -F 'hairpin_iif_group' "$PAGE" >/dev/null
grep -F 'hairpin_oif_group' "$PAGE" >/dev/null
grep -F 'ct status dnat' "$CORE" >/dev/null
grep -q 'Input device (DNAT / redirect)' "$PAGE"
grep -F 'local ttl_match_value = ttl_rules:option(Value, "match_value"' "$PAGE" >/dev/null
grep -F 'first-hop-only matching' "$PAGE" >/dev/null
grep -F 'SS_FW_MATCH="$SS_FW_MATCH $_ttl_expr $_match_value"' "$CORE" >/dev/null
grep -F 'Invalid incoming TTL/Hop Limit match' "$CORE" >/dev/null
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
grep -F 'encrypted_dns_block_doq_alt' "$PAGE" >/dev/null
grep -F 'common alternate DoQ UDP ports 784 and 8853' "$PAGE" >/dev/null
grep -F 'encrypted_dns_extra_tcp_ports' "$PAGE" >/dev/null
grep -F 'encrypted_dns_extra_udp_ports' "$PAGE" >/dev/null
grep -F 'TCP/443 blocks all ordinary HTTPS websites/apps' "$PAGE" >/dev/null
grep -F 'UDP/443 blocks all QUIC/HTTP/3 traffic' "$PAGE" >/dev/null
grep -F 'encrypted_dns_action' "$PAGE" >/dev/null
grep -F 'encrypted_dns_router_output_enabled' "$PAGE" >/dev/null
grep -F 'encrypted_dns_router_output_group' "$PAGE" >/dev/null
grep -F 'Independent opt-in rule in the router output hook' "$PAGE" >/dev/null
printf 'encrypted-DNS port guard LuCI wiring and scope disclosure: PASS\\n'

grep -F 'TypedSection, "portal_input_exception"' "$PAGE" >/dev/null
grep -F 'Captive-portal router-service exceptions' "$PAGE" >/dev/null
grep -F 'later fw4 rules may still reject them' "$PAGE" >/dev/null
grep -F 'portal_protocol:value("tcp_udp"' "$PAGE" >/dev/null
grep -F 'portal_port.validate' "$PAGE" >/dev/null
printf 'captive-portal input-exception LuCI wiring and scope disclosure: PASS\n'

grep -F 'Standard TCP/853 and UDP/853 guards plus administrator-selected extra TCP/UDP destination ports' "$NETWORK_POLICY_VIEW" >/dev/null
grep -F 'broad port matches, not DNS payload inspection' "$NETWORK_POLICY_VIEW" >/dev/null
grep -F 'VPN tunnels and HTTPS DoH payloads are not inspected.' "$NETWORK_POLICY_VIEW" >/dev/null
grep -F 'Bridged TCP/UDP destination-port guards can be configured separately on Bridge Firewall' "$NETWORK_POLICY_VIEW" >/dev/null
grep -F 'live Suite-owned per-rule counters when available' "$NETWORK_POLICY_VIEW" >/dev/null
grep -F 'zero counters do not prove that no encrypted-DNS bypass exists' "$NETWORK_POLICY_VIEW" >/dev/null
printf 'network DNS audit limited-enforcement disclosure: PASS\n'

# The firewall mangle page exposes the bounded DSCP-class aggregate policer.
grep -F 'police_dscp' "$PAGE" >/dev/null
grep -F 'police_rate_kbytes' "$PAGE" >/dev/null
grep -F 'police_burst_kbytes' "$PAGE" >/dev/null
grep -F 'One shared token bucket' "$PAGE" >/dev/null
grep -F 'mangle_src_mac = mangle_rules:option(Value, "src_mac"' "$PAGE" >/dev/null
grep -F 'mangle_src_mac:depends("chain", "forward")' "$PAGE" >/dev/null
grep -F 'mangle_src_mac_group = mangle_rules:option(Value, "src_mac_group"' "$PAGE" >/dev/null
grep -F 'same-bridge switching traffic uses the separate Bridge & VLAN Filtering page' "$PAGE" >/dev/null
grep -F 'MAC randomization/spoofing means this is not authenticated identity' "$PAGE" >/dev/null
printf 'DSCP-class aggregate policer and forward-only MAC classifier UI wiring and disclosure: PASS\n'

FW4_MANAGER_PAGE="$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/luci/model/cbi/stealth-suite/fw4-manager.lua"
grep -F 'object:value("offload", translate("Software / hardware flow offload"))' "$FW4_MANAGER_PAGE" >/dev/null
grep -F 'kind == "offload" and (action ~= "set" or id ~= "defaults")' "$FW4_MANAGER_PAGE" >/dev/null
grep -F 'hardware requires software=1' "$FW4_MANAGER_PAGE" >/dev/null
grep -F 'Offloaded flows may not traverse all firewall hooks or contribute to all counters.' "$FW4_MANAGER_PAGE" >/dev/null
printf 'fw4 manager flow-offload typed editor and limitation disclosure: PASS\\n'
