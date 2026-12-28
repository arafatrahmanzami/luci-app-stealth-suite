local M = {}

local function checked_text(value, limit, required, label)
        if type(value) ~= "string" then
                return nil, (label or "Value") .. " must be text."
        end
        if required and value:match("^%s*$") then
                return nil, (label or "Value") .. " is required."
        end
        if #value > limit then
                return nil, (label or "Value") .. " is too long (maximum " .. limit .. " bytes)."
        end
        for i = 1, #value do
                local byte = string.byte(value, i)
                if byte < 32 or byte == 127 then
                        return nil, (label or "Value") .. " must not contain control characters or line breaks."
                end
        end
        return true
end

function M.name(value)
        return checked_text(value, 128, true, "Policy name")
end

function M.target(value)
        local ok, err = checked_text(value, 32, true, "Target interface or strategy")
        if not ok then return nil, err end
        if not value:match("^[A-Za-z0-9_.%-]+$") then
                return nil, "Use a network interface or mwan4 strategy name containing only letters, digits, dot, underscore or hyphen."
        end
        return true
end

-- PBR strategy pseudo-targets include a fixed prefix plus a UCI section name.
-- Keep them distinct from ordinary interface names, whose safe length is 32.
function M.policy_target_syntax(value)
        local prefix = "mwan4_strategy_"
        if type(value) == "string" and value:sub(1, #prefix) == prefix then
                local ok, err = checked_text(value, 64, true, "Target interface or strategy")
                if not ok then return nil, err end
                if not value:match("^[A-Za-z0-9_.%-]+$") then
                        return nil, "Use a network interface or mwan4 strategy name containing only letters, digits, dot, underscore or hyphen."
                end
                if value:sub(#prefix + 1) == "" then
                        return nil, "A mwan4 strategy target must include the configured strategy name."
                end
                return true
        end
        return M.target(value)
end

function M.address_list(value)
        return checked_text(value, 2048, false, "Address list")
end

function M.port_list(value)
        local ok, err = checked_text(value, 512, false, "Port list")
        if not ok then return nil, err end
        local count = 0
        for token in value:gmatch("%S+") do
                count = count + 1
                if count > 15 then
                        return nil, "Use no more than 15 space-separated ports or ranges."
                end
                local port_token = token
                if port_token:sub(1, 1) == "!" then
                        port_token = port_token:sub(2)
                end
                if port_token == "" then
                        return nil, "A port exclusion must include a port after '!'."
                end
                local first, last = port_token:match("^(%d+)%-(%d+)$")
                if first then
                        first, last = tonumber(first), tonumber(last)
                        if first > 65535 or last > 65535 or first > last then
                                return nil, "Port ranges must be ordered and between 0 and 65535."
                        end
                else
                        local number = tonumber(port_token)
                        if not port_token:match("^%d+$") or not number or number > 65535 then
                                return nil, "Use numeric ports from 0 to 65535 or ranges such as 8000-8100."
                        end
                end
        end
        return true
end

local valid_protocols = {
        [""] = true,
        tcp = true,
        udp = true,
        ["tcp udp"] = true,
        sctp = true,
        dccp = true,
        udplite = true
}

local valid_chains = {
        prerouting = true,
        forward = true,
        output = true
}

function M.policy(values)
        if type(values) ~= "table" then
                return nil, "Policy values are missing."
        end
        local ok, err = M.name(values.name)
        if not ok then return nil, err end
        ok, err = M.policy_target_syntax(values.interface)
        if not ok then return nil, err end
        local chain = values.chain or "prerouting"
        if not valid_chains[chain] then
                return nil, "PBR supports only prerouting, forward and output policy chains."
        end
        local proto = values.proto or ""
        if not valid_protocols[proto] then
                return nil, "Use an empty selector for all protocols, or tcp, udp, tcp udp, sctp, dccp or udplite for port matching."
        end
        local has_ports = false
        local has_match = false
        for _, key in ipairs({ "src_port", "dest_port" }) do
                local port_value = values[key] or ""
                ok, err = M.port_list(port_value)
                if not ok then return nil, err end
                if not port_value:match("^%s*$") then
                        has_ports = true
                        has_match = true
                end
        end
        if proto ~= "" and not has_ports then
                return nil, "A protocol selector only qualifies a port match; add a source or destination port, or select all protocols."
        end
        for _, key in ipairs({ "src_addr", "dest_addr" }) do
                local address_value = values[key] or ""
                ok, err = M.address_list(address_value)
                if not ok then return nil, err end
                if not address_value:match("^%s*$") then has_match = true end
        end
        if not has_match then
                return nil, "Add at least one source or destination address, domain, source port or destination port to define the traffic match."
        end
        return true
end

function M.dns_policy(values)
        if type(values) ~= "table" then
                return nil, "DNS policy values are missing."
        end
        local ok, err = M.name(values.name)
        if not ok then return nil, err end
        ok, err = M.address_list(values.src_addr or "")
        if not ok then return nil, err end
        if not values.src_addr or values.src_addr:match("^%s*$") then
                return nil, "A DNS policy requires at least one source address, subnet, device or MAC address."
        end
        ok, err = M.address_list(values.dest_dns or "")
        if not ok then return nil, err end
        if not values.dest_dns or values.dest_dns:match("^%s*$") then
                return nil, "A DNS policy requires a destination DNS server or network interface."
        end
        local port = values.dest_dns_port
        if port and not port:match("^%s*$") then
                local number = tonumber(port)
                if not port:match("^%d+$") or not number or number < 1 or number > 65535 then
                        return nil, "DNS destination port must be a whole number from 1 to 65535."
                end
        end
        return true
end

-- Compare a packaged PBR release without lexicographic version ordering.
-- The installed pkg.uc reports versions as X.Y.Z-rN on APK and IPK builds.
-- Unknown/dev/prerelease strings deliberately fail closed.
local function release_tuple(value)
        if type(value) ~= "string" then return nil end
        local major, minor, patch = value:match("^(%d+)%.(%d+)%.(%d+)$")
        if not major then
                major, minor, patch = value:match("^(%d+)%.(%d+)%.(%d+)%-r%d+$")
        end
        if not major then return nil end
        return tonumber(major), tonumber(minor), tonumber(patch)
end

-- PBR's package Makefile substitutes its actual package version into
-- /lib/pbr/pkg.uc during install. The source checkout says "dev-test", so
-- always parse the installed file and fail closed if it is absent/unexpanded.
function M.extract_installed_version(source)
        if type(source) ~= "string" then return nil end
        return source:match("version%s*:%s*'([%w%.%-]+)'")
                or source:match('version%s*:%s*"([%w%.%-]+)"')
end

function M.version_at_least(value, minimum)
        local major, minor, patch = release_tuple(value)
        local min_major, min_minor, min_patch = release_tuple(minimum)
        if not major or not min_major then return false end
        if major ~= min_major then return major > min_major end
        if minor ~= min_minor then return minor > min_minor end
        return patch >= min_patch
end

-- mwan4 strategy pseudo-targets are valid only in policy.interface, not in
-- PBR's supported_interface, ignored_interface or icmp_interface lists.
function M.logical_target(value)
        local ok, err = M.target(value)
        if not ok then return nil, err end
        if value:match("^mwan4_strategy_") then
                return nil, "mwan4 strategy targets are valid only in a traffic policy, not in an interface list."
        end
        return true
end


M.MWAN4_STRATEGY_MIN_VERSION = "1.2.4"

-- Validate PBR's pseudo-interface form for a configured mwan4 strategy.
-- This does not test whether mwan4 is currently running: PBR owns that runtime
-- detection and the associated strategy-chain resolution.
function M.mwan4_strategy_target(value, pbr_version, mwan4_configured,
        mwan4_service_installed, mwan3_configured, strategy_names)
        local ok, err = M.policy_target_syntax(value)
        if not ok then return nil, err end
        local prefix = "mwan4_strategy_"
        if value:sub(1, #prefix) ~= prefix then return true end
        local strategy = value:sub(#prefix + 1)
        if mwan3_configured then
                return nil, "mwan3 and mwan4 configurations coexist; resolve the WAN-manager conflict before selecting a mwan4 strategy."
        end
        if not mwan4_configured or not mwan4_service_installed then
                return nil, "A mwan4 strategy target requires both /etc/config/mwan4 and the installed /etc/init.d/mwan4 service."
        end
        if not M.version_at_least(pbr_version, M.MWAN4_STRATEGY_MIN_VERSION) then
                return nil, "The installed PBR version (" .. tostring(pbr_version or "unknown") ..
                        ") does not provide stable mwan4 strategy integration. PBR " ..
                        M.MWAN4_STRATEGY_MIN_VERSION .. " or later is required."
        end
        if type(strategy_names) ~= "table" or not strategy_names[strategy] then
                return nil, "The selected mwan4 strategy '" .. strategy .. "' is not present in /etc/config/mwan4."
        end
        return true
end
return M
