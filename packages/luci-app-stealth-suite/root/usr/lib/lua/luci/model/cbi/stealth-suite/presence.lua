local sys = require "luci.sys"
local m = Map("stealth-suite", translate("Presence & Trusted Devices"),
        translate("Read-only discovery of wireless station and ARP/NDP observations. This release does not enforce client access policy; presence signals are not authentication."))
local s = m:section(SimpleSection)
s.title = translate("Presence inputs")
s.description = sys.exec("/usr/sbin/stealth-suite presence inspect 2>&1") or translate("Presence telemetry is unavailable.")
return m
