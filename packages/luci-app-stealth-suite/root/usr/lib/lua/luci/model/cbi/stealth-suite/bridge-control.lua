local sys = require "luci.sys"
local util = require "luci.util"
local fs = require "nixio.fs"

local status_log = "/tmp/stealth-suite-bridge-network-status.log"
local result_log = "/tmp/stealth-suite-bridge-network-result.log"

local m = Map("stealth-suite", translate("Bridge Network Controls"),
        translate("Manage bridge STP, IGMP/MLD snooping and selected bridge-port isolation through netifd-owned network UCI. The read-only DSA/VLAN preflight reports DSA identity or legacy swconfig port PVIDs/VLAN membership, plus bridge VLAN state, without changes. This page does not create VLANs or infer switch CPU-port mappings."))

local function invoke(args, log_path)
        local words = {
                util.shellquote("/usr/sbin/stealth-suite"),
                util.shellquote("bridge-network")
        }
        for _, value in ipairs(args) do words[#words + 1] = util.shellquote(tostring(value)) end
        local rc = sys.call(table.concat(words, " ") .. " >" .. util.shellquote(log_path) .. " 2>&1")
        return rc, fs.readfile(log_path) or ""
end

local manager = m:section(NamedSection, "bridge_manager", "module", translate("Manager safety"))
manager.addremove = false
manager.description = translate("The manager is disabled by default. Enable it explicitly before validating or applying bridge network changes. All network edits use a snapshot, a timed rollback watchdog and runtime verification.")
local manager_enabled = manager:option(Flag, "enabled", translate("Enable bridge network manager"))
manager_enabled.default = "0"
manager_enabled.rmempty = false

local confirm_timeout = manager:option(Value, "confirm_timeout", translate("Confirmation timeout (seconds)"))
confirm_timeout.default = "90"
confirm_timeout.rmempty = false
confirm_timeout.description = translate("Choose 30 to 600 seconds. Use a longer window on remote or wireless administration links.")
function confirm_timeout.validate(self, value)
        local seconds = tonumber(value)
        if not seconds or seconds % 1 ~= 0 or seconds < 30 or seconds > 600 then
                return nil, translate("Confirmation timeout must be a whole number from 30 to 600 seconds.")
        end
        return tostring(seconds)
end

local state = m:section(SimpleSection)
state.title = translate("Transaction status")
local function refresh_status()
        local rc, output = invoke({ "status" }, status_log)
        state.description = output ~= "" and output or translate("Status command exited with code ") .. tostring(rc)
end
refresh_status()

local controls = m:section(TypedSection, "bridge_control", translate("Bridge-level controls"))
controls.addremove = true
controls.anonymous = false
controls.description = translate("Each enabled section targets one existing netifd bridge device. Leave a field empty to preserve its current network UCI value. IGMP versions are 2 or 3; MLD versions are 1 or 2.")

local enabled = controls:option(Flag, "enabled", translate("Enable this bridge profile"))
enabled.default = "0"
enabled.rmempty = false

local bridge = controls:option(Value, "bridge", translate("Bridge device"))
bridge.placeholder = "br-lan"
bridge.rmempty = false
function bridge.validate(self, value)
        if type(value) ~= "string" or #value < 1 or #value > 15 or value == "." or value == ".." or not value:match("^[A-Za-z0-9_.:%-]+$") then
                return nil, translate("Enter a valid Linux bridge interface name.")
        end
        return value
end

local function bool_option(section, key, label, help)
        local option = section:option(ListValue, key, label)
        option:value("", translate("(leave unchanged)"))
        option:value("0", translate("Disabled"))
        option:value("1", translate("Enabled"))
        option.rmempty = true
        option.description = help
        return option
end

bool_option(controls, "stp", translate("Spanning Tree Protocol (STP)"), translate("Enable loop prevention on this Linux bridge. Coordinate settings across all connected switches; STP may change active paths."))
bool_option(controls, "igmp_snooping", translate("IGMP/MLD multicast snooping"), translate("Limit multicast forwarding using learned listener membership. Availability depends on the target kernel configuration."))
bool_option(controls, "multicast_querier", translate("Multicast querier"), translate("Enable the bridge to send IGMP/MLD queries when this LAN needs a local querier."))

local igmp = controls:option(ListValue, "snoop_igmp_version", translate("IGMP snooping version"))
igmp:value("", translate("(leave unchanged)")); igmp:value("2", "IGMPv2"); igmp:value("3", "IGMPv3")
igmp.rmempty = true

local mld = controls:option(ListValue, "snoop_mld_version", translate("MLD snooping version"))
mld:value("", translate("(leave unchanged)")); mld:value("1", "MLDv1"); mld:value("2", "MLDv2")
mld.rmempty = true

local policies = m:section(TypedSection, "bridge_port_policy", translate("Bridge-port isolation"))
policies.addremove = true
policies.anonymous = false
policies.description = translate("Isolated bridge ports cannot forward directly to other isolated ports; they can still communicate with non-isolated ports. This is port isolation, not VLAN separation. Select only verified members of the specified bridge.")
local p_enabled = policies:option(Flag, "enabled", translate("Enable this port policy"))
p_enabled.default = "0"
p_enabled.rmempty = false
local p_bridge = policies:option(Value, "bridge", translate("Bridge device"))
p_bridge.placeholder = "br-lan"
p_bridge.rmempty = false
local p_ports = policies:option(Value, "ports", translate("Comma-separated bridge ports"))
p_ports.placeholder = "lan2,lan3"
p_ports.rmempty = false
p_ports.description = translate("Use Linux interface names only, separated by commas. Each must be a current member of the selected bridge.")
function p_ports.validate(self, value)
        if type(value) ~= "string" or #value > 255 or not value:match("^[A-Za-z0-9_.:%-]+(,[A-Za-z0-9_.:%-]+)*$") then
                return nil, translate("Enter one or more comma-separated Linux interface names.")
        end
        return value
end
local isolate = policies:option(ListValue, "isolate", translate("Bridge port isolation"))
isolate:value("1", translate("Isolated")); isolate:value("0", translate("Not isolated"))
isolate.default = "1"
isolate.rmempty = false

local output = m:section(SimpleSection)
output.title = translate("Last operation")
output.description = fs.readfile(result_log) or translate("No bridge network operation has been run from this page yet.")
local actions = m:section(SimpleSection)
actions.title = translate("Validate, apply and recover")
actions.description = translate("Apply starts a 30–600 second rollback window and reloads netifd. Keep an independent recovery path. Verify the router management connection, all required LAN/WAN paths, multicast behavior and loop prevention before confirming. A reboot with a pending transaction restores the snapshot.")

local function action_button(name, label, args, style)
        local button = actions:option(Button, name, label)
        button.inputtitle = label
        button.inputstyle = style or "apply"
        button.write = function(self, section)
                local rc, result = invoke(args, result_log)
                output.description = translate("Exit status: ") .. tostring(rc) .. "\n" .. result
                refresh_status()
        end
        return button
end

action_button("_bridge_vlan_preflight", translate("Inspect DSA / swconfig VLAN readiness (read-only)"), { "preflight" })
action_button("_bridge_network_validate", translate("Validate configuration"), { "validate" })
action_button("_bridge_network_apply", translate("Apply with timed rollback"), { "apply" })
action_button("_bridge_network_confirm", translate("Confirm pending changes"), { "confirm" })
action_button("_bridge_network_rollback", translate("Roll back pending changes"), { "rollback" }, "reset")
action_button("_bridge_network_restore", translate("Restore previous confirmed network config"), { "restore" }, "reset")

return m
