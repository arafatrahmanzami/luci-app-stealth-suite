module("luci.controller.stealth_suite", package.seeall)

function index()
        local fs = require "nixio.fs"
        local has_core = fs.access("/etc/config/stealth-suite")
        local has_dns = fs.access("/etc/config/stealth-adblock")
        local has_pbr = fs.access("/etc/config/pbr")
        local has_mwan3 = fs.access("/etc/config/mwan3")
        local has_mwan4 = fs.access("/etc/config/mwan4")
        local has_sqm = fs.access("/etc/config/sqm")
        if not has_core and not has_dns then return end

        entry({"admin", "network", "stealth-suite"}, cbi("stealth-suite/overview"), _("Stealth Suite"), 58).dependent = true

        if has_core then
                entry({"admin", "network", "stealth-suite", "network"}, cbi("stealth-suite/network-inventory"), _("Network & Interfaces"), 10).dependent = true
                entry({"admin", "network", "stealth-suite", "firewall"}, cbi("stealth-suite/firewall"), _("Firewall & NAT"), 20).dependent = true
                entry({"admin", "network", "stealth-suite", "fw4-manager"}, cbi("stealth-suite/fw4-manager"), _("fw4 UCI Manager"), 22).dependent = true
                entry({"admin", "network", "stealth-suite", "bridge"}, cbi("stealth-suite/bridge"), _("Bridge & VLAN Filtering"), 21).dependent = true
                entry({"admin", "network", "stealth-suite", "bridge-control"}, cbi("stealth-suite/bridge-control"), _("Bridge Network Controls"), 23).dependent = true
                entry({"admin", "network", "stealth-suite", "conntrack"}, cbi("stealth-suite/conntrack"), _("Connection Tracking"), 25).dependent = true
                entry({"admin", "network", "stealth-suite", "multiwan"}, cbi("stealth-suite/multiwan"), _("Routing & Multi-WAN"), 30).dependent = true
                if has_pbr then
                        entry({"admin", "network", "stealth-suite", "pbr"}, cbi("stealth-suite/pbr"), _("Policy Routing (PBR)"), 35).dependent = true
                end
                if has_mwan3 and not has_mwan4 then
                        entry({"admin", "network", "stealth-suite", "mwan3"}, cbi("stealth-suite/mwan3"), _("mwan3 Multi-WAN"), 36).dependent = true
                end
                if has_mwan4 then
                        entry({"admin", "network", "stealth-suite", "mwan4"}, cbi("stealth-suite/mwan4"), _("mwan4 Multi-WAN"), 36).dependent = true
                end
                if has_sqm then
                        entry({"admin", "network", "stealth-suite", "sqm"}, cbi("stealth-suite/sqm"), _("SQM / Traffic Shaping"), 37).dependent = true
                end
                entry({"admin", "network", "stealth-suite", "core-backup"}, cbi("stealth-suite/core-backup"), _("Core Backup / Restore"), 55).dependent = true
                entry({"admin", "network", "stealth-suite", "tunables"}, cbi("stealth-suite/tunables"), _("System Tunables"), 40).dependent = true
                entry({"admin", "network", "stealth-suite", "crowdsec"}, cbi("stealth-suite/crowdsec"), _("CrowdSec Diagnostics"), 41).dependent = true
                entry({"admin", "network", "stealth-suite", "presence"}, cbi("stealth-suite/presence"), _("Presence & Trusted Devices"), 50).dependent = true
        end

        if has_dns then
                entry({"admin", "network", "stealth-suite", "dns"}, cbi("stealth-suite/status"), _("DNS Protection"), 60).dependent = true
                entry({"admin", "network", "stealth-suite", "sources"}, cbi("stealth-suite/sources"), _("DNS Sources"), 10).dependent = true
                entry({"admin", "network", "stealth-suite", "rules"}, cbi("stealth-suite/rules"), _("DNS Local Rules"), 20).dependent = true
                entry({"admin", "network", "stealth-suite", "backup"}, cbi("stealth-suite/backup"), _("DNS Backup / Restore"), 30).dependent = true
                entry({"admin", "network", "stealth-suite", "network-policy"}, cbi("stealth-suite/network-policy"), _("DNS Handoff Audit"), 40).dependent = true
                entry({"admin", "network", "stealth-suite", "help"}, cbi("stealth-suite/help"), _("DNS Help & Resolver Guide"), 50).dependent = true
        end
end
