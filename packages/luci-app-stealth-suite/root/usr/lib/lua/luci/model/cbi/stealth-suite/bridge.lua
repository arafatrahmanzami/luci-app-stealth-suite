local fs = require "nixio.fs"
local sys = require "luci.sys"

local m = Map("stealth-suite", translate("Bridge & VLAN Filtering"),
        translate("Separate nftables bridge-family filtering for same-bridge traffic. This uses bridge stealth_suite_bridge, never inet fw4 or inet stealth_suite."))

local intro = m:section(SimpleSection)
intro.title = translate("Bridge firewall status and safety")
intro.description = translate("Bridge rules can filter early ingress, input to the router, inter-port forwarding, local output from the router to a bridge port, and bridge postrouting. The output hook runs after the bridge selects its physical egress port, so output rules require that port. Prerouting runs before the forwarding-database decision and cannot select egress. Notrack is limited to early prerouting, before bridge connection tracking; it bypasses connection-state processing and may affect NAT or other stateful policies. These rules do not replace routed inet firewall rules. All policies are disabled by default and require a separate timed Apply/Confirm transaction.")
intro.description = intro.description .. "\n\n" .. (sys.exec("/usr/sbin/stealth-suite bridge status 2>&1") or "")

local module = m:section(NamedSection, "bridge_firewall", "module", translate("Bridge firewall module"))
module.addremove = false
local enabled = module:option(Flag, "enabled", translate("Enable bridge-family filtering"))
enabled.default = "0"
enabled.rmempty = false
enabled.description = translate("Does not enable or apply rules by itself. Save the configuration, validate it, then explicitly apply and confirm through the core CLI. A timed watchdog rolls back an unconfirmed table.")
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

local ports = {}
local directory = fs.dir("/sys/class/net")
if directory then
        for name in directory do
                if name ~= "." and name ~= ".." and name ~= "lo"
                        and #name <= 15 and name:match("^[A-Za-z0-9_.:%-]+$")
                        and fs.access("/sys/class/net/" .. name .. "/master/bridge") then
                        ports[name] = true
                end
        end
end

local rules = m:section(TypedSection, "bridge_rule", translate("Explicit bridge rules"))
rules.anonymous = false
rules.addremove = true
rules.template = "cbi/tblsection"
rules.description = translate("Rules are evaluated in ascending order within each bridge hook. Prerouting uses priority -300; input, forward and postrouting use priority -200; local-output filtering uses bridge output filter priority 200. Prerouting selects an ingress bridge port before the forwarding-database decision. Output and postrouting select the physical egress port after the bridge chooses it. Input/forward use ingress and may use egress only on forward. The notrack action is valid only in prerouting, before bridge connection tracking; it cannot undo connection tracking already performed by the routed IP stack on local output. Accept in one bridge base chain does not override later base chains or inet/fw4 policy. Each enabled rule also needs a MAC, trusted-device MAC group, EtherType, VLAN or TCP/UDP destination-port selector. Existing enabled static MAC groups from Firewall & NAT can be reused. Group matching remains MAC-based, not authenticated identity or switch-level VLAN isolation. Transport selectors match ports only; they do not inspect TLS/QUIC payloads.")

local rule_name = rules:option(Value, "name", translate("Display name"))
rule_name.rmempty = true

local rule_enabled = rules:option(Flag, "enabled", translate("Enabled"))
rule_enabled.default = "0"
rule_enabled.rmempty = false

local order = rules:option(Value, "order", translate("Order (lower first)"))
order.datatype = "uinteger"
order.default = "1000"
order.rmempty = false
function order.validate(self, value)
        local n = tonumber(value)
        if not n or n ~= math.floor(n) or n < 0 or n > 65535 then
                return nil, translate("Use a whole number between 0 and 65535.")
        end
        return value
end

local chain = rules:option(ListValue, "chain", translate("Bridge hook"))
chain:value("prerouting", translate("Early ingress (before forwarding-database lookup)"))
chain:value("input", translate("Input to router"))
chain:value("forward", translate("Forward between bridge ports"))
chain:value("output", translate("Local output (router to selected bridge port)"))
chain:value("postrouting", translate("Bridge postrouting (egress port selected)"))
chain.default = "forward"
chain.rmempty = false

local ingress = rules:option(ListValue, "iifname", translate("Ingress bridge port (prerouting/input/forward)"))
ingress.rmempty = true
ingress:value("", translate("-- select physical ingress port --"))
for name in pairs(ports) do ingress:value(name, name) end
function ingress.validate(self, value)
        if value == nil or value == "" then return value end
        if type(value) ~= "string" or not ports[value] then
                return nil, translate("Select an existing Linux bridge-port device.")
        end
        return value
end

local egress = rules:option(ListValue, "oifname", translate("Egress bridge port (forward/output/postrouting)"))
egress.rmempty = true
egress.description = translate("Optional in forward; required for output and postrouting; prohibited for prerouting and input.")
egress:value("", translate("(any egress port)"))
for name in pairs(ports) do egress:value(name, name) end
function egress.validate(self, value)
        if value == nil or value == "" then return value end
        if not ports[value] then return nil, translate("Select an existing Linux bridge-port device.") end
        return value
end

local function add_mac(option_name, label)
        local option = rules:option(Value, option_name, label)
        option.rmempty = true
        function option.validate(self, value)
                if value == nil or value == "" then return value end
                if type(value) ~= "string" or not value:match("^[%x][%x]:[%x][%x]:[%x][%x]:[%x][%x]:[%x][%x]:[%x][%x]$") then
                        return nil, translate("Enter a six-octet hexadecimal MAC address.")
                end
                return value:lower()
        end
        return option
end
local src_mac = add_mac("src_mac", translate("Source MAC address"))
local dst_mac = add_mac("dst_mac", translate("Destination MAC address"))
local available_mac_groups = {}
m.uci:foreach("stealth-suite", "mac_group", function(section)
        local id = section[".name"]
        if id and id:match("^[A-Za-z0-9_-]+$") and section.enabled == "1" then
                available_mac_groups[id] = section.name or id
        end
end)

local function add_mac_group(option_name, label)
        local option = rules:option(ListValue, option_name, label)
        option:value("", translate("(no MAC group)"))
        for id, name in pairs(available_mac_groups) do
                option:value(id, name .. " (" .. id .. ")")
        end
        option.rmempty = true
        function option.validate(self, value)
                if value == nil or value == "" then return value end
                if not available_mac_groups[value] then
                        return nil, translate("Select an enabled trusted-device MAC group from Firewall & NAT.")
                end
                return value
        end
        return option
end
local src_mac_group = add_mac_group("src_mac_group", translate("Source trusted-device MAC group"))
local dst_mac_group = add_mac_group("dst_mac_group", translate("Destination trusted-device MAC group"))


local ethertype = rules:option(ListValue, "ethertype", translate("EtherType"))
ethertype:value("", translate("(any EtherType)"))
ethertype:value("ipv4", "IPv4")
ethertype:value("ipv6", "IPv6")
ethertype:value("arp", "ARP")
ethertype.rmempty = true

local protocol = rules:option(ListValue, "protocol", translate("Transport protocol (optional)"))
protocol:value("", translate("(any transport)"))
protocol:value("tcp", "TCP")
protocol:value("udp", "UDP")
protocol:value("tcp_udp", translate("TCP + UDP"))
protocol.rmempty = true

local dport = rules:option(Value, "dport", translate("Transport destination port/range"))
dport.placeholder = "53, 853 or 10000-10100"
dport.rmempty = true
local function valid_port_range(value)
        if type(value) ~= "string" then return false end
        local first, last = value:match("^(%d+)%-(%d+)$")
        if first then
                first, last = tonumber(first), tonumber(last)
                return first and last and first >= 1 and first <= last and last <= 65535
        end
        local port = tonumber(value)
        return value:match("^%d+$") ~= nil and port ~= nil
                and port >= 1 and port <= 65535 and port == math.floor(port)
end
function dport.validate(self, value)
        if value == nil or value == "" then return value end
        if not valid_port_range(value) then
                return nil, translate("Use one port from 1 to 65535 or an ascending range such as 10000-10100.")
        end
        return value
end

local vlan = rules:option(Value, "vlan_id", translate("802.1Q VLAN ID"))
vlan.datatype = "uinteger"
vlan.rmempty = true
function vlan.validate(self, value)
        if value == nil or value == "" then return value end
        local n = tonumber(value)
        if not n or n ~= math.floor(n) or n < 1 or n > 4094 then
                return nil, translate("Use a VLAN ID from 1 to 4094.")
        end
        return value
end

local action = rules:option(ListValue, "action", translate("Action"))
action:value("drop", translate("Drop"))
action:value("accept", translate("Accept"))
action:value("notrack", translate("Notrack (skip bridge connection tracking)"))
action.default = "drop"
action.rmempty = false
action.description = translate("Notrack is a raw-stage action, valid only in early prerouting before bridge connection tracking. Matching packets bypass connection tracking; this can make conntrack state, NAT and stateful firewall behavior unavailable for them.")

local parse_rules = rules.parse
function rules.parse(self, ...)
        parse_rules(self, ...)
        for _, section in ipairs(self:cfgsections()) do
                local is_enabled = m.uci:get("stealth-suite", section, "enabled") or "0"
                if is_enabled == "1" then
                        local hook = m.uci:get("stealth-suite", section, "chain") or "forward"
                        local iif = m.uci:get("stealth-suite", section, "iifname") or ""
                        local oif = m.uci:get("stealth-suite", section, "oifname") or ""
                        local src = m.uci:get("stealth-suite", section, "src_mac") or ""
                        local dst = m.uci:get("stealth-suite", section, "dst_mac") or ""
                        local src_group = m.uci:get("stealth-suite", section, "src_mac_group") or ""
                        local dst_group = m.uci:get("stealth-suite", section, "dst_mac_group") or ""
                        local ether = m.uci:get("stealth-suite", section, "ethertype") or ""
                        local vid = m.uci:get("stealth-suite", section, "vlan_id") or ""
                        local proto = m.uci:get("stealth-suite", section, "protocol") or ""
                        local port = m.uci:get("stealth-suite", section, "dport") or ""
                        local rule_action = m.uci:get("stealth-suite", section, "action") or "drop"
                        if hook ~= "prerouting" and hook ~= "input" and hook ~= "forward" and hook ~= "output" and hook ~= "postrouting" then
                                chain:add_error(section, "invalid", translate("Select prerouting, input, forward, output or postrouting."))
                        end
                        if hook == "output" or hook == "postrouting" then
                                if iif ~= "" then
                                        ingress:add_error(section, "invalid", translate("Output and postrouting rules cannot select an ingress port."))
                                end
                                if not ports[oif] then
                                        egress:add_error(section, "invalid", translate("Select an existing egress bridge port for output/postrouting."))
                                end
                        elseif not ports[iif] then
                                ingress:add_error(section, "invalid", translate("An existing ingress bridge port is required."))
                        end
                        if hook == "prerouting" and oif ~= "" then
                                egress:add_error(section, "invalid", translate("Early prerouting runs before the forwarding-database decision and cannot select an egress port."))
                        elseif hook == "input" and oif ~= "" then
                                egress:add_error(section, "invalid", translate("Input rules cannot select an egress port."))
                        end
                        if (proto == "") ~= (port == "") then
                                protocol:add_error(section, "invalid", translate("Choose TCP/UDP and a destination port/range together."))
                        elseif proto ~= "" and not valid_port_range(port) then
                                dport:add_error(section, "invalid", translate("Choose a valid destination port/range."))
                        end
                        if proto ~= "" and ether == "arp" then
                                protocol:add_error(section, "invalid", translate("TCP/UDP port selectors cannot be combined with ARP."))
                        end
                        if src ~= "" and src_group ~= "" then
                                src_mac_group:add_error(section, "invalid", translate("Use either a source MAC or source MAC group, not both."))
                        end
                        if dst ~= "" and dst_group ~= "" then
                                dst_mac_group:add_error(section, "invalid", translate("Use either a destination MAC or destination MAC group, not both."))
                        end
                        if rule_action == "notrack" and hook ~= "prerouting" then
                                action:add_error(section, "invalid", translate("Notrack is only valid in early prerouting, before bridge connection tracking."))
                        end
                        if src == "" and dst == "" and src_group == "" and dst_group == "" and ether == "" and vid == "" and proto == "" then
                                src_mac:add_error(section, "invalid", translate("Add at least one MAC, trusted-device MAC group, EtherType, VLAN or transport-port match."))
                        end
                        if ether ~= "" and vid ~= "" then
                                vlan:add_error(section, "invalid", translate("Choose VLAN ID or EtherType in one rule, not both."))
                        end
                end
        end
end

return m
