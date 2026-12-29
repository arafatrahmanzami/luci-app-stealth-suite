local base = require "stealth_suite.mwan4_validate"
local M = {}

function M.mask(value) return base.mask(value) end
function M.masks_overlap(first, second) return base.masks_overlap(first, second) end
function M.mark_values_overlap(first, second) return base.mark_values_overlap(first, second) end

local function id(value, label)
        return base.identifier(value, label or "mwan3 section ID", 15)
end

local function copy(values)
        local result = {}
        for key, value in pairs(values or {}) do result[key] = value end
        return result
end

local function families(value, allow_any)
        if value == nil or value == "" then return {} end
        if value == "any" and allow_any then return {} end
        if value == "any" then return { "ipv4", "ipv6" } end
        return value
end

function M.interface(section, values)
        local ok, err = id(section, "mwan3 interface ID")
        if not ok then return nil, err end
        local input = copy(values)
        input.family = families(input.family, false)
        return base.interface(section, input)
end

function M.member(section, values, known_interfaces)
        local ok, err = id(section, "mwan3 member ID")
        if not ok then return nil, err end
        return base.route(section, values, known_interfaces)
end

function M.policy(section, values, known_members)
        local ok, err = id(section, "mwan3 policy ID")
        if not ok then return nil, err end
        local input = {
                last_resort = values and values.last_resort,
                use_route = values and values.use_member
        }
        return base.strategy(section, input, known_members)
end

function M.rule(section, values, known_policies, known_interfaces, capabilities)
        local ok, err = id(section, "mwan3 rule ID")
        if not ok then return nil, err end
        local input = copy(values)
        input.family = families(input.family, true)
        input.use_strategy = input.use_policy
        if input.proto == "icmp" then
                if (input.src_port or "") ~= "" or (input.dest_port or "") ~= "" then
                        return nil, "ICMP rules cannot use TCP/UDP port selectors."
                end
                input.proto = "all"
        end
        capabilities = capabilities or {}
        return base.rule(section, input, known_policies, known_interfaces, {
                allow_mwan3 = true,
                allow_address_lists = capabilities.address_lists ~= false,
                allow_mwan3_selectors = capabilities.extended_rule_selectors ~= false
        })
end

return M
