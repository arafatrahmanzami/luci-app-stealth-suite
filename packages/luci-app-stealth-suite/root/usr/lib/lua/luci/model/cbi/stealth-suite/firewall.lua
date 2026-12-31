local sys = require "luci.sys"
local util = require "luci.util"
local uci = require "luci.model.uci".cursor()

local log_path = "/tmp/stealth-suite-firewall-ui.log"
local m = Map("stealth-suite", translate("Firewall & NAT"),
        translate("Build typed, additive nftables policies in the separately-owned inet stealth_suite table. Save configuration first, then explicitly validate and apply with a timed rollback window. This does not replace fw4."))

local module = m:section(NamedSection, "firewall", "module", translate("Firewall policy engine"))
module.addremove = false
local enabled = module:option(Flag, "enabled", translate("Enable the firewall module"))
enabled.default = "0"
enabled.rmempty = false
enabled.description = translate("Disabled by default. Enabling this flag does not apply rules; use the explicit transaction controls below.")
local auto_reconcile = module:option(Flag, "auto_reconcile", translate("Refresh logical interface groups on network events"))
auto_reconcile.default = "0"
auto_reconcile.rmempty = false
auto_reconcile.description = translate("Off by default. When enabled, matching netifd ifup/ifdown/ifupdate events re-resolve logical network members and refresh only the confirmed inet stealth_suite table. The refresh skips pending transactions, drift, staged edits and any committed UCI configuration that differs from the last confirmed firewall policy; it does not reload fw4 or external WAN managers. After upgrading an existing policy, perform one normal Apply and Confirm to establish the configuration baseline. A configuration edit made during a confirmation window blocks confirmation until reverted or rolled back.")

local fw4_zone = m:section(NamedSection, "wan_zone", "module", translate("fw4 WAN-zone input policy"))
fw4_zone.addremove = false
fw4_zone.description = translate("Optional fw4 UCI hardening for one existing zone. This changes only that zone's default router-input policy, not explicit allow rules, forwarding, NAT or global firewall defaults. DROP/REJECT can interrupt remote administration; keep an independent LAN or console recovery path and confirm during the timed window.")
local fw4_zone_enabled = fw4_zone:option(Flag, "enabled", translate("Enable managed fw4 zone policy"))
fw4_zone_enabled.default = "0"
fw4_zone_enabled.rmempty = false
local fw4_zone_name = fw4_zone:option(ListValue, "zone", translate("Existing fw4 zone"))
uci:foreach("firewall", "zone", function(section)
        if section.name and section.name ~= "" then fw4_zone_name:value(section.name, section.name) end
end)
fw4_zone_name.default = "wan"
fw4_zone_name.rmempty = false
local fw4_zone_input = fw4_zone:option(ListValue, "input_policy", translate("Default input policy"))
fw4_zone_input:value("DROP", translate("DROP (silent discard)"))
fw4_zone_input:value("REJECT", translate("REJECT (send rejection)"))
fw4_zone_input.default = "DROP"
fw4_zone_input.rmempty = false
local fw4_zone_timeout = fw4_zone:option(Value, "confirm_timeout", translate("Confirmation timeout (seconds)"))
fw4_zone_timeout.datatype = "range(30,600)"
fw4_zone_timeout.default = "90"
fw4_zone_timeout.rmempty = false

local function add_group_selector(section, option_name, label)
        local option = section:option(Value, option_name, label)
        option.rmempty = true
        function option.validate(self, value)
                if value == nil or value == "" then return value end
                if #value > 31 or not value:match("^[A-Za-z_][A-Za-z0-9_]*$") then
                        return nil, translate("Use an interface-group section ID containing only letters, digits and underscores.")
                end
                return value
        end
        return option
end

local function add_rule_order(section)
        local option = section:option(Value, "order", translate("Order within hook (lower first)"))
        option.datatype = "uinteger"
        option.default = "1000"
        option.rmempty = true
        option.description = translate("Lower numbers run first within the same hook. Equal values retain UCI section order. This does not change the nftables base-chain hook priority.")
        function option.validate(self, value)
                if value == nil or value == "" then return value end
                local n = tonumber(value)
                if not n or n ~= math.floor(n) or n < 0 or n > 65535 then
                        return nil, translate("Use a whole number from 0 to 65535.")
                end
                return value
        end
        return option
end

local encrypted_dns_enabled = module:option(Flag, "encrypted_dns_enabled", translate("Enable client DNS egress port guard"))
encrypted_dns_enabled.default = "0"
encrypted_dns_enabled.rmempty = false
encrypted_dns_enabled.description = translate("Disabled by default. When enabled, blocks selected standard DNS TCP/53 and/or UDP/53, encrypted-DNS TCP/853 (DoT default) and/or UDP/853 (DoQ default), and optionally all QUIC over UDP/443 for routed clients entering the selected interface group. Port 53 rules block forwarded DNS to external or other routed DNS servers; DNS addressed to this router uses the input path and is not blocked. UDP/443 blocking affects all QUIC/HTTP/3 applications, not only DNS. This is a protocol/port match, not DNS payload inspection; it does not block DoH over TCP/443, arbitrary alternate ports, VPN tunnels or traffic bridged without routing. The renderer refuses to apply this guard while software/hardware flow offload is enabled or an nftables flowtable is present; disable the external offload setting and re-validate before applying. Apply through the normal timed-confirmation transaction.")
local encrypted_dns_group = add_group_selector(module, "encrypted_dns_group", translate("DNS client ingress interface group"))
encrypted_dns_group.description = translate("Choose a reusable group containing client-facing Linux devices or logical networks. The guard affects forwarded packets entering these devices; it does not affect router-originated DNS traffic or DNS addressed to this router.")
local encrypted_dns_tcp53 = module:option(Flag, "encrypted_dns_block_tcp53", translate("Block standard DNS over TCP destination port 53"))
encrypted_dns_tcp53.default = "0"
encrypted_dns_tcp53.rmempty = false
local encrypted_dns_udp53 = module:option(Flag, "encrypted_dns_block_udp53", translate("Block standard DNS over UDP destination port 53"))
encrypted_dns_udp53.default = "0"
encrypted_dns_udp53.rmempty = false
local encrypted_dns_dot = module:option(Flag, "encrypted_dns_block_dot", translate("Block DNS-over-TLS TCP destination port 853"))
encrypted_dns_dot.default = "0"
encrypted_dns_dot.rmempty = false
local encrypted_dns_doq = module:option(Flag, "encrypted_dns_block_doq", translate("Block DNS-over-QUIC UDP destination port 853"))
encrypted_dns_doq.default = "0"
encrypted_dns_doq.rmempty = false
local encrypted_dns_quic = module:option(Flag, "encrypted_dns_block_quic", translate("Block QUIC / HTTP/3 UDP destination port 443"))
encrypted_dns_quic.default = "0"
encrypted_dns_quic.rmempty = false
encrypted_dns_quic.description = translate("Optional and disabled by default. Blocks all forwarded UDP/443 from the selected client group, not only DNS. This can disable HTTP/3 and other QUIC applications; browsers may fall back to TCP. It can stop DoH over HTTP/3 but does not stop DoH over TCP/443, TLS proxies, alternate ports or VPN-carried traffic.")
local encrypted_dns_action = module:option(ListValue, "encrypted_dns_action", translate("DNS port guard action"))
encrypted_dns_action:value("reject", translate("Reject"))
encrypted_dns_action:value("drop", translate("Drop"))
encrypted_dns_action.default = "reject"
encrypted_dns_action.rmempty = false
local vpn_tunnel_egress_enabled = module:option(Flag, "vpn_tunnel_egress_enabled", translate("Block routed clients exiting through selected tunnel interfaces"))
vpn_tunnel_egress_enabled.default = "0"
vpn_tunnel_egress_enabled.rmempty = false
vpn_tunnel_egress_enabled.description = translate("Disabled by default. When enabled, blocks only forwarded traffic entering the selected client group when it would leave through the selected router-owned tunnel/overlay egress group (for example wg0, tun0 or tailscale0). This does not stop tunnel services or router-originated tunnel control traffic, block VPN applications running directly on client devices, inspect HTTPS proxies over physical WAN, or affect same-bridge traffic. Use only when you intend to prevent these client networks from using those router tunnel egress paths.")
local vpn_tunnel_client_group = add_group_selector(module, "vpn_tunnel_egress_client_group", translate("Client ingress interface group"))
vpn_tunnel_client_group.rmempty = true
vpn_tunnel_client_group:depends("vpn_tunnel_egress_enabled", "1")
vpn_tunnel_client_group.description = translate("The client-facing Linux devices or logical networks whose routed traffic should not use the selected tunnel egress group.")
local vpn_tunnel_egress_group = add_group_selector(module, "vpn_tunnel_egress_tunnel_group", translate("Tunnel / overlay egress interface group"))
vpn_tunnel_egress_group.rmempty = true
vpn_tunnel_egress_group:depends("vpn_tunnel_egress_enabled", "1")
vpn_tunnel_egress_group.description = translate("Select an enabled interface group containing router-owned tunnel devices such as wg0, tun0, tailscale0 or zt0. Keep this group separate from the client ingress group.")
local vpn_tunnel_egress_action = module:option(ListValue, "vpn_tunnel_egress_action", translate("Tunnel egress guard action"))
vpn_tunnel_egress_action:value("drop", translate("Drop"))
vpn_tunnel_egress_action:value("reject", translate("Reject"))
vpn_tunnel_egress_action.default = "drop"
vpn_tunnel_egress_action.rmempty = false
vpn_tunnel_egress_action:depends("vpn_tunnel_egress_enabled", "1")

local vpn_wan_egress_enabled = module:option(Flag, "vpn_wan_egress_enabled", translate("Block selected clients from direct physical-WAN egress"))
vpn_wan_egress_enabled.default = "0"
vpn_wan_egress_enabled.rmempty = false
vpn_wan_egress_enabled.description = translate("Disabled by default. Blocks all forwarded traffic entering the selected client group when it would leave through any device in the selected physical-WAN group. This can serve as a router-tunnel-only kill switch when client routes use a router-owned wg/tun interface: inner traffic through the tunnel is not matched, while direct client VPN endpoints, HTTPS proxies and DoH over TCP/443 routed to a listed physical WAN are blocked. Include every physical WAN/WWAN uplink that can carry client traffic, including failover links; an omitted uplink is not protected. Do not also enable the separate tunnel-egress block for overlapping client interfaces: that would block the tunnel path as well. This does not block same-bridge traffic or router-originated tunnel control traffic. The renderer refuses to apply this guard while software/hardware flow offload is enabled or an nftables flowtable is present; disable the external offload setting and re-validate before applying. Apply through the normal timed-confirmation transaction.")
local vpn_wan_client_group = add_group_selector(module, "vpn_wan_egress_client_group", translate("Client ingress interface group"))
vpn_wan_client_group.rmempty = true
vpn_wan_client_group:depends("vpn_wan_egress_enabled", "1")
vpn_wan_client_group.description = translate("The client-facing Linux devices/logical networks whose direct physical-WAN egress should be blocked.")
local vpn_wan_egress_group = add_group_selector(module, "vpn_wan_egress_wan_group", translate("Physical WAN / WWAN egress interface group"))
vpn_wan_egress_group.rmempty = true
vpn_wan_egress_group:depends("vpn_wan_egress_enabled", "1")
vpn_wan_egress_group.description = translate("Include every direct physical WAN/WWAN egress interface, including backup and failover uplinks. Do not include wg/tun/tailscale/ZeroTier tunnel interfaces. This group must be disjoint from the client group.")
local vpn_wan_egress_action = module:option(ListValue, "vpn_wan_egress_action", translate("Physical-WAN egress guard action"))
vpn_wan_egress_action:value("drop", translate("Drop"))
vpn_wan_egress_action:value("reject", translate("Reject"))
vpn_wan_egress_action.default = "drop"
vpn_wan_egress_action.rmempty = false
vpn_wan_egress_action:depends("vpn_wan_egress_enabled", "1")


local groups = m:section(TypedSection, "interface_group", translate("Reusable interface groups"))
groups.anonymous = false
groups.addremove = true
groups.template = "cbi/tblsection"
groups.description = translate("Groups are nftables ifname sets shared by Raw, Filter and NAT rules. Add static Linux device names, logical netifd networks, or both. Logical networks resolve to their current l3_device when you render, validate or apply. With the opt-in hotplug refresh above enabled, matching ifup/ifdown/ifupdate events re-resolve the group and transactionally refresh the confirmed suite-owned table. Down or unresolved links contribute no member. No polling daemon, fw4 reload or external WAN-manager mutation is performed.")
local group_name = groups:option(Value, "name", translate("Display name"))
group_name.rmempty = false
local group_enabled = groups:option(Flag, "enabled", translate("Enabled"))
group_enabled.default = "0"
group_enabled.rmempty = false
local group_members = groups:option(DynamicList, "member", translate("Linux device members"))
group_members.rmempty = true
function group_members.validate(self, value)
        local values = type(value) == "table" and value or { value }
        local seen = {}
        for _, member in ipairs(values) do
                if type(member) ~= "string" or member == "" or #member > 15 or not member:match("^[A-Za-z0-9_.:%-]+$") then
                        return nil, translate("Each member must be a valid Linux interface name of at most 15 characters.")
                end
                if seen[member] then
                        return nil, translate("Duplicate interface-group members are not allowed.")
                end
                seen[member] = true
        end
        return value
end

local network_names = {}
uci:foreach("network", "interface", function(section)
        network_names[section[".name"]] = true
end)
local logical_members = groups:option(DynamicList, "network", translate("Logical network members"))
for name in pairs(network_names) do logical_members:value(name, name) end
logical_members.rmempty = true
logical_members.description = translate("Choose /etc/config/network logical interface names such as wan, wan6, lte or wwan. The firewall renderer maps each active logical interface to netifd's current l3_device; physical lower links can remain separate static members.")
function logical_members.validate(self, value)
        local values = type(value) == "table" and value or { value }
        local seen = {}
        for _, network in ipairs(values) do
                if type(network) ~= "string" or network == "" or #network > 64 or not network:match("^[A-Za-z0-9_-]+$") then
                        return nil, translate("Each logical network must be a valid /etc/config/network interface section ID.")
                end
                if not network_names[network] then
                        return nil, translate("Choose a logical interface that exists in /etc/config/network.")
                end
                if seen[network] then return nil, translate("Duplicate logical network members are not allowed.") end
                seen[network] = true
        end
        return value
end

local mac_groups = m:section(TypedSection, "mac_group", translate("Trusted-device MAC groups"))
mac_groups.anonymous = false
mac_groups.addremove = true
mac_groups.template = "cbi/tblsection"
mac_groups.description = translate("Static MAC address sets can match routed client traffic in forward Filter rules only. MAC addresses are not identity proof; randomized/spoofed addresses and same-bridge switching are outside this policy.")
local mac_name = mac_groups:option(Value, "name", translate("Group name"))
mac_name.rmempty = false
local mac_enabled = mac_groups:option(Flag, "enabled", translate("Enabled"))
mac_enabled.default = "0"
mac_enabled.rmempty = false
local mac_members = mac_groups:option(DynamicList, "member", translate("Member MAC addresses"))
mac_members.rmempty = true
function mac_members.validate(self, value)
        local values = type(value) == "table" and value or { value }
        local seen = {}
        for _, address in ipairs(values) do
                if type(address) ~= "string" or not address:match("^[%x][%x]:[%x][%x]:[%x][%x]:[%x][%x]:[%x][%x]:[%x][%x]$") then
                        return nil, translate("Enter each MAC address as six two-digit hexadecimal octets.")
                end
                local normalized = address:lower()
                if seen[normalized] then return nil, translate("Duplicate MAC addresses are not allowed.") end
                seen[normalized] = true
        end
        return value
end

local wan_policies = m:section(TypedSection, "wan_input_policy", translate("WAN router-input protection"))
wan_policies.anonymous = false
wan_policies.addremove = true
wan_policies.template = "cbi/tblsection"
wan_policies.description = translate("Optional final input guard for explicitly selected WAN Linux-device groups. It is additive in the suite-owned inet table and does not edit fw4 WAN zones. Existing/related replies, essential IPv4/IPv6 ICMP errors, IPv6 neighbour discovery/MLD, and optional DHCP client replies are preserved. Explicit input accept rules above this guard exempt those packets from this suite-owned guard only; OpenWrt's later fw4 input chain may still reject them, so a matching fw4 zone/rule allowance can also be required. Keep a wired/LAN recovery path available and use timed confirmation when applying.")
local wan_policy_name = wan_policies:option(Value, "name", translate("Policy name"))
wan_policy_name.rmempty = false
local wan_policy_enabled = wan_policies:option(Flag, "enabled", translate("Enabled"))
wan_policy_enabled.default = "0"
wan_policy_enabled.rmempty = false
add_group_selector(wan_policies, "iif_group", translate("WAN input interface-group ID"))
local wan_dhcp4 = wan_policies:option(Flag, "allow_dhcp4", translate("Allow DHCPv4 client replies (UDP 67 to 68)"))
wan_dhcp4.default = "1"
wan_dhcp4.rmempty = false
local wan_dhcp6 = wan_policies:option(Flag, "allow_dhcp6", translate("Allow DHCPv6 client replies (UDP 547 to 546)"))
wan_dhcp6.default = "1"
wan_dhcp6.rmempty = false
local wan_ping4 = wan_policies:option(Flag, "allow_ping4", translate("Allow inbound IPv4 ping"))
wan_ping4.default = "0"
wan_ping4.rmempty = false
local wan_ping6 = wan_policies:option(Flag, "allow_ping6", translate("Allow inbound IPv6 ping"))
wan_ping6.default = "0"
wan_ping6.rmempty = false
local wan_action = wan_policies:option(ListValue, "action", translate("Final WAN input action"))
wan_action:value("drop", translate("Drop"))
wan_action:value("reject", translate("Reject"))
wan_action.default = "drop"
local wan_log = wan_policies:option(Flag, "log", translate("Rate-limited log before final action"))
wan_log.default = "0"
wan_log.rmempty = false
local wan_rate = wan_policies:option(Value, "log_rate", translate("Log rate per second"))
wan_rate.datatype = "uinteger"
wan_rate.default = "5"
wan_rate:depends("log", "1")
local wan_burst = wan_policies:option(Value, "log_burst", translate("Log burst"))
wan_burst.datatype = "uinteger"
wan_burst.default = "10"
wan_burst:depends("log", "1")

local timeout = module:option(Value, "confirm_timeout", translate("Confirmation timeout (seconds)"))
timeout.datatype = "uinteger"
timeout.default = "90"
timeout.rmempty = false
function timeout.validate(self, value)
        local n = tonumber(value)
        if not n or n ~= math.floor(n) or n < 30 or n > 600 then
                return nil, translate("Use a whole number between 30 and 600 seconds.")
        end
        return value
end

local raw_rules = m:section(TypedSection, "raw_rule", translate("Raw-priority rules"))
raw_rules.anonymous = false
raw_rules.addremove = true
raw_rules.template = "cbi/tblsection"
raw_rules.description = translate("Uses nftables raw priority (-300) on the selected hook. Prerouting and router output run before conntrack; input, forward and postrouting run after conntrack has attached state. Conntrack-state selectors are intentionally unavailable in this rule family. IPv4/IPv6 addresses, family-matched address lists and ICMP type/code matches are supported.")
local raw_name = raw_rules:option(Value, "name", translate("Name"))
raw_name.rmempty = false
local raw_enabled = raw_rules:option(Flag, "enabled", translate("Enabled"))
raw_enabled.default = "0"
raw_enabled.rmempty = false
add_rule_order(raw_rules)
local raw_chain = raw_rules:option(ListValue, "chain", translate("Hook"))
raw_chain:value("prerouting", "Prerouting (before conntrack; input device only)")
raw_chain:value("input", "Input (local destination; input device only)")
raw_chain:value("forward", "Forward (routed transit; input and output devices)")
raw_chain:value("output", "Router output (before conntrack; output device only)")
raw_chain:value("postrouting", "Postrouting (after routing; input and output devices)")
raw_chain.default = "prerouting"
local raw_family = raw_rules:option(ListValue, "family", translate("Address family"))
raw_family:value("ipv4", "IPv4")
raw_family:value("ipv6", "IPv6")
raw_family.default = "ipv4"
local raw_iif = raw_rules:option(Value, "iifname", translate("Input device"))
raw_iif.rmempty = true
local raw_oif = raw_rules:option(Value, "oifname", translate("Output device"))
raw_oif.rmempty = true
add_group_selector(raw_rules, "iif_group", translate("Input interface-group ID (prerouting/input/forward/postrouting)"))
add_group_selector(raw_rules, "oif_group", translate("Output interface-group ID (forward/output/postrouting)"))
local raw_src = raw_rules:option(Value, "src_addr", translate("Source IPv4 / IPv6 address or prefix"))
raw_src.placeholder = "192.0.2.0/24 or 2001:db8::/32"
raw_src.rmempty = true
local raw_dst = raw_rules:option(Value, "dst_addr", translate("Destination IPv4 / IPv6 address or prefix"))
raw_dst.placeholder = "198.51.100.10 or 2001:db8::10"
raw_dst.rmempty = true
local raw_src_list = raw_rules:option(Value, "src_list", translate("Source address-list ID"))
raw_src_list.rmempty = true
local raw_dst_list = raw_rules:option(Value, "dst_list", translate("Destination address-list ID"))
raw_dst_list.rmempty = true
local raw_proto = raw_rules:option(ListValue, "protocol", translate("Protocol"))
raw_proto:value("all", translate("All"))
raw_proto:value("tcp", "TCP")
raw_proto:value("udp", "UDP")
raw_proto:value("icmp", "ICMPv4")
raw_proto:value("icmpv6", "ICMPv6")
raw_proto.default = "all"
local raw_icmp_type = raw_rules:option(Value, "icmp_type", translate("ICMP type (0-255)"))
raw_icmp_type.datatype = "uinteger"
raw_icmp_type.rmempty = true
raw_icmp_type.description = translate("Optional numeric type; interpreted as ICMPv4 or ICMPv6 according to the address family and protocol.")
function raw_icmp_type.validate(self, value)
        if value == nil or value == "" then return value end
        local n = tonumber(value)
        if not n or n ~= math.floor(n) or n < 0 or n > 255 then
                return nil, translate("ICMP type must be a whole number from 0 to 255.")
        end
        return value
end
local raw_icmp_code = raw_rules:option(Value, "icmp_code", translate("ICMP code (0-255)"))
raw_icmp_code.datatype = "uinteger"
raw_icmp_code.rmempty = true
function raw_icmp_code.validate(self, value)
        if value == nil or value == "" then return value end
        local n = tonumber(value)
        if not n or n ~= math.floor(n) or n < 0 or n > 255 then
                return nil, translate("ICMP code must be a whole number from 0 to 255.")
        end
        return value
end
local raw_sport = raw_rules:option(Value, "sport", translate("Source port / range"))
raw_sport.rmempty = true
local raw_dport = raw_rules:option(Value, "dport", translate("Destination port / range"))
raw_dport.rmempty = true
local raw_action = raw_rules:option(ListValue, "action", translate("Action"))
raw_action:value("accept", translate("Accept"))
raw_action:value("drop", translate("Drop"))
raw_action.default = "drop"
local raw_log = raw_rules:option(Flag, "log", translate("Rate-limited log"))
raw_log.default = "0"
local raw_rate = raw_rules:option(Value, "log_rate", translate("Log rate / second"))
raw_rate.datatype = "uinteger"
raw_rate.default = "5"
local raw_burst = raw_rules:option(Value, "log_burst", translate("Log burst"))
raw_burst.datatype = "uinteger"
raw_burst.default = "10"

local ttl_rules = m:section(TypedSection, "ttl_rule", translate("TTL / IPv6 Hop Limit rewriting"))
ttl_rules.anonymous = false
ttl_rules.addremove = true
ttl_rules.template = "cbi/tblsection"
ttl_rules.description = translate("Optional per-interface packet rewriting at nftables mangle priority (-150). IPv4 rules set the IP TTL; IPv6 rules set the Hop Limit. Values must be 1-255. Select the interface/direction and address family carefully. Rules are disabled by default and use the same explicit validate/apply/confirmation/rollback workflow as other firewall rules.")
local ttl_name = ttl_rules:option(Value, "name", translate("Name"))
ttl_name.rmempty = false
local ttl_enabled = ttl_rules:option(Flag, "enabled", translate("Enabled"))
ttl_enabled.default = "0"
ttl_enabled.rmempty = false
add_rule_order(ttl_rules)
local ttl_chain = ttl_rules:option(ListValue, "chain", translate("Hook"))
ttl_chain:value("prerouting", "Prerouting (input device only)")
ttl_chain:value("input", "Input (input device only)")
ttl_chain:value("forward", "Forward (input and output devices)")
ttl_chain:value("output", "Router output (output device only)")
ttl_chain:value("postrouting", "Postrouting (input and output devices)")
ttl_chain.default = "forward"
local ttl_family = ttl_rules:option(ListValue, "family", translate("Address family / field"))
ttl_family:value("ipv4", "IPv4 TTL")
ttl_family:value("ipv6", "IPv6 Hop Limit")
ttl_family.default = "ipv4"
local ttl_iif = ttl_rules:option(Value, "iifname", translate("Input device"))
ttl_iif.placeholder = "br-lan"
ttl_iif.rmempty = true
local ttl_oif = ttl_rules:option(Value, "oifname", translate("Output device"))
ttl_oif.placeholder = "eth0.2"
ttl_oif.rmempty = true
add_group_selector(ttl_rules, "iif_group", translate("Input interface-group ID"))
add_group_selector(ttl_rules, "oif_group", translate("Output interface-group ID"))
local ttl_src = ttl_rules:option(Value, "src_addr", translate("Source IPv4 / IPv6 address or prefix"))
ttl_src.placeholder = "192.0.2.0/24 or 2001:db8::/32"
ttl_src.rmempty = true
local ttl_dst = ttl_rules:option(Value, "dst_addr", translate("Destination IPv4 / IPv6 address or prefix"))
ttl_dst.placeholder = "198.51.100.0/24 or 2001:db8::/32"
ttl_dst.rmempty = true
local ttl_src_list = ttl_rules:option(Value, "src_list", translate("Source address-list ID"))
ttl_src_list.rmempty = true
local ttl_dst_list = ttl_rules:option(Value, "dst_list", translate("Destination address-list ID"))
ttl_dst_list.rmempty = true
local ttl_proto = ttl_rules:option(ListValue, "protocol", translate("Protocol"))
ttl_proto:value("all", translate("All"))
ttl_proto:value("tcp", "TCP")
ttl_proto:value("udp", "UDP")
ttl_proto:value("icmp", "ICMPv4")
ttl_proto:value("icmpv6", "ICMPv6")
ttl_proto.default = "all"
local ttl_sport = ttl_rules:option(Value, "sport", translate("Source port / range"))
ttl_sport.rmempty = true
local ttl_dport = ttl_rules:option(Value, "dport", translate("Destination port / range"))
ttl_dport.rmempty = true
local ttl_value = ttl_rules:option(Value, "value", translate("New TTL / Hop Limit (1-255)"))
ttl_value.datatype = "uinteger"
ttl_value.default = "64"
ttl_value.rmempty = false
function ttl_value.validate(self, value)
        local n = tonumber(value)
        if not n or n ~= math.floor(n) or n < 1 or n > 255 then
                return nil, translate("Use a whole number from 1 to 255; zero is not valid.")
        end
        return value
end

local mangle_rules = m:section(TypedSection, "mangle_rule", translate("DSCP / TCP MSS mangle rules"))
mangle_rules.anonymous = false
mangle_rules.addremove = true
mangle_rules.template = "cbi/tblsection"
mangle_rules.description = translate("Optional per-interface or per-client DSCP marking and TCP SYN MSS ceiling at mangle + 1 priority. DSCP is 0-63. The MSS ceiling is 536-65535 and only lowers TCP SYN packets whose existing advertised MSS is above that value; smaller MSS values are not increased. Forward-only client MAC selectors can tag a device or enabled MAC group for CAKE diffserv classification when SQM is configured accordingly. These controls do not create queues or enable SQM. Rules are disabled by default and use the same validation, timed confirmation and rollback workflow.")
local mangle_name = mangle_rules:option(Value, "name", translate("Name"))
mangle_name.rmempty = false
local mangle_enabled = mangle_rules:option(Flag, "enabled", translate("Enabled"))
mangle_enabled.default = "0"
mangle_enabled.rmempty = false
add_rule_order(mangle_rules)
local mangle_action = mangle_rules:option(ListValue, "action", translate("Action"))
mangle_action:value("set_dscp", translate("Set DSCP"))
mangle_action:value("clamp_mss", translate("Set TCP SYN MSS ceiling"))
mangle_action.default = "set_dscp"
local mangle_chain = mangle_rules:option(ListValue, "chain", translate("Hook"))
mangle_chain:value("prerouting", "Prerouting")
mangle_chain:value("input", "Input")
mangle_chain:value("forward", "Forward")
mangle_chain:value("output", "Router output")
mangle_chain:value("postrouting", "Postrouting")
mangle_chain.default = "postrouting"
local mangle_family = mangle_rules:option(ListValue, "family", translate("Address family"))
mangle_family:value("ipv4", "IPv4")
mangle_family:value("ipv6", "IPv6")
mangle_family.default = "ipv4"
local mangle_iif = mangle_rules:option(Value, "iifname", translate("Input device"))
mangle_iif.placeholder = "br-lan"
mangle_iif.rmempty = true
local mangle_oif = mangle_rules:option(Value, "oifname", translate("Output device"))
mangle_oif.placeholder = "eth0.2"
mangle_oif.rmempty = true
add_group_selector(mangle_rules, "iif_group", translate("Input interface-group ID"))
add_group_selector(mangle_rules, "oif_group", translate("Output interface-group ID"))
local mangle_src_mac = mangle_rules:option(Value, "src_mac", translate("Client source MAC (forward DSCP only)"))
mangle_src_mac.rmempty = true
mangle_src_mac:depends("chain", "forward")
mangle_src_mac:depends("action", "set_dscp")
function mangle_src_mac.validate(self, value)
        if value == nil or value == "" then return value end
        if not value:match("^[%x][%x]:[%x][%x]:[%x][%x]:[%x][%x]:[%x][%x]:[%x][%x]$") then
                return nil, translate("Enter a MAC address as six two-digit hexadecimal octets.")
        end
        return value:lower()
end
local mangle_src_mac_group = mangle_rules:option(Value, "src_mac_group", translate("Client MAC group (forward DSCP only)"))
mangle_src_mac_group.rmempty = true
mangle_src_mac_group:depends("chain", "forward")
mangle_src_mac_group:depends("action", "set_dscp")
function mangle_src_mac_group.validate(self, value)
        if value == nil or value == "" then return value end
        if #value > 31 or not value:match("^[A-Za-z_][A-Za-z0-9_]*$") then
                return nil, translate("Use a MAC-group section ID containing only letters, digits and underscores.")
        end
        return value
end
local mangle_src = mangle_rules:option(Value, "src_addr", translate("Source IPv4 / IPv6 address or prefix"))
mangle_src.placeholder = "192.0.2.0/24 or 2001:db8::/32"
mangle_src.rmempty = true
local mangle_dst = mangle_rules:option(Value, "dst_addr", translate("Destination IPv4 / IPv6 address or prefix"))
mangle_dst.placeholder = "198.51.100.0/24 or 2001:db8::/32"
mangle_dst.rmempty = true
local mangle_src_list = mangle_rules:option(Value, "src_list", translate("Source address-list ID"))
mangle_src_list.rmempty = true
local mangle_dst_list = mangle_rules:option(Value, "dst_list", translate("Destination address-list ID"))
mangle_dst_list.rmempty = true
local mangle_proto = mangle_rules:option(ListValue, "protocol", translate("Protocol"))
mangle_proto:value("all", translate("All"))
mangle_proto:value("tcp", "TCP")
mangle_proto:value("udp", "UDP")
mangle_proto:value("icmp", "ICMPv4")
mangle_proto:value("icmpv6", "ICMPv6")
mangle_proto.default = "all"
local mangle_sport = mangle_rules:option(Value, "sport", translate("Source port / range"))
mangle_sport.rmempty = true
local mangle_dport = mangle_rules:option(Value, "dport", translate("Destination port / range"))
mangle_dport.rmempty = true
local mangle_value = mangle_rules:option(Value, "value", translate("DSCP (0-63) or TCP MSS ceiling (536-65535)"))
mangle_value.datatype = "uinteger"
mangle_value.default = "46"
mangle_value.rmempty = false
function mangle_value.validate(self, value, section)
        local n = tonumber(value)
        if not n or n ~= math.floor(n) then
                return nil, translate("Enter a whole number.")
        end
        local action = m.uci:get("stealth-suite", section, "action") or "set_dscp"
        if action == "set_dscp" and (n < 0 or n > 63) then
                return nil, translate("DSCP must be between 0 and 63.")
        elseif action == "clamp_mss" and (n < 536 or n > 65535) then
                return nil, translate("TCP MSS ceiling must be between 536 and 65535.")
        end
        return value
end

local rate_limit_rules = m:section(TypedSection, "rate_limit_rule", translate("Routed per-host rate policers"))
rate_limit_rules.anonymous = false
rate_limit_rules.addremove = true
rate_limit_rules.template = "cbi/tblsection"
rate_limit_rules.description = translate("Optional per-host byte-rate policing for routed forwarded traffic only. Each enabled rule matches one exact IPv4 /32 or IPv6 /128 client address and one interface group. Upload can additionally match one source MAC or enabled static MAC group; download uses the exact destination IP because the final client Ethernet destination is not reliably available at the inet forward hook. MAC addresses can be spoofed or randomized and are not authenticated device identity. Packets above the configured rate are dropped after a byte-token-bucket burst. This is policing, not smooth shaping or fair sharing; use SQM/CAKE for shaping. It does not isolate same-bridge clients or follow a client's address changes. Rules are disabled by default and use the timed firewall transaction.")
local rate_limit_name = rate_limit_rules:option(Value, "name", translate("Client / rule name"))
rate_limit_name.rmempty = false
local rate_limit_enabled = rate_limit_rules:option(Flag, "enabled", translate("Enabled"))
rate_limit_enabled.default = "0"
rate_limit_enabled.rmempty = false
add_rule_order(rate_limit_rules)
local rate_limit_family = rate_limit_rules:option(ListValue, "family", translate("Address family"))
rate_limit_family:value("ipv4", "IPv4")
rate_limit_family:value("ipv6", "IPv6")
rate_limit_family.default = "ipv4"
rate_limit_family.rmempty = false
local rate_limit_direction = rate_limit_rules:option(ListValue, "direction", translate("Traffic direction"))
rate_limit_direction:value("upload", translate("Upload (client to WAN)"))
rate_limit_direction:value("download", translate("Download (WAN to client)"))
rate_limit_direction.default = "upload"
rate_limit_direction.rmempty = false
local rate_limit_address = rate_limit_rules:option(Value, "address", translate("Exact client IP address"))
rate_limit_address.placeholder = "192.0.2.10 or 2001:db8::10"
rate_limit_address.rmempty = false
rate_limit_address.description = translate("One host only: IPv4 address or /32, or IPv6 address or /128. Subnets and address lists are rejected so each rule has one independent token bucket.")
local rate_limit_group = add_group_selector(rate_limit_rules, "interface_group", translate("Client-facing interface group"))
rate_limit_group.rmempty = false
local rate_limit_mac = rate_limit_rules:option(Value, "client_mac", translate("Client source MAC (upload only)"))
rate_limit_mac.rmempty = true
rate_limit_mac:depends("direction", "upload")
rate_limit_mac.placeholder = "02:00:00:00:00:10"
function rate_limit_mac.validate(self, value)
        if value == nil or value == "" then return value end
        if not value:match("^[%x][%x]:[%x][%x]:[%x][%x]:[%x][%x]:[%x][%x]:[%x][%x]$") then
                return nil, translate("Enter six two-digit hexadecimal MAC octets.")
        end
        return value:lower()
end
local rate_limit_mac_group = rate_limit_rules:option(ListValue, "client_mac_group", translate("Client MAC group (upload only)"))
rate_limit_mac_group:value("", translate("None"))
uci:foreach("stealth-suite", "mac_group", function(group)
        local section_id = group[".name"]
        if group.enabled == "1" and type(section_id) == "string"
                and #section_id <= 31 and section_id:match("^[A-Za-z_][A-Za-z0-9_]*$") then
                local label = type(group.name) == "string" and group.name ~= "" and group.name or section_id
                rate_limit_mac_group:value(section_id, label)
        end
end)
rate_limit_mac_group.rmempty = true
rate_limit_mac_group:depends("direction", "upload")
rate_limit_mac_group.description = translate("Choose an enabled static MAC group. Do not combine this with Client source MAC. MAC groups are static match lists, not authenticated identities.")
local rate_limit_rate = rate_limit_rules:option(Value, "rate_kbit", translate("Maximum byte rate (kbit/s)"))
rate_limit_rate.datatype = "uinteger"
rate_limit_rate.default = "10000"
rate_limit_rate.rmempty = false
function rate_limit_rate.validate(self, value)
        local n = tonumber(value)
        if not n or n ~= math.floor(n) or n < 1 or n > 1000000 then
                return nil, translate("Use a whole number from 1 to 1000000 kbit/s.")
        end
        return value
end
local rate_limit_burst = rate_limit_rules:option(Value, "burst_kbyte", translate("Initial burst allowance (kbytes)"))
rate_limit_burst.datatype = "uinteger"
rate_limit_burst.default = "256"
rate_limit_burst.rmempty = false
function rate_limit_burst.validate(self, value)
        local n = tonumber(value)
        if not n or n ~= math.floor(n) or n < 4 or n > 65536 then
                return nil, translate("Use a whole number from 4 to 65536 kbytes.")
        end
        return value
end

local portal_exceptions = m:section(TypedSection, "portal_input_exception", translate("Captive-portal router-service exceptions"))
portal_exceptions.anonymous = false
portal_exceptions.addremove = true
portal_exceptions.template = "cbi/tblsection"
portal_exceptions.description = translate("Optional, disabled-by-default input accepts for a router-local captive-portal service. Each entry is restricted to one enabled client interface group, an address family, a transport and a destination port/range. Add separate entries for separate listeners. This only exempts matching packets from the Stealth Suite input guard; later fw4 rules may still reject them, and this does not change OpenNDS, DNS, forwarding or internet-access policy.")
local portal_name = portal_exceptions:option(Value, "name", translate("Service name"))
portal_name.rmempty = false
local portal_enabled = portal_exceptions:option(Flag, "enabled", translate("Enabled"))
portal_enabled.default = "0"
portal_enabled.rmempty = false
add_group_selector(portal_exceptions, "iif_group", translate("Client ingress interface-group ID"))
local portal_family = portal_exceptions:option(ListValue, "family", translate("Address family"))
portal_family:value("any", translate("IPv4 + IPv6"))
portal_family:value("ipv4", "IPv4")
portal_family:value("ipv6", "IPv6")
portal_family.default = "any"
portal_family.rmempty = false
local portal_protocol = portal_exceptions:option(ListValue, "protocol", translate("Transport"))
portal_protocol:value("tcp", "TCP")
portal_protocol:value("udp", "UDP")
portal_protocol:value("tcp_udp", translate("TCP + UDP"))
portal_protocol.default = "tcp"
portal_protocol.rmempty = false
local portal_port = portal_exceptions:option(Value, "dport", translate("Listener destination port / range"))
portal_port.rmempty = false
portal_port.description = translate("Use the port on which the router-local portal service actually listens; this does not create or start a service.")
function portal_port.validate(self, value)
        if type(value) ~= "string" or not value:match("^%d+%-?%d*$") then
                return nil, translate("Enter one port or an inclusive range, for example 7891 or 8000-8010.")
        end
        local first, last = value:match("^(%d+)%-(%d+)$")
        local port = tonumber(value)
        if first then
                first, last = tonumber(first), tonumber(last)
                if first < 1 or last > 65535 or first > last then
                        return nil, translate("Port ranges must be ordered and stay within 1-65535.")
                end
        elseif not port or port < 1 or port > 65535 then
                return nil, translate("Ports must be between 1 and 65535.")
        end
        return value
end

local rules = m:section(TypedSection, "filter_rule", translate("Filter rules"))
rules.anonymous = false
rules.addremove = true
rules.description = translate("Prerouting, input, forward, output and postrouting hooks are available. Prerouting is before routing (so output-device matches are unavailable); postrouting is after routing but before source NAT, and supports accept/drop only. Interface fields refer to live Linux device names, not logical UCI network names. IPv4/IPv6 selectors, family-matched address lists and ICMP/ICMPv6 type/code matches are supported. Source-MAC selectors are limited to forward rules. Rule order is configurable within each hook: lower order values run first, with UCI section order breaking ties. This does not change nftables base-chain hook priority.")
rules.template = "cbi/tblsection"
local rname = rules:option(Value, "name", translate("Name"))
rname.rmempty = false
local renabled = rules:option(Flag, "enabled", translate("Enabled"))
renabled.default = "0"
renabled.rmempty = false
add_rule_order(rules)
local chain = rules:option(ListValue, "chain", translate("Hook"))
chain:value("prerouting", "Prerouting (after destination NAT)")
chain:value("input", "Input")
chain:value("forward", "Forward")
chain:value("output", "Output")
chain:value("postrouting", "Postrouting (before source NAT; accept/drop only)")
chain.default = "forward"
local family = rules:option(ListValue, "family", translate("Address family"))
family:value("ipv4", "IPv4")
family:value("ipv6", "IPv6")
family.default = "ipv4"
local iif = rules:option(Value, "iifname", translate("Input device"))
iif.placeholder = "br-guest"
iif.rmempty = true
local oif = rules:option(Value, "oifname", translate("Output device"))
oif.placeholder = "eth0.2"
oif.rmempty = true
add_group_selector(rules, "iif_group", translate("Input interface-group ID"))
add_group_selector(rules, "oif_group", translate("Output interface-group ID"))
local source_mac = rules:option(Value, "src_mac", translate("Source MAC (forward only)"))
source_mac.rmempty = true
source_mac:depends("chain", "forward")
function source_mac.validate(self, value)
        if value == nil or value == "" then return value end
        if not value:match("^[%x][%x]:[%x][%x]:[%x][%x]:[%x][%x]:[%x][%x]:[%x][%x]$") then
                return nil, translate("Enter a MAC address as six two-digit hexadecimal octets.")
        end
        return value:lower()
end
local source_mac_group = rules:option(Value, "src_mac_group", translate("Source MAC group ID (forward only)"))
source_mac_group.rmempty = true
source_mac_group:depends("chain", "forward")
function source_mac_group.validate(self, value)
        if value == nil or value == "" then return value end
        if #value > 31 or not value:match("^[A-Za-z_][A-Za-z0-9_]*$") then
                return nil, translate("Use a MAC-group section ID containing only letters, digits and underscores.")
        end
        return value
end
local src = rules:option(Value, "src_addr", translate("Source IPv4 / IPv6 address or prefix"))
src.placeholder = "192.0.2.0/24 or 2001:db8::/32"
src.rmempty = true
local dst = rules:option(Value, "dst_addr", translate("Destination IPv4 / IPv6 address or prefix"))
dst.placeholder = "198.51.100.10 or 2001:db8::10"
dst.rmempty = true
local srcset = rules:option(Value, "src_list", translate("Source address-list ID"))
srcset.rmempty = true
local dstset = rules:option(Value, "dst_list", translate("Destination address-list ID"))
dstset.rmempty = true
local proto = rules:option(ListValue, "protocol", translate("Protocol"))
proto:value("all", translate("All"))
proto:value("tcp", "TCP")
proto:value("udp", "UDP")
proto:value("icmp", "ICMPv4")
proto:value("icmpv6", "ICMPv6")
proto.default = "all"
local icmp_type = rules:option(Value, "icmp_type", translate("ICMP type (0-255)"))
icmp_type.datatype = "uinteger"
icmp_type.rmempty = true
icmp_type.description = translate("Optional numeric type; interpreted as ICMPv4 or ICMPv6 according to the address family and protocol.")
function icmp_type.validate(self, value)
        if value == nil or value == "" then return value end
        local n = tonumber(value)
        if not n or n ~= math.floor(n) or n < 0 or n > 255 then
                return nil, translate("ICMP type must be a whole number from 0 to 255.")
        end
        return value
end
local icmp_code = rules:option(Value, "icmp_code", translate("ICMP code (0-255)"))
icmp_code.datatype = "uinteger"
icmp_code.rmempty = true
function icmp_code.validate(self, value)
        if value == nil or value == "" then return value end
        local n = tonumber(value)
        if not n or n ~= math.floor(n) or n < 0 or n > 255 then
                return nil, translate("ICMP code must be a whole number from 0 to 255.")
        end
        return value
end
local sport = rules:option(Value, "sport", translate("Source port / range"))
sport.rmempty = true
local dport = rules:option(Value, "dport", translate("Destination port / range"))
dport.rmempty = true
local ctstate = rules:option(Value, "ct_state", translate("Connection states"))
ctstate.placeholder = "new,established,related"
ctstate.rmempty = true
local action = rules:option(ListValue, "action", translate("Action"))
action:value("accept", translate("Accept"))
action:value("drop", translate("Drop"))
action:value("reject", translate("Reject"))
action.default = "drop"
local log = rules:option(Flag, "log", translate("Rate-limited log"))
log.default = "0"
local rate = rules:option(Value, "log_rate", translate("Log rate / second"))
rate.datatype = "uinteger"
rate.default = "5"
local burst = rules:option(Value, "log_burst", translate("Log burst"))
burst.datatype = "uinteger"
burst.default = "10"

local lists = m:section(TypedSection, "address_list", translate("Reusable IPv4 / IPv6 address lists"))
lists.anonymous = false
lists.addremove = true
lists.template = "cbi/tblsection"
local lname = lists:option(Value, "name", translate("Display name"))
lname.rmempty = false
local lfamily = lists:option(ListValue, "family", translate("Family"))
lfamily:value("ipv4", "IPv4")
lfamily:value("ipv6", "IPv6")
lfamily.default = "ipv4"
local lenabled = lists:option(Flag, "enabled", translate("Enabled"))
lenabled.default = "0"
lenabled.rmempty = false

local entries = m:section(TypedSection, "address_entry", translate("Address-list entries"))
entries.anonymous = false
entries.addremove = true
entries.template = "cbi/tblsection"
local listid = entries:option(Value, "list", translate("Address-list section ID"))
listid.rmempty = false
local address = entries:option(Value, "address", translate("IPv4 / IPv6 address or prefix"))
address.placeholder = "203.0.113.0/24 or 2001:db8::/32"
address.rmempty = false
local entryenabled = entries:option(Flag, "enabled", translate("Enabled"))
entryenabled.default = "0"
entryenabled.rmempty = false

local nat = m:section(TypedSection, "masquerade_rule", translate("Source NAT / masquerading"))
nat.anonymous = false
nat.addremove = true
nat.template = "cbi/tblsection"
nat.description = translate("IPv4 or IPv6 masquerading supports either an output device or an enabled output interface group, with optional input device/group and family-matched source address/list selectors. IPv6 NAT is optional and depends on kernel nftables NAT support.")
local nname = nat:option(Value, "name", translate("Name"))
nname.rmempty = false
local nenabled = nat:option(Flag, "enabled", translate("Enabled"))
nenabled.default = "0"
nenabled.rmempty = false
add_rule_order(nat)
local masq_family = nat:option(ListValue, "family", translate("Address family"))
masq_family:value("ipv4", "IPv4")
masq_family:value("ipv6", "IPv6")
masq_family.default = "ipv4"
masq_family.rmempty = true
local niif = nat:option(Value, "iifname", translate("Input device (optional)"))
niif.rmempty = true
local noif = nat:option(Value, "oifname", translate("Output device"))
noif.rmempty = true
add_group_selector(nat, "iif_group", translate("Input interface-group ID (optional)"))
add_group_selector(nat, "oif_group", translate("Output interface-group ID"))
local nsrc = nat:option(Value, "src_addr", translate("Source IPv4 / IPv6 address or prefix"))
nsrc.rmempty = true
local nset = nat:option(Value, "src_list", translate("Source address-list ID"))
nset.rmempty = true

local nat_rules = m:section(TypedSection, "nat_rule", translate("IPv4 destination NAT, static source NAT and redirect"))
nat_rules.anonymous = false
nat_rules.addremove = true
nat_rules.template = "cbi/tblsection"
nat_rules.description = translate("IPv4/IPv6 DNAT and redirect are input-device/group scoped in prerouting; static SNAT is output-device/group scoped in postrouting. IPv6 target literals require compatible kernel nftables NAT support.")
local nat_name = nat_rules:option(Value, "name", translate("Name"))
nat_name.rmempty = false
local nat_enabled = nat_rules:option(Flag, "enabled", translate("Enabled"))
nat_enabled.default = "0"
nat_enabled.rmempty = false
add_rule_order(nat_rules)
local nat_family = nat_rules:option(ListValue, "family", translate("Family"))
nat_family:value("ipv4", "IPv4")
nat_family:value("ipv6", "IPv6")
nat_family.default = "ipv4"
local nat_action = nat_rules:option(ListValue, "action", translate("Action"))
nat_action:value("dnat", "Destination NAT")
nat_action:value("snat", "Static source NAT")
nat_action:value("redirect", "Redirect to local port")
nat_action.default = "dnat"
local nat_iif = nat_rules:option(Value, "iifname", translate("Input device (DNAT / redirect)"))
nat_iif.rmempty = true
local nat_oif = nat_rules:option(Value, "oifname", translate("Output device (SNAT)"))
nat_oif.rmempty = true
add_group_selector(nat_rules, "iif_group", translate("Input interface-group ID (DNAT / redirect)"))
add_group_selector(nat_rules, "oif_group", translate("Output interface-group ID (SNAT)"))
local nat_src = nat_rules:option(Value, "src_addr", translate("Source IPv4 / prefix"))
nat_src.rmempty = true
local nat_dst = nat_rules:option(Value, "dst_addr", translate("Destination IPv4 / prefix"))
nat_dst.rmempty = true
local nat_src_list = nat_rules:option(Value, "src_list", translate("Source address-list ID"))
nat_src_list.rmempty = true
local nat_dst_list = nat_rules:option(Value, "dst_list", translate("Destination address-list ID"))
nat_dst_list.rmempty = true
local nat_proto = nat_rules:option(ListValue, "protocol", translate("Protocol"))
nat_proto:value("all", translate("All"))
nat_proto:value("tcp", "TCP")
nat_proto:value("udp", "UDP")
nat_proto:value("tcp_udp", translate("TCP + UDP"))
nat_proto:value("icmp", "ICMPv4")
nat_proto:value("icmpv6", "ICMPv6")
nat_proto.default = "all"
nat_proto.description = translate("For redirect rules choose TCP, UDP or TCP + UDP. The combined option matches the same destination port on both transports (useful for complete ordinary DNS redirection).")
local nat_sport = nat_rules:option(Value, "sport", translate("Source port / range"))
nat_sport.rmempty = true
local nat_dport = nat_rules:option(Value, "dport", translate("Destination port / range"))
nat_dport.rmempty = true
local nat_to_addr = nat_rules:option(Value, "to_addr", translate("Target IPv4 address (DNAT / SNAT)"))
nat_to_addr.rmempty = true
local nat_to_port = nat_rules:option(Value, "to_port", translate("Target port (optional)"))
nat_to_port.datatype = "port"
nat_to_port.rmempty = true

local function operation(name, label, style)
        local b = m:section(SimpleSection)
        local button = b:option(Button, "_" .. name, label)
        button.inputtitle = label
        button.inputstyle = style or "apply"
        button.write = function(self)
                local cmd = "/usr/sbin/stealth-suite firewall " .. name .. " >" .. util.shellquote(log_path) .. " 2>&1"
                local rc = sys.call(cmd)
                self.description = (rc == 0) and translate("Operation completed; inspect the backend output below.") or translate("Operation failed; inspect the backend output below.")
        end
        return button
end

operation("validate", translate("Validate only (no rule changes)"), "action")
operation("apply", translate("Apply with timed rollback"), "apply")
operation("confirm", translate("Confirm pending policy"), "apply")
operation("rollback", translate("Rollback pending policy"), "reset")
operation("disable", translate("Disable module and remove owned firewall table"), "reset")

local function wan_zone_operation(name, label, style)
        local b = m:section(SimpleSection)
        local button = b:option(Button, "_wan_zone_" .. name, label)
        button.inputtitle = label
        button.inputstyle = style or "apply"
        button.write = function(self)
                local cmd = "/usr/sbin/stealth-suite wan-zone " .. name .. " >" .. util.shellquote(log_path) .. " 2>&1"
                local rc = sys.call(cmd)
                self.description = (rc == 0) and translate("Operation completed; inspect the backend output below.") or translate("Operation failed; inspect the backend output below.")
        end
        return button
end

wan_zone_operation("validate", translate("Validate fw4 zone policy (no change)"), "action")
wan_zone_operation("apply", translate("Apply fw4 zone policy with timed rollback"), "apply")
wan_zone_operation("confirm", translate("Confirm fw4 zone policy"), "apply")
wan_zone_operation("rollback", translate("Roll back pending fw4 zone policy"), "reset")
wan_zone_operation("restore", translate("Restore previously confirmed fw4 zone policy"), "reset")

local counters = m:section(SimpleSection)
counters.title = translate("Live packet and byte counters")
counters.description = (sys.exec("/usr/sbin/stealth-suite firewall counters 2>&1") or translate("Live counters are unavailable.")) ..
        "\n\n" .. translate("Counters are read-only aggregate totals for each nftables rule. A per-client DSCP rule has its own counter; shared rules aggregate all matching clients. Values reset when the rule is recreated. This page does not poll or reset counters.")

local output = m:section(SimpleSection)
output.title = translate("Runtime ownership and transaction status")
output.description = (sys.exec("/usr/sbin/stealth-suite firewall status 2>&1") or "") .. "\n\n" .. (sys.exec("/usr/sbin/stealth-suite wan-zone status 2>&1") or "") .. "\n\n" .. (sys.exec("cat " .. util.shellquote(log_path) .. " 2>/dev/null") or "")

return m
