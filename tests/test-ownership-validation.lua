local validation = require "stealth_suite.ownership_validate"

local function expect_ok(label, callback)
        local ok, err = callback()
        if not ok then error((label or "expected success") .. ": " .. tostring(err), 2) end
end

local function expect_bad(label, callback)
        local ok = callback()
        if ok then error((label or "expected validation failure") .. " unexpectedly passed", 2) end
end

local base = {
        enabled = "1", backend = "custom", owner = "legacy_vpn",
        resource = "fwmark_mask", object_id = "vpn_mark_bits",
        value = "0x0000000f", notes = "Managed by the external VPN service"
}

expect_ok("valid custom mark owner", function() return validation.entry("legacy_vpn", base) end)
expect_ok("valid SQM interface binding", function() return validation.entry("sqm_upload", {
        enabled = "1", backend = "sqm", owner = "sqm-scripts",
        resource = "interface", object_id = "wan_uplink", value = "eth0.2", notes = ""
}) end)
expect_ok("valid route table record", function() return validation.entry("mwan4_table", {
        enabled = "1", backend = "mwan4", owner = "mwan4",
        resource = "routing_table", object_id = "wan_primary", value = "100", notes = ""
}) end)
expect_ok("valid priority record", function() return validation.entry("mwan3_priority", {
        enabled = "1", backend = "mwan3", owner = "mwan3",
        resource = "rule_priority", object_id = "fwmark_rules", value = "2000", notes = ""
}) end)
expect_ok("valid disabled qdisc record", function() return validation.entry("custom_qdisc", {
        enabled = "0", backend = "custom", owner = "vendor_qos",
        resource = "qdisc", object_id = "wan_scheduler", value = "cake", notes = ""
}) end)

expect_bad("unsafe section ID", function() return validation.entry("bad;reboot", base) end)
local copy = {}; for k, v in pairs(base) do copy[k] = v end
copy.backend = "shell"
expect_bad("unsupported backend", function() return validation.entry("unsafe_backend", copy) end)
copy = {}; for k, v in pairs(base) do copy[k] = v end
copy.owner = "vpn;reboot"
expect_bad("unsafe owner name", function() return validation.entry("unsafe_owner", copy) end)
copy = {}; for k, v in pairs(base) do copy[k] = v end
copy.resource = "shell"
expect_bad("unsupported resource", function() return validation.entry("unsafe_resource", copy) end)
copy = {}; for k, v in pairs(base) do copy[k] = v end
copy.value = "0x00000000"
expect_bad("zero mark mask", function() return validation.entry("zero_mask", copy) end)
copy = {}; for k, v in pairs(base) do copy[k] = v end
copy.value = "0x100000000"
expect_bad("mask wider than 32 bits", function() return validation.entry("wide_mask", copy) end)
copy = {}; for k, v in pairs(base) do copy[k] = v end
copy.resource = "routing_table"; copy.value = "0"
expect_bad("zero route table", function() return validation.entry("zero_table", copy) end)
copy = {}; for k, v in pairs(base) do copy[k] = v end
copy.resource = "rule_priority"; copy.value = "4294967296"
expect_bad("priority wider than 32 bits", function() return validation.entry("wide_priority", copy) end)
copy = {}; for k, v in pairs(base) do copy[k] = v end
copy.resource = "interface"; copy.value = "interface-name-too-long"
expect_bad("long Linux interface name", function() return validation.entry("long_interface", copy) end)
copy = {}; for k, v in pairs(base) do copy[k] = v end
copy.notes = "one\ntwo"
expect_bad("multiline notes", function() return validation.entry("multiline_notes", copy) end)

local seen = {}
expect_ok("first unique record", function() return validation.entry("ledger_a", base, seen) end)
expect_bad("duplicate backend/resource/object declaration", function() return validation.entry("ledger_b", base, seen) end)

print("ownership ledger validation: PASS")
