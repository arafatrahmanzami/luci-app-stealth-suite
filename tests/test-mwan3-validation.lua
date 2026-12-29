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
expect_ok(validation.mark_values_overlap("256", "0x100") == true,
        "decimal selector mask overlaps a hexadecimal manager mask")
expect_ok(validation.mark_values_overlap("0x10000", "00ff0000") == true,
        "unprefixed hexadecimal PBR masks compare as hexadecimal")
expect_ok(validation.mark_values_overlap("0x100", "0x200") == false,
        "disjoint selector and manager masks")
expect_bad(validation.mark_values_overlap("0x100", "invalid"),
        "malformed configured selector mask")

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
expect_ok(validation.rule("native_extended", {
        enabled = "1", family = "ipv4", proto = "tcp",
        src_ip = "192.0.2.10, 198.51.100.10",
        dest_ip = "203.0.113.10,203.0.113.11",
        ipset_src = "clients_v4", ipset = "targets_v4",
        fwmark = "0x100", fwmask = "0xFF00",
        use_policy = "balanced", sticky = "1", timeout = "600"
}, policies, networks), "native mwan3 multiple addresses, source/destination sets and mark selectors")
expect_ok(validation.rule("mark_decimal", {
        proto = "all", fwmark = "256", fwmask = "65280", use_policy = "balanced"
}, policies, networks), "decimal fwmark/fwmask selector")
expect_ok(validation.rule("icmp_native", {
        family = "any", proto = "icmp", dest_ip = "203.0.113.1", use_policy = "balanced"
}, policies, networks), "native ICMP-only rule remains valid")
expect_ok(validation.rule("rule_disabled", {
        enabled = "0", dest_ip = "203.0.113.10", use_policy = "balanced"
}, policies, networks), "explicitly disabled native rule")
expect_ok(validation.rule("ipv6_list", {
        family = "ipv6", src_ip = "2001:db8::1, 2001:db8::2",
        dest_ip = "2001:db8:1::1,2001:db8:1::2", use_policy = "balanced"
}, policies, networks), "same-family IPv6 address lists")
expect_bad(validation.rule("bad_list", {
        src_ip = "192.0.2.1,,198.51.100.1", use_policy = "balanced"
}, policies, networks), "empty entry in comma-separated address list")
expect_bad(validation.rule("bad_list", {
        src_ip = "192.0.2.1,2001:db8::1", use_policy = "balanced"
}, policies, networks), "mixed-family comma-separated address list")
expect_bad(validation.rule("bad_list", {
        src_ip = "192.0.2.1,198.51.100.1", dest_ip = "2001:db8::1",
        use_policy = "balanced"
}, policies, networks), "source and destination address lists use different families")
expect_bad(validation.rule("bad_list", {
        enabled = "yes", dest_ip = "203.0.113.1", use_policy = "balanced"
}, policies, networks), "rule enabled flag must be boolean")
expect_bad(validation.rule("mark_pair", {
        fwmark = "0x100", use_policy = "balanced"
}, policies, networks), "fwmark requires fwmask")
expect_bad(validation.rule("mark_pair", {
        fwmask = "0xFF00", use_policy = "balanced"
}, policies, networks), "fwmask requires fwmark")
expect_bad(validation.rule("mark_pair", {
        fwmark = "0x100", fwmask = "not-hex", use_policy = "balanced"
}, policies, networks), "malformed fwmask")
expect_bad(validation.rule("mark_pair", {
        fwmark = "0x100", fwmask = "0x000000000", use_policy = "balanced"
}, policies, networks), "fwmask wider than 32 bits")
expect_bad(validation.rule("mark_pair", {
        fwmark = "0x100", fwmask = "0", use_policy = "balanced"
}, policies, networks), "zero fwmask")
expect_bad(validation.rule("mark_pair", {
        fwmark = "0x101", fwmask = "0xFF00", use_policy = "balanced"
}, policies, networks), "fwmark bits outside fwmask")
expect_bad(validation.rule("bad_set", {
        ipset_src = "source-set;flush", use_policy = "balanced"
}, policies, networks), "invalid source nft set name")
expect_ok(validation.rule("legacy_single", {
        src_ip = "192.0.2.10", dest_ip = "203.0.113.10", use_policy = "balanced"
}, policies, networks, { address_lists = false, extended_rule_selectors = false }),
        "legacy manager retains single-address rule validation")
expect_bad(validation.rule("legacy_list", {
        src_ip = "192.0.2.10,198.51.100.10", use_policy = "balanced"
}, policies, networks, { address_lists = false, extended_rule_selectors = false }),
        "comma-separated list rejected when manager helper is absent")
expect_bad(validation.rule("legacy_mark", {
        fwmark = "0x100", fwmask = "0xFF00", use_policy = "balanced"
}, policies, networks, { address_lists = true, extended_rule_selectors = false }),
        "nft-only mark selector rejected when runtime markers are absent")
expect_bad(validation.rule("legacy_set", {
        ipset_src = "clients", use_policy = "balanced"
}, policies, networks, { address_lists = true, extended_rule_selectors = false }),
        "nft-only source set rejected when runtime markers are absent")

expect_bad(validation.rule("bad_rule", {
        family = "ipv4", proto = "tcp", dest_ip = "203.0.113.1",
        use_policy = "missing"
}, policies, networks), "unknown policy")

print("mwan3 validation: PASS")
