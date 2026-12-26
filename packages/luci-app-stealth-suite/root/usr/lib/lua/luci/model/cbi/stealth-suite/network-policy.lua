local sys = require "luci.sys"

local m = Map("stealth-adblock", translate("Network DNS Handoff Audit"),
        translate("Read-only inventory of network interfaces, DHCP sections, IPv4/IPv6 DNS handoff settings and dnsmasq instances. This page does not change router configuration or enforce per-network policies."))

local s = m:section(SimpleSection)
s.template = "stealth-suite/network-policy"

sys.call("/usr/sbin/stealth-adblock network-policy inspect > /tmp/stealth-adblock-network-policy.log 2>&1")

return m
