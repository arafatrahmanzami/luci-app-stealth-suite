local m = Map("stealth-adblock", translate("Stealth Suite Help and Resolver Guide"),
        translate("Understand the resolver choices, DNS filtering boundaries and low-resource operating defaults."))

local s = m:section(SimpleSection)
s.template = "stealth-suite/help"

return m
