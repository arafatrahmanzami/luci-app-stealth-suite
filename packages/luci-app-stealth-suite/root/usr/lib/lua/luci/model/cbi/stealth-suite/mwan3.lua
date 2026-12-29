local validation = require "stealth_suite.mwan3_validate"
local fs = require "nixio.fs"
local uci = require "luci.model.uci".cursor()

-- mwan3 and mwan4 must not be operated as competing WAN managers.
if fs.access("/etc/config/mwan4") then
        local blocked = Map("mwan3", translate("mwan3 editor unavailable"),
                translate("Both mwan3 and mwan4 configurations are present. Stealth Suite will not expose a write editor while two WAN managers coexist. Resolve the manager conflict and back up both configurations before continuing."))
        local section = blocked:section(SimpleSection)
        section.title = translate("Multi-WAN ownership conflict")
        return blocked
end

local m = Map("mwan3", translate("mwan3 Multi-WAN"),
        translate("Native editor for the installed mwan3 service. This page writes only /etc/config/mwan3; mwan3 owns health probes, mark allocation, firewall rules, routing tables and runtime service lifecycle."))

local intro = m:section(SimpleSection)
intro.title = translate("mwan3 configuration ownership")
intro.description = translate("Configure tracked WAN interfaces, weighted members, policies and traffic rules using native mwan3 UCI sections. Back up /etc/config/mwan3 before changing active policies. Stealth Suite does not start, stop or reload mwan3. Keep its mark mask disjoint from PBR and every other configured mark consumer.")

-- Expose nftables-only selectors only when the installed manager source actually
-- implements them. Do not infer compatibility from package names or version text.
local mwan3_source = fs.readfile("/lib/mwan3/mwan3.sh") or ""
local has_mwan3_address_lists = fs.access("/usr/bin/mwan3ipcheck")
        and mwan3_source:find("MWAN3IPCHECK", 1, true) ~= nil
        and mwan3_source:find("grep -q ','", 1, true) ~= nil
local has_mwan3_extended_rule_selectors =
        mwan3_source:find("config_get ipset_src", 1, true) ~= nil
        and mwan3_source:find("config_get fwmark", 1, true) ~= nil
        and mwan3_source:find("config_get fwmask", 1, true) ~= nil
        and mwan3_source:find("meta mark & $fwmask == $fwmark", 1, true) ~= nil
        and mwan3_source:find("ip saddr @$ipset_src", 1, true) ~= nil

local feature_notes = {}
if not has_mwan3_address_lists then
        feature_notes[#feature_notes + 1] = translate("The installed manager does not expose the comma-separated address-list helper; single addresses/CIDRs remain available.")
end
if not has_mwan3_extended_rule_selectors then
        feature_notes[#feature_notes + 1] = translate("The installed manager does not expose nftables source-set/fwmark selectors; those controls are hidden and existing unsupported values are rejected.")
end
if #feature_notes > 0 then intro.description = intro.description .. "\n\n" .. table.concat(feature_notes, " ") end

local function collect_names(package, section_type)
        local names = {}
        m.uci:foreach(package, section_type, function(section) names[section[".name"]] = true end)
        return names
end

local function network_interfaces()
        local names = {}
        uci:foreach("network", "interface", function(section) names[section[".name"]] = true end)
        return names
end

local function as_list(value)
        if type(value) == "table" then return value end
        if type(value) == "string" and value ~= "" then return { value } end
        return {}
end

local function values_for(section, keys, list_keys)
        local values = {}
        for _, key in ipairs(keys) do
                if list_keys and list_keys[key] then
                        values[key] = m.uci:get_list("mwan3", section, key)
                else
                        values[key] = m.uci:get("mwan3", section, key)
                end
        end
        return values
end

local globals = m:section(NamedSection, "globals", "globals", translate("Global settings"))
globals.addremove = false
local mask = globals:option(Value, "mmx_mask", translate("mwan3 mark mask"))
mask.default = "0x3F00"
mask.rmempty = false
mask.description = translate("A non-zero 32-bit hexadecimal mask. It must not overlap PBR's fw_mask or any other WAN manager/custom firewall mark users.")
function mask.validate(self, value)
        local ok, err = validation.mask(value)
        if not ok then return nil, translate(err) end
        local previous = m.uci:get("mwan3", "globals", "mmx_mask") or ""
        if value ~= previous and fs.access("/etc/config/pbr") then
                local pbr_cursor = require("luci.model.uci").cursor()
                local pbr_mask = pbr_cursor:get("pbr", "config", "fw_mask") or "00ff0000"
                local overlap
                overlap, err = validation.masks_overlap(value, pbr_mask)
                if overlap == nil then
                        return nil, translate("PBR's fw_mask is invalid or unavailable; cannot safely change the mwan3 mark mask.")
                end
                if overlap then return nil, translate("This mwan3 mmx_mask overlaps PBR's fw_mask.") end
        end
        return value
end

local logging = globals:option(Flag, "logging", translate("Enable mwan3 logging"))
logging.default = "0"
logging.rmempty = true
local loglevel = globals:option(ListValue, "loglevel", translate("Log level"))
for _, level in ipairs({ "emerg", "alert", "crit", "err", "warning", "notice", "info", "debug" }) do
        loglevel:value(level, level)
end
loglevel.default = "notice"
loglevel.rmempty = true

local function add_number(section, option, label, default, minimum, maximum)
        local field = section:option(Value, option, label)
        field.datatype = "uinteger"
        field.default = tostring(default)
        field.rmempty = true
        function field.validate(self, value)
                if value == nil or value == "" then return value end
                local number = tonumber(value)
                if not number or number ~= math.floor(number) or number < minimum or number > maximum then
                        return nil, translate("Use a whole number from ") .. minimum .. translate(" to ") .. maximum .. "."
                end
                return value
        end
        return field
end

local interfaces = m:section(TypedSection, "interface", translate("WAN interfaces and health tracking"))
interfaces.anonymous = false
interfaces.addremove = true
interfaces.template = "cbi/tblsection"
interfaces.description = translate("Enabled interfaces require track_ip targets. Family is IPv4 or IPv6. mwan3 runs the probes and owns the resulting online/offline state.")

local iface_enabled = interfaces:option(Flag, "enabled", translate("Enable tracking"))
iface_enabled.default = "0"
iface_enabled.rmempty = false

local family = interfaces:option(ListValue, "family", translate("Address family"))
family:value("ipv4", "IPv4")
family:value("ipv6", "IPv6")
family.default = "ipv4"
family.rmempty = true

local flush_conntrack = interfaces:option(DynamicList, "flush_conntrack", translate("Flush conntrack on"))
flush_conntrack:value("ifup", translate("Interface comes up"))
flush_conntrack:value("ifdown", translate("Interface goes down"))
flush_conntrack.rmempty = true
flush_conntrack.description = translate("Current mwan3 uses ifup/ifdown event-list values. The installed mwan3 upgrade script migrates legacy always/never values; do not enter those obsolete values here.")

local track_ip = interfaces:option(DynamicList, "track_ip", translate("Tracking targets"))
track_ip.rmempty = true
track_ip.description = translate("Numeric IP addresses or host names probed by mwan3.")

local reliability = interfaces:option(Value, "reliability", translate("Required successful targets"))
reliability.datatype = "uinteger"
reliability.default = "1"
reliability.rmempty = true

local track_method = interfaces:option(ListValue, "track_method", translate("Tracking method"))
for _, method in ipairs({ "ping", "arping", "httping", "nslookup", "nping-tcp", "nping-udp", "nping-icmp" }) do
        track_method:value(method, method)
end
track_method.default = "ping"
track_method.rmempty = true

add_number(interfaces, "count", translate("Probe count"), 1, 1, 20)
add_number(interfaces, "timeout", translate("Probe timeout (seconds)"), 2, 1, 60)
add_number(interfaces, "interval", translate("Probe interval (seconds)"), 5, 1, 3600)
add_number(interfaces, "down", translate("Failures before interface is down"), 3, 1, 100)
add_number(interfaces, "up", translate("Successes before interface is up"), 3, 1, 100)
add_number(interfaces, "failure_interval", translate("Failure probe interval (seconds)"), 5, 1, 3600)
local keep_failure_interval = interfaces:option(Flag, "keep_failure_interval", translate("Keep failure interval while degraded"))
keep_failure_interval.default = "0"
keep_failure_interval.rmempty = true
add_number(interfaces, "recovery_interval", translate("Recovery probe interval (seconds)"), 5, 1, 3600)

local probe_size = add_number(interfaces, "size", translate("Probe packet size"), 56, 1, 1400)
local max_ttl = add_number(interfaces, "max_ttl", translate("Maximum probe TTL"), 60, 1, 255)
local httping_ssl = interfaces:option(Flag, "httping_ssl", translate("Use SSL with httping"))
httping_ssl.default = "0"
httping_ssl.rmempty = true
local check_quality = interfaces:option(Flag, "check_quality", translate("Check latency and packet loss"))
check_quality.default = "0"
check_quality.rmempty = true
add_number(interfaces, "failure_latency", translate("Failure latency threshold (ms)"), 1000, 1, 60000)
add_number(interfaces, "recovery_latency", translate("Recovery latency threshold (ms)"), 500, 1, 60000)
add_number(interfaces, "failure_loss", translate("Failure packet-loss threshold (%)"), 40, 0, 100)
add_number(interfaces, "recovery_loss", translate("Recovery packet-loss threshold (%)"), 10, 0, 100)
probe_size.description = translate("Packet size passed to the native ping tracker.")
max_ttl.description = translate("Maximum TTL used by the native ping tracker.")
check_quality.description = translate("When enabled, mwan3 uses failure/recovery latency and loss thresholds for probe quality.")

local parse_interfaces = interfaces.parse
function interfaces.parse(self, ...)
        parse_interfaces(self, ...)
        for _, section in ipairs(self:cfgsections()) do
                local values = values_for(section, {
                        "enabled", "family", "flush_conntrack", "track_ip", "reliability", "track_method",
                        "count", "timeout", "interval", "down", "up", "failure_interval",
                        "keep_failure_interval", "recovery_interval", "size", "max_ttl",
                        "httping_ssl", "check_quality", "failure_latency", "recovery_latency",
                        "failure_loss", "recovery_loss"
                }, { track_ip = true, flush_conntrack = true })
                local ok, err = validation.interface(section, values)
                if not ok then track_ip:add_error(section, "invalid", translate(err)) end
        end
end

local member_section_ids = collect_names("mwan3", "interface")
local members = m:section(TypedSection, "member", translate("Weighted members"))
members.anonymous = false
members.addremove = true
members.template = "cbi/tblsection"
members.description = translate("Each member maps a tracked mwan3 interface to a metric/weight pair. Lower metrics are preferred; equal metrics are load-balanced by weight.")

local member_iface = members:option(ListValue, "interface", translate("Tracked interface"))
member_iface.rmempty = false
for name in pairs(member_section_ids) do member_iface:value(name, name) end

add_number(members, "metric", translate("Metric"), 1, 1, 256)
add_number(members, "weight", translate("Weight"), 1, 1, 1000)

local parse_members = members.parse
function members.parse(self, ...)
        parse_members(self, ...)
        local known = collect_names("mwan3", "interface")
        for _, section in ipairs(self:cfgsections()) do
                local values = values_for(section, { "interface", "metric", "weight" })
                local ok, err = validation.member(section, values, known)
                if not ok then member_iface:add_error(section, "invalid", translate(err)) end
        end
end

local known_members = collect_names("mwan3", "member")
local policies = m:section(TypedSection, "policy", translate("Weighted and failover policies"))
policies.anonymous = false
policies.addremove = true
policies.template = "cbi/tblsection"
policies.description = translate("A policy contains one or more members. mwan3 selects the lowest metric among online members and applies weights among equal-metric members.")

local use_member = policies:option(DynamicList, "use_member", translate("Members in this policy"))
use_member.rmempty = false
for name in pairs(known_members) do use_member:value(name, name) end
local last_resort = policies:option(ListValue, "last_resort", translate("Last resort"))
last_resort:value("unreachable", translate("Unreachable"))
last_resort:value("blackhole", translate("Blackhole"))
last_resort:value("default", translate("Default route"))
last_resort.default = "unreachable"
last_resort.rmempty = true

local parse_policies = policies.parse
function policies.parse(self, ...)
        parse_policies(self, ...)
        local known = collect_names("mwan3", "member")
        for _, section in ipairs(self:cfgsections()) do
                local values = values_for(section, { "last_resort", "use_member" }, { use_member = true })
                local ok, err = validation.policy(section, values, known)
                if not ok then use_member:add_error(section, "invalid", translate(err)) end
        end
end

local known_policies = collect_names("mwan3", "policy")
local known_network = network_interfaces()
local rules = m:section(TypedSection, "rule", translate("Traffic steering rules"))
rules.anonymous = false
rules.addremove = true
rules.template = "cbi/tblsection"
rules.description = translate("Rules choose an existing policy. A rule with no family set is evaluated by mwan3 for both address families. ISP-Split-owned rules tagged isp_split=1 are hidden here; manage those only with isp-split so first-match ordering and tagged ownership are preserved.")
-- ISP-Split owns its explicitly tagged rule sections. Keep them out of this
-- editor's add/remove controls and validation/write pass.
rules.filter = function(self, section)
        if (m.uci:get("mwan3", section, "isp_split") or "0") == "1" then
                return nil
        end
        return section
end

local rule_family = rules:option(ListValue, "family", translate("Address family"))
rule_family:value("", translate("Any"))
rule_family:value("ipv4", "IPv4")
rule_family:value("ipv6", "IPv6")
rule_family.rmempty = true
local rule_enabled = rules:option(Flag, "enabled", translate("Enable rule"))
rule_enabled.default = "1"
rule_enabled.rmempty = false
rule_enabled.description = translate("mwan3 treats a missing enabled option as enabled. Disable a rule without deleting its selectors or first-match position.")

local proto = rules:option(ListValue, "proto", translate("Protocol"))
for _, value in ipairs({ "all", "tcp", "udp", "icmp" }) do proto:value(value, value:upper()) end
proto.default = "all"
proto.rmempty = true

local src_ip = rules:option(Value, "src_ip", translate("Source IP / prefix"))
src_ip.rmempty = true
src_ip.description = has_mwan3_address_lists
        and translate("This installed manager accepts comma-separated IPv4 or IPv6 addresses/CIDRs. Every item in one list must use the same family.")
        or translate("This manager accepts one IPv4 or IPv6 address/CIDR per field.")
local src_iface = rules:option(ListValue, "src_iface", translate("Source logical interface"))
src_iface:value("", translate("Any"))
for name in pairs(known_network) do src_iface:value(name, name) end
src_iface.rmempty = true

local src_port = rules:option(Value, "src_port", translate("Source port / range"))
src_port.rmempty = true
local dest_ip = rules:option(Value, "dest_ip", translate("Destination IP / prefix"))
dest_ip.rmempty = true
local dest_port = rules:option(Value, "dest_port", translate("Destination port / range"))
dest_port.rmempty = true
local ipset_label = has_mwan3_extended_rule_selectors
        and translate("Destination nftables set (inet mwan3)")
        or translate("Existing destination IP set")
local ipset = rules:option(Value, "ipset", ipset_label)
ipset.rmempty = true
ipset.description = has_mwan3_extended_rule_selectors
        and translate("Existing destination-address nft set in table inet mwan3; its element type must match the rule address family.")
        or translate("Existing destination IP set supported by this installed manager. The set must already exist and use the same address family as the rule.")
if has_mwan3_extended_rule_selectors then
        local ipset_src = rules:option(Value, "ipset_src", translate("Source nftables set (inet mwan3)"))
        ipset_src.rmempty = true
        ipset_src.description = translate("Existing source-address nft set in table inet mwan3; its element type must match the rule address family.")
        local fwmark = rules:option(Value, "fwmark", translate("External packet mark"))
        fwmark.rmempty = true
        fwmark.description = translate("Match an externally assigned packet mark using decimal or 0x-prefixed hexadecimal notation.")
        local fwmask = rules:option(Value, "fwmask", translate("External packet mark mask"))
        fwmask.rmempty = true
        fwmask.description = translate("Required with External packet mark. Both fields must be supplied; mark bits outside the mask are rejected. Stealth Suite rejects overlap with the detected mwan3 MMX_MASK and PBR fw_mask. Reserve masks used by other custom services separately.")
end
local use_policy = rules:option(ListValue, "use_policy", translate("Target policy"))
use_policy.rmempty = false
for name in pairs(known_policies) do use_policy:value(name, name) end
local sticky = rules:option(Flag, "sticky", translate("Sticky source affinity"))
sticky.default = "0"
sticky.rmempty = true
add_number(rules, "timeout", translate("Sticky timeout (seconds)"), 600, 1, 604800)
local rule_logging = rules:option(Flag, "logging", translate("Log matching rule"))
rule_logging.default = "0"
rule_logging.rmempty = true

local parse_rules = rules.parse
function rules.parse(self, ...)
        parse_rules(self, ...)
        local policies_now = collect_names("mwan3", "policy")
        local networks_now = network_interfaces()
        local mwan3_internal_mask = m.uci:get("mwan3", "globals", "mmx_mask") or "0x3F00"
        local pbr_mask
        if fs.access("/etc/config/pbr") then
                local pbr_cursor = require("luci.model.uci").cursor()
                pbr_mask = pbr_cursor:get("pbr", "config", "fw_mask") or "00ff0000"
        end
        for _, section in ipairs(self:cfgsections()) do
                if (m.uci:get("mwan3", section, "isp_split") or "0") ~= "1" then
                        local values = values_for(section, {
                                "enabled", "family", "proto", "src_ip", "src_iface", "src_port",
                                "dest_ip", "dest_port", "ipset", "ipset_src", "fwmark", "fwmask",
                                "use_policy", "sticky", "timeout", "logging"
                        })
                        local ok, err = validation.rule(section, values, policies_now, networks_now, {
                                address_lists = has_mwan3_address_lists,
                                extended_rule_selectors = has_mwan3_extended_rule_selectors
                        })
                        if not ok then
                                use_policy:add_error(section, "invalid", translate(err))
                        elseif has_mwan3_extended_rule_selectors and (values.fwmark or "") ~= "" then
                                local overlap, overlap_err = validation.mark_values_overlap(values.fwmask or "", mwan3_internal_mask)
                                if overlap == nil then
                                        use_policy:add_error(section, "invalid", translate("Cannot safely compare this rule's fwmask with mwan3 MMX_MASK: ") .. translate(overlap_err))
                                elseif overlap then
                                        use_policy:add_error(section, "invalid", translate("This rule's fwmask overlaps mwan3 internal MMX_MASK; choose a disjoint mask."))
                                end
                                if pbr_mask then
                                        local pbr_overlap, pbr_err = validation.mark_values_overlap(values.fwmask or "", pbr_mask)
                                        if pbr_overlap == nil then
                                                use_policy:add_error(section, "invalid", translate("Cannot safely compare this rule's fwmask with PBR fw_mask: ") .. translate(pbr_err))
                                        elseif pbr_overlap then
                                                use_policy:add_error(section, "invalid", translate("This rule's fwmask overlaps PBR fw_mask; choose a disjoint mask."))
                                        end
                                end
                        end
                end
        end
end

return m
