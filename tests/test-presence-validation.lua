local validation = require "stealth_suite.presence_validate"

local function expect_ok(value, message)
        if not value then
                io.stderr:write("FAIL: ", tostring(message), "\n")
                os.exit(1)
        end
end

local function expect_bad(value, message)
        if value then
                io.stderr:write("FAIL: expected rejection: ", tostring(message), "\n")
                os.exit(1)
        end
end

expect_ok(validation.mac("AA:BB:CC:DD:EE:FF") == "aa:bb:cc:dd:ee:ff", "MAC normalization")
expect_bad(validation.mac("AA:BB:CC:DD:EE:FG"), "non-hex MAC")
expect_bad(validation.mac("AABBCCDDEEFF"), "unseparated MAC")
expect_bad(validation.mac("aa:bb:cc:dd:ee:ff\n"), "control character in MAC")
expect_ok(validation.label("Family tablet") == "Family tablet", "ordinary device label")
expect_bad(validation.label("   "), "blank device label")
expect_bad(validation.label("label\nnext"), "multi-line label")
expect_bad(validation.label(string.rep("x", 65)), "overlong label")
expect_ok(validation.section_id("family_tablet"), "valid label section")
expect_bad(validation.section_id("bad-name"), "hyphen section rejected")
expect_ok(validation.device_label("family_tablet", {
        mac = "AA:BB:CC:DD:EE:FF", label = "Family tablet"
}).mac == "aa:bb:cc:dd:ee:ff", "validated device label")
expect_ok(validation.unique_macs({
        "AA:BB:CC:DD:EE:01", "aa:bb:cc:dd:ee:02"
}), "unique MAC addresses")
expect_bad(validation.unique_macs({
        "AA:BB:CC:DD:EE:01", "aa:bb:cc:dd:ee:01"
}), "duplicate MAC after case normalization")

print("presence/device-label validation: PASS")
