local sys = require "luci.sys"
local util = require "luci.util"
local fs = require "nixio.fs"
local ownership_validation = require "stealth_suite.ownership_validate"
local pcc_log = "/tmp/stealth-suite-pcc-mark-ui.log"
local m = Map("stealth-suite", translate("Routing & Multi-WAN"),
        translate("Read-only discovery of WAN candidates, PBR, mwan3, mwan4, SQM, routing rules, route tables and mark consumers, plus administrator-declared external resource ownership. External services own their runtime marks/routes/queues. The separate opt-in Suite IPv4 PCC profile below installs its own confirmed routing and nftables dataplane using resources reserved by the allocator."))

local function pcc_invoke(args)
        local words = {
                util.shellquote("/usr/sbin/stealth-suite"),
                util.shellquote("multiwan"),
                util.shellquote("mark")
        }
        for _, value in ipairs(args) do
                words[#words + 1] = util.shellquote(tostring(value))
        end
        local command = table.concat(words, " ") .. " >" .. util.shellquote(pcc_log) .. " 2>&1"
        local rc = sys.call(command)
        return rc, fs.readfile(pcc_log) or ""
end

local function pcc_status()
        return sys.exec("/usr/sbin/stealth-suite multiwan mark status 2>&1") or
                translate("PCC mark reservation status is unavailable.")
end

local function pcc_runtime_invoke(args)
        local words = {
                util.shellquote("/usr/sbin/stealth-suite"),
                util.shellquote("multiwan"),
                util.shellquote("pcc")
        }
        for _, value in ipairs(args) do
                words[#words + 1] = util.shellquote(tostring(value))
        end
        local command = table.concat(words, " ") .. " >" .. util.shellquote(pcc_log) .. " 2>&1"
        local rc = sys.call(command)
        return rc, fs.readfile(pcc_log) or ""
end

local pcc_runtime = m:section(NamedSection, "main", "pcc", translate("Standalone weighted PCC profile"))
pcc_runtime.addremove = false
pcc_runtime.description = translate("IPv4 weighted per-connection balancing with optional IPv6 balancing. Each family uses independent nftables classification and family-specific routes/rules while sharing the reserved per-WAN marks and table IDs. Optional per-family ICMP checks are independent and run only during Validate/Apply/Refresh and selected netifd events; they are event-driven by default; optional periodic monitoring can be enabled separately. Configure masquerading/return routing in each required fw4 WAN zone separately: PCC does not create NAT or edit fw4.")

local pcc_enabled = pcc_runtime:option(Flag, "enabled", translate("Enable PCC profile"))
pcc_enabled.default = "0"
pcc_enabled.rmempty = false
pcc_enabled.description = translate("Configuration only. Use Validate, Apply and Confirm below to activate the runtime dataplane.")

local client_group = pcc_runtime:option(ListValue, "client_group", translate("Client interface group"))
client_group:value("", translate("-- select --"))
m.uci:foreach("stealth-suite", "interface_group", function(section)
        if section.enabled == "1" then
                client_group:value(section[".name"], section.name or section[".name"])
        end
end)
client_group.rmempty = false
client_group.description = translate("Forwarded IPv4 clients and, when enabled, IPv6 clients entering these resolved Linux devices are balanced. Only choose networks you intend to distribute across the configured WANs.")

local router_output = pcc_runtime:option(Flag, "router_output_enabled", translate("Also balance router-originated connections"))
router_output.default = "0"
router_output.rmempty = false
router_output.description = translate("Optional output route-chain for IPv4 and, when enabled, IPv6. This includes router services such as DNS clients; review local-service and source-address requirements before enabling.")
local pcc_ipv6 = pcc_runtime:option(Flag, "ipv6_enabled", translate("Enable IPv6 PCC"))
pcc_ipv6.default = "0"
pcc_ipv6.rmempty = false
pcc_ipv6.description = translate("Disabled by default. IPv6 uses its own weighted map, route/rule snapshots and rollback path. IPv6-less or unhealthy IPv6 WANs are excluded independently; when no IPv6 lane remains, healthy IPv4 lanes can continue as an IPv4-only map. Optional IPv6 health checks are configured independently per WAN below.")

local pcc_weight_mode = pcc_runtime:option(ListValue, "weight_mode", translate("PCC weight source"))
pcc_weight_mode:value("manual", translate("Manual per-WAN weights"))
pcc_weight_mode:value("sqm_upload", translate("Derive from SQM upload rates"))
pcc_weight_mode:value("sqm_download", translate("Derive from SQM download rates"))
pcc_weight_mode.default = "manual"
pcc_weight_mode.rmempty = false
pcc_weight_mode.description = translate("Manual is the default. Rate-derived modes require exactly one enabled SQM queue on each up logical WAN, matched to its live netifd l3_device, with a positive integer rate up to 8000000 kbit/s in the selected direction. Family weights are normalized independently over WANs with valid routes and health checks. PCC reads /etc/config/sqm only; it does not change SQM settings or qdiscs, and recalculates only during validation/apply/refresh or existing interface events.")

local pcc_timeout = pcc_runtime:option(Value, "confirm_timeout", translate("Apply confirmation timeout (seconds)"))
pcc_timeout.datatype = "range(30,600)"
pcc_timeout.default = "90"
pcc_timeout.rmempty = false

local pcc_health_monitor = pcc_runtime:option(Flag, "health_monitor_enabled", translate("Enable automatic upstream health monitoring"))
pcc_health_monitor.default = "0"
pcc_health_monitor.rmempty = false
pcc_health_monitor.description = translate("Disabled by default. When enabled, a lightweight procd service checks configured IPv4/IPv6 targets at the interval below. It refreshes only when the eligible WAN route set changes; unchanged cycles do not rewrite routes or nftables. Enable only when one or more per-WAN health checks are configured.")
local pcc_health_interval = pcc_runtime:option(Value, "health_monitor_interval", translate("Health-monitor interval (seconds)"))
pcc_health_interval.datatype = "range(15,3600)"
pcc_health_interval.default = "60"
pcc_health_interval.rmempty = false
pcc_health_interval:depends("health_monitor_enabled", "1")
pcc_health_interval.description = translate("Delay after each complete probe cycle. Allowed range: 15–3600 seconds; this is not a strict deadline when probes take longer.")

local pcc_uplinks = m:section(TypedSection, "pcc_uplink", translate("PCC uplinks and weights"))
pcc_uplinks.anonymous = false
pcc_uplinks.addremove = true
pcc_uplinks.template = "cbi/tblsection"
pcc_uplinks.description = translate("Each enabled row is assigned a reserved mark value and table/priority shared across the independent IPv4 and optional IPv6 routing namespaces. Manual weights are relative shares of new connections; SQM-derived mode scales shares from configured shaping rates. Each active family requires exactly one default route per WAN; ambiguous/multipath routes are rejected.")
local uplink_enabled = pcc_uplinks:option(Flag, "enabled", translate("Enabled"))
uplink_enabled.default = "0"
uplink_enabled.rmempty = false
local uplink_network = pcc_uplinks:option(ListValue, "network", translate("Logical WAN network"))
m.uci:foreach("network", "interface", function(section)
        uplink_network:value(section[".name"], section[".name"])
end)
uplink_network.rmempty = false
local uplink_weight = pcc_uplinks:option(Value, "weight", translate("Relative weight"))
uplink_weight.datatype = "range(1,100)"
uplink_weight.default = "1"
uplink_weight.rmempty = false

local health_enabled = pcc_uplinks:option(Flag, "health_check_enabled", translate("Enable upstream reachability checks"))
health_enabled.default = "0"
health_enabled.rmempty = false
health_enabled.description = translate("Disabled by default. When enabled, at least one configured numeric IPv4 target must answer through this WAN; an unresponsive WAN is excluded from the next PCC build/refresh. ICMP may be filtered by the target network.")
local health_target = pcc_uplinks:option(Value, "health_target", translate("Health target IPv4 address"))
health_target.datatype = "ip4addr"
health_target.placeholder = "1.1.1.1"
health_target.rmempty = true
health_target.description = translate("Optional first numeric IPv4 probe target; no DNS lookup is used.")
local health_target2 = pcc_uplinks:option(Value, "health_target2", translate("Second health target IPv4 address"))
health_target2.datatype = "ip4addr"
health_target2.placeholder = "9.9.9.9"
health_target2.rmempty = true
health_target2.description = translate("Optional distinct second target. At least one configured target must answer.")
local health_timeout = pcc_uplinks:option(Value, "health_timeout", translate("Health probe timeout (seconds)"))
health_timeout.datatype = "range(1,5)"
health_timeout.default = "2"
health_timeout.rmempty = false
health_timeout.description = translate("One IPv4 ICMP echo attempt per target. Probes run only during validation, apply, refresh or matching WAN netifd events; the optional PCC health monitor can repeat checks at its configured interval.")
local health_ipv6_enabled = pcc_uplinks:option(Flag, "health_ipv6_enabled", translate("Enable IPv6 upstream reachability checks"))
health_ipv6_enabled.default = "0"
health_ipv6_enabled.rmempty = false
health_ipv6_enabled.description = translate("Independent of IPv4 health. A failed IPv6 probe set excludes only this WAN's IPv6 lane; the IPv4 route can remain eligible. Requires the ping6 command provided by the firmware's BusyBox package.")
local health_ipv6_target = pcc_uplinks:option(Value, "health_ipv6_target", translate("Health target IPv6 address"))
health_ipv6_target.datatype = "ip6addr"
health_ipv6_target.placeholder = "2001:4860:4860::8888"
health_ipv6_target.rmempty = true
health_ipv6_target:depends("health_ipv6_enabled", "1")
health_ipv6_target.description = translate("Optional numeric IPv6 address without a prefix or hostname.")
local health_ipv6_target2 = pcc_uplinks:option(Value, "health_ipv6_target2", translate("Second health target IPv6 address"))
health_ipv6_target2.datatype = "ip6addr"
health_ipv6_target2.placeholder = "2606:4700:4700::1111"
health_ipv6_target2.rmempty = true
health_ipv6_target2:depends("health_ipv6_enabled", "1")
health_ipv6_target2.description = translate("Optional distinct second IPv6 address. At least one configured target must answer.")
local health_ipv6_timeout = pcc_uplinks:option(Value, "health_ipv6_timeout", translate("IPv6 health probe timeout (seconds)"))
health_ipv6_timeout.datatype = "range(1,5)"
health_ipv6_timeout.default = "2"
health_ipv6_timeout.rmempty = false
health_ipv6_timeout:depends("health_ipv6_enabled", "1")
health_ipv6_timeout.description = translate("One ping6 attempt per target, bound to the WAN device. Checks run only during validation/apply/refresh and matching netifd events; the optional PCC health monitor can repeat checks at its configured interval.")

local pcc_policies = m:section(TypedSection, "pcc_policy", translate("Per-device WAN pinning"))
pcc_policies.anonymous = false
pcc_policies.addremove = true
pcc_policies.template = "cbi/tblsection"
pcc_policies.description = translate("Optional static source-MAC policies for new forwarded connections. A matching device is pinned to one configured PCC uplink using the Suite-reserved mark for that WAN; existing conntrack entries keep their current mark. If that WAN has no eligible route in a family, that family's policy is omitted and the device falls back to the normal weighted lanes. MAC randomization/spoofing is not authenticated identity. Policies are disabled by default and still require PCC Validate, Apply and Confirm.")
local pcc_policy_enabled = pcc_policies:option(Flag, "enabled", translate("Enabled"))
pcc_policy_enabled.default = "0"
pcc_policy_enabled.rmempty = false
local pcc_policy_mac = pcc_policies:option(Value, "source_mac", translate("Device source MAC"))
pcc_policy_mac.rmempty = false
pcc_policy_mac.placeholder = "02:00:00:00:00:20"
function pcc_policy_mac.validate(self, value)
        if value == nil or value == "" or not value:match("^[%x][%x]:[%x][%x]:[%x][%x]:[%x][%x]:[%x][%x]:[%x][%x]$") then
                return nil, translate("Enter a MAC address as six two-digit hexadecimal octets.")
        end
        value = value:lower()
        local first_octet = tonumber(value:sub(2, 2), 16)
        if first_octet == nil or first_octet % 2 ~= 0 or
           value == "00:00:00:00:00:00" or value == "ff:ff:ff:ff:ff:ff" then
                return nil, translate("Use a non-zero unicast MAC address.")
        end
        return value
end
local pcc_policy_uplink = pcc_policies:option(ListValue, "uplink", translate("Pinned PCC uplink"))
pcc_policy_uplink.rmempty = false
m.uci:foreach("stealth-suite", "pcc_uplink", function(section)
        if section.enabled == "1" then
                pcc_policy_uplink:value(section[".name"], section.name or section.network or section[".name"])
        end
end)
local pcc_policy_family = pcc_policies:option(ListValue, "family", translate("Address family"))
pcc_policy_family:value("ipv4", "IPv4")
pcc_policy_family:value("ipv6", "IPv6")
pcc_policy_family:value("both", translate("IPv4 + IPv6"))
pcc_policy_family.default = "ipv4"
pcc_policy_family.rmempty = false

local pcc_runtime_status = m:section(SimpleSection)
pcc_runtime_status.title = translate("PCC runtime status")
pcc_runtime_status.description = sys.exec("/usr/sbin/stealth-suite multiwan pcc status 2>&1") or
        translate("PCC runtime status is unavailable.")

local pcc_runtime_result = m:section(SimpleSection)
pcc_runtime_result.title = translate("Last PCC operation")
pcc_runtime_result.description = translate("No PCC runtime operation has been run from this page.")

local function pcc_runtime_button(option, args, style)
        option.inputtitle = option.title
        option.inputstyle = style or "apply"
        option.write = function(self, section)
                local rc, output = pcc_runtime_invoke(args)
                pcc_runtime_result.description = translate("Exit status: ") .. tostring(rc) .. "\n" .. output
                pcc_runtime_status.description = sys.exec("/usr/sbin/stealth-suite multiwan pcc status 2>&1") or
                        translate("PCC runtime status is unavailable.")
        end
end

local pcc_validate = pcc_runtime:option(Button, "_pcc_validate", translate("Validate PCC profile"))
pcc_runtime_button(pcc_validate, { "validate" }, "apply")
local pcc_refresh = pcc_runtime:option(Button, "_pcc_refresh", translate("Refresh confirmed profile from current WAN routes"))
pcc_runtime_button(pcc_refresh, { "refresh" }, "apply")
local pcc_apply = pcc_runtime:option(Button, "_pcc_apply", translate("Apply with timed rollback"))
pcc_runtime_button(pcc_apply, { "apply" }, "apply")
local pcc_confirm = pcc_runtime:option(Button, "_pcc_confirm", translate("Confirm pending PCC change"))
pcc_runtime_button(pcc_confirm, { "confirm" }, "apply")
local pcc_rollback = pcc_runtime:option(Button, "_pcc_rollback", translate("Roll back pending PCC change"))
pcc_runtime_button(pcc_rollback, { "rollback" }, "reset")
local pcc_disable = pcc_runtime:option(Button, "_pcc_disable", translate("Disable confirmed PCC dataplane"))
pcc_runtime_button(pcc_disable, { "disable" }, "reset")

local allocation = m:section(NamedSection, "multiwan", "module", translate("Suite PCC resource reservation"))
allocation.addremove = false
allocation.description = translate("This reservation action only records the Suite-owned mark slice, route-table range and RPDB priority range after collision checks. It does not itself create routes, ip rules, nftables chains, health probes or traffic balancing. The standalone weighted PCC profile above consumes the reservation through its separate timed Apply/Confirm transaction. The allocator refuses to compete with installed mwan3, mwan4 or ISP-Split.")

local function transient(option)
        option.rmempty = true
        function option.write(self, section, value) end
        function option.remove(self, section) end
        return option
end

local lanes = transient(allocation:option(ListValue, "_pcc_lanes", translate("Number of uplink slots")))
lanes:value("2", "2")
lanes:value("3", "3")
lanes:value("4", "4")
lanes.default = "4"
lanes.description = translate("Reserve 2–4 distinct mark values, routing-table IDs and rule priorities. This setting is used only by the buttons below; it is not saved as active routing configuration.")

local pcc_state = allocation:option(DummyValue, "_pcc_state", translate("Current reservation"))
pcc_state.rawhtml = false
pcc_state.default = pcc_status()

local pcc_result = allocation:option(DummyValue, "_pcc_result", translate("Last operation"))
pcc_result.rawhtml = false
pcc_result.default = translate("No PCC reservation operation has been run from this page.")

local plan = allocation:option(Button, "_pcc_plan", translate("Plan allocation"))
plan.inputtitle = translate("Plan only")
plan.inputstyle = "apply"
plan.write = function(self, section)
        local count = lanes:formvalue(section) or "4"
        if count ~= "2" and count ~= "3" and count ~= "4" then
                pcc_result.default = translate("Choose 2, 3 or 4 uplink slots.")
                return
        end
        local rc, result = pcc_invoke({ "plan", count })
        pcc_result.default = translate("Exit status: ") .. tostring(rc) .. "\n" .. result
        pcc_state.default = pcc_status()
end

local reserve = allocation:option(Button, "_pcc_reserve", translate("Reserve identifiers"))
reserve.inputtitle = translate("Reserve")
reserve.inputstyle = "apply"
reserve.write = function(self, section)
        local count = lanes:formvalue(section) or "4"
        if count ~= "2" and count ~= "3" and count ~= "4" then
                pcc_result.default = translate("Choose 2, 3 or 4 uplink slots.")
                return
        end
        local rc, result = pcc_invoke({ "reserve", count })
        pcc_result.default = translate("Exit status: ") .. tostring(rc) .. "\n" .. result
        pcc_state.default = pcc_status()
end

local release = allocation:option(Button, "_pcc_release", translate("Release reservation"))
release.inputtitle = translate("Release")
release.inputstyle = "reset"
release.write = function(self, section)
        local rc, result = pcc_invoke({ "release" })
        pcc_result.default = translate("Exit status: ") .. tostring(rc) .. "\n" .. result
        pcc_state.default = pcc_status()
end



local discovery = m:section(SimpleSection)
discovery.title = translate("On-demand WAN discovery")
discovery.description = translate("Reopening the page rescans active routes and logical uplink candidates. Candidate detection is advisory; verify gateways, modem state, metering and return paths before configuring a manager.")
local candidates = discovery:option(DummyValue, "_wan_candidates", translate("WAN candidates"))
candidates.rawhtml = false
candidates.default = sys.exec("/usr/sbin/stealth-suite wan discover 2>&1") or translate("WAN discovery is unavailable.")

local ownership = m:section(SimpleSection)
ownership.title = translate("Routing integration and observed ownership")
ownership.description = sys.exec("/usr/sbin/stealth-suite multiwan inspect 2>&1") or translate("Routing diagnostics are unavailable.")

local ledger = m:section(TypedSection, "backend_ownership", translate("Declared external ownership ledger"))
ledger.anonymous = true
ledger.addremove = true
ledger.template = "cbi/tblsection"
ledger.description = translate("Record resources assigned to external packages, services or custom scripts: fwmark masks, route-table IDs, ip-rule priorities, Linux interfaces or qdiscs. These are administrator declarations only: they do not reserve kernel resources or prove runtime use. The Suite PCC preflight honors declared mark masks, route-table IDs and rule priorities, and also checks observed runtime state before writing its own advisory reservation.")

local record_enabled = ledger:option(Flag, "enabled", translate("Include declaration"))
record_enabled.default = "1"
record_enabled.rmempty = false

local backend = ledger:option(ListValue, "backend", translate("Backend class"))
for _, value in ipairs({ "pbr", "mwan3", "mwan4", "sqm", "firewall", "netifd", "custom" }) do
        backend:value(value, value)
end
backend.rmempty = false

local owner = ledger:option(Value, "owner", translate("Owner / package / service"))
owner.rmempty = false
owner.placeholder = "wireguard-policy or sqm-scripts"

local resource = ledger:option(ListValue, "resource", translate("Owned resource"))
resource:value("fwmark_mask", translate("Packet mark mask"))
resource:value("routing_table", translate("Routing table ID"))
resource:value("rule_priority", translate("ip rule priority"))
resource:value("interface", translate("Linux interface"))
resource:value("qdisc", translate("Queue discipline"))
resource.rmempty = false

local object_id = ledger:option(Value, "object_id", translate("Object ID / name"))
object_id.rmempty = false
object_id.placeholder = "vpn_mark_bits or wan_upload"

local value = ledger:option(Value, "value", translate("Resource value"))
value.rmempty = false
value.placeholder = "0x0000000f, 100, 2000, eth0.2 or cake"

local notes = ledger:option(Value, "notes", translate("Notes"))
notes.rmempty = true
notes.description = translate("Optional single-line explanation, maximum 160 characters.")

-- Validate complete records before CBI persists them. This is a local
-- declaration ledger only; no external package or kernel resource is touched.
local parse_ownership_ledger = ledger.parse
function ledger.parse(self, ...)
        parse_ownership_ledger(self, ...)
        local seen = {}
        for _, section in ipairs(self:cfgsections()) do
                local values = {}
                for _, key in ipairs({ "enabled", "backend", "owner", "resource", "object_id", "value", "notes" }) do
                        values[key] = m.uci:get("stealth-suite", section, key)
                end
                local ok, err = ownership_validation.entry(section, values, seen)
                if not ok then
                        value:add_error(section, "invalid", translate(err))
                end
        end
end

return m
