local sys = require "luci.sys"

local m = Map("stealth-suite", translate("Stealth Suite – CrowdSec Diagnostics"),
        translate("Read-only inspection of the installed CrowdSec agent, firewall bouncer, Local API decisions and configured nftables references. No CrowdSec configuration, API credentials, decisions or firewall objects are modified."))

local s = m:section(SimpleSection)
s.title = translate("CrowdSec decision and enforcement status")
s.description = translate("Local API decision counts describe decisions currently visible to the local CrowdSec CLI. They do not prove that the firewall bouncer has applied every decision. Bouncer-reported drops and configured nftables rule counters are reported separately. Decision values, IP addresses, ranges, usernames and scenario names are deliberately omitted.")

local output = s:option(TextValue, "_crowdsec_inspect", translate("Read-only diagnostics"))
output.rows = 32
output.wrap = "off"
output.readonly = true
output.rmempty = true
function output.cfgvalue()
        return sys.exec("/usr/sbin/stealth-suite crowdsec inspect 2>&1") or
                translate("CrowdSec diagnostics are unavailable.")
end
function output.write()
        -- Diagnostic-only page: no UCI write action.
end

return m
