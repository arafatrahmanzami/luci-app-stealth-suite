m = Map("stealth-adblock", translate("AdBlock Sources"),
        translate("Configure independent block and allow feeds. Only HTTP(S) URLs are accepted. Review each upstream source's license and update behavior."))

s = m:section(TypedSection, "source", translate("Sources"))
s.addremove = true
s.anonymous = false
s.sortable = true
s.template = "cbi/tblsection"

x = s:option(Flag, "enabled", translate("Enabled"))
x.default = "0"
x.rmempty = false

x = s:option(Value, "name", translate("Name"))
x.rmempty = false

x = s:option(Value, "url", translate("Feed URL"))
x.rmempty = false
x.datatype = "string"

x = s:option(ListValue, "action", translate("Default action"))
x:value("block", translate("Block"))
x:value("allow", translate("Allow"))
x.default = "block"

x = s:option(ListValue, "category", translate("Category"))
for _, v in ipairs({"ads", "tracking", "analytics", "malware", "phishing", "threat-intelligence", "fraud", "telemetry", "cryptomining", "custom"}) do x:value(v) end
x.default = "ads"

x = s:option(Value, "sha256", translate("Expected SHA-256 (optional)"))
x.datatype = "string"

x = s:option(Value, "license", translate("Upstream feed license"))
x.optional = true

x = s:option(Value, "homepage", translate("Upstream project"))
x.optional = true

x = s:option(Value, "timeout", translate("Timeout seconds"))
x.datatype = "uinteger"
x.optional = true

x = s:option(Value, "retries", translate("Retries"))
x.datatype = "uinteger"
x.optional = true

return m
