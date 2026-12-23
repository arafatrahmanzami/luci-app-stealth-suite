local M = {}

local function safe_text(value, maximum, label)
        if type(value) ~= "string" then
                return nil, (label or "Value") .. " must be text."
        end
        if #value > maximum then
                return nil, (label or "Value") .. " is too long (maximum " .. maximum .. " bytes)."
        end
        if value:match("[%c]") then
                return nil, (label or "Value") .. " must not contain control characters or line breaks."
        end
        if value:match("^%s*$") then
                return nil, (label or "Value") .. " is required."
        end
        return true
end

function M.mac(value)
        local ok, err = safe_text(value, 17, "MAC address")
        if not ok then return nil, err end
        if not value:match("^[%x][%x]:[%x][%x]:[%x][%x]:[%x][%x]:[%x][%x]:[%x][%x]$") then
                return nil, "Enter a MAC address as six two-digit hexadecimal octets."
        end
        return value:lower()
end

function M.label(value)
        local ok, err = safe_text(value, 64, "Device label")
        if not ok then return nil, err end
        return value
end

function M.section_id(value)
        local ok, err = safe_text(value, 31, "Label section ID")
        if not ok then return nil, err end
        if not value:match("^[A-Za-z_][A-Za-z0-9_]*$") then
                return nil, "Use letters, digits and underscores; the first character must be a letter or underscore."
        end
        return true
end

function M.device_label(section_id, values)
        local ok, err = M.section_id(section_id)
        if not ok then return nil, err end
        if type(values) ~= "table" then
                return nil, "Device label values are missing."
        end
        local mac
        mac, err = M.mac(values.mac or "")
        if not mac then return nil, err end
        local label
        label, err = M.label(values.label or "")
        if not label then return nil, err end
        return { mac = mac, label = label }
end

function M.unique_macs(values)
        if type(values) ~= "table" then
                return nil, "Device labels must be a list."
        end
        local seen = {}
        for _, value in ipairs(values) do
                local mac, err = M.mac(value)
                if not mac then return nil, err end
                if seen[mac] then return nil, "A MAC address may have only one saved device label." end
                seen[mac] = true
        end
        return true
end

return M
