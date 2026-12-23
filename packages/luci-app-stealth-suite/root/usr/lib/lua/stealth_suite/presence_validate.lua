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

function M.match(value)
        if value == "any" or value == "all" then return value end
        return nil, "Choose either any or all anchor members."
end

function M.confidence(value)
        if value == "wifi" or value == "observed" then return value end
        return nil, "Choose Wi-Fi association or any current inventory observation."
end

function M.grace_seconds(value)
        value = tostring(value or "")
        local ok, err = safe_text(value, 5, "Grace interval")
        if not ok then return nil, err end
        if not value:match("^%d+$") then return nil, "Grace interval must be a whole number of seconds." end
        local seconds = tonumber(value)
        if not seconds or seconds < 0 or seconds > 86400 then
                return nil, "Grace interval must be between 0 and 86400 seconds."
        end
        return tostring(seconds)
end

function M.time(value)
        local ok, err = safe_text(value or "", 5, "Schedule time")
        if not ok then return nil, err end
        local hour, minute = value:match("^(%d%d):(%d%d)$")
        hour, minute = tonumber(hour), tonumber(minute)
        if not hour or not minute or hour > 23 or minute > 59 then
                return nil, "Use 24-hour time in HH:MM format."
        end
        return string.format("%02d:%02d", hour, minute)
end

function M.override(value)
        if value == "auto" or value == "force_present" or value == "force_absent" then
                return value
        end
        return nil, "Choose automatic evaluation or an explicit manual override."
end

return M
