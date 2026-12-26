local sys = require "luci.sys"

local m = Map("stealth-suite", translate("Stealth Suite – Network Protection & Control"),
        translate("Unified control plane for capability-aware network protection. This build preserves the DNS engine and begins the shared system inventory; modules explicitly report when they are diagnostic-only or not yet implemented."))

local s = m:section(SimpleSection)
s.title = translate("System and module status")
s.description = sys.exec("/usr/sbin/stealth-suite status 2>&1") or translate("Stealth Suite core status is unavailable.")

return m
