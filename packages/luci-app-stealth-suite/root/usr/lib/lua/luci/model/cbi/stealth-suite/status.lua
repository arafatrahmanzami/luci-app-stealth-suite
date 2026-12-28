local sys = require "luci.sys"

local m = Map("stealth-adblock", translate("Stealth Suite – AdBlock"),
        translate("Router-wide DNS filtering. Devices using this router's DNS service need no per-device setup."))

local s = m:section(NamedSection, "main", "core", translate("Protection and scheduling"))
s.addremove = false

local x = s:option(ListValue, "resolver", translate("DNS resolver adapter"))
x:value("auto", translate("Automatic (dnsmasq first, then supported Unbound/SmartDNS)"))
x:value("dnsmasq", translate("dnsmasq"))
x:value("unbound", translate("Unbound (OpenWrt UCI-managed configuration)"))
x:value("smartdns", translate("SmartDNS (OpenWrt package integration)"))
x.default = "auto"
x.description = translate("Choose one resolver engine for the client-facing DNS path. dnsmasq is the low-resource baseline. SmartDNS is an upstream-selection/cache proxy with domain groups and optional DoT/DoH/DoQ upstreams. Unbound is a recursive caching resolver and can validate DNSSEC only when its validator module and trust anchor are configured; the Status page reports configuration evidence, not a passed live DNSSEC test. SmartDNS and Unbound running together on separate ports is a future mode, not implemented here. See Help & Resolver Guide before switching.")

x = s:option(Value, "dnsmasq_section", translate("dnsmasq UCI section (optional)"))
x.rmempty = true
x:depends("resolver", "dnsmasq")
x:depends("resolver", "auto")
x.description = translate("Leave blank when exactly one dnsmasq instance serves clients. For multi-instance setups, enter the exact client-facing section name. The engine validates it before making changes.")
function x.validate(self, value, section)
        if value and value ~= "" and not value:match("^[A-Za-z0-9_]+$") then
                return nil, translate("Use only letters, numbers and underscore.")
        end
        return value
end

x = s:option(Value, "refresh_interval", translate("Refresh interval (seconds)"))
x.datatype = "uinteger"
x.default = "28800"
x.description = translate("Use sub-hour intervals that divide evenly into 60 minutes, whole hours up to 23 hours, or 24 hours.")
function x.validate(self, value, section)
        local n = tonumber(value)
        if not n or n < 60 or n ~= math.floor(n) or n % 60 ~= 0 then
                return nil, translate("Enter a whole-minute interval of at least 60 seconds.")
        end
        local minutes = n / 60
        if not ((minutes < 60 and 60 % minutes == 0) or (minutes <= 1380 and minutes % 60 == 0) or minutes == 1440) then
                return nil, translate("Use a sub-hour interval that divides evenly into 60, a whole-hour interval up to 23 hours, or 24 hours.")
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

x = s:option(Value, "max_sources", translate("Maximum enabled feed sources"))
x.datatype = "uinteger"
x.default = "32"
x.description = translate("Rejects refresh before downloading when the enabled source count exceeds this bound. Range: 1–256.")
function x.validate(self, value, section)
        local n = tonumber(value)
        if not n or n < 1 or n > 256 or n ~= math.floor(n) then
                return nil, translate("Enter a whole number from 1 to 256.")
        end
        return value
end

x = s:option(Value, "max_source_bytes", translate("Maximum downloaded source size (bytes)"))
x.datatype = "uinteger"
x.default = "4194304"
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
x.default = "250000"
x.description = translate("Caps the combined active rule set. Range: 1–2000000. The starter feeds are sized for this default; lower it for smaller routers or fewer sources.")
function x.validate(self, value, section)
        local n = tonumber(value)
        if not n or n < 1 or n > 2000000 or n ~= math.floor(n) then
                return nil, translate("Enter a whole number from 1 to 2000000.")
        end
        return value
end

x = s:option(Value, "min_valid_entries", translate("Minimum valid entries per applied policy"))
x.datatype = "uinteger"
x.default = "3000"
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
x.description = translate("For dnsmasq, applies only when IPv6 support is detected. Unbound blocks both address families. SmartDNS uses its #4 rule when disabled and # (A+AAAA) when enabled.")
x:depends("resolver", "dnsmasq")
x:depends("resolver", "auto")
x:depends("resolver", "smartdns")

local stats = m:section(NamedSection, "main", "core", translate("Statistics (optional)"))
stats.addremove = false

x = stats:option(Flag, "statistics_enabled", translate("Collect historical DNS statistics"))
x.default = "0"
x.rmempty = false
x.description = translate("Opt-in, low-frequency snapshots for supported Unbound or dnsmasq adapters. dnsmasq requires administrator-enabled logqueries=1; the Suite never enables or changes resolver logging. When enabled, snapshots retain requester-IP query aggregates plus partial sinkhole-response observations. Queried domain names are not stored.")

x = stats:option(ListValue, "statistics_interval_minutes", translate("Statistics snapshot interval"))
x:value("60", translate("Every hour"))
x:value("120", translate("Every 2 hours"))
x:value("180", translate("Every 3 hours"))
x:value("240", translate("Every 4 hours"))
x:value("360", translate("Every 6 hours"))
x:value("720", translate("Every 12 hours"))
x:value("1440", translate("Every 24 hours"))
x.default = "60"
x:depends("statistics_enabled", "1")

x = stats:option(Value, "statistics_retention_days", translate("Statistics history retention (days)"))
x.datatype = "uinteger"
x.default = "7"
x:depends("statistics_enabled", "1")
x.description = translate("Retains Unbound aggregates, dnsmasq requester-IP observations and salted sinkhole-response event fingerprints for 1–30 days; each history is capped at 50,000 rows. DNS response fingerprints contain no query names or clear client addresses. Optional DHCP identity correlation is stored separately.")

 
x = stats:option(Flag, "statistics_include_device_identity", translate("Correlate dnsmasq snapshots with DHCP leases"))
x.default = "0"
x.rmempty = false
x:depends("statistics_enabled", "1")
x:depends("resolver", "dnsmasq")
x:depends("resolver", "auto")
x.description = translate("Optional extra history stores requester IP, DHCP lease MAC address and lease hostname in a separate file. This is best-effort correlation at snapshot time, not authentication: expired/missing leases, IPv6-only clients without an IPv4 lease, MAC randomization and address reuse can prevent or misattribute a match. Off by default; no queried domain names are stored.")
function x.validate(self, value, section)
        local n = tonumber(value)
        if not n or n < 1 or n > 30 or n ~= math.floor(n) then
                return nil, translate("Enter a whole number from 1 to 30.")
        end
        return value
end

local function run_action(self, action)
        if action == "refresh" then
                -- Feed downloads may take several timeouts. Spawn a detached one-shot
                -- job so the LuCI HTTP request returns immediately; the engine's
                -- own mkdir lock prevents overlapping refreshes.
                local rc = sys.call("/bin/sh -c '/usr/sbin/stealth-adblock refresh </dev/null >/tmp/stealth-adblock-refresh.log 2>&1 &'")
                if rc ~= 0 then
                        self.description = translate("Could not start the refresh job. Check router logs.")
                else
                        self.description = translate("Refresh started in the background. Runtime status and output appear below.")
                end
                return
        end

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
        local rc = sys.call("/usr/sbin/stealth-adblock schedule update >/tmp/stealth-adblock-schedule.log 2>&1")
        if rc ~= 0 then
                sys.call("logger -t stealth-suite 'Could not update managed AdBlock schedule after LuCI settings commit'")
        end
end

local status = m:section(SimpleSection)
status.title = translate("Runtime status")
status.description = translate("Statistics are shown only when a compatible metrics adapter is available; query counters are never invented.")
status.template = "stealth-suite/status"

return m
