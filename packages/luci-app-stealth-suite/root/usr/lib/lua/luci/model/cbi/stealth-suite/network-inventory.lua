local sys = require "luci.sys"
local m = Map("stealth-suite", translate("Network & Interface Inventory"),
        translate("Logical network, device, address and link inventory. Missing telemetry is reported instead of inventing a network state."))
local s = m:section(SimpleSection)
s.title = translate("Detected interfaces")
s.description = sys.exec("/usr/sbin/stealth-suite interfaces 2>&1") or translate("Interface inventory is unavailable.")

local devices = m:section(SimpleSection)
devices.title = translate("Device inventory")
devices.description = translate("DHCP leases, IPv4/IPv6 neighbor entries and Wi-Fi associations are joined by MAC address. Saved administrator labels are shown when available. This inventory is read-only and does not authenticate clients or enforce policies.")
local table = devices:option(DummyValue, "_device_inventory", translate("Observed devices"))
table.rawhtml = false
table.default = sys.exec("/usr/sbin/stealth-suite devices 2>&1") or translate("Device inventory is unavailable.")
return m
