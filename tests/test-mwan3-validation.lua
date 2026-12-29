local validation = require "stealth_suite.mwan3_validate"

local function expect_ok(ok, message)
        if not ok then io.stderr:write("FAIL: ", tostring(message), "\n"); os.exit(1) end
end
local function expect_bad(ok, message)
        if ok then io.stderr:write("FAIL: expected rejection: ", tostring(message), "\n"); os.exit(1) end
end

expect_ok(validation.mask("0x3F00"), "valid mwan3 mark mask")
expect_ok(validation.masks_overlap("0x3F00", "00ff0000") == false, "disjoint PBR and mwan3 masks")
expect_ok(validation.masks_overlap("0x3F00", "00003F00") == true, "overlapping masks")
expect_bad(validation.mask("0x00000000"), "zero mark mask")

local interfaces = { wan = true, wanb = true }
local members = { wan_m1_w3 = true, wanb_m1_w2 = true }
local policies = { balanced = true }
local networks = { lan = true }

expect_ok(validation.interface("wan", {
        enabled = "1", family = "ipv4", flush_conntrack = { "ifup", "ifdown" },
        track_ip = { "1.1.1.1", "1.0.0.1" }, reliability = "2",
        track_method = "ping", count = "1", timeout = "4", interval = "10",
        down = "5", up = "5", failure_interval = "5", keep_failure_interval = "1",
        recovery_interval = "5", size = "56", max_ttl = "60", httping_ssl = "0",
        check_quality = "1", failure_latency = "1000", recovery_latency = "500",
        failure_loss = "40", recovery_loss = "10"
}), "valid monitored interface with native health controls")

expect_bad(validation.interface("wan_interface_name_too_long", {
        enabled = "0", family = "ipv4", track_ip = {}
}), "interface section ID length")

expect_bad(validation.interface("wan", {
        enabled = "1", family = "ipv4", track_ip = {}, reliability = "1"
}), "enabled interface requires tracking targets")
expect_bad(validation.interface("wan", {
        enabled = "0", family = "ipv4", track_ip = {}, flush_conntrack = { "always" }
}), "legacy always event is rejected")
expect_bad(validation.interface("wan", {
        enabled = "0", family = "ipv4", track_ip = {}, flush_conntrack = { "never" }
}), "legacy never event is rejected")
expect_bad(validation.interface("wan", {
        enabled = "0", family = "ipv4", track_ip = {}, check_quality = "yes"
}), "quality flag must be boolean")

expect_ok(validation.member("wan_m1_w3", {
        interface = "wan", metric = "1", weight = "3"
}, interfaces), "valid weighted member")
expect_bad(validation.member("wan_m1_w3", {
        interface = "missing", metric = "1", weight = "3"
}, interfaces), "member references unknown interface")
expect_bad(validation.member("member_identifier_over15", {
        interface = "wan", metric = "1", weight = "3"
}, interfaces), "member section ID length")

expect_ok(validation.policy("balanced", {
        last_resort = "default", use_member = { "wan_m1_w3", "wanb_m1_w2" }
}, members), "valid weighted policy")
expect_bad(validation.policy("broken", {
        last_resort = "exec", use_member = { "wan_m1_w3" }
}, members), "invalid last resort")
expect_bad(validation.policy("broken", {
        last_resort = "unreachable", use_member = { "missing_member" }
}, members), "unknown member reference")
expect_bad(validation.policy("broken", {
        last_resort = "unreachable", use_member = {}
}, members), "empty policy")

expect_ok(validation.rule("https", {
        family = "ipv4", proto = "tcp", dest_ip = "203.0.113.0/24",
        dest_port = "443", use_policy = "balanced", sticky = "1",
        timeout = "600", logging = "0"
}, policies, networks), "valid TCP traffic rule")

expect_ok(validation.rule("ping_rule", {
        family = "ipv4", proto = "icmp", dest_ip = "203.0.113.1",
        use_policy = "balanced"
}, policies, networks), "valid ICMP traffic rule")

expect_bad(validation.rule("ping_rule", {
        family = "ipv4", proto = "icmp", dest_port = "53",
        dest_ip = "203.0.113.1", use_policy = "balanced"
}, policies, networks), "ICMP cannot use transport ports")

expect_bad(validation.rule("bad_rule", {
        family = "ipv4", proto = "tcp", dest_port = "70000",
        dest_ip = "203.0.113.1", use_policy = "balanced"
}, policies, networks), "port out of range")

expect_bad(validation.rule("bad_rule", {
        family = "ipv4", proto = "tcp", dest_ip = "2001:db8::1",
        use_policy = "balanced"
}, policies, networks), "family mismatch")
expect_bad(validation.rule("mixed_family", {
        family = "any", src_ip = "192.0.2.1", dest_ip = "2001:db8::1",
        use_policy = "balanced"
}, policies, networks), "mwan3 adapter rejects mixed-family endpoints")

expect_bad(validation.rule("bad_rule", {
        family = "ipv4", proto = "tcp", dest_ip = "203.0.113.1",
        use_policy = "missing"
}, policies, networks), "unknown policy")

print("mwan3 validation: PASS")
