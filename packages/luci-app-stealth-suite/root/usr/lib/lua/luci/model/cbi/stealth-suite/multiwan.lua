local sys = require "luci.sys"
local m = Map("stealth-suite", translate("Routing & Multi-WAN"),
        translate("Read-only discovery of PBR, mwan3, mwan4, routing rules and route tables. Stealth Suite does not allocate marks/tables or modify another routing manager."))
local s = m:section(SimpleSection)
s.title = translate("Routing integration and ownership")
s.description = sys.exec("/usr/sbin/stealth-suite multiwan inspect 2>&1") or translate("Routing diagnostics are unavailable.")
return m
