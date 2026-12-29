local M = {}

local function text(value, limit, required, label)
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

local function list(value)
        if type(value) == "table" then return value end
        if type(value) == "string" and value ~= "" then return { value } end
        return {}
end

local function identifier(value, label, limit)
        local ok, err = text(value, limit or 15, true, label or "Section ID")
        if not ok then return nil, err end
        if not value:match("^[A-Za-z0-9_%-]+$") then
                return nil, (label or "Section ID") .. " must contain only letters, digits, underscore or hyphen."
        end
        return true
end

local function boolean(value, label)
        if value == nil or value == "" or value == "0" or value == "1" then return true end
        return nil, (label or "Boolean option") .. " must be 0 or 1."
end

local function integer(value, default, minimum, maximum, label)
        if value == nil or value == "" then value = tostring(default) end
        if type(value) ~= "string" and type(value) ~= "number" then
                return nil, (label or "Value") .. " must be an integer."
        end
        local str = tostring(value)
        local number = tonumber(str)
        if not str:match("^%d+$") or not number or number ~= math.floor(number)
                or number < minimum or number > maximum then
                return nil, (label or "Value") .. " must be a whole number from " .. minimum .. " to " .. maximum .. "."
        end
        return number
end

local function unique_list(value, allowed, label, maximum)
        local values = list(value)
        local seen = {}
        if maximum and #values > maximum then
                return nil, (label or "List") .. " may contain no more than " .. maximum .. " entries."
        end
        for _, item in ipairs(values) do
                if type(item) ~= "string" or item == "" then
                        return nil, (label or "List") .. " contains an empty entry."
                end
                if allowed and not allowed[item] then
                        return nil, "Unsupported " .. (label or "list") .. " value: " .. item .. "."
                end
                if seen[item] then
                        return nil, (label or "List") .. " must not contain duplicates."
                end
                seen[item] = true
        end
        return values
end

local function mask_bits(value)
        if type(value) ~= "string" then return nil end
        local hex = value:gsub("^0[xX]", "")
        if hex == "" or #hex > 8 or not hex:match("^[%x]+$") then return nil end
        hex = string.rep("0", 8 - #hex) .. hex:upper()
        local bits = {
                ["0"]="0000", ["1"]="0001", ["2"]="0010", ["3"]="0011",
                ["4"]="0100", ["5"]="0101", ["6"]="0110", ["7"]="0111",
                ["8"]="1000", ["9"]="1001", A="1010", B="1011",
                C="1100", D="1101", E="1110", F="1111"
        }
        local result = {}
        for i = 1, #hex do
                result[#result + 1] = bits[hex:sub(i, i)]
        end
        return table.concat(result)
end

function M.mask(value)
        local bits = mask_bits(value)
        if not bits or not bits:find("1", 1, true) then
                return nil, "Mark mask must be a non-zero hexadecimal value of at most 32 bits."
        end
        return true
end

function M.masks_overlap(first, second)
        local a, b = mask_bits(first), mask_bits(second)
        if not a or not b then
                return nil, "Cannot compare mark masks that are not valid 32-bit hexadecimal values."
        end
        for i = 1, 32 do
                if a:sub(i, i) == "1" and b:sub(i, i) == "1" then
                        return true
                end
        end
        return false
end

local function ipv4(value)
        local address, prefix = value, nil
        local slash = value:find("/", 1, true)
        if slash then
                if value:find("/", slash + 1, true) then return false end
                address, prefix = value:sub(1, slash - 1), value:sub(slash + 1)
                if prefix == "" or not prefix:match("^%d+$") then return false end
        end
        -- Tokenization skips empty fields, so reject empty IPv4 octets first.
        if address == "" or address:sub(1, 1) == "."
                or address:sub(-1) == "." or address:find("..", 1, true) then
                return false
        end
        local count = 0
        for part in address:gmatch("[^%.]+") do
                count = count + 1
                if not part:match("^%d+$") then return false end
                local n = tonumber(part)
                if not n or n > 255 or (#part > 1 and part:sub(1, 1) == "0") then return false end
        end
        if count ~= 4 then return false end
        if prefix ~= nil then
                local n = tonumber(prefix)
                if not n or n > 32 or not prefix:match("^%d+$") then return false end
        end
        return true
end

local function ipv6(value)
        local address, prefix = value, nil
        local slash = value:find("/", 1, true)
        if slash then
                if value:find("/", slash + 1, true) then return false end
                address, prefix = value:sub(1, slash - 1), value:sub(slash + 1)
                if prefix == "" or not prefix:match("^%d+$") then return false end
        end
        if not address or address == "" then return false end
        -- RFC 4291 permits an IPv4 dotted-decimal tail (two 16-bit groups).
        -- Validate that tail with the strict IPv4 parser, then count it as
        -- two hexadecimal groups for the ordinary IPv6 compression checks.
        if address:find("%.") then
                local tail = address:match("([^:]+)$")
                if not tail then return false end
                local prefix_part = address:sub(1, #address - #tail)
                if prefix_part == "" or prefix_part:sub(-1) ~= ":" or not ipv4(tail) then
                        return false
                end
                address = prefix_part .. "0:0"
        end
        if address:find("[^%x:]", 1) then return false end
        if address:find(":::", 1, true) then return false end
        local _, double_count = address:gsub("::", "")
        if double_count > 1 then return false end
        local has_double = address:find("::", 1, true) ~= nil
        if address:sub(1, 1) == ":" and address:sub(1, 2) ~= "::" then return false end
        if address:sub(-1) == ":" and address:sub(-2) ~= "::" then return false end
        local groups = 0
        for group in address:gmatch("[^:]+") do
                if #group > 4 or not group:match("^[%x]+$") then return false end
                groups = groups + 1
        end
        if has_double then
                if groups >= 8 then return false end
        elseif groups ~= 8 then
                return false
        end
        if prefix ~= nil then
                local n = tonumber(prefix)
                if not n or n > 128 or not prefix:match("^%d+$") then return false end
        end
        return true
end

local function address(value, family, label)
        if value == nil or value == "" then return true end
        local ok, err = text(value, 64, false, label or "Address")
        if not ok then return nil, err end
        local v4, v6 = ipv4(value), ipv6(value)
        if not v4 and not v6 then
                return nil, (label or "Address") .. " must be a numeric IPv4 or IPv6 address/prefix."
        end
        if family == "ipv4" and not v4 then
                return nil, (label or "Address") .. " does not match IPv4 family."
        end
        if family == "ipv6" and not v6 then
                return nil, (label or "Address") .. " does not match IPv6 family."
        end
        return true
end

-- mwan3-nft accepts comma-separated address lists. Its native parser
-- requires every item to be valid and from the same address family. Keep
-- this extension opt-in so the mwan4 editor remains strict and single-address.
local function address_list(value, family, label, allow_multiple)
        if value == nil or value == "" then return true, nil end
        if type(value) ~= "string" then
                return nil, (label or "Address") .. " must be text."
        end
        if not allow_multiple or not value:find(",", 1, true) then
                local ok, err = address(value, family, label)
                if not ok then return nil, err end
                return true, ipv4(value) and "ipv4" or "ipv6"
        end
        local ok, err = text(value, 512, true, label or "Address list")
        if not ok then return nil, err end
        local common_family, count = nil, 0
        for token in (value .. ","):gmatch("(.-),") do
                token = token:gsub("^%s+", ""):gsub("%s+$", "")
                if token == "" then return nil, (label or "Address list") .. " contains an empty entry." end
                count = count + 1
                if count > 32 then return nil, (label or "Address list") .. " may contain no more than 32 entries." end
                ok, err = address(token, family, label)
                if not ok then return nil, err end
                local item_family = ipv4(token) and "ipv4" or "ipv6"
                if common_family and common_family ~= item_family then
                        return nil, (label or "Address list") .. " must contain only one address family."
                end
                common_family = item_family
        end
        return true, common_family
end

local function parse_mark_value(value, label, allow_zero)
        if type(value) ~= "string" and type(value) ~= "number" then
                return nil, (label or "fwmark") .. " must be decimal or hexadecimal."
        end
        local str = tostring(value)
        local number
        if str:match("^0[xX][%x]+$") then
                local hex = str:sub(3):gsub("^0+", "")
                if hex == "" then hex = "0" end
                if #hex > 8 then return nil, (label or "fwmark") .. " must fit in an unsigned 32-bit value." end
                number = tonumber(str:sub(3), 16)
        elseif str:match("^%d+$") then
                local decimal = str:gsub("^0+", "")
                if decimal == "" then decimal = "0" end
                if #decimal > 10 then return nil, (label or "fwmark") .. " must fit in an unsigned 32-bit value." end
                number = tonumber(str, 10)
        else
                return nil, (label or "fwmark") .. " must be an unsigned decimal or 0x-prefixed hexadecimal value."
        end
        if not number or number > 4294967295 or number < 0 then
                return nil, (label or "fwmark") .. " must fit in an unsigned 32-bit value."
        end
        if not allow_zero and number == 0 then return nil, (label or "fwmask") .. " must be non-zero." end
        return number
end

local function mark_fits_mask(mark, mask)
        for _ = 1, 32 do
                if mark % 2 == 1 and mask % 2 == 0 then return false end
                mark = math.floor(mark / 2)
                mask = math.floor(mask / 2)
        end
        return true
end

-- Compare decimal/hex packet selectors against configuration masks without
-- relying on Lua bit libraries unavailable on some supported firmware builds.
function M.mark_values_overlap(selector_mask, configured_mask)
        local selector, err = parse_mark_value(selector_mask, "External packet mask", false)
        if selector == nil then return nil, err end
        local configured_text = tostring(configured_mask or "")
        if not configured_text:match("^0[xX]") then configured_text = "0x" .. configured_text end
        local configured
        configured, err = parse_mark_value(configured_text, "Configured packet mask", false)
        if configured == nil then return nil, err end
        for _ = 1, 32 do
                if selector % 2 == 1 and configured % 2 == 1 then return true end
                selector = math.floor(selector / 2)
                configured = math.floor(configured / 2)
        end
        return false
end

local function firewall_set_name(value, label)
        if value == nil or value == "" then return true end
        local ok, err = text(value, 31, true, label or "Firewall set name")
        if not ok then return nil, err end
        if not value:match("^[A-Za-z_][A-Za-z0-9_]*$") then
                return nil, (label or "Firewall set name") .. " must be a simple nftables identifier."
        end
        return true
end

local function port_list(value, label)
        if value == nil or value == "" then return true end
        local ok, err = text(value, 256, false, label or "Port list")
        if not ok then return nil, err end
        local count = 0
        for token in value:gmatch("%S+") do
                count = count + 1
                if count > 15 then
                        return nil, (label or "Port list") .. " may contain no more than 15 entries."
                end
                local first, last = token:match("^(%d+)%-(%d+)$")
                if first then
                        first, last = tonumber(first), tonumber(last)
                        if first < 1 or last > 65535 or first > last then
                                return nil, (label or "Port list") .. " ranges must be ordered and between 1 and 65535."
                        end
                else
                        local number = tonumber(token)
                        if not token:match("^%d+$") or not number or number < 1 or number > 65535 then
                                return nil, (label or "Port list") .. " must contain numeric ports or ranges such as 8000-8100."
                        end
                end
        end
        return true
end

local families = { ipv4 = true, ipv6 = true }
local methods = {
        ping = true, arping = true, httping = true, nslookup = true,
        ["nping-tcp"] = true, ["nping-udp"] = true, ["nping-icmp"] = true
}
local protocols = { all = true, tcp = true, udp = true }
local last_resorts = { default = true, unreachable = true, blackhole = true }
local reserved_strategies = { default = true, unreachable = true, blackhole = true }

function M.identifier(value, label, limit)
        return identifier(value, label, limit)
end

function M.interface(section_id, values, known_network_interfaces)
        local ok, err = identifier(section_id, "mwan4 interface ID", 15)
        if not ok then return nil, err end
        if type(values) ~= "table" then return nil, "Interface settings are missing." end
        if known_network_interfaces ~= nil then
                if type(known_network_interfaces) ~= "table" then
                        return nil, "Network interface inventory is unavailable; cannot validate this mwan4 interface."
                end
                if not known_network_interfaces[section_id] then
                        return nil, "mwan4 interface ID must match a logical interface section in /etc/config/network."
                end
        end
        local flush_events
        flush_events, err = unique_list(values.flush_conntrack, { ifup = true, ifdown = true }, "flush_conntrack event", 2)
        if not flush_events then return nil, err end
        ok, err = boolean(values.enabled, "Interface enabled flag")
        if not ok then return nil, err end
        local selected_families
        selected_families, err = unique_list(values.family, families, "address family", 2)
        if not selected_families then return nil, err end
        if #selected_families == 0 then selected_families = { "ipv4" } end
        local track_ips
        track_ips, err = unique_list(values.track_ip, nil, "tracking address", 16)
        if not track_ips then return nil, err end
        local tracking_families = {}
        for _, family in ipairs(selected_families) do tracking_families[family] = true end
        for _, ip in ipairs(track_ips) do
                local valid_text, text_err = text(ip, 255, true, "Tracking address")
                if not valid_text then return nil, text_err end

                -- Numeric probe targets must be valid addresses and must match
                -- at least one family enabled for this mwan4 interface. Host
                -- names remain supported because mwan4 resolves them at runtime.
                if ip:find(":", 1, true) then
                        if ip:find("/", 1, true) or not ipv6(ip) then
                                return nil, "Tracking address '" .. ip .. "' is not a valid numeric IPv6 address."
                        end
                        if not tracking_families.ipv6 then
                                return nil, "IPv6 tracking address '" .. ip .. "' requires the IPv6 family to be enabled."
                        end
                elseif ip:match("^[0-9%.]+$") then
                        if ip:find("/", 1, true) or not ipv4(ip) then
                                return nil, "Tracking address '" .. ip .. "' is not a valid numeric IPv4 address."
                        end
                        if not tracking_families.ipv4 then
                                return nil, "IPv4 tracking address '" .. ip .. "' requires the IPv4 family to be enabled."
                        end
                else
                        local hostname = ip
                        if hostname:sub(-1) == "." then hostname = hostname:sub(1, -2) end
                        if hostname == "" or #hostname > 253 or hostname:sub(1, 1) == "."
                                or hostname:sub(-1) == "." or hostname:find("%.%.") then
                                return nil, "Tracking address '" .. ip .. "' is not a valid DNS host name."
                        end
                        for label in hostname:gmatch("[^.]+") do
                                if #label > 63 or not label:match("^[A-Za-z0-9][A-Za-z0-9%-]*$")
                                        or label:sub(-1) == "-" then
                                        return nil, "Tracking address '" .. ip .. "' is not a valid DNS host name."
                                end
                        end
                end
        end
        if values.enabled == "1" and #track_ips == 0 then
                return nil, "An enabled mwan4 interface requires at least one track_ip target."
        end
        local max_reliability = values.enabled == "1" and math.max(1, #track_ips) or 16
        local reliability
        reliability, err = integer(values.reliability, 1, 1, max_reliability, "Reliability")
        if not reliability then return nil, err end
        local method = values.track_method or "ping"
        if not methods[method] then return nil, "Unsupported track_method. Use ping, arping, httping, nslookup or nping-tcp/udp/icmp." end
        local ranges = {
                { "count", 1, 20, 1, "Probe count" },
                { "timeout", 1, 60, 4, "Probe timeout" },
                { "interval", 1, 3600, 10, "Probe interval" },
                { "down", 1, 100, 5, "Down threshold" },
                { "up", 1, 100, 5, "Up threshold" },
                { "size", 1, 1400, 56, "Probe packet size" },
                { "max_ttl", 1, 255, 60, "Maximum probe TTL" },
                { "failure_interval", 1, 3600, tonumber(values.interval) or 10, "Failure interval" },
                { "recovery_interval", 1, 3600, tonumber(values.interval) or 10, "Recovery interval" },
                { "failure_latency", 1, 60000, 1000, "Failure latency threshold" },
                { "recovery_latency", 1, 60000, 500, "Recovery latency threshold" },
                { "failure_loss", 0, 100, 40, "Failure loss threshold" },
                { "recovery_loss", 0, 100, 10, "Recovery loss threshold" }
        }
        for _, field in ipairs(ranges) do
                local number
                number, err = integer(values[field[1]], field[4], field[2], field[3], field[5])
                if not number then return nil, err end
        end
        for _, key in ipairs({ "httping_ssl", "keep_failure_interval", "check_quality" }) do
                ok, err = boolean(values[key], key)
                if not ok then return nil, err end
        end
        return true
end

function M.route(section_id, values, known_interfaces)
        local ok, err = identifier(section_id, "mwan4 route ID", 63)
        if not ok then return nil, err end
        if type(values) ~= "table" then return nil, "Route settings are missing." end
        local iface = values.interface or ""
        if not known_interfaces or not known_interfaces[iface] then
                return nil, "Route must reference an existing mwan4 interface section."
        end
        local metric
        metric, err = integer(values.metric, 1, 1, 256, "Route metric")
        if not metric then return nil, err end
        local weight
        weight, err = integer(values.weight, 1, 1, 1000, "Route weight")
        if not weight then return nil, err end
        return true
end

function M.strategy(section_id, values, known_routes)
        local ok, err = identifier(section_id, "mwan4 strategy ID", 15)
        if not ok then return nil, err end
        if type(values) ~= "table" then return nil, "Strategy settings are missing." end
        local last_resort = values.last_resort or "unreachable"
        if not last_resorts[last_resort] then
                return nil, "Strategy last_resort must be default, unreachable or blackhole."
        end
        local routes
        routes, err = unique_list(values.use_route, nil, "strategy route", 64)
        if not routes then return nil, err end
        if #routes == 0 then return nil, "A strategy must include at least one route." end
        for _, route in ipairs(routes) do
                if not known_routes or not known_routes[route] then
                        return nil, "Strategy references an unknown route: " .. route .. "."
                end
        end
        return true
end

function M.rule(section_id, values, known_strategies, known_interfaces, options)
        local ok, err = identifier(section_id, "mwan4 rule ID", 15)
        if not ok then return nil, err end
        if type(values) ~= "table" then return nil, "Rule settings are missing." end
        options = options or {}
        local allow_mwan3 = options.allow_mwan3 == true
        local allow_address_lists = allow_mwan3 and options.allow_address_lists ~= false
        local allow_mwan3_selectors = allow_mwan3 and options.allow_mwan3_selectors ~= false
        if not allow_mwan3_selectors and ((values.ipset_src or "") ~= ""
                or (values.fwmark or "") ~= "" or (values.fwmask or "") ~= "") then
                return nil, "The installed mwan3 backend does not expose source nft sets or external fwmark selectors."
        end
        ok, err = boolean(values.enabled, "Rule enabled flag")
        if not ok then return nil, err end
        local selected_families
        selected_families, err = unique_list(values.family, families, "rule family", 2)
        if not selected_families then return nil, err end
        local proto = values.proto or "all"
        if not protocols[proto] then return nil, "Rule protocol must be all, tcp or udp." end
        local src_ip = values.src_ip or ""
        local dest_ip = values.dest_ip or ""
        local source_family, destination_family
        if #selected_families == 1 then
                ok, source_family = address_list(src_ip, selected_families[1], "Source address", allow_address_lists)
                if not ok then return nil, source_family end
                ok, destination_family = address_list(dest_ip, selected_families[1], "Destination address", allow_address_lists)
                if not ok then return nil, destination_family end
        else
                ok, source_family = address_list(src_ip, nil, "Source address", allow_address_lists)
                if not ok then return nil, source_family end
                ok, destination_family = address_list(dest_ip, nil, "Destination address", allow_address_lists)
                if not ok then return nil, destination_family end
        end
        if source_family and destination_family and source_family ~= destination_family then
                return nil, "Source and destination addresses must use the same IP family."
        end
        local src_iface = values.src_iface or ""
        if src_iface ~= "" and (not known_interfaces or not known_interfaces[src_iface]) then
                return nil, "Rule source interface must reference a configured logical network interface."
        end
        local src_port = values.src_port or ""
        local dest_port = values.dest_port or ""
        ok, err = port_list(src_port, "Source ports")
        if not ok then return nil, err end
        ok, err = port_list(dest_port, "Destination ports")
        if not ok then return nil, err end
        if proto == "all" and (src_port ~= "" or dest_port ~= "") then
                return nil, "Select TCP or UDP when using source or destination ports."
        end
        local ipset = values.ipset or ""
        local ipset_src = allow_mwan3_selectors and (values.ipset_src or "") or ""
        ok, err = firewall_set_name(ipset, "Destination nft set name")
        if not ok then return nil, err end
        ok, err = firewall_set_name(ipset_src, "Source nft set name")
        if not ok then return nil, err end
        local fwmark, fwmask = values.fwmark or "", values.fwmask or ""
        local has_mark = fwmark ~= "" or fwmask ~= ""
        if has_mark then
                if not allow_mwan3_selectors then return nil, "The installed mwan3 backend does not support external fwmark matching." end
                if fwmark == "" or fwmask == "" then return nil, "fwmark and fwmask must be configured together." end
                local mark_value
                mark_value, err = parse_mark_value(fwmark, "fwmark", true)
                if mark_value == nil then return nil, err end
                local mask_value
                mask_value, err = parse_mark_value(fwmask, "fwmask", false)
                if mask_value == nil then return nil, err end
                if not mark_fits_mask(mark_value, mask_value) then
                        return nil, "fwmark contains bits outside fwmask; the selector would never match."
                end
        end
        local strategy = values.use_strategy or ""
        if not reserved_strategies[strategy] and not (known_strategies and known_strategies[strategy]) then
                return nil, "Rule must reference an existing mwan4 strategy or the default, unreachable or blackhole action."
        end
        ok, err = boolean(values.sticky, "Rule sticky flag")
        if not ok then return nil, err end
        ok, err = boolean(values.logging, "Rule logging flag")
        if not ok then return nil, err end
        local timeout
        timeout, err = integer(values.timeout, 600, 1, 604800, "Sticky timeout")
        if not timeout then return nil, err end
        if src_ip == "" and dest_ip == "" and src_iface == "" and src_port == "" and dest_port == ""
                and ipset == "" and ipset_src == "" and not has_mark then
                return nil, "Add a source/destination address, source interface, port, IP set or fwmark selector."
        end
        return true
end

return M
