local sys = require "luci.sys"
local fs = require "nixio.fs"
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
t.description = translate("The validated baseline, four optional TCP lifecycle controls and four conntrack parameters are writable. TCP lifecycle and conntrack settings are opt-in; optional kernel keys may be unavailable on some builds. Per-interface IPv4/IPv6 tunables are available below; dynamic module and driver writes remain read-only.")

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
        elseif section == "tcp_fin_timeout" then
                if n < 10 or n > 120 then return nil, translate("Use a FIN timeout from 10 to 120 seconds.") end
        elseif section == "tcp_keepalive_time" then
                if n < 60 or n > 86400 then return nil, translate("Use a keepalive idle time from 60 to 86400 seconds.") end
        elseif section == "tcp_keepalive_intvl" then
                if n < 10 or n > 300 then return nil, translate("Use a keepalive interval from 10 to 300 seconds.") end
        elseif section == "tcp_keepalive_probes" then
                if n < 1 or n > 15 then return nil, translate("Use 1 to 15 keepalive probes.") end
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

local it = m:section(TypedSection, "interface_tunable", translate("Per-interface IPv4/IPv6 tunables"))
it.anonymous = false
it.addremove = true
it.sortable = false
it.template = "cbi/tblsection"
it.description = translate("These settings apply to currently present Linux interfaces only. The backend accepts a strict allowlist, records original values per interface, restores only values it still owns, and refuses to discard state while an interface is absent. Forwarding and IPv6 disable controls are intentionally excluded.")

local iface = it:option(ListValue, "interface", translate("Linux interface"))
iface.rmempty = false
local iface_iter = fs.dir("/sys/class/net")
local first_iface
if iface_iter then
        for ifname in iface_iter do
                if #ifname <= 15 and ifname:match("^[%w_.-]+$") then
                        iface:value(ifname, ifname)
                        first_iface = first_iface or ifname
                end
        end
end
iface.default = first_iface

local family = it:option(ListValue, "family", translate("Address family"))
family:value("ipv4", "IPv4")
family:value("ipv6", "IPv6")
family.default = "ipv4"
family.rmempty = false

local parameter = it:option(ListValue, "parameter", translate("Kernel parameter"))
parameter:value("rp_filter", "Reverse-path filtering (IPv4, 0–2)")
parameter:value("accept_redirects", "Accept ICMP redirects (IPv4/IPv6, 0–1)")
parameter:value("send_redirects", "Send ICMP redirects (IPv4, 0–1)")
parameter:value("log_martians", "Log martian packets (IPv4, 0–1)")
parameter:value("arp_filter", "ARP interface filtering (IPv4, 0–1)")
parameter:value("arp_announce", "ARP announce mode (IPv4, 0–2)")
parameter:value("arp_ignore", "ARP reply mode (IPv4, 0–8)")
parameter:value("arp_notify", "Notify peers on interface up (IPv4, 0–1)")
parameter:value("proxy_arp", "Proxy ARP (IPv4, 0–1)")
parameter:value("drop_gratuitous_arp", "Drop gratuitous ARP (IPv4, 0–1)")
parameter:value("accept_ra", "Accept router advertisements (IPv6, 0–2)")
parameter.default = "rp_filter"
parameter.rmempty = false
function parameter.validate(self, v, section)
        local fam = family:formvalue(section)
        local ipv4 = { rp_filter=true, accept_redirects=true, send_redirects=true,
                log_martians=true, arp_filter=true, arp_announce=true, arp_ignore=true,
                arp_notify=true, proxy_arp=true, drop_gratuitous_arp=true }
        local ipv6 = { accept_redirects=true, accept_ra=true }
        if (fam == "ipv4" and ipv4[v]) or (fam == "ipv6" and ipv6[v]) then
                return v
        end
        return nil, translate("The selected parameter is not valid for this address family.")
end

local iface_active = it:option(Flag, "enabled", translate("Apply"))
iface_active.default = "0"
iface_active.rmempty = false

local iface_value = it:option(Value, "value", translate("Value"))
iface_value.datatype = "uinteger"
iface_value.rmempty = false
function iface_value.validate(self, v, section)
        local fam = family:formvalue(section)
        local param = parameter:formvalue(section)
        local n = tonumber(v)
        if not n or n < 0 or n ~= math.floor(n) then
                return nil, translate("Enter a non-negative whole number.")
        end
        if (param == "rp_filter" or param == "arp_announce" or param == "accept_ra") and n <= 2 then
                if param == "accept_ra" and fam ~= "ipv6" then
                        return nil, translate("Accept RA is an IPv6-only parameter.")
                end
                if param ~= "accept_ra" and fam ~= "ipv4" then
                        return nil, translate("This parameter is IPv4-only.")
                end
                return v
        elseif param == "arp_ignore" and fam == "ipv4" and n <= 8 then
                return v
        elseif (param == "accept_redirects" or param == "send_redirects" or param == "log_martians" or param == "arp_filter"
                or param == "arp_notify" or param == "proxy_arp" or param == "drop_gratuitous_arp")
                and n <= 1 then
                if (param == "send_redirects" or param == "log_martians" or param == "arp_filter") and fam ~= "ipv4" then
                        return nil, translate("This parameter is IPv4-only.")
                end
                if param == "accept_redirects" and fam ~= "ipv4" and fam ~= "ipv6" then
                        return nil, translate("Choose IPv4 or IPv6.")
                end
                return v
        end
        return nil, translate("The value is outside the supported range for this parameter.")
end

m.on_after_commit = function(self)
        local rc = sys.call("/usr/sbin/stealth-suite tunables apply >/tmp/stealth-suite-tunables-apply.log 2>&1")
        if rc ~= 0 then
                sys.call("logger -t stealth-suite 'Managed tunables apply failed; inspect /tmp/stealth-suite-tunables-apply.log'")
        end
end

local catalogue = m:section(SimpleSection)
catalogue.title = translate("Dynamic kernel and device catalogue (read-only)")
catalogue.description = translate("Discovers available /proc/sys values, loaded module parameters, selected network queue settings and boot command-line parameters. Discovery does not make a parameter writable; only the global ten-key allowlist and per-interface IPv4/IPv6 allowlist can be changed.") .. "\n\n" .. (sys.exec("/usr/sbin/stealth-suite tunables catalog all 80 2>&1") or translate("Catalogue unavailable."))

local s = m:section(SimpleSection)
s.title = translate("Runtime values and apply status")
s.description = (sys.exec("/usr/sbin/stealth-suite tunables list 2>&1") or translate("Tunables inventory is unavailable.")) .. "\n\n" .. (sys.exec("cat /tmp/stealth-suite-tunables-apply.log 2>/dev/null") or "")

return m
