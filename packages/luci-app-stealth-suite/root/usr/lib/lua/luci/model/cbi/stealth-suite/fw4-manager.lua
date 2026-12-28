local sys = require "luci.sys"
local util = require "luci.util"
local fs = require "nixio.fs"

local status_log = "/tmp/stealth-suite-fw4-manager-status.log"
local result_log = "/tmp/stealth-suite-fw4-manager-result.log"

local m = Map("stealth-suite", translate("fw4 UCI Manager"),
        translate("Manage typed fw4 UCI objects and optional software/hardware flow-offload defaults through the core transaction manager. Each staged change uses fw4 validation and timed rollback; flow offload can bypass parts of packet inspection, filtering and counters for accelerated flows."))

local function invoke(args, log_path)
        local words = {
                util.shellquote("/usr/sbin/stealth-suite"),
                util.shellquote("fw4-manager")
        }
        for _, value in ipairs(args) do
                words[#words + 1] = util.shellquote(tostring(value))
        end
        local command = table.concat(words, " ") .. " >" .. util.shellquote(log_path) .. " 2>&1"
        local rc = sys.call(command)
        return rc, fs.readfile(log_path) or ""
end

local status = m:section(SimpleSection)
status.title = translate("Current transaction state")
local function refresh_status()
        local rc, output = invoke({ "status" }, status_log)
        status.description = output ~= "" and output or
                (translate("Status command exited with code ") .. tostring(rc))
end
refresh_status()

local output = m:section(SimpleSection)
output.title = translate("Last operation")
output.description = fs.readfile(result_log) or
        translate("No fw4 manager operation has been run from this page yet.")

local form = m:section(NamedSection, "main", "core", translate("Typed firewall object operation"))
form.addremove = false
form.description = translate("Choose an object and operation. Enter allowlisted key=value fields, one per line. The backend validates each value and rejects unsupported keys. This page does not write firewall UCI directly.")

local function transient(option)
        option.rmempty = true
        function option.write(self, section, value)
                -- Form-only field; the fixed CLI below is its only consumer.
        end
        function option.remove(self, section)
                -- Never persist or remove a config option for a transient field.
        end
        return option
end

local object = transient(form:option(ListValue, "_fw4_object", translate("Object type")))
object:value("zone", translate("Zone"))
object:value("forwarding", translate("Zone forwarding"))
object:value("rule", translate("Filter rule (ACCEPT / REJECT / DROP)"))
object:value("redirect", translate("DNAT port redirect"))
object:value("nat", translate("SNAT / masquerade"))
object:value("offload", translate("Software / hardware flow offload"))
object.default = "rule"

local operation = transient(form:option(ListValue, "_fw4_operation", translate("Operation")))
operation:value("create", translate("Create"))
operation:value("set", translate("Update"))
operation:value("delete", translate("Delete"))
operation.default = "create"

local identifier = transient(form:option(Value, "_fw4_id", translate("Object ID")))
identifier.placeholder = "guest_web"
identifier.description = translate("Use ID defaults for flow offload; other objects use an ID starting with a letter. Zone names are limited to 11 characters; other Suite object IDs are limited to 16.")

local fields = transient(form:option(TextValue, "_fw4_fields", translate("Fields (one key=value per line)")))
fields.rows = 9
fields.wrap = "off"
fields.placeholder = "src=lan\ndest=wan\nproto=tcp\ntarget=ACCEPT"
fields.description = translate("Zone: network, input, output, forward, masq, mtu_fix. Forwarding: src, dest. Rule: src, dest, family, proto, src_ip, dest_ip, src_port, dest_port, icmp_type, target. Redirect: src, dest, proto, src_dport, dest_ip, dest_port, reflection. SNAT: src, proto, target, family, src_ip, src_port, dest_ip, dest_port, snat_ip, snat_port. Flow offload (ID defaults): software=0|1, hardware=0|1; hardware requires software=1. To turn both off, set both to 0. Flow offload may bypass parts of firewall processing and counters for accelerated flows.")

local function parse_fields(raw)
        local result = {}
        for line in (raw .. "\n"):gmatch("([^\n]*)\n") do
                line = line:gsub("\r$", ""):match("^%s*(.-)%s*$")
                if line ~= "" then
                        local key = line:match("^([a-z][a-z0-9_]*)=")
                        if not key or #line > 256 then
                                return nil, translate("Each field must be a lowercase key=value line of at most 256 characters.")
                        end
                        result[#result + 1] = line
                        if #result > 16 then
                                return nil, translate("Use no more than 16 fields per operation.")
                        end
                end
        end
        return result
end

local allowed_objects = { zone=true, forwarding=true, rule=true, redirect=true, nat=true, offload=true }
local allowed_operations = { create=true, set=true, delete=true }

local stage = form:option(Button, "_fw4_stage", translate("Stage object change"))
stage.inputtitle = translate("Stage change")
stage.inputstyle = "apply"
stage.write = function(self, section)
        local kind = object:formvalue(section) or ""
        local action = operation:formvalue(section) or ""
        local id = identifier:formvalue(section) or ""
        local params, err = parse_fields(fields:formvalue(section) or "")

        if not allowed_objects[kind] or not allowed_operations[action] or id == "" or not params then
                output.description = err or translate("Select an object and operation, and enter an object ID.")
                refresh_status()
                return
        end
        if kind == "offload" and (action ~= "set" or id ~= "defaults") then
                output.description = translate("Flow offload accepts only Update on object ID defaults.")
                refresh_status()
                return
        end
        if action == "delete" and #params > 0 then
                output.description = translate("Delete operations do not accept fields. Clear the fields box and retry.")
                refresh_status()
                return
        end

        local args = { kind, action, id }
        for _, pair in ipairs(params) do args[#args + 1] = pair end
        local rc, result = invoke(args, result_log)
        output.description = translate("Exit status: ") .. tostring(rc) .. "\n" .. result
        refresh_status()
end

local confirm = form:option(Button, "_fw4_confirm", translate("Confirm pending change"))
confirm.inputtitle = translate("Confirm")
confirm.inputstyle = "apply"
confirm.write = function(self, section)
        local rc, result = invoke({ "confirm" }, result_log)
        output.description = translate("Exit status: ") .. tostring(rc) .. "\n" .. result
        refresh_status()
end

local rollback = form:option(Button, "_fw4_rollback", translate("Roll back pending change"))
rollback.inputtitle = translate("Rollback")
rollback.inputstyle = "reset"
rollback.write = function(self, section)
        local rc, result = invoke({ "rollback" }, result_log)
        output.description = translate("Exit status: ") .. tostring(rc) .. "\n" .. result
        refresh_status()
end

local restore = form:option(Button, "_fw4_restore", translate("Restore previous confirmed firewall config"))
restore.inputtitle = translate("Restore confirmed snapshot")
restore.inputstyle = "reset"
restore.write = function(self, section)
        local rc, result = invoke({ "restore" }, result_log)
        output.description = translate("Exit status: ") .. tostring(rc) .. "\n" .. result
        refresh_status()
end

local note = m:section(SimpleSection)
note.title = translate("Safety and scope")
note.description = translate("Staging starts the rollback timer immediately. Keep an independent LAN or console recovery path, verify routing, firewall and critical services after staging, then confirm before the deadline. Flow offload is explicitly opt-in; hardware support depends on the target driver/platform and fw4 may fall back to software. Offloaded flows may not traverse all firewall hooks or contribute to all counters. This page does not expose arbitrary nftables text, unrestricted fw4 options, hardware-specific acceleration controls or complete VLAN isolation.")

return m
