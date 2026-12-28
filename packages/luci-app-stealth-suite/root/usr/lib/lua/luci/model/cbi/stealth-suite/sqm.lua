local fs = require "nixio.fs"
local sys = require "luci.sys"
local jsonc = require "luci.jsonc"
local validation = require "stealth_suite.sqm_validate"

local m = Map("sqm", translate("SQM / Traffic Shaping"),
        translate("Validated editor for the installed upstream SQM configuration. Stealth Suite writes only /etc/config/sqm; sqm-scripts owns tc/qdisc creation, teardown and runtime monitoring."))

local intro = m:section(SimpleSection)
intro.title = translate("SQM ownership and compatibility")
intro.description = translate("SQM is an optional external package. Keep the package and qdisc modules matched to this firmware. Rates are in kbit/s. On small routers, CAKE and ingress shaping can consume substantial CPU; begin with conservative rates and verify throughput/latency before enabling a queue. This page does not install packages, change kernel modules or call the SQM service.")

local runtime = m:section(SimpleSection)
runtime.title = translate("Live qdisc / class / filter statistics (read-only)")
runtime.description = sys.exec("/usr/sbin/stealth-suite sqm status 2>&1") or
        translate("SQM runtime statistics are unavailable.")
runtime.description = runtime.description .. "\\n" ..
        translate("This is a snapshot on page load. sqm-scripts remains the runtime owner; no queue or classifier is changed and no background polling is started.")

local function collect_interfaces()
        local names = {}
        local directory = fs.dir("/sys/class/net")
        if directory then
                for name in directory do
                        if name ~= "." and name ~= ".." and name ~= "lo"
                                and name:match("^[A-Za-z0-9_.:%-]+$") then names[name] = true end
                end
        end
        m.uci:foreach("sqm", "queue", function(section)
                local name = section.interface
                if type(name) == "string" and name:match("^[A-Za-z0-9_.:%-]+$")
                        and name ~= "lo" then names[name] = true end
        end)
        return names
end

local function collect_scripts()
        local names = {}
        local directory = fs.dir("/usr/lib/sqm")
        if directory then
                for name in directory do
                        if name:match("^[A-Za-z0-9_.%-]+%.qos$")
                                and fs.access("/usr/lib/sqm/" .. name) then names[name] = true end
                end
        end
        return names
end

local interfaces = collect_interfaces()
local scripts = collect_scripts()
local queues = m:section(TypedSection, "queue", translate("SQM queues"))
queues.anonymous = true
queues.addremove = true
queues.sortable = true
queues.template = "cbi/tblsection"
queues.description = translate("Use one enabled queue per Linux device. Multiple enabled queues on the same interface are rejected. Existing anonymous queue sections are preserved.")

local enabled = queues:option(Flag, "enabled", translate("Enable"))
enabled.default = "0"
enabled.rmempty = false

local iface = queues:option(ListValue, "interface", translate("Linux interface"))
iface:value("", translate("-- select interface --"))
for name in pairs(interfaces) do iface:value(name, name) end
iface.rmempty = false
function iface.validate(self, value)
        if value == "" then return value end
        local ok, err = validation.interface(value, interfaces)
        if not ok then return nil, translate(err) end
        return value
end

local function add_rate(option, label)
        local field = queues:option(Value, option, label)
        field.datatype = "uinteger"
        field.rmempty = false
        field.default = "0"
        function field.validate(self, value)
                local number, err = validation.rate(value, label)
                if number == nil then return nil, translate(err) end
                return value
        end
        return field
end
add_rate("download", translate("Download / ingress (kbit/s)"))
add_rate("upload", translate("Upload / egress (kbit/s)"))

local qdisc = queues:option(ListValue, "qdisc", translate("Queue discipline"))
for _, name in ipairs({ "cake", "fq_codel", "fq_codel_mq", "pie", "sfq", "codel" }) do qdisc:value(name, name) end
qdisc.default = "fq_codel"
qdisc.rmempty = true

local script = queues:option(ListValue, "script", translate("SQM script"))
script.rmempty = true
for name in pairs(scripts) do script:value(name, name) end
if scripts["piece_of_cake.qos"] then script.default = "piece_of_cake.qos"
elseif scripts["simple.qos"] then script.default = "simple.qos" end

local linklayer = queues:option(ListValue, "linklayer", translate("Link-layer adaptation"))
linklayer:value("none", "none")
linklayer:value("ethernet", "ethernet")
linklayer:value("atm", "ATM")
linklayer.default = "none"
linklayer.rmempty = true

local overhead = queues:option(Value, "overhead", translate("Per-packet overhead (bytes)"))
overhead.datatype = "integer"
overhead.rmempty = true
overhead.description = translate("Used with Ethernet/ATM adaptation. Leave blank unless the access technology and provider overhead are known.")

local mtu = queues:option(Value, "tcMTU", translate("tcMTU (bytes)"))
mtu.datatype = "uinteger"
mtu.rmempty = true

local advanced = queues:option(Flag, "qdisc_advanced", translate("Enable supported SQM advanced options"))
advanced.default = "0"
advanced.rmempty = true

local function add_cake_options(key, label, placeholder, description)
        local field = queues:option(Value, key, label)
        field.rmempty = true
        field:depends({ qdisc = "cake", qdisc_advanced = "1" })
        field.placeholder = placeholder
        field.description = translate(description)
        return field
end
add_cake_options("iqdisc_opts", translate("CAKE ingress options (IFB / download)"),
        "dual-dsthost nat diffserv4 wash",
        "Optional space-separated CAKE options passed to upstream sqm-scripts IQDISC_OPTS. Supports one host-isolation mode, nat/nonat, one DiffServ preset, wash/nowash, one ACK-filter mode, split-gso/no-split-gso, and autorate-ingress. Autorate is ingress-only and requires a non-zero download rate. CAKE fwmark and arbitrary tc arguments are not exposed.")
add_cake_options("eqdisc_opts", translate("CAKE egress options (upload)"),
        "dual-srchost nat diffserv4",
        "Optional space-separated CAKE options passed to upstream sqm-scripts EQDISC_OPTS. Supports one host-isolation mode, nat/nonat, one DiffServ preset, wash/nowash, one ACK-filter mode and split-gso/no-split-gso. CAKE fwmark and arbitrary tc arguments are not exposed.")

local squash_dscp = queues:option(Flag, "squash_dscp", translate("Squash DSCP"))
squash_dscp.default = "1"
squash_dscp.rmempty = true
squash_dscp.description = translate("Enables CAKE wash on the download/IFB shaping path; DSCP can be used for CAKE classification before being cleared from packets.")

local squash_ingress = queues:option(Flag, "squash_ingress", translate("Squash ingress"))
squash_ingress.default = "1"
squash_ingress.rmempty = true
squash_ingress.description = translate("Makes the download/IFB CAKE path use best-effort classification, ignoring incoming DSCP for tin selection.")

local ingress_ecn = queues:option(ListValue, "ingress_ecn", translate("Ingress ECN"))
ingress_ecn:value("NOECN", "NOECN")
ingress_ecn:value("ECN", "ECN")
ingress_ecn.rmempty = true

local egress_ecn = queues:option(ListValue, "egress_ecn", translate("Egress ECN"))
egress_ecn:value("NOECN", "NOECN")
egress_ecn:value("ECN", "ECN")
egress_ecn.rmempty = true

local debug = queues:option(Flag, "debug_logging", translate("Debug logging"))
debug.default = "0"
debug.rmempty = true

local verbosity = queues:option(Value, "verbosity", translate("Verbosity (0–8)"))
verbosity.datatype = "uinteger"
verbosity.rmempty = true

local parse_queues = queues.parse
function queues.parse(self, ...)
        parse_queues(self, ...)
        local configured = {}
        local seen = {}
        for _, section in ipairs(self:cfgsections()) do
                local values = {}
                for _, key in ipairs({
                        "enabled", "interface", "download", "upload", "qdisc", "script",
                        "linklayer", "overhead", "tcMTU", "qdisc_advanced", "squash_dscp",
                        "squash_ingress", "ingress_ecn", "egress_ecn", "iqdisc_opts", "eqdisc_opts", "debug_logging", "verbosity"
                }) do values[key] = m.uci:get("sqm", section, key) end
                local ok, err = validation.queue(section, values, interfaces, scripts)
                if not ok then
                        iface:add_error(section, "invalid", translate(err))
                elseif values.enabled == "1" and values.interface and values.interface ~= "" then
                        if seen[values.interface] then
                                iface:add_error(section, "invalid",
                                        translate("Only one enabled SQM queue may use this interface: ") .. values.interface)
                        else
                                seen[values.interface] = true
                        end
                end
                configured[#configured + 1] = { enabled = values.enabled or "0", interface = values.interface or "" }
        end
        local unique, unique_err = validation.unique_enabled_interfaces(configured)
        if not unique then iface:add_error("__sqm", "invalid", translate(unique_err)) end
end


local pcc_coordination = m:section(SimpleSection)
pcc_coordination.title = translate("PCC uplink / SQM queue mapping (read-only)")
local pcc_uplinks = {}
local pcc_runtime_devices = {}
m.uci:foreach("stealth-suite", "pcc_uplink", function(section)
        if section.enabled == "1" and type(section.network) == "string" and section.network ~= "" then
                pcc_uplinks[#pcc_uplinks + 1] = {
                        section = section[".name"],
                        enabled = section.enabled,
                        network = section.network,
                        weight = section.weight or "1"
                }
                if not pcc_runtime_devices[section.network]
                        and section.network:match("^[A-Za-z0-9_%-]+$") then
                        local raw = sys.exec("ubus call network.interface." ..
                                section.network .. " status 2>/dev/null") or ""
                        local netifd_status = jsonc.parse(raw)
                        local device = type(netifd_status) == "table"
                                and netifd_status.l3_device or nil
                        if type(device) == "string"
                                and device:match("^[A-Za-z0-9_.:%-]+$")
                                and device ~= "lo" then
                                pcc_runtime_devices[section.network] = device
                        end
                end
        end
end)

local dscp_coordination = m:section(SimpleSection)
dscp_coordination.title = translate("DSCP classifier / SQM handling")
local dscp_policies = {}
m.uci:foreach("stealth-suite", "mangle_rule", function(section)
        if section.enabled == "1" and section.action == "set_dscp" then
                dscp_policies[#dscp_policies + 1] = {
                        section = section[".name"],
                        name = section.name or section[".name"],
                        enabled = section.enabled,
                        action = section.action,
                        chain = section.chain or "postrouting",
                        family = section.family or "ipv4",
                        oifname = section.oifname or "",
                        oif_group = section.oif_group or "",
                        value = section.value or ""
                }
        end
end)

local dscp_groups = {}
m.uci:foreach("stealth-suite", "interface_group", function(section)
        if section.enabled == "1" then
                local members = section.member or {}
                local networks = section.network or {}
                if type(members) == "string" then members = { members } end
                if type(networks) == "string" then networks = { networks } end
                dscp_groups[section[".name"]] = {
                        members = type(members) == "table" and members or {},
                        networks = type(networks) == "table" and networks or {}
                }
        end
end)

local saved_queues = {}
m.uci:foreach("sqm", "queue", function(section)
        saved_queues[#saved_queues + 1] = {
                section = section[".name"],
                enabled = section.enabled or "0",
                interface = section.interface or "",
                qdisc = section.qdisc or "",
                script = section.script or "",
                download = section.download or "0",
                upload = section.upload or "0",
                squash_dscp = section.squash_dscp or "1",
                squash_ingress = section.squash_ingress or "1",
                iqdisc_opts = section.iqdisc_opts or "",
                eqdisc_opts = section.eqdisc_opts or ""
        }
end)

local coordination_lines = {}
coordination_lines[#coordination_lines + 1] =
        translate("Enabled Suite DSCP marking policies: ") .. tostring(#dscp_policies)
local dscp_status = validation.dscp_sqm_status(saved_queues, dscp_policies, dscp_groups)
local pcc_sqm_status = validation.pcc_sqm_status(
        pcc_uplinks, pcc_runtime_devices, saved_queues, dscp_status)
local pcc_mapping_lines = {}
if #pcc_sqm_status == 0 then
        pcc_mapping_lines[#pcc_mapping_lines + 1] =
                translate("No enabled PCC uplink is configured.")
else
        local function share_text(value)
                return type(value) == "number" and string.format("%.1f%%", value) or "unavailable"
        end
        for _, uplink in ipairs(pcc_sqm_status) do
                if uplink.match_status == "unresolved" then
                        pcc_mapping_lines[#pcc_mapping_lines + 1] = string.format(
                                "%s (%s, weight %s): runtime l3_device unresolved; no SQM queue match is inferred.",
                                uplink.section, uplink.network, uplink.weight)
                elseif uplink.match_status == "no_queue" then
                        pcc_mapping_lines[#pcc_mapping_lines + 1] = string.format(
                                "%s (%s -> %s, weight %s): no enabled SQM queue on this device.",
                                uplink.section, uplink.network, uplink.device, uplink.weight)
                elseif uplink.match_status == "matched_cake" then
                        pcc_mapping_lines[#pcc_mapping_lines + 1] = string.format(
                                "%s (%s -> %s, weight %s) matches SQM %s: CAKE download %s / upload %s kbit/s; PCC share %s, SQM upload share %s, download share %s; ingress %s, egress %s.",
                                uplink.section, uplink.network, uplink.device, uplink.weight,
                                uplink.sqm_section, uplink.download, uplink.upload,
                                share_text(uplink.pcc_weight_share_pct),
                                share_text(uplink.sqm_upload_share_pct),
                                share_text(uplink.sqm_download_share_pct),
                                uplink.ingress_diffserv_mode or "unknown",
                                uplink.egress_diffserv_mode or "unknown")
                else
                        pcc_mapping_lines[#pcc_mapping_lines + 1] = string.format(
                                "%s (%s -> %s, weight %s) matches SQM %s using qdisc %s: PCC share %s, SQM upload share %s, download share %s (not CAKE).",
                                uplink.section, uplink.network, uplink.device, uplink.weight,
                                uplink.sqm_section or "", uplink.qdisc or "unknown",
                                share_text(uplink.pcc_weight_share_pct),
                                share_text(uplink.sqm_upload_share_pct),
                                share_text(uplink.sqm_download_share_pct))
                end
        end
end
pcc_mapping_lines[#pcc_mapping_lines + 1] =
        translate("Mapping uses live netifd l3_device and exact Linux-interface equality. PCC weight is a share of new connections, not measured capacity or an automatic SQM rate; this report changes neither subsystem.")
pcc_mapping_lines[#pcc_mapping_lines + 1] =
        translate("Configured matches are not proof that PCC is currently active. PCC share is based on configured weights; SQM shares are based on configured rates and are shown only when every enabled PCC uplink has an exact queue match. CAKE modes are derived from stock script defaults and saved UCI options; custom global overrides in /etc/sqm/sqm.conf can change runtime behavior. No weight or rate is changed.")
pcc_coordination.description = table.concat(pcc_mapping_lines, "\n")

if #dscp_status > 0 then
        for _, queue in ipairs(dscp_status) do
                coordination_lines[#coordination_lines + 1] = string.format(
                        "%s on %s: ingress %s, egress %s; %d matching egress DSCP policy/policies.",
                        queue.section, queue.interface, queue.ingress_diffserv_mode,
                        queue.egress_diffserv_mode, queue.matched_egress_dscp_policies)
                if queue.egress_diffserv_mode == "besteffort" and queue.matched_egress_dscp_policies > 0 then
                        coordination_lines[#coordination_lines + 1] =
                                translate("Egress is configured best-effort: Suite DSCP marks cannot select separate CAKE tins on this queue.")
                elseif queue.matched_egress_dscp_policies > 0 then
                        coordination_lines[#coordination_lines + 1] =
                                translate("Egress CAKE mode uses Diffserv tins; matching Suite DSCP marks can influence CAKE tin selection.")
                end
                if queue.possible_logical_group_matches > 0 then
                        coordination_lines[#coordination_lines + 1] =
                                translate("Some matches are possible logical-network group members; this page does not resolve their runtime l3_device.")
                end
                if queue.ingress_dscp_ignored then
                        coordination_lines[#coordination_lines + 1] =
                                translate("The download/IFB CAKE path uses best-effort classification and ignores incoming DSCP for tin selection.")
                end
                if queue.ingress_dscp_washed then
                        coordination_lines[#coordination_lines + 1] =
                                translate("Ingress wash is configured: CAKE clears DSCP after classification.")
                end
                if queue.egress_dscp_washed then
                        coordination_lines[#coordination_lines + 1] =
                                translate("Egress wash is configured: CAKE clears DSCP after classification.")
                end
        end
else
        coordination_lines[#coordination_lines + 1] =
                translate("No enabled CAKE queue is currently configured.")
end
dscp_coordination.description = table.concat(coordination_lines, "\n") .. "\n" ..
        translate("This is a read-only comparison of saved UCI policies and SQM queues. It does not write firewall rules, change SQM options or invoke sqm-scripts; each subsystem retains its own explicit configuration and apply workflow.")

return m
