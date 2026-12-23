local sys = require "luci.sys"
local validation = require "stealth_suite.presence_validate"

local m = Map("stealth-suite", translate("Presence & Trusted Devices"),
        translate("Read-only discovery of wireless station and ARP/NDP observations. Saved device labels are local metadata; a MAC address is not authentication and this page does not enforce access policy."))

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

return m
