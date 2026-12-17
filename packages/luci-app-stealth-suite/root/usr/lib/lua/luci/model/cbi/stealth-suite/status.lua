local sys = require "luci.sys"

local m = Map("stealth-adblock", translate("Stealth Suite – AdBlock"),
        translate("Router-wide DNS filtering. Devices using this router's DNS service need no per-device setup."))

local s = m:section(NamedSection, "main", "core", translate("Protection and scheduling"))
s.addremove = false

local x = s:option(Value, "refresh_interval", translate("Refresh interval (seconds)"))
x.datatype = "uinteger"
x.default = "28800"
x.description = translate("Use whole minutes up to 59 minutes, whole hours up to 23 hours, or 24 hours.")
function x.validate(self, value, section)
        local n = tonumber(value)
        if not n or n < 60 or n ~= math.floor(n) or n % 60 ~= 0 then
                return nil, translate("Enter a whole-minute interval of at least 60 seconds.")
        end
        local minutes = n / 60
        if not (minutes < 60 or (minutes <= 1380 and minutes % 60 == 0) or minutes == 1440) then
                return nil, translate("This interval cannot be represented by the current cron scheduler.")
        end
        return value
end

x = s:option(Flag, "refresh_on_boot", translate("Refresh feeds after boot"))
x.default = "1"
x.rmempty = false

x = s:option(Value, "boot_delay", translate("Boot refresh delay (seconds)"))
x.datatype = "uinteger"
x.default = "20"
x.description = translate("The one-shot boot refresh is limited to a 0–600 second delay.")
function x.validate(self, value, section)
        local n = tonumber(value)
        if not n or n < 0 or n > 600 or n ~= math.floor(n) then
                return nil, translate("Enter a whole number from 0 to 600.")
        end
        return value
end

x = s:option(Value, "history_retention_days", translate("Feed history retention (days)"))
x.datatype = "uinteger"
x.default = "30"
x.description = translate("Keeps source-level update outcomes only, not requested domains or browsing history. Range: 1–3650 days; storage is additionally capped at 500 records.")
function x.validate(self, value, section)
        local n = tonumber(value)
        if not n or n < 1 or n > 3650 or n ~= math.floor(n) then
                return nil, translate("Enter a whole number from 1 to 3650.")
        end
        return value
end

x = s:option(Flag, "require_wan", translate("Require WAN connectivity before refreshing"))
x.default = "0"
x.rmempty = false

x = s:option(Value, "wan_interface", translate("WAN logical interface"))
x.default = "wan"
x:depends("require_wan", "1")
x.description = translate("Used only when WAN connectivity is required; commonly wan, but configurable for derivatives.")
function x.validate(self, value, section)
        if not value or not value:match("^[A-Za-z0-9_-]+$") then
                return nil, translate("Use only letters, numbers, underscore and hyphen.")
        end
        return value
end

x = s:option(Value, "timeout", translate("Default feed timeout (seconds)"))
x.datatype = "uinteger"
x.default = "30"
x.description = translate("Applied when a source does not define its own timeout. Range: 1–1800 seconds.")
function x.validate(self, value, section)
        local n = tonumber(value)
        if not n or n < 1 or n > 1800 or n ~= math.floor(n) then
                return nil, translate("Enter a whole number from 1 to 1800.")
        end
        return value
end

x = s:option(Value, "retries", translate("Default download retries"))
x.datatype = "uinteger"
x.default = "2"
x.description = translate("Applied when a source does not define its own retry count. Range: 0–5.")
function x.validate(self, value, section)
        local n = tonumber(value)
        if not n or n < 0 or n > 5 or n ~= math.floor(n) then
                return nil, translate("Enter a whole number from 0 to 5.")
        end
        return value
end

x = s:option(Value, "max_source_bytes", translate("Maximum downloaded source size (bytes)"))
x.datatype = "uinteger"
x.default = "2097152"
x.description = translate("Hard limit for each raw feed download; bounded to 1 KiB–100 MiB.")
function x.validate(self, value, section)
        local n = tonumber(value)
        if not n or n < 1024 or n > 104857600 or n ~= math.floor(n) then
                return nil, translate("Enter a whole number from 1024 to 104857600 bytes.")
        end
        return value
end

x = s:option(Value, "max_total_bytes", translate("Maximum normalized cache size (bytes)"))
x.datatype = "uinteger"
x.default = "8388608"
x.description = translate("Aggregate normalized source cache budget; bounded to 1 KiB–128 MiB.")
function x.validate(self, value, section)
        local n = tonumber(value)
        if not n or n < 1024 or n > 134217728 or n ~= math.floor(n) then
                return nil, translate("Enter a whole number from 1024 to 134217728 bytes.")
        end
        return value
end

x = s:option(Value, "max_entries", translate("Maximum active domain rules"))
x.datatype = "uinteger"
x.default = "100000"
x.description = translate("Caps the combined active rule set. Range: 1–2000000.")
function x.validate(self, value, section)
        local n = tonumber(value)
        if not n or n < 1 or n > 2000000 or n ~= math.floor(n) then
                return nil, translate("Enter a whole number from 1 to 2000000.")
        end
        return value
end

x = s:option(Value, "min_valid_entries", translate("Minimum valid entries per applied policy"))
x.datatype = "uinteger"
x.default = "1"
x.description = translate("Rejects empty or unexpectedly small merged results. Range: 1–2000000.")
function x.validate(self, value, section)
        local n = tonumber(value)
        if not n or n < 1 or n > 2000000 or n ~= math.floor(n) then
                return nil, translate("Enter a whole number from 1 to 2000000.")
        end
        return value
end

x = s:option(Flag, "block_ipv6", translate("Return null IPv6 answers for blocked domains"))
x.default = "1"
x.rmempty = false
x.description = translate("Applied only when the installed dnsmasq build reports IPv6 support.")

local function run_action(self, action)
        local log = "/tmp/stealth-adblock-luci-action.log"
        local rc = sys.call("/usr/sbin/stealth-adblock " .. action .. " >" .. log .. " 2>&1")
        local f = io.open(log, "a")
        if f then
                f:write("\nexit_status=" .. tostring(rc) .. "\n")
                f:close()
        end
        if rc ~= 0 then
                self.description = translate("Action failed. See the latest action output below.")
        else
                self.description = translate("Action completed. See the latest action output below.")
        end
end

local actions = m:section(SimpleSection)
actions.title = translate("Protection controls")

local b = actions:option(Button, "_enable", translate("Enable protection"))
b.inputtitle = translate("Enable")
b.inputstyle = "apply"
b.write = function(self, section) run_action(self, "enable") end

b = actions:option(Button, "_disable", translate("Disable protection"))
b.inputtitle = translate("Disable")
b.inputstyle = "reset"
b.write = function(self, section) run_action(self, "disable") end

b = actions:option(Button, "_pause", translate("Pause automatic updates"))
b.inputtitle = translate("Pause updates")
b.inputstyle = "reset"
b.write = function(self, section) run_action(self, "pause") end

b = actions:option(Button, "_resume", translate("Resume automatic updates"))
b.inputtitle = translate("Resume updates")
b.inputstyle = "apply"
b.write = function(self, section) run_action(self, "resume") end

b = actions:option(Button, "_refresh", translate("Refresh feeds now"))
b.inputtitle = translate("Refresh now")
b.inputstyle = "apply"
b.write = function(self, section) run_action(self, "refresh") end

b = actions:option(Button, "_apply", translate("Apply cached rules"))
b.inputtitle = translate("Apply")
b.inputstyle = "apply"
b.write = function(self, section) run_action(self, "apply") end

b = actions:option(Button, "_rollback", translate("Restore previous DNS policy"))
b.inputtitle = translate("Rollback")
b.inputstyle = "reset"
b.write = function(self, section) run_action(self, "rollback") end

m.on_after_commit = function(self)
        -- Rebuild only the managed scheduler block after a settings save.
        -- The engine preserves all unrelated root-crontab entries.
        sys.call("/usr/sbin/stealth-adblock schedule update >/tmp/stealth-adblock-schedule.log 2>&1")
end

local status = m:section(SimpleSection)
status.title = translate("Runtime status")
status.description = translate("Statistics are shown only when a compatible metrics adapter is available; query counters are never invented.")
status.template = "stealth-suite/status"

return m
