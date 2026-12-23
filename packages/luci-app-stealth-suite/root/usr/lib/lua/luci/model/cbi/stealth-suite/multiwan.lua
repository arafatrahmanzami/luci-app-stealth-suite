local sys = require "luci.sys"
local m = Map("stealth-suite", translate("Routing & Multi-WAN"),
        translate("Read-only discovery of WAN candidates, PBR, mwan3, mwan4, routing rules, route tables and mark consumers. External routing managers own runtime marks/routes; Stealth Suite does not infer free bits or reload them from this page."))

local discovery = m:section(SimpleSection)
discovery.title = translate("On-demand WAN discovery")
discovery.description = translate("Reopening the page rescans active routes and logical uplink candidates. Candidate detection is advisory; verify gateways, modem state, metering and return paths before configuring a manager.")
local candidates = discovery:option(DummyValue, "_wan_candidates", translate("WAN candidates"))
candidates.rawhtml = false
candidates.default = sys.exec("/usr/sbin/stealth-suite wan discover 2>&1") or translate("WAN discovery is unavailable.")

local ownership = m:section(SimpleSection)
ownership.title = translate("Routing integration and ownership")
ownership.description = sys.exec("/usr/sbin/stealth-suite multiwan inspect 2>&1") or translate("Routing diagnostics are unavailable.")
return m
