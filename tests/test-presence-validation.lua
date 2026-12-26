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

expect_ok(validation.match("any") == "any", "any expression")
expect_ok(validation.match("all") == "all", "all expression")
expect_bad(validation.match("none"), "unsupported presence expression")
expect_ok(validation.confidence("wifi") == "wifi", "Wi-Fi confidence")
expect_ok(validation.confidence("observed") == "observed", "observed confidence")
expect_bad(validation.confidence("ping"), "unsupported confidence")
expect_ok(validation.grace_seconds("0") == "0", "zero grace")
expect_ok(validation.grace_seconds("86400") == "86400", "maximum grace")
expect_bad(validation.grace_seconds("-1"), "negative grace")
expect_bad(validation.grace_seconds("86401"), "excessive grace")
expect_ok(validation.time("00:00") == "00:00", "midnight schedule")
expect_ok(validation.time("23:59") == "23:59", "end-of-day schedule")
expect_bad(validation.time("24:00"), "invalid hour")
expect_bad(validation.time("12:60"), "invalid minute")
expect_ok(validation.override("force_present") == "force_present", "manual present override")
expect_bad(validation.override("shell"), "invalid manual override")

print("presence/device-label/anchor validation: PASS")

