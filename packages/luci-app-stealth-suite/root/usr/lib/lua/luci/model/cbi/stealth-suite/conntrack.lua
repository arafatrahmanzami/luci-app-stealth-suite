local sys = require "luci.sys"
local m = Map("stealth-suite", translate("Connection Tracking Diagnostics"),
        translate("Read-only conntrack capacity and selected timeout inspection. Connection tuples are not enumerated; no entries are flushed and no kernel settings are changed."))
local s = m:section(SimpleSection)
s.title = translate("Kernel connection tracking")
s.description = sys.exec("/usr/sbin/stealth-suite conntrack inspect 2>&1") or translate("Conntrack diagnostics are unavailable.")
return m
