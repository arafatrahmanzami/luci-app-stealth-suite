local validation = require "stealth_suite.pbr_validate"
local fs = require "nixio.fs"

local m = Map("pbr", translate("Policy-Based Routing"),
        translate("Native editor for the installed PBR service. It writes only /etc/config/pbr; routing marks, tables, firewall chains and runtime reloads remain owned by PBR and its WAN manager."))

local intro = m:section(SimpleSection)
intro.title = translate("Upstream PBR integration")
intro.description = translate("This page appears only when /etc/config/pbr is present. Policy targets can be logical WAN/VPN interfaces or mwan4 strategy names when that integration is supported by the installed PBR version. Stealth Suite does not create routing tables, packet marks, nftables chains or firewall rules for PBR.")

local function validate_with(fn)
        return function(self, value)
                local ok, err = fn(value)
                if not ok then return nil, translate(err) end
                return value
        end
end

local config = m:section(NamedSection, "config", "pbr", translate("PBR service settings"))
config.addremove = false
config.description = translate("These are the stable service settings. Version-specific PBR options not shown here are left untouched in UCI.")

local enabled = config:option(Flag, "enabled", translate("Enable PBR service"))
enabled.default = "0"
enabled.rmempty = false
enabled.description = translate("Master switch owned by PBR. Review all policies and WAN/VPN interfaces before enabling.")

local strict = config:option(Flag, "strict_enforcement", translate("Strict enforcement"))
strict.default = "1"
strict.rmempty = true
strict.description = translate("When supported and enabled by PBR, traffic matching a policy is not allowed to fall back to the default uplink if its target is unavailable.")

local ipv6 = config:option(Flag, "ipv6_enabled", translate("Enable IPv6 policy routing"))
ipv6.default = "0"
ipv6.rmempty = true
ipv6.description = translate("Enable only when the installed PBR package, network and target interfaces support IPv6 routing.")

local verbosity = config:option(ListValue, "verbosity", translate("PBR log verbosity"))
verbosity:value("0", translate("Errors only"))
verbosity:value("1", translate("Normal"))
verbosity:value("2", translate("Detailed"))
verbosity.default = "2"
verbosity.rmempty = true

local supported = config:option(DynamicList, "supported_interface", translate("Additional supported interfaces"))
supported.rmempty = true
supported.description = translate("Logical network names for tunnels or non-standard interfaces that PBR does not discover automatically.")
function supported.validate(self, value)
        local values = type(value) == "table" and value or { value }
        for _, item in ipairs(values) do
                if item and item ~= "" then
                        local ok, err = validation.logical_target(item)
                        if not ok then return nil, translate(err) end
                end
        end
        return value
end

local ignored = config:option(DynamicList, "ignored_interface", translate("Ignored interfaces"))
ignored.rmempty = true
ignored.description = translate("Interfaces PBR must leave alone. Do not add a WAN/VPN here unless that is intentional.")
function ignored.validate(self, value)
        local values = type(value) == "table" and value or { value }
        for _, item in ipairs(values) do
                if item and item ~= "" then
                        local ok, err = validation.logical_target(item)
                        if not ok then return nil, translate(err) end
                end
        end
        return value
end

local icmp = config:option(Value, "icmp_interface", translate("ICMP routing interface"))
icmp.rmempty = true
icmp.description = translate("Optional logical interface used by PBR for ICMP traffic.")
icmp.validate = validate_with(validation.logical_target)

local function configured_names(package, section_type)
        local names = {}
        m.uci:foreach(package, section_type, function(section)
                names[#names + 1] = section[".name"]
        end)
        table.sort(names)
        return names
end

-- PBR 1.2.4 is the current stable release with native mwan4 strategy
-- target integration. Read the version from PBR's packaged module instead
-- of guessing from the OpenWrt release or UCI schema.
local pbr_pkg_source = fs.readfile("/lib/pbr/pkg.uc") or ""
local pbr_version = pbr_pkg_source:match("version%s*:%s*'([%w%.%-]+)'")
        or pbr_pkg_source:match('version%s*:%s*"([%w%.%-]+)"')
local pbr_mwan4_supported = validation.version_at_least(pbr_version, validation.MWAN4_STRATEGY_MIN_VERSION)
local mwan4_configured = fs.access("/etc/config/mwan4")
local mwan4_service_installed = fs.access("/etc/init.d/mwan4")
local mwan3_configured = fs.access("/etc/config/mwan3")
local mwan4_strategy_names = {}
local mwan4_strategy_set = {}
local mwan4_strategy_available = mwan4_configured and mwan4_service_installed
        and not mwan3_configured and pbr_mwan4_supported
if mwan4_strategy_available then
        for _, name in ipairs(configured_names("mwan4", "strategy")) do
                mwan4_strategy_names[#mwan4_strategy_names + 1] = name
                mwan4_strategy_set[name] = true
        end
end

local function validate_policy_target(value)
        return validation.mwan4_strategy_target(value, pbr_version,
                mwan4_configured, mwan4_service_installed, mwan3_configured,
                mwan4_strategy_set)
end

local policies = m:section(TypedSection, "policy", translate("Traffic routing policies"))
policies.anonymous = true
policies.addremove = true
policies.template = "cbi/tblsection"
policies.description = translate("Policies are evaluated in UCI order. Add explicit source/destination addresses, domains or ports as required. PBR uses the protocol selector only to qualify a port match; without a source or destination port, the protocol does not narrow the match. New policies default to disabled to avoid unexpectedly changing live traffic.")

local pname = policies:option(Value, "name", translate("Policy name"))
pname.rmempty = false
pname.validate = validate_with(validation.name)

local penabled = policies:option(Flag, "enabled", translate("Enabled"))
penabled.default = "0"
penabled.rmempty = false

local target = policies:option(Value, "interface", translate("Target interface / strategy"))
target.rmempty = false
target.placeholder = "wan, vpn0, or mwan4_strategy_balanced"
target.description = translate("Use a logical network interface or an installed PBR-supported mwan4 strategy target. The special target 'ignore' bypasses PBR matching. PBR handles strategy lookup and runtime chain resolution; Stealth Suite only validates and suggests saved strategy names.")
if #mwan4_strategy_names > 0 then
        target.description = target.description .. " " .. translate("Saved mwan4 strategy names (read-only; prefix the target with 'mwan4_strategy_'): ") .. table.concat(mwan4_strategy_names, ", ")
elseif mwan3_configured and mwan4_configured then
        target.description = target.description .. " " .. translate("Both mwan3 and mwan4 configs are present; no mwan4 strategy targets are offered.")
elseif mwan4_configured and not mwan4_service_installed then
        target.description = target.description .. " " .. translate("mwan4 UCI exists but its init service is missing; strategy targets are unavailable.")
elseif mwan4_configured and not pbr_mwan4_supported then
        target.description = target.description .. " " .. translate("Strategy suggestions are disabled because PBR's installed version is unknown or older than 1.2.4 (detected: ") .. tostring(pbr_version or "unknown") .. "). Logical interface targets remain available.")
end
target.validate = function(self, value)
        local ok, err = validate_policy_target(value)
        if not ok then return nil, translate(err) end
        return value
end

local src = policies:option(Value, "src_addr", translate("Source address / device / MAC"))
src.rmempty = true
src.placeholder = "192.168.1.50 192.168.2.0/24 AA:BB:CC:DD:EE:FF"
src.description = translate("Space-separated IP addresses, CIDRs, host names, device names or MAC addresses. Domain lists and negated entries follow upstream PBR syntax.")
src.validate = validate_with(validation.address_list)

local dst = policies:option(Value, "dest_addr", translate("Destination address / domain"))
dst.rmempty = true
dst.placeholder = "example.net 203.0.113.0/24"
dst.description = translate("Space-separated remote IP addresses, CIDRs or domain names. Domain routing depends on the resolver-set support configured in the installed PBR package.")
dst.validate = validate_with(validation.address_list)

local src_port = policies:option(Value, "src_port", translate("Source port / range"))
src_port.rmempty = true
src_port.placeholder = "5000 6000-6010"
src_port.validate = validate_with(validation.port_list)

local dest_port = policies:option(Value, "dest_port", translate("Destination port / range"))
dest_port.rmempty = true
dest_port.placeholder = "443 8000-8100"
dest_port.validate = validate_with(validation.port_list)

local proto = policies:option(ListValue, "proto", translate("Protocol for port match"))
proto:value("", translate("All protocols"))
proto:value("tcp", "TCP")
proto:value("udp", "UDP")
proto:value("tcp udp", translate("TCP + UDP"))
proto:value("sctp", "SCTP")
proto:value("dccp", "DCCP")
proto:value("udplite", "UDPLITE")
proto.default = ""
proto.rmempty = true

local chain = policies:option(ListValue, "chain", translate("Policy chain"))
chain:value("prerouting", translate("Prerouting"))
chain:value("forward", translate("Forward"))
chain:value("output", translate("Router output"))
chain.default = "prerouting"
chain.rmempty = true

-- Validate each complete traffic policy after its fields have been parsed,
-- but before Map.parse saves the PBR UCI config.
local parse_traffic_policies = policies.parse
function policies.parse(self, ...)
        parse_traffic_policies(self, ...)
        for _, section in ipairs(self:cfgsections()) do
                local values = {}
                for _, key in ipairs({ "name", "interface", "src_addr", "dest_addr",
                        "src_port", "dest_port", "proto", "chain" }) do
                        values[key] = m.uci:get("pbr", section, key)
                end
                local target_ok, target_err = validate_policy_target(values.interface or "")
                if not target_ok then
                        target:add_error(section, "invalid", translate(target_err))
                else
                        local ok, err = validation.policy(values)
                        if not ok then
                                pname:add_error(section, "invalid", translate(err))
                        end
                end
        end
end

local dns = m:section(TypedSection, "dns_policy", translate("DNS redirection policies"))
dns.anonymous = true
dns.addremove = true
dns.template = "cbi/tblsection"
dns.description = translate("These are native PBR DNS policies, not DNS interception rules generated by Stealth Suite. Each requires a source selector and a destination DNS server or network interface.")

local dns_name = dns:option(Value, "name", translate("DNS policy name"))
dns_name.rmempty = false
dns_name.validate = validate_with(validation.name)

local dns_enabled = dns:option(Flag, "enabled", translate("Enabled"))
dns_enabled.default = "0"
dns_enabled.rmempty = false

local dns_source = dns:option(Value, "src_addr", translate("Source address / subnet / device"))
dns_source.rmempty = false
dns_source.placeholder = "192.168.1.50 or 192.168.1.0/24"
function dns_source.validate(self, value)
        if not value or value:match("^%s*$") then
                return nil, translate("A DNS policy requires at least one source address, subnet, device or MAC address.")
        end
        local ok, err = validation.address_list(value)
        if not ok then return nil, translate(err) end
        return value
end

local dns_server = dns:option(Value, "dest_dns", translate("Destination DNS server / interface"))
dns_server.rmempty = false
dns_server.placeholder = "1.1.1.1 or wan"
function dns_server.validate(self, value)
        if not value or value:match("^%s*$") then
                return nil, translate("A DNS policy requires a destination DNS server or network interface.")
        end
        local ok, err = validation.address_list(value)
        if not ok then return nil, translate(err) end
        return value
end

local dns_port = dns:option(Value, "dest_dns_port", translate("DNS destination port"))
dns_port.rmempty = true
dns_port.placeholder = "Leave empty to preserve the original destination port"
function dns_port.validate(self, value)
        local ok, err = validation.dns_policy({
                name = "validation",
                src_addr = "192.0.2.1",
                dest_dns = "1.1.1.1",
                dest_dns_port = value
        })
        if not ok then return nil, translate(err) end
        return value
end

return m
