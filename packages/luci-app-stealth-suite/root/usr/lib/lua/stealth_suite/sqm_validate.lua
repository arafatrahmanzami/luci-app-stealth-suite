local M = {}

local qdiscs = {
        cake = true, fq_codel = true, fq_codel_mq = true,
        pie = true, sfq = true, codel = true
}
local linklayers = { none = true, ethernet = true, atm = true }
local ecn_modes = { ECN = true, NOECN = true }

local function boolean(value, label)
        if value == nil or value == "" or value == "0" or value == "1" then return true end
        return nil, (label or "Flag") .. " must be 0 or 1."
end

local function text(value, label, maximum, required)
        if type(value) ~= "string" then return nil, (label or "Value") .. " must be text." end
        if required and value:match("^%s*$") then return nil, (label or "Value") .. " is required." end
        if #value > (maximum or 128) then return nil, (label or "Value") .. " is too long." end
        for i = 1, #value do
                local byte = value:byte(i)
                if byte < 32 or byte == 127 then return nil, (label or "Value") .. " must not contain control characters." end
        end
        return true
end

local function integer(value, label, minimum, maximum, allow_empty)
        if value == nil or value == "" then
                if allow_empty then return nil end
                return nil, (label or "Value") .. " is required."
        end
        if type(value) ~= "string" and type(value) ~= "number" then return nil, (label or "Value") .. " must be a whole number." end
        local raw = tostring(value)
        local number = tonumber(raw)
        if not raw:match("^%d+$") or not number or number ~= math.floor(number)
                or number < minimum or number > maximum then
                return nil, (label or "Value") .. " must be a whole number from " .. minimum .. " to " .. maximum .. "."
        end
        return number
end

local function safe_section_id(value)
        if type(value) ~= "string" or #value > 31 then return false end
        if value:match("^[A-Za-z0-9_%-]+$") then return true end
        return value:match("^@queue%[%d+%]$") ~= nil
end

function M.rate(value, label)
        return integer(value, label or "Rate", 0, 10000000, false)
end

function M.interface(value, known_interfaces)
        local ok, err = text(value, "SQM interface", 32, true)
        if not ok then return nil, err end
        if not value:match("^[A-Za-z0-9_.:%-]+$") or value == "lo" then
                return nil, "SQM interface must be a valid non-loopback Linux interface name."
        end
        if type(known_interfaces) ~= "table" or not known_interfaces[value] then
                return nil, "SQM interface must match a detected or already-configured network device."
        end
        return true
end

local cake_option_categories = {
        besteffort = "diffserv", precedence = "diffserv",
        diffserv3 = "diffserv", diffserv4 = "diffserv", diffserv8 = "diffserv",
        flowblind = "host", srchost = "host", dsthost = "host", hosts = "host",
        ["dual-srchost"] = "host", ["dual-dsthost"] = "host", ["triple-isolate"] = "host",
        nat = "nat", nonat = "nat",
        wash = "wash", nowash = "wash",
        ["ack-filter"] = "ack", ["ack-filter-aggressive"] = "ack",
        ["split-gso"] = "gso", ["no-split-gso"] = "gso",
        ["autorate-ingress"] = "autorate"
}

-- Strict token allowlist for upstream sqm-scripts iqdisc_opts/eqdisc_opts.
-- No shell syntax, arbitrary tc options, numeric arguments or CAKE fwmark
-- selector is accepted. CAKE fwmark is intentionally withheld because skb
-- mark bits may be reserved by the Suite PCC allocator or external PBR/mwan.
function M.cake_options(value, label, direction, direction_rate)
        if value == nil or value == "" then return true end
        label = label or "CAKE options"
        local ok, err = text(value, label, 256, true)
        if not ok then return nil, err end
        if direction ~= "ingress" and direction ~= "egress" then
                return nil, label .. " has an unsupported direction."
        end
        local seen_tokens, seen_categories = {}, {}
        local count = 0
        for token in value:gmatch("%S+") do
                count = count + 1
                if count > 7 then return nil, label .. " accepts no more than seven options." end
                local category = cake_option_categories[token]
                if not category then
                        return nil, label .. " contains an unsupported CAKE option: " .. token .. "."
                end
                if seen_tokens[token] then return nil, label .. " contains a duplicate option: " .. token .. "." end
                if category ~= "autorate" and seen_categories[category] then
                        return nil, label .. " contains conflicting options in the " .. category .. " category."
                end
                if category == "autorate" then
                        if direction ~= "ingress" then
                                return nil, "autorate-ingress is valid only in CAKE ingress options."
                        end
                        local rate = tonumber(direction_rate or "0")
                        if not rate or rate <= 0 then
                                return nil, "autorate-ingress requires an enabled SQM download rate greater than zero."
                        end
                end
                seen_tokens[token] = true
                seen_categories[category] = true
        end
        if count == 0 then return nil, label .. " must contain at least one supported option or be empty." end
        return true
end

function M.queue(section_id, values, known_interfaces, known_scripts)
        if not safe_section_id(section_id) then return nil, "SQM queue section ID is invalid." end
        if type(values) ~= "table" then return nil, "SQM queue settings are missing." end

        local ok, err = boolean(values.enabled, "SQM enabled flag")
        if not ok then return nil, err end
        for _, key in ipairs({ "debug_logging", "qdisc_advanced", "squash_dscp", "squash_ingress" }) do
                ok, err = boolean(values[key], key)
                if not ok then return nil, err end
        end

        local interface = values.interface or ""
        if values.enabled == "1" or interface ~= "" then
                ok, err = M.interface(interface, known_interfaces)
                if not ok then return nil, err end
        end

        local download, upload
        if values.download ~= nil and values.download ~= "" then
                download, err = M.rate(values.download, "Download rate")
                if not download then return nil, err end
        end
        if values.upload ~= nil and values.upload ~= "" then
                upload, err = M.rate(values.upload, "Upload rate")
                if not upload then return nil, err end
        end
        if values.enabled == "1" then
                if download == nil or upload == nil then
                        return nil, "Enabled SQM queues require both rates in kbit/s; use 0 to disable one direction."
                end
                if download == 0 and upload == 0 then return nil, "At least one SQM direction must have a non-zero rate." end
        end

        local qdisc = values.qdisc or ""
        if qdisc ~= "" and not qdiscs[qdisc] then
                return nil, "Unsupported SQM qdisc. Use cake, fq_codel, fq_codel_mq, pie, sfq or codel."
        end
        if values.enabled == "1" and qdisc == "" then return nil, "Enabled SQM queues require a qdisc." end

        -- Validate Suite-edited CAKE options only while the advanced editor is
        -- explicitly enabled. Existing out-of-band sqm-scripts options remain
        -- untouched and do not become invalid when this editor is disabled.
        if values.qdisc_advanced == "1" then
                for _, option in ipairs({
                        { key = "iqdisc_opts", label = "CAKE ingress options", direction = "ingress", rate = download },
                        { key = "eqdisc_opts", label = "CAKE egress options", direction = "egress", rate = upload }
                }) do
                        local configured = values[option.key] or ""
                        if configured ~= "" and qdisc ~= "cake" then
                                return nil, option.label .. " require the CAKE qdisc."
                        end
                        ok, err = M.cake_options(configured, option.label, option.direction, option.rate)
                        if not ok then return nil, err end
                end
        end

        local script = values.script or ""
        if script ~= "" then
                ok, err = text(script, "SQM script", 64, true)
                if not ok then return nil, err end
                if not script:match("^[A-Za-z0-9_.%-]+%.qos$") then
                        return nil, "SQM script must be a plain installed .qos filename."
                end
                if type(known_scripts) ~= "table" or not known_scripts[script] then
                        return nil, "SQM script must exist in /usr/lib/sqm."
                end
        elseif values.enabled == "1" then
                return nil, "Enabled SQM queues require an installed .qos script."
        end

        local linklayer = values.linklayer or "none"
        if not linklayers[linklayer] then return nil, "Link layer must be none, ethernet or atm." end
        if values.overhead ~= nil and values.overhead ~= "" then
                local raw = tostring(values.overhead)
                local overhead = tonumber(raw)
                if not raw:match("^%-?%d+$") or not overhead or overhead < -1500 or overhead > 256 then
                        return nil, "Per-packet overhead must be a whole number from -1500 to 256 bytes."
                end
        end
        if values.tcMTU ~= nil and values.tcMTU ~= "" then
                local mtu
                mtu, err = integer(values.tcMTU, "tcMTU", 576, 9216, false)
                if not mtu then return nil, err end
        end
        for _, key in ipairs({ "ingress_ecn", "egress_ecn" }) do
                local mode = values[key] or ""
                if mode ~= "" and not ecn_modes[mode] then return nil, key .. " must be ECN or NOECN." end
        end
        if values.verbosity ~= nil and values.verbosity ~= "" then
                local verbosity
                verbosity, err = integer(values.verbosity, "SQM verbosity", 0, 8, false)
                if not verbosity then return nil, err end
        end
        return true
end

function M.unique_enabled_interfaces(queues)
        if type(queues) ~= "table" then return nil, "SQM queue collection is missing." end
        local seen = {}
        for _, queue in ipairs(queues) do
                if type(queue) == "table" and queue.enabled == "1" then
                        local interface = queue.interface or ""
                        if interface ~= "" then
                                if seen[interface] then
                                        return nil, "Only one enabled SQM queue may shape a given interface: " .. interface .. "."
                                end
                                seen[interface] = true
                        end
                end
        end
        return true
end


local function list_values(value)
        if type(value) == "string" then return { value } end
        return type(value) == "table" and value or {}
end

local function group_matches(groups, group_id, interface)
        if type(groups) ~= "table" or type(groups[group_id]) ~= "table" then
                return false, false
        end
        local group = groups[group_id]
        for _, member in pairs(group.members or group) do
                if member == interface then return true, false end
        end
        -- Logical network names are not assumed to equal Linux ifnames.
        -- Report a possible match until netifd's runtime l3_device is resolved.
        if #list_values(group.networks) > 0 then return true, true end
        return false, false
end

local function valid_dscp_policy(policy)
        if type(policy) ~= "table" or policy.enabled ~= "1" or policy.action ~= "set_dscp"
                or policy.chain == "input" then return false end
        local value = tonumber(policy.value)
        return value ~= nil and value == math.floor(value) and value >= 0 and value <= 63
end

local cake_diffserv_modes = {
        besteffort = true, precedence = true,
        diffserv3 = true, diffserv4 = true, diffserv8 = true
}

-- sqm-scripts appends iqdisc_opts/eqdisc_opts after script defaults.
-- CAKE uses the last mutually exclusive Diffserv preset in that argument list.
-- This parser never evaluates shell syntax or treats unknown tokens as options.
local function last_diffserv_mode(options, fallback)
        local mode = fallback
        if type(options) == "string" then
                for token in options:gmatch("%S+") do
                        if cake_diffserv_modes[token] then mode = token end
                end
        end
        return mode or "script_defined"
end

local function last_cake_flag(options, positive, negative, fallback)
        local enabled = fallback
        if type(options) == "string" then
                for token in options:gmatch("%S+") do
                        if token == positive then enabled = true
                        elseif token == negative then enabled = false end
                end
        end
        return enabled
end

local function cake_script_default(script, ingress, squash_ingress)
        if script == "piece_of_cake.qos" then return "besteffort" end
        if script == "layer_cake.qos" then
                if ingress and squash_ingress == "1" then return "besteffort" end
                return "diffserv3"
        end
        return nil
end

function M.dscp_sqm_status(queues, policies, groups)
        local report = {}
        if type(queues) ~= "table" or type(policies) ~= "table" then return report end
        for _, queue in ipairs(queues) do
                if type(queue) == "table" and queue.enabled == "1" and queue.qdisc == "cake"
                        and type(queue.interface) == "string" and queue.interface ~= "" then
                        local download = tonumber(queue.download or "0") or 0
                        local upload = tonumber(queue.upload or "0") or 0
                        local matched = 0
                        local possible = 0
                        if upload > 0 then
                                for _, policy in ipairs(policies) do
                                        if valid_dscp_policy(policy) then
                                                local match = true
                                                local has_egress_selector = false
                                                local logical_unresolved = false
                                                if type(policy.oifname) == "string" and policy.oifname ~= "" then
                                                        has_egress_selector = true
                                                        match = match and policy.oifname == queue.interface
                                                end
                                                if type(policy.oif_group) == "string" and policy.oif_group ~= "" then
                                                        has_egress_selector = true
                                                        local group_match, group_unresolved =
                                                                group_matches(groups, policy.oif_group, queue.interface)
                                                        match = match and group_match
                                                        logical_unresolved = group_unresolved
                                                end
                                                if not has_egress_selector then match = true end
                                                if match then
                                                        matched = matched + 1
                                                        if logical_unresolved then possible = possible + 1 end
                                                end
                                        end
                                end
                        end
                        local script = queue.script or ""
                        -- sqm-scripts defaults both ingress squash flags to 1 if absent.
                        local squash_ingress = queue.squash_ingress
                        if squash_ingress == nil or squash_ingress == "" then squash_ingress = "1" end
                        local squash_dscp = queue.squash_dscp
                        if squash_dscp == nil or squash_dscp == "" then squash_dscp = "1" end
                        local ingress_mode = last_diffserv_mode(queue.iqdisc_opts,
                                cake_script_default(script, true, squash_ingress))
                        local egress_mode = last_diffserv_mode(queue.eqdisc_opts,
                                cake_script_default(script, false, squash_ingress))
                        local ingress_wash = last_cake_flag(queue.iqdisc_opts, "wash", "nowash",
                                squash_dscp == "1")
                        local egress_wash = last_cake_flag(queue.eqdisc_opts, "wash", "nowash", false)
                        local ingress_active = download > 0
                        report[#report + 1] = {
                                section = queue.section or "",
                                interface = queue.interface,
                                script = script,
                                script_mode = script == "piece_of_cake.qos" and "besteffort"
                                        or (script == "layer_cake.qos" and "diffserv3" or "script_defined"),
                                ingress_diffserv_mode = ingress_mode,
                                egress_diffserv_mode = egress_mode,
                                matched_egress_dscp_policies = matched,
                                possible_logical_group_matches = possible,
                                ingress_active = ingress_active,
                                ingress_dscp_ignored = ingress_active and ingress_mode == "besteffort",
                                ingress_dscp_washed = ingress_active and ingress_wash == true,
                                egress_dscp_washed = upload > 0 and egress_wash == true,
                                egress_dscp_mode = egress_mode
                        }
                end
        end
        return report
end

local function valid_linux_ifname(value)
        return type(value) == "string" and #value > 0 and #value <= 32
                and value ~= "lo" and value:match("^[A-Za-z0-9_.:%-]+$") ~= nil
end

-- Resolve PCC logical WANs using only the caller's live netifd l3_device data.
-- Never infer a match from a logical network name that resembles an ifname.
function M.pcc_sqm_status(uplinks, runtime_devices, queues, cake_status)
        local report = {}
        if type(uplinks) ~= "table" then return report end
        local cake_by_section = {}
        for _, item in ipairs(type(cake_status) == "table" and cake_status or {}) do
                if type(item) == "table" then cake_by_section[item.section or ""] = item end
        end

        local total_weight = 0
        local valid_weights = true
        local all_queues_matched = true
        local total_upload = 0
        local total_download = 0
        for _, uplink in ipairs(uplinks) do
                if type(uplink) == "table" and uplink.enabled == "1"
                        and type(uplink.network) == "string" and uplink.network ~= "" then
                        local weight = tonumber(uplink.weight or "1")
                        if not weight or weight ~= math.floor(weight) or weight < 1 or weight > 100 then
                                valid_weights = false
                                weight = 0
                        end
                        total_weight = total_weight + weight
                        local device = type(runtime_devices) == "table"
                                and runtime_devices[uplink.network] or nil
                        local row = {
                                section = uplink.section or "",
                                network = uplink.network,
                                weight = uplink.weight or "1",
                                device = valid_linux_ifname(device) and device or nil,
                                match_status = "unresolved",
                                _weight_value = weight
                        }
                        if row.device then
                                row.match_status = "no_queue"
                                for _, queue in ipairs(type(queues) == "table" and queues or {}) do
                                        if type(queue) == "table" and queue.enabled == "1"
                                                and queue.interface == row.device then
                                                row.match_status = queue.qdisc == "cake"
                                                        and "matched_cake" or "matched_other_qdisc"
                                                row.sqm_section = queue.section or ""
                                                row.qdisc = queue.qdisc or ""
                                                row.download = queue.download or "0"
                                                row.upload = queue.upload or "0"
                                                local upload = tonumber(row.upload)
                                                local download = tonumber(row.download)
                                                if not upload or upload < 0 or not download or download < 0 then
                                                        all_queues_matched = false
                                                else
                                                        total_upload = total_upload + upload
                                                        total_download = total_download + download
                                                        row._upload_value = upload
                                                        row._download_value = download
                                                end
                                                local cake = cake_by_section[row.sqm_section]
                                                if cake then
                                                        row.ingress_diffserv_mode = cake.ingress_diffserv_mode
                                                        row.egress_diffserv_mode = cake.egress_diffserv_mode
                                                end
                                                break
                                        end
                                end
                        end
                        if row.match_status == "unresolved" or row.match_status == "no_queue" then
                                all_queues_matched = false
                        end
                        report[#report + 1] = row
                end
        end

        local function percentage(value, total)
                if not total or total <= 0 then return nil end
                return math.floor((value / total * 100) * 10 + 0.5) / 10
        end
        for _, row in ipairs(report) do
                if valid_weights and total_weight > 0 then
                        row.pcc_weight_share_pct = percentage(row._weight_value or 0, total_weight)
                end
                if all_queues_matched then
                        row.sqm_upload_share_pct = percentage(row._upload_value or 0, total_upload)
                        row.sqm_download_share_pct = percentage(row._download_value or 0, total_download)
                        if row.pcc_weight_share_pct and row.sqm_upload_share_pct then
                                row.upload_share_gap_pp = math.floor(
                                        (row.pcc_weight_share_pct - row.sqm_upload_share_pct) * 10 + 0.5) / 10
                        end
                end
                row._weight_value = nil
                row._upload_value = nil
                row._download_value = nil
        end
        return report
end
return M
