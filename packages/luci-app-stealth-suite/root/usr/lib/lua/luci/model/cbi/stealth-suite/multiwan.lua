local sys = require "luci.sys"
local util = require "luci.util"
local fs = require "nixio.fs"
local ownership_validation = require "stealth_suite.ownership_validate"
local pcc_log = "/tmp/stealth-suite-pcc-mark-ui.log"
local m = Map("stealth-suite", translate("Routing & Multi-WAN"),
        translate("Read-only discovery of WAN candidates, PBR, mwan3, mwan4, SQM, routing rules, route tables and mark consumers, plus administrator-declared external resource ownership. External services own their runtime marks/routes/queues; the optional Suite PCC allocator only reserves candidate identifiers and does not install a dataplane."))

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

local allocation = m:section(NamedSection, "multiwan", "module", translate("Suite PCC resource reservation"))
allocation.addremove = false
allocation.description = translate("This is an advisory reservation for a future Suite-owned PCC dataplane. Preflight checks PBR mask separation, active policy-rule selectors, nftables/legacy mark masks, route-table IDs and RPDB priorities. The allocator refuses to compete with installed mwan3, mwan4 or ISP-Split. Plan is read-only; Reserve writes only the Suite UCI reservation record. It does not create routes, ip rules, nftables chains, health probes or traffic balancing.")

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
