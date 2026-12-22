local sys = require "luci.sys"
local m = Map("stealth-suite", translate("System Hardening & Tunables"),
        translate("Manage a validated Linux sysctl subset. Every parameter is off by default; values are applied only when the module is enabled. Original values are recorded and restored only when Stealth Suite can verify that it still owns the active value."))

local module = m:section(NamedSection, "tunables", "module", translate("Tunables module"))
module.addremove = false
local enabled = module:option(Flag, "enabled", translate("Enable managed tunables"))
enabled.default = "0"
enabled.rmempty = false
enabled.description = translate("Disabling this module attempts to restore each original value without overwriting a later administrator change.")

local t = m:section(TypedSection, "tunable", translate("Validated Linux parameters"))
t.anonymous = false
t.addremove = false
t.sortable = false
t.template = "cbi/tblsection"
t.description = translate("The validated baseline and four optional conntrack parameters are writable. Conntrack settings are opt-in and may be unavailable when the kernel module is not loaded. The wider dynamic catalogue and per-interface/module tuning are still in development.")

local name = t:option(DummyValue, "name", translate("Kernel parameter"))
name.rawhtml = false

local active = t:option(Flag, "enabled", translate("Apply"))
active.default = "0"
active.rmempty = false
active.description = translate("Enable this parameter as part of the managed profile.")

local value = t:option(Value, "value", translate("Value"))
value.datatype = "uinteger"
value.rmempty = false
value.default = "0"
function value.validate(self, v, section)
        local n = tonumber(v)
        if not n or n < 0 or n ~= math.floor(n) then
                return nil, translate("Enter a non-negative whole number.")
        end
        if section == "tcp_syncookies" or section == "ipv4_redirects" or section == "ipv6_redirects" then
                if n > 1 then return nil, translate("This parameter accepts only 0 or 1.") end
        elseif section == "icmp_ratelimit" then
                if n > 60000 then return nil, translate("Maximum value is 60000.") end
        elseif section == "rmem_max" or section == "wmem_max" then
                if n < 4096 or n > 16777216 then return nil, translate("Use a value from 4096 to 16777216.") end
        elseif section == "conntrack_max" then
                if n < 1024 or n > 32768 then return nil, translate("Use a conservative connection-table limit from 1024 to 32768.") end
        elseif section == "conntrack_tcp_established" then
                if n < 60 or n > 604800 then return nil, translate("Use a timeout from 60 to 604800 seconds.") end
        elseif section == "conntrack_udp_timeout" then
                if n < 10 or n > 600 then return nil, translate("Use a timeout from 10 to 600 seconds.") end
        elseif section == "conntrack_udp_stream" then
                if n < 10 or n > 3600 then return nil, translate("Use a timeout from 10 to 3600 seconds.") end
        else
                return nil, translate("This tunable is not in the supported allowlist.")
        end
        return v
end

m.on_after_commit = function(self)
        local rc = sys.call("/usr/sbin/stealth-suite tunables apply >/tmp/stealth-suite-tunables-apply.log 2>&1")
        if rc ~= 0 then
                sys.call("logger -t stealth-suite 'Managed tunables apply failed; inspect /tmp/stealth-suite-tunables-apply.log'")
        end
end

local catalogue = m:section(SimpleSection)
catalogue.title = translate("Dynamic kernel and device catalogue (read-only)")
catalogue.description = translate("Discovers available /proc/sys values, loaded module parameters, selected network queue settings and boot command-line parameters. Discovery does not make a parameter writable; only the ten explicitly validated parameters above can be changed.") .. "\n\n" .. (sys.exec("/usr/sbin/stealth-suite tunables catalog all 80 2>&1") or translate("Catalogue unavailable."))

local s = m:section(SimpleSection)
s.title = translate("Runtime values and apply status")
s.description = (sys.exec("/usr/sbin/stealth-suite tunables list 2>&1") or translate("Tunables inventory is unavailable.")) .. "\n\n" .. (sys.exec("cat /tmp/stealth-suite-tunables-apply.log 2>/dev/null") or "")

return m
