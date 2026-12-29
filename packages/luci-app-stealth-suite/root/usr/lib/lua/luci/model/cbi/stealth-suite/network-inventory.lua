local sys = require "luci.sys"
local m = Map("stealth-suite", translate("Network & Interface Inventory"),
        translate("On-demand discovery across Linux links, netifd logical interfaces, device/bridge/VLAN topology, wireless and mesh, and current route state. Discovery is read-only; reopening this page refreshes the scan."))

local interfaces = m:section(SimpleSection)
interfaces.title = translate("All detected interfaces and topology")
interfaces.description = translate("Each Linux netdev is classified from sysfs, iproute2 and driver metadata. Logical interfaces and configured bridge/VLAN/switch devices are reported separately so physical ports are not confused with netifd network names.")
local table = interfaces:option(DummyValue, "_interface_inventory", translate("Live network inventory"))
table.rawhtml = false
table.default = sys.exec("/usr/sbin/stealth-suite interfaces 2>&1") or translate("Interface discovery is unavailable.")

local candidates = m:section(SimpleSection)
candidates.title = translate("WAN and uplink discovery")
candidates.description = translate("Current IPv4/IPv6 default routes are strongest evidence; PPPoE, QMI, MBIM, NCM, 3G/WWAN and WAN-like logical UCI names are candidate hints. Candidates are not automatically selected or configured.")
local wan = candidates:option(DummyValue, "_wan_discovery", translate("Detected uplink candidates"))
wan.rawhtml = false
wan.default = sys.exec("/usr/sbin/stealth-suite wan discover 2>&1") or translate("WAN discovery is unavailable.")

local bypass = m:section(SimpleSection)
bypass.title = translate("Encrypted DNS and VPN bypass diagnostics")
bypass.description = translate("Read-only local evidence from installed proxy/VPN packages, running process names, listening sockets, tunnel-capable interfaces and nftables port expressions. This cannot reliably identify remote HTTPS DoH endpoints or DNS inside VPN tunnels.")
local bypass_report = bypass:option(DummyValue, "_dns_vpn_bypass", translate("Local bypass exposure report"))
bypass_report.rawhtml = false
bypass_report.default = sys.exec("/usr/sbin/stealth-suite dns-bypass inspect 2>&1") or translate("DNS/VPN bypass diagnostics are unavailable.")

local devices = m:section(SimpleSection)
devices.title = translate("Client/device inventory")
devices.description = translate("DHCP leases, IPv4/IPv6 neighbor entries and Wi-Fi associations are joined by MAC address. Saved administrator labels are shown when available. This inventory is read-only and does not authenticate clients or enforce policies.")
local device_table = devices:option(DummyValue, "_device_inventory", translate("Observed devices"))
device_table.rawhtml = false
device_table.default = sys.exec("/usr/sbin/stealth-suite devices 2>&1") or translate("Device inventory is unavailable.")
return m
