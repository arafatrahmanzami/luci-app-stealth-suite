local sys = require "luci.sys"
local m = Map("stealth-suite", translate("Network & Interface Inventory"),
        translate("Logical network, device, address and link inventory. Missing telemetry is reported instead of inventing a network state."))
local s = m:section(SimpleSection)
s.title = translate("Detected interfaces")
s.description = sys.exec("/usr/sbin/stealth-suite interfaces 2>&1") or translate("Interface inventory is unavailable.")
return m
