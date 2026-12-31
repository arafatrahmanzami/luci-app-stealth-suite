local sys = require "luci.sys"
local m = Map("stealth-suite", translate("Connection Tracking Diagnostics"),
        translate("The page shows read-only conntrack capacity and timeout diagnostics without exposing endpoint addresses. For an explicit, capped sample of original-direction IPv4/IPv6 tuples, run `stealth-suite conntrack sample [limit]` over SSH (default 20, maximum 100). This displays addresses and ports; treat the output as sensitive. No entries are flushed and no kernel settings are changed."))
local s = m:section(SimpleSection)
s.title = translate("Kernel connection tracking")
s.description = sys.exec("/usr/sbin/stealth-suite conntrack inspect 2>&1") or translate("Conntrack diagnostics are unavailable.")
return m
