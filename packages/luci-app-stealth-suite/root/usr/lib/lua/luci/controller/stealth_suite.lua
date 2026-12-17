module("luci.controller.stealth_suite", package.seeall)

function index()
        if not nixio.fs.access("/etc/config/stealth-adblock") then return end
        entry({"admin", "network", "stealth-suite"}, cbi("stealth-suite/status"), _("Stealth Suite"), 58).dependent = true
        entry({"admin", "network", "stealth-suite", "sources"}, cbi("stealth-suite/sources"), _("Sources"), 10).dependent = true
        entry({"admin", "network", "stealth-suite", "rules"}, cbi("stealth-suite/rules"), _("Local Rules"), 20).dependent = true
        entry({"admin", "network", "stealth-suite", "backup"}, cbi("stealth-suite/backup"), _("Backup / Restore"), 30).dependent = true
        entry({"admin", "network", "stealth-suite", "network-policy"}, cbi("stealth-suite/network-policy"), _("Network DNS Audit"), 40).dependent = true
        entry({"admin", "network", "stealth-suite", "help"}, cbi("stealth-suite/help"), _("Help & Resolver Guide"), 50).dependent = true
end
