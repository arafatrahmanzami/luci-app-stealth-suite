local sys = require "luci.sys"
local ownership_validation = require "stealth_suite.ownership_validate"
local m = Map("stealth-suite", translate("Routing & Multi-WAN"),
        translate("Read-only discovery of WAN candidates, PBR, mwan3, mwan4, SQM, routing rules, route tables and mark consumers, plus administrator-declared external resource ownership. External services own runtime marks/routes/queues; Stealth Suite does not allocate or reserve them."))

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
ledger.description = translate("Record resources assigned to external packages, services or custom scripts: fwmark masks, route-table IDs, ip-rule priorities, Linux interfaces or qdiscs. These are administrator declarations only. They do not reserve kernel resources, prove runtime use, change external configs, or make any mark bit safe to allocate. Review the read-only overlap report above after adding records.")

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
