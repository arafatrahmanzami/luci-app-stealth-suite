local sys = require "luci.sys"
local validation = require "stealth_suite.presence_validate"

local m = Map("stealth-suite", translate("Presence & Trusted Devices"),
        translate("Read-only wireless/ARP/NDP observations with optional on-demand advisory anchor evaluation. A MAC address is not identity proof and this page does not enforce network access policy."))

local s = m:section(SimpleSection)
s.title = translate("Presence inputs")
s.description = sys.exec("/usr/sbin/stealth-suite presence inspect 2>&1") or translate("Presence telemetry is unavailable.")

local labels = m:section(TypedSection, "device_label", translate("Administrator device labels"))
labels.anonymous = false
labels.addremove = true
labels.template = "cbi/tblsection"
labels.description = translate("Assign a local label to a MAC address observed in the read-only device inventory. Labels do not reserve an address, authenticate a client or automatically allow/deny traffic. Use Firewall & NAT for explicitly scoped forward-filter MAC groups.")

local label = labels:option(Value, "label", translate("Device label"))
label.rmempty = false
label.placeholder = translate("For example: Family tablet")
function label.validate(self, value)
        local checked, err = validation.label(value or "")
        if not checked then return nil, translate(err) end
        return value
end

local mac = labels:option(Value, "mac", translate("MAC address"))
mac.rmempty = false
mac.placeholder = "AA:BB:CC:DD:EE:FF"
function mac.validate(self, value)
        local checked, err = validation.mac(value or "")
        if not checked then return nil, translate(err) end
        return checked
end

local parse_labels = labels.parse
function labels.parse(self, ...)
        parse_labels(self, ...)
        local addresses = {}
        local first_section_by_mac = {}
        local duplicate_section
        for _, section in ipairs(self:cfgsections()) do
                local values = {
                        label = m.uci:get("stealth-suite", section, "label") or "",
                        mac = m.uci:get("stealth-suite", section, "mac") or ""
                }
                local checked, err = validation.device_label(section, values)
                if not checked then
                        mac:add_error(section, "invalid", translate(err))
                else
                        addresses[#addresses + 1] = checked.mac
                        if first_section_by_mac[checked.mac] and not duplicate_section then
                                duplicate_section = section
                        else
                                first_section_by_mac[checked.mac] = section
                        end
                end
        end
        local unique, err = validation.unique_macs(addresses)
        if not unique and duplicate_section then
                mac:add_error(duplicate_section, "invalid", translate(err))
        end
end


local anchors = m:section(TypedSection, "presence_anchor", translate("Presence anchor groups"))
anchors.anonymous = false
anchors.addremove = true
anchors.template = "cbi/tblsection"
anchors.description = translate("Define an on-demand any/all expression over saved MAC addresses. Evaluation uses read-only DHCP/neighbor/Wi-Fi observations, optional time windows, a grace interval and a manual override. No polling daemon or network enforcement is installed; observations are not identity proof.")
local anchor_enabled = anchors:option(Flag, "enabled", translate("Enable evaluation"))
anchor_enabled.default = "0"
anchor_enabled.rmempty = false
local anchor_name = anchors:option(Value, "name", translate("Anchor name"))
anchor_name.rmempty = false
anchor_name.placeholder = translate("For example: Home devices")
function anchor_name.validate(self, value)
        local checked, err = validation.label(value or "")
        if not checked then return nil, translate(err) end
        return value
end
local members = anchors:option(DynamicList, "members", translate("Member MAC addresses"))
members.rmempty = false
members.placeholder = "AA:BB:CC:DD:EE:FF"
function members.validate(self, value)
        local values = type(value) == "table" and value or { value }
        if type(values) == "table" and #values > 64 then
                return nil, translate("An anchor group may contain at most 64 member MAC addresses.")
        end
        local normalized, seen = {}, {}
        for _, address in ipairs(values) do
                local checked, err = validation.mac(address or "")
                if not checked then return nil, translate(err) end
                if seen[checked] then return nil, translate("Duplicate MAC addresses are not allowed in one anchor group.") end
                seen[checked] = true
                normalized[#normalized + 1] = checked
        end
        if #normalized == 0 then return nil, translate("Add at least one member MAC address.") end
        return normalized
end
local match = anchors:option(ListValue, "match", translate("Expression"))
match:value("any", translate("Any member present"))
match:value("all", translate("All members present"))
match.default = "any"
match.rmempty = false
function match.validate(self, value)
        local checked, err = validation.match(value)
        if not checked then return nil, translate(err) end
        return checked
end
local confidence = anchors:option(ListValue, "confidence", translate("Observation confidence"))
confidence:value("wifi", translate("Associated Wi-Fi station only"))
confidence:value("observed", translate("Any current inventory observation"))
confidence.default = "wifi"
confidence.rmempty = false
function confidence.validate(self, value)
        local checked, err = validation.confidence(value)
        if not checked then return nil, translate(err) end
        return checked
end
local grace = anchors:option(Value, "grace_seconds", translate("Grace interval (seconds)"))
grace.datatype = "range(0,86400)"
grace.default = "60"
grace.rmempty = false
function grace.validate(self, value)
        local checked, err = validation.grace_seconds(value)
        if not checked then return nil, translate(err) end
        return checked
end
local schedule = anchors:option(Flag, "schedule_enabled", translate("Restrict evaluation to a time window"))
schedule.default = "0"
schedule.rmempty = false
local start_time = anchors:option(Value, "schedule_start", translate("Schedule start (local time)"))
start_time.default = "00:00"
start_time.rmempty = false
function start_time.validate(self, value)
        local checked, err = validation.time(value or "")
        if not checked then return nil, translate(err) end
        return checked
end
local end_time = anchors:option(Value, "schedule_end", translate("Schedule end (local time)"))
end_time.default = "00:00"
end_time.rmempty = false
function end_time.validate(self, value)
        local checked, err = validation.time(value or "")
        if not checked then return nil, translate(err) end
        return checked
end
local override = anchors:option(ListValue, "override", translate("Manual override"))
override:value("auto", translate("Automatic"))
override:value("force_present", translate("Force present"))
override:value("force_absent", translate("Force absent"))
override.default = "auto"
override.rmempty = false
function override.validate(self, value)
        local checked, err = validation.override(value or "")
        if not checked then return nil, translate(err) end
        return checked
end

local evaluation = m:section(SimpleSection)
evaluation.title = translate("Anchor evaluation")
evaluation.description = sys.exec("/usr/sbin/stealth-suite presence evaluate 2>&1") or translate("Presence evaluation is unavailable.")
local history = m:section(SimpleSection)
history.title = translate("Recent presence transitions")
history.description = sys.exec("/usr/sbin/stealth-suite presence history 2>&1") or translate("Presence history is unavailable.")

return m
