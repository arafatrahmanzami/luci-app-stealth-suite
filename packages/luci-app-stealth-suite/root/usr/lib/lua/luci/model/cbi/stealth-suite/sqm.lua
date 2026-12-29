local fs = require "nixio.fs"
local validation = require "stealth_suite.sqm_validate"

local m = Map("sqm", translate("SQM / Traffic Shaping"),
        translate("Validated editor for the installed upstream SQM configuration. Stealth Suite writes only /etc/config/sqm; sqm-scripts owns tc/qdisc creation, teardown and runtime monitoring."))

local intro = m:section(SimpleSection)
intro.title = translate("SQM ownership and compatibility")
intro.description = translate("SQM is an optional external package. Keep the package and qdisc modules matched to this firmware. Rates are in kbit/s. On small routers, CAKE and ingress shaping can consume substantial CPU; begin with conservative rates and verify throughput/latency before enabling a queue. This page does not install packages, change kernel modules or call the SQM service.")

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

local egress_cake_opts = queues:option(Value, "eqdisc_opts", translate("CAKE upload / egress options"))
egress_cake_opts.rmempty = true
egress_cake_opts.placeholder = "diffserv4 dual-srchost nat ack-filter"
egress_cake_opts.description = translate("Space-separated, allowlisted CAKE options. Diffserv controls how existing DSCP marks map to CAKE tins; host isolation controls per-host fairness. Forward DSCP rules can tag a routed client or MAC group. No arbitrary tc/shell commands are accepted.")
egress_cake_opts:depends("qdisc", "cake")
function egress_cake_opts.validate(self, value)
        if value == nil or value == "" then return value end
        local ok, err = validation.cake_options(value, translate("CAKE egress options"))
        if not ok then return nil, translate(err) end
        return value
end

local ingress_cake_opts = queues:option(Value, "iqdisc_opts", translate("CAKE download / ingress options"))
ingress_cake_opts.rmempty = true
ingress_cake_opts.placeholder = "diffserv4 dual-dsthost nat wash"
ingress_cake_opts.description = translate("Space-separated, allowlisted CAKE options for the download/IFB qdisc. Choose a diffserv mode only when the ingress policy preserves DSCP marks.")
ingress_cake_opts:depends("qdisc", "cake")
function ingress_cake_opts.validate(self, value)
        if value == nil or value == "" then return value end
        local ok, err = validation.cake_options(value, translate("CAKE ingress options"))
        if not ok then return nil, translate(err) end
        return value
end

local squash_dscp = queues:option(Flag, "squash_dscp", translate("Squash DSCP"))
squash_dscp.default = "0"
squash_dscp.rmempty = true

local squash_ingress = queues:option(Flag, "squash_ingress", translate("Squash ingress"))
squash_ingress.default = "0"
squash_ingress.rmempty = true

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
                        "linklayer", "overhead", "tcMTU", "qdisc_advanced", "eqdisc_opts", "iqdisc_opts", "squash_dscp",
                        "squash_ingress", "ingress_ecn", "egress_ecn", "debug_logging", "verbosity"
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

return m
