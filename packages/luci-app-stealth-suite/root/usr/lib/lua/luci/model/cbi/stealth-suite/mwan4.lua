local validation = require "stealth_suite.mwan4_validate"
local fs = require "nixio.fs"
local uci = require "luci.model.uci".cursor()

-- Do not expose two write-capable WAN-manager editors at once. The existing
-- mwan3 page applies the reciprocal guard when an mwan4 config is present.
if fs.access("/etc/config/mwan3") then
        local blocked = Map("mwan4", translate("mwan4 editor unavailable"),
                translate("Both mwan3 and mwan4 configurations are present. Stealth Suite will not expose a write editor while two WAN managers coexist. Resolve the manager conflict and back up both configurations before continuing."))
        local section = blocked:section(SimpleSection)
        section.title = translate("Multi-WAN ownership conflict")
        return blocked
end

local m = Map("mwan4", translate("mwan4 Multi-WAN"),
        translate("Native editor for the installed mwan4 service. This page writes only /etc/config/mwan4. mwan4 remains responsible for health tracking, nftables marks, routing tables and runtime rules; Stealth Suite does not start, stop or reload the service."))

local intro = m:section(SimpleSection)
intro.title = translate("mwan4 configuration ownership")
intro.description = translate("Configure interface tracking, route metric/weight, strategies and traffic rules using native mwan4 UCI sections. Back up /etc/config/mwan4 before changing active policies. Runtime apply is left to mwan4's normal procd configuration trigger. The read-only Routing & Multi-WAN page reports mark-mask overlap and runtime mark consumers.")

local function as_list(value)
        if type(value) == "table" then return value end
        if type(value) == "string" and value ~= "" then return { value } end
        return {}
end

local function collect_names(package, section_type)
        local names = {}
        local cursor = package == "mwan4" and m.uci or uci
        cursor:foreach(package, section_type, function(section)
                names[section[".name"]] = true
        end)
        return names
end

local function collect_network_interfaces()
        local names = {}
        uci:foreach("network", "interface", function(section)
                names[section[".name"]] = true
        end)
        return names
end

local function sorted_names(set)
        local names = {}
        for name in pairs(set or {}) do names[#names + 1] = name end
        table.sort(names)
        return names
end

local network_interfaces = collect_network_interfaces()
local network_interface_names = table.concat(sorted_names(network_interfaces), ", ")
if network_interface_names == "" then network_interface_names = translate("none detected") end

local list_options = {
        family = true,
        track_ip = true,
        flush_conntrack = true,
        use_route = true
}

local function section_values(section, keys)
        local values = {}
        for _, key in ipairs(keys) do
                if list_options[key] then
                        values[key] = m.uci:get_list("mwan4", section, key)
                else
                        values[key] = m.uci:get("mwan4", section, key)
                end
        end
        return values
end

local globals = m:section(NamedSection, "globals", "globals", translate("Global settings"))
globals.addremove = false
globals.description = translate("The mark mask is owned by mwan4. Changes that overlap the installed PBR fw_mask are rejected; the diagnostics page also reports other configured mark consumers. No bit is assumed free.")

local mask = globals:option(Value, "mmx_mask", translate("mwan4 mark mask"))
mask.default = "0x3F00"
mask.rmempty = false
mask.description = translate("A non-zero 32-bit hexadecimal mask. Keep it disjoint from PBR and any custom firewall mark users.")
function mask.validate(self, value)
        local ok, err = validation.mask(value)
        if not ok then return nil, translate(err) end
        local previous = m.uci:get("mwan4", "globals", "mmx_mask") or ""
        if value ~= previous then
                local external_cursor = require("luci.model.uci").cursor()
                if fs.access("/etc/config/pbr") then
                        local pbr_mask = external_cursor:get("pbr", "config", "fw_mask") or "00ff0000"
                        local overlap
                        overlap, err = validation.masks_overlap(value, pbr_mask)
                        if overlap == nil then
                                return nil, translate("PBR's configured fw_mask is invalid or unavailable; cannot safely change the mwan4 mark mask.")
                        end
                        if overlap then
                                return nil, translate("This mwan4 mmx_mask overlaps PBR's fw_mask. Choose disjoint masks before saving.")
                        end
                end
                if fs.access("/etc/config/mwan3") then
                        local mwan3_mask = external_cursor:get("mwan3", "globals", "mmx_mask") or "0x3F00"
                        local overlap
                        overlap, err = validation.masks_overlap(value, mwan3_mask)
                        if overlap == nil then
                                return nil, translate("mwan3's configured mmx_mask is invalid or unavailable; cannot safely change the mwan4 mark mask.")
                        end
                        if overlap then
                                return nil, translate("This mwan4 mmx_mask overlaps mwan3's mmx_mask. Choose disjoint masks before saving.")
                        end
                end
        end
        return value
end

local source_routing = globals:option(Flag, "source_routing", translate("Enable source-based routing"))
source_routing.default = "0"
source_routing.rmempty = true
source_routing.description = translate("Use only when the installed mwan4 release and your network topology require source-based routing.")

local logging = globals:option(Flag, "logging", translate("Enable mwan4 rule logging"))
logging.default = "0"
logging.rmempty = true

local loglevel = globals:option(ListValue, "loglevel", translate("Log level"))
for _, level in ipairs({ "emerg", "alert", "crit", "err", "warning", "notice", "info", "debug" }) do
        loglevel:value(level, level)
end
loglevel.default = "notice"
loglevel.rmempty = true

local interfaces = m:section(TypedSection, "interface", translate("WAN interfaces and health tracking"))
interfaces.anonymous = false
interfaces.addremove = true
interfaces.template = "cbi/tblsection"
interfaces.description = translate("Each mwan4 interface section ID must exactly match a logical interface in /etc/config/network. Detected logical interfaces: ") .. network_interface_names .. translate(". Health checks run only when enabled and at least one track_ip is configured. Family defaults to IPv4 when no family is selected. Save a new interface section first; then create routes that reference it.")

local iface_enabled = interfaces:option(Flag, "enabled", translate("Enable tracking"))
iface_enabled.default = "0"
iface_enabled.rmempty = false

local iface_family = interfaces:option(DynamicList, "family", translate("Address families"))
iface_family:value("ipv4", "IPv4")
iface_family:value("ipv6", "IPv6")
iface_family.rmempty = true

local flush_conntrack = interfaces:option(DynamicList, "flush_conntrack", translate("Flush conntrack on"))
flush_conntrack:value("ifup", translate("Interface comes up"))
flush_conntrack:value("ifdown", translate("Interface goes down"))
flush_conntrack.rmempty = true
flush_conntrack.description = translate("Optional native mwan4 events that flush affected connection tracking state. Leave empty to preserve existing conntrack entries.")

local track_ip = interfaces:option(DynamicList, "track_ip", translate("Tracking targets"))
track_ip.rmempty = true
track_ip.description = translate("Add independent reachability targets for each WAN. Numeric IPv4/IPv6 targets must match the selected address family; DNS host names are also accepted and are resolved by mwan4 at runtime. Use stable external targets, not the WAN gateway alone.")

local reliability = interfaces:option(Value, "reliability", translate("Required successful targets"))
reliability.datatype = "uinteger"
reliability.default = "1"
reliability.rmempty = true
reliability.description = translate("Minimum successful targets required for the interface to be considered reachable. This cannot exceed the number of configured tracking targets.")

local track_method = interfaces:option(ListValue, "track_method", translate("Tracking method"))
for _, method in ipairs({ "ping", "arping", "httping", "nslookup", "nping-tcp", "nping-udp", "nping-icmp" }) do
        track_method:value(method, method)
end
track_method.default = "ping"
track_method.rmempty = true

local httping_ssl = interfaces:option(Flag, "httping_ssl", translate("Use SSL with httping"))
httping_ssl.default = "0"
httping_ssl.rmempty = true

local function add_number(section, option, label, default, minimum, maximum)
        local field = section:option(Value, option, label)
        field.datatype = "uinteger"
        field.default = tostring(default)
        field.rmempty = true
        function field.validate(self, value)
                if value == nil or value == "" then return value end
                local n = tonumber(value)
                if not n or n ~= math.floor(n) or n < minimum or n > maximum then
                        return nil, translate("Use a whole number from ") .. minimum .. translate(" to ") .. maximum .. "."
                end
                return value
        end
        return field
end

add_number(interfaces, "count", translate("Probe count"), 1, 1, 20)
add_number(interfaces, "timeout", translate("Probe timeout (seconds)"), 4, 1, 60)
add_number(interfaces, "interval", translate("Probe interval (seconds)"), 10, 1, 3600)
add_number(interfaces, "down", translate("Failures before interface is down"), 5, 1, 100)
add_number(interfaces, "up", translate("Successes before interface is up"), 5, 1, 100)
add_number(interfaces, "size", translate("Probe packet size"), 56, 1, 1400)
add_number(interfaces, "max_ttl", translate("Maximum probe TTL"), 60, 1, 255)
add_number(interfaces, "failure_interval", translate("Failure probe interval (seconds)"), 10, 1, 3600)
local keep_failure = interfaces:option(Flag, "keep_failure_interval", translate("Keep failure interval while degraded"))
keep_failure.default = "0"
keep_failure.rmempty = true
add_number(interfaces, "recovery_interval", translate("Recovery probe interval (seconds)"), 10, 1, 3600)
local check_quality = interfaces:option(Flag, "check_quality", translate("Check latency and packet loss"))
check_quality.default = "0"
check_quality.rmempty = true
add_number(interfaces, "failure_latency", translate("Failure latency threshold (ms)"), 1000, 1, 60000)
add_number(interfaces, "recovery_latency", translate("Recovery latency threshold (ms)"), 500, 1, 60000)
add_number(interfaces, "failure_loss", translate("Failure packet-loss threshold (%)"), 40, 0, 100)
add_number(interfaces, "recovery_loss", translate("Recovery packet-loss threshold (%)"), 10, 0, 100)

local parse_interfaces = interfaces.parse
function interfaces.parse(self, ...)
        parse_interfaces(self, ...)
        for _, section in ipairs(self:cfgsections()) do
                local values = section_values(section, {
                        "enabled", "family", "flush_conntrack", "track_ip", "reliability", "track_method",
                        "count", "timeout", "interval", "down", "up", "size", "max_ttl",
                        "failure_interval", "keep_failure_interval", "recovery_interval",
                        "check_quality", "failure_latency", "recovery_latency",
                        "failure_loss", "recovery_loss", "httping_ssl"
                })
                local ok, err = validation.interface(section, values, network_interfaces)
                if not ok then track_ip:add_error(section, "invalid", translate(err)) end
        end
end

local routes = m:section(TypedSection, "route", translate("Route metric and weight entries"))
routes.anonymous = false
routes.addremove = true
routes.template = "cbi/tblsection"
routes.description = translate("Each route points to a saved WAN interface. Routes sharing the lowest online metric form the active weighted pool; their positive weights set relative per-connection distribution. Use a higher metric for standby/failover routes, which are considered when lower-metric routes are unavailable.")

local configured_mwan_interfaces = collect_names("mwan4", "interface")
local route_iface = routes:option(ListValue, "interface", translate("mwan4 interface section ID"))
route_iface.rmempty = false
for _, name in ipairs(sorted_names(configured_mwan_interfaces)) do
        route_iface:value(name, name)
end
route_iface.description = translate("Choose a saved mwan4 interface section. To add a new WAN: create/save its interface section above using the matching logical /etc/config/network name, reopen this page, then add its route entry.")

local route_metric = routes:option(Value, "metric", translate("Route metric"))
route_metric.datatype = "uinteger"
route_metric.default = "1"
route_metric.rmempty = true
route_metric.description = translate("Lower metrics have priority. Use the same metric across WANs to balance them together; assign a larger metric to a backup WAN for metric-priority failover.")
local route_weight = routes:option(Value, "weight", translate("Route weight"))
route_weight.datatype = "uinteger"
route_weight.default = "1"
route_weight.rmempty = true
route_weight.description = translate("Positive relative weight (1–1000). For example, weights 3 and 1 create a 3:1 weighted pool among online routes with the same metric.")

local parse_routes = routes.parse
function routes.parse(self, ...)
        parse_routes(self, ...)
        local known_interfaces = collect_names("mwan4", "interface")
        for _, section in ipairs(self:cfgsections()) do
                local values = section_values(section, { "interface", "metric", "weight" })
                local ok, err = validation.route(section, values, known_interfaces)
                if not ok then route_iface:add_error(section, "invalid", translate(err)) end
        end
end

local known_routes = collect_names("mwan4", "route")
local strategies = m:section(TypedSection, "strategy", translate("Weighted and failover strategies"))
strategies.anonymous = false
strategies.addremove = true
strategies.template = "cbi/tblsection"
strategies.description = translate("A strategy groups routes into weighted and metric-priority tiers. Same-metric online routes share traffic by relative weight; higher-metric routes are standby tiers. Last resort applies only when every listed route is unavailable.")

local strategy_routes = strategies:option(DynamicList, "use_route", translate("Routes in this strategy"))
strategy_routes.rmempty = false
for name in pairs(known_routes) do strategy_routes:value(name, name) end

local last_resort = strategies:option(ListValue, "last_resort", translate("Last resort"))
last_resort:value("unreachable", translate("Unreachable"))
last_resort:value("blackhole", translate("Blackhole"))
last_resort:value("default", translate("Default route"))
last_resort.default = "unreachable"
last_resort.rmempty = true
last_resort.description = translate("Action when all routes in this strategy are offline: return unreachable, silently blackhole, or use the system default route.")

local parse_strategies = strategies.parse
function strategies.parse(self, ...)
        parse_strategies(self, ...)
        local route_ids = collect_names("mwan4", "route")
        for _, section in ipairs(self:cfgsections()) do
                local values = section_values(section, { "last_resort", "use_route" })
                local ok, err = validation.strategy(section, values, route_ids)
                if not ok then strategy_routes:add_error(section, "invalid", translate(err)) end
        end
end

local known_strategies = collect_names("mwan4", "strategy")
local rules = m:section(TypedSection, "rule", translate("Traffic steering rules"))
rules.anonymous = false
rules.addremove = true
rules.template = "cbi/tblsection"
rules.description = translate("Rules select traffic and send it to a strategy or reserved action. Rules are evaluated by mwan4 in its own order and mark space. Sticky affinity is per rule/connection assignment, not authentication or a guarantee that every device always uses one WAN. Rule IDs are limited to 15 characters; an empty family list matches both address families.")

local rule_family = rules:option(DynamicList, "family", translate("Address families"))
rule_family:value("ipv4", "IPv4")
rule_family:value("ipv6", "IPv6")
rule_family.rmempty = true

local rule_proto = rules:option(ListValue, "proto", translate("Protocol"))
rule_proto:value("all", translate("All protocols"))
rule_proto:value("tcp", "TCP")
rule_proto:value("udp", "UDP")
rule_proto.default = "all"
rule_proto.rmempty = true

local src_ip = rules:option(Value, "src_ip", translate("Source IP / prefix"))
src_ip.rmempty = true
src_ip.placeholder = "192.0.2.0/24 or 2001:db8::/32"
local src_iface = rules:option(ListValue, "src_iface", translate("Source logical interface"))
src_iface:value("", translate("Any"))
for name in pairs(network_interfaces) do src_iface:value(name, name) end
src_iface.rmempty = true

local src_port = rules:option(Value, "src_port", translate("Source port / range"))
src_port.rmempty = true
src_port.placeholder = "5000 or 5000-5100"
local dest_ip = rules:option(Value, "dest_ip", translate("Destination IP / prefix"))
dest_ip.rmempty = true
dest_ip.placeholder = "0.0.0.0/0 or ::/0"
local dest_port = rules:option(Value, "dest_port", translate("Destination port / range"))
dest_port.rmempty = true
dest_port.placeholder = "443 or 8000-8100"
local ipset = rules:option(Value, "ipset", translate("Existing firewall IP set"))
ipset.rmempty = true
ipset.description = translate("Optional existing nftables set in fw4. The editor does not create, rename or delete external sets.")

local use_strategy = rules:option(Value, "use_strategy", translate("Target strategy / action"))
use_strategy.rmempty = false
use_strategy.placeholder = "balanced, default, unreachable or blackhole"
use_strategy.description = translate("Enter an existing strategy section ID or one of the reserved actions. A strategy created above in this form can be referenced by its ID.")

local sticky = rules:option(Flag, "sticky", translate("Sticky source affinity"))
sticky.default = "0"
sticky.rmempty = true
sticky.description = translate("Ask mwan4 to retain the chosen WAN for matching connections using its per-rule sticky map. This does not pin all traffic from a client across unrelated rules.")
local sticky_timeout = add_number(rules, "timeout", translate("Sticky timeout (seconds)"), 600, 1, 604800)
sticky_timeout.description = translate("How long mwan4 keeps the per-rule sticky assignment. This is effective when Sticky source affinity is enabled.")
local rule_logging = rules:option(Flag, "logging", translate("Log matching rule"))
rule_logging.default = "0"
rule_logging.rmempty = true

local parse_rules = rules.parse
function rules.parse(self, ...)
        parse_rules(self, ...)
        local strategy_ids = collect_names("mwan4", "strategy")
        local network_ids = collect_network_interfaces()
        for _, section in ipairs(self:cfgsections()) do
                local values = section_values(section, {
                        "family", "proto", "src_ip", "src_iface", "src_port",
                        "dest_ip", "dest_port", "ipset", "use_strategy",
                        "sticky", "timeout", "logging"
                })
                local ok, err = validation.rule(section, values, strategy_ids, network_ids)
                if not ok then use_strategy:add_error(section, "invalid", translate(err)) end
        end
end

return m
