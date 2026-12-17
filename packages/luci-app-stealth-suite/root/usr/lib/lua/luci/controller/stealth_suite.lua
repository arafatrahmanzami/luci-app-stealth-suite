module("luci.controller.stealth_suite", package.seeall)

function index()
        if not nixio.fs.access("/etc/config/stealth-adblock") then return end
        entry({"admin", "network", "stealth-suite"}, cbi("stealth-suite/status"), _("Stealth Suite"), 58).dependent = true
        entry({"admin", "network", "stealth-suite", "sources"}, cbi("stealth-suite/sources"), _("Sources"), 10).dependent = true
        entry({"admin", "network", "stealth-suite", "rules"}, cbi("stealth-suite/rules"), _("Local Rules"), 20).dependent = true
end
