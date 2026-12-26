local mwan4 = require "stealth_suite.mwan4_validate"

local M = {}

local backends = {
        pbr = true,
        mwan3 = true,
        mwan4 = true,
        sqm = true,
        firewall = true,
        netifd = true,
        custom = true
}

local resources = {
        fwmark_mask = true,
        routing_table = true,
        rule_priority = true,
        interface = true,
        qdisc = true
}

local function token(value, maximum, label)
        if type(value) ~= "string" or value == "" or #value > maximum
                or not value:match("^[A-Za-z0-9_.:%-]+$") then
                return nil, (label or "Value") .. " must be a bounded identifier using letters, digits, dot, underscore, colon or hyphen."
        end
        return true
end

local function positive_u32(value, label)
        if type(value) ~= "string" or not value:match("^[0-9]+$") then
                return nil, (label or "Value") .. " must be a decimal integer from 1 to 4294967295."
        end
        local number = tonumber(value)
        if not number or number < 1 or number > 4294967295 or number ~= math.floor(number) then
                return nil, (label or "Value") .. " must be a decimal integer from 1 to 4294967295."
        end
        return true
end

local function resource_value(resource, value)
        if type(resource) ~= "string" or not resources[resource] then
                return nil, "Choose a supported ownership resource type."
        end
        if resource == "fwmark_mask" then
                return mwan4.mask(value)
        elseif resource == "routing_table" or resource == "rule_priority" then
                return positive_u32(value, resource == "routing_table" and "Routing table ID" or "Rule priority")
        elseif resource == "interface" then
                if type(value) ~= "string" or #value > 15 or not value:match("^[A-Za-z0-9_.:%-]+$") then
                        return nil, "Interface value must be a Linux interface name of at most 15 safe characters."
                end
                return true
        elseif resource == "qdisc" then
                return token(value, 48, "Queue discipline")
        end
        return nil, "Unsupported ownership resource type."
end

function M.entry(section, values, seen)
        local ok, err = token(section, 63, "Ownership section ID")
        if not ok then return nil, err end
        if type(values) ~= "table" then return nil, "Ownership record is missing." end
        if values.enabled ~= "0" and values.enabled ~= "1" then
                return nil, "Ownership record enabled flag must be 0 or 1."
        end
        if not backends[values.backend] then
                return nil, "Choose a supported backend owner."
        end
        ok, err = token(values.owner, 48, "Owner name")
        if not ok then return nil, err end
        if not resources[values.resource] then
                return nil, "Choose a supported ownership resource type."
        end
        ok, err = token(values.object_id, 48, "Resource object ID")
        if not ok then return nil, err end
        ok, err = resource_value(values.resource, values.value)
        if not ok then return nil, err end
        local notes = values.notes or ""
        if type(notes) ~= "string" or #notes > 160 or notes:find("[%z\1-\31\127]") then
                return nil, "Ownership notes must be a single line of at most 160 characters."
        end
        local key = table.concat({ values.backend, values.owner:lower(), values.resource, values.object_id:lower() }, "\0")
        if seen and seen[key] then
                return nil, "This backend owner/resource/object combination is already declared."
        end
        if seen then seen[key] = true end
        return true
end

function M.resource_value(resource, value)
        return resource_value(resource, value)
end

return M
