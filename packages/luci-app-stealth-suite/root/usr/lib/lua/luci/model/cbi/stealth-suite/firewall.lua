local sys = require "luci.sys"
local m = Map("stealth-suite", translate("Firewall Diagnostics"),
        translate("Read-only inspection of fw4/nftables presence, existing tables and flow-offload settings. No firewall values or rules are changed from this page."))
local s = m:section(SimpleSection)
s.title = translate("Firewall backend and ownership")
s.description = sys.exec("/usr/sbin/stealth-suite firewall inspect 2>&1") or translate("Firewall diagnostics are unavailable.")
return m
