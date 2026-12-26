local sys = require "luci.sys"
local util = require "luci.util"

local m = Map("stealth-adblock", translate("Local AdBlock Rules"),
        translate("Manage permanent and temporary domain exceptions. A more-specific domain rule can override a broader parent-domain rule."))

local s = m:section(NamedSection, "main", "core", translate("Add or remove a local rule"))
s.addremove = false

local domain = s:option(Value, "_rule_domain", translate("Domain"))
domain.placeholder = "ads.example.org"
domain.rmempty = true
domain.description = translate("Enter a hostname only, not a URL or path. The engine validates the domain before changing policy.")
function domain.write(self, section, value)
        -- This is a transient form field. Never persist it to UCI.
end
function domain.remove(self, section)
        -- Do not create or delete UCI values for transient form fields.
end

local kind = s:option(ListValue, "_rule_type", translate("Rule type"))
kind:value("allow", translate("Allow"))
kind:value("block", translate("Block"))
kind.default = "allow"
kind.rmempty = true
function kind.write(self, section, value)
        -- This is a transient form field. Never persist it to UCI.
end
function kind.remove(self, section)
        -- Do not create or delete UCI values for transient form fields.
end

local lifetime = s:option(ListValue, "_rule_lifetime", translate("Allow rule duration"))
lifetime:value("permanent", translate("Permanent"))
lifetime:value("3600", translate("1 hour"))
lifetime:value("86400", translate("24 hours"))
lifetime:value("604800", translate("7 days"))
lifetime.default = "permanent"
lifetime.rmempty = true
function lifetime.write(self, section, value)
        -- This is a transient form field. Never persist it to UCI.
end
function lifetime.remove(self, section)
        -- Do not create or delete UCI values for transient form fields.
end

local function record_result(rc, verb, kind_value, safe_domain)
        local log = "/tmp/stealth-adblock-luci-rules.log"
        local f = io.open(log, "a")
        if f then
                f:write(string.format("%s %s %s: exit_status=%s\n", verb, kind_value, safe_domain, tostring(rc)))
                f:close()
        end
end

local function run_rule(self, verb, section)
        local domain_value = domain:formvalue(section) or ""
        local kind_value = kind:formvalue(section) or "allow"
        local lifetime_value = lifetime:formvalue(section) or "permanent"
        local safe_domain = domain_value:gsub("[^A-Za-z0-9%.%-]", "?"):sub(1, 253)
        local command = "/usr/sbin/stealth-adblock rule " .. verb .. " " ..
                util.shellquote(kind_value) .. " " .. util.shellquote(domain_value)
        if verb == "add" and kind_value == "allow" and lifetime_value ~= "permanent" then
                command = command .. " " .. util.shellquote(lifetime_value)
        end
        local log = "/tmp/stealth-adblock-luci-rules.log"
        local rc = sys.call(command .. " >>" .. util.shellquote(log) .. " 2>&1")
        record_result(rc, verb, kind_value, safe_domain)
        if rc ~= 0 then
                self.description = translate("Rule operation failed. Review the operation output below.")
        else
                self.description = translate("Rule operation completed. Review the current rules below.")
        end
end

local add = s:option(Button, "_rule_add", translate("Add rule"))
add.inputtitle = translate("Add / update")
add.inputstyle = "apply"
add.write = function(self, section)
        run_rule(self, "add", section)
end

local remove = s:option(Button, "_rule_remove", translate("Remove rule"))
remove.inputtitle = translate("Remove")
remove.inputstyle = "reset"
remove.write = function(self, section)
        run_rule(self, "remove", section)
end

local inspect = m:section(NamedSection, "main", "core", translate("Explain an effective DNS rule"))
inspect.addremove = false

local explain_domain = inspect:option(Value, "_explain_domain", translate("Hostname to explain"))
explain_domain.placeholder = "sub.example.org"
explain_domain.rmempty = true
explain_domain.description = translate("Shows whether an exact or parent-domain rule applies and which enabled feed or local rule wins. The query is evaluated locally and is not written to DNS history.")
function explain_domain.write(self, section, value) end
function explain_domain.remove(self, section) end

local explain = inspect:option(Button, "_explain_rule", translate("Explain policy"))
explain.inputtitle = translate("Explain this hostname")
explain.inputstyle = "action"
explain.write = function(self, section)
        local value = explain_domain:formvalue(section) or ""
        if value == "" or value:match("[^A-Za-z0-9%.%-]") or value:find("%.%.") then
                self.description = translate("Enter a hostname only, without a URL, port or path.")
                return
        end
        local log = "/tmp/stealth-adblock-luci-explain.log"
        local rc = sys.call("/usr/sbin/stealth-adblock explain " .. util.shellquote(value) .. " >" .. util.shellquote(log) .. " 2>&1")
        if rc ~= 0 then
                self.description = translate("Could not explain this hostname. Check the hostname and active feed configuration.")
        else
                self.description = translate("Policy explanation generated below.")
        end
end

local explanation = m:section(SimpleSection)
explanation.template = "stealth-suite/explain"

local current = m:section(SimpleSection)
current.title = translate("Current local rules")
current.template = "stealth-suite/rules"

return m
