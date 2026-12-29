local validation = require "stealth_suite.mwan4_validate"

local function expect_ok(ok, message)
        if not ok then io.stderr:write("FAIL: ", tostring(message), "\n"); os.exit(1) end
end
local function expect_bad(ok, message)
        if ok then io.stderr:write("FAIL: expected rejection: ", tostring(message), "\n"); os.exit(1) end
end

expect_ok(validation.mask("0x3F00"), "valid mwan4 mask")
expect_ok(validation.mask("00ff0000"), "valid PBR-like mask")
expect_bad(validation.mask("0x000000000"), "mask wider than 32 bits")
expect_bad(validation.mask("0x00000000"), "zero mask")
expect_ok(validation.masks_overlap("00ff0000", "0x3F00") == false, "PBR and default mwan mask disjoint")
expect_ok(validation.masks_overlap("0x00003F00", "0x3F00") == true, "overlapping masks")
expect_bad(validation.masks_overlap("not-hex", "0x3F00"), "invalid mask comparison")

local interfaces = { wan = true, wanb = true }
local routes = { wan_m1_w3 = true, wanb_m1_w2 = true }
local strategies = { balanced = true }
local network = { lan = true }
local logical_interfaces = { wan = true, wanb = true, lte = true }

expect_ok(validation.interface("wan", {
        enabled = "1", family = { "ipv4" }, track_ip = { "1.1.1.1", "1.0.0.1" },
        reliability = "2", track_method = "ping", count = "1", timeout = "4",
        interval = "10", down = "5", up = "5"
}, logical_interfaces), "valid tracked interface maps to detected logical network")
expect_ok(validation.interface("wan", {
        enabled = "0", track_ip = {}, flush_conntrack = { "ifup", "ifdown" }
}, logical_interfaces), "both native conntrack flush events")
expect_bad(validation.interface("wan", {
        enabled = "0", track_ip = {}, flush_conntrack = { "always" }
}, logical_interfaces), "obsolete mwan3 flush_conntrack value rejected")
expect_bad(validation.interface("unknown_wan", {
        enabled = "0", track_ip = {}
}, logical_interfaces), "mwan4 interface must map to a configured logical network")
expect_bad(validation.interface("wan", {
        enabled = "1", family = { "ipv4" }, track_ip = {}, reliability = "1"
}), "enabled interface requires tracking targets")
expect_bad(validation.interface("wan", {
        enabled = "1", family = { "ipv4" }, track_ip = { "1.1.1.1" }, reliability = "2"
}), "reliability cannot exceed target count")
expect_ok(validation.interface("disabled_wan", {
        enabled = "0", track_ip = {}, reliability = "2", track_method = "ping"
}), "disabled interface can retain tracking defaults")

expect_ok(validation.interface("wan", {
        enabled = "1", family = { "ipv4" }, track_ip = { "1.1.1.1", "probe.example.net" },
        track_method = "ping"
}, logical_interfaces), "IPv4 numeric and hostname tracking targets")
expect_ok(validation.interface("wan", {
        enabled = "1", family = { "ipv6" }, track_ip = { "2001:db8::1" },
        track_method = "ping"
}, logical_interfaces), "IPv6 tracking target")
expect_ok(validation.interface("wan", {
        enabled = "1", family = { "ipv6" }, track_ip = { "::ffff:192.0.2.1" },
        track_method = "ping"
}, logical_interfaces), "IPv4-embedded IPv6 tracking target")
expect_ok(validation.interface("wan", {
        enabled = "1", family = { "ipv4", "ipv6" },
        track_ip = { "192.0.2.1", "2001:db8::1" }, track_method = "ping"
}, logical_interfaces), "dual-stack tracking targets")
expect_bad(validation.interface("wan", {
        enabled = "1", family = { "ipv6" }, track_ip = { "192.0.2.1" },
        track_method = "ping"
}, logical_interfaces), "IPv4 target rejected on IPv6-only interface")
expect_bad(validation.interface("wan", {
        enabled = "1", family = { "ipv4" }, track_ip = { "2001:db8::1" },
        track_method = "ping"
}, logical_interfaces), "IPv6 target rejected on IPv4-only interface")
expect_bad(validation.interface("wan", {
        enabled = "1", family = { "ipv4" }, track_ip = { "999.999.999.999" },
        track_method = "ping"
}, logical_interfaces), "malformed numeric IPv4 target")
expect_bad(validation.interface("wan", {
        enabled = "1", family = { "ipv4" }, track_ip = { "192..0.2.1" },
        track_method = "ping"
}, logical_interfaces), "empty IPv4 octet in numeric tracking target")
expect_bad(validation.interface("wan", {
        enabled = "1", family = { "ipv4" }, track_ip = { ".192.0.2.1" },
        track_method = "ping"
}, logical_interfaces), "leading empty IPv4 octet in numeric tracking target")
expect_bad(validation.interface("wan", {
        enabled = "1", family = { "ipv4" }, track_ip = { "192.0.2.1." },
        track_method = "ping"
}, logical_interfaces), "trailing empty IPv4 octet in numeric tracking target")
expect_bad(validation.interface("wan", {
        enabled = "1", family = { "ipv6" }, track_ip = { "2001:::1" },
        track_method = "ping"
}, logical_interfaces), "malformed numeric IPv6 target")
expect_bad(validation.interface("wan", {
        enabled = "1", family = { "ipv6" }, track_ip = { "::ffff:192..0.2.1" },
        track_method = "ping"
}, logical_interfaces), "malformed embedded IPv4 tail rejected in IPv6 tracking target")
expect_bad(validation.interface("wan", {
        enabled = "1", family = { "ipv4" }, track_ip = { "probe..example.net" },
        track_method = "ping"
}, logical_interfaces), "malformed DNS tracking hostname")
expect_bad(validation.interface("wan", {
        enabled = "1", family = { "ipv6" }, track_ip = { ":1::" },
        track_method = "ping"
}, logical_interfaces), "IPv6 target with stray leading colon")
expect_bad(validation.interface("wan", {
        enabled = "1", family = { "ipv6" }, track_ip = { "::1:" },
        track_method = "ping"
}, logical_interfaces), "IPv6 target with stray trailing colon")
expect_bad(validation.interface("wan", {
        enabled = "1", family = { "ipv4" }, track_ip = { "192.0.2.1/24" },
        track_method = "ping"
}, logical_interfaces), "CIDR prefix rejected as IPv4 tracking target")
expect_bad(validation.interface("wan", {
        enabled = "1", family = { "ipv6" }, track_ip = { "2001:db8::1/64" },
        track_method = "ping"
}, logical_interfaces), "CIDR prefix rejected as IPv6 tracking target")
expect_bad(validation.interface("wan", {
        enabled = "1", family = { "ipv4" }, track_ip = { "probe.example.net.." },
        track_method = "ping"
}, logical_interfaces), "multiple trailing dots rejected in DNS hostname")
expect_ok(validation.interface("wan", {
        enabled = "1", family = { "ipv4" }, track_ip = { "probe.example.net." },
        track_method = "ping"
}, logical_interfaces), "single DNS absolute-name trailing dot accepted")

expect_bad(validation.interface("wan", {
        enabled = "0", track_ip = { "1.1.1.1" }, track_method = "shell;exec"
}), "unsupported tracking method")

expect_ok(validation.route("wan_m1_w3", { interface = "wan", metric = "1", weight = "3" }, interfaces), "valid route")
expect_bad(validation.route("route", { interface = "missing", metric = "1", weight = "3" }, interfaces), "unknown interface")
expect_bad(validation.route("route", { interface = "wan", metric = "257", weight = "3" }, interfaces), "metric out of range")
expect_bad(validation.route("route", { interface = "wan", metric = "1", weight = "0" }, interfaces), "zero route weight")

expect_ok(validation.strategy("balanced", {
        last_resort = "unreachable", use_route = { "wan_m1_w3", "wanb_m1_w2" }
}, routes), "valid weighted strategy")
expect_bad(validation.strategy("strategy", {
        last_resort = "exec", use_route = { "wan_m1_w3" }
}, routes), "invalid last resort")
expect_bad(validation.strategy("strategy", { use_route = { "missing_route" } }, routes), "unknown route")
expect_bad(validation.strategy("strategy", { use_route = {} }, routes), "empty strategy")

expect_ok(validation.rule("https", {
        family = { "ipv4" }, proto = "tcp", dest_ip = "203.0.113.0/24", dest_port = "443",
        src_iface = "lan", use_strategy = "balanced", sticky = "1", timeout = "600", logging = "0"
}, strategies, network), "valid sticky traffic rule")
expect_ok(validation.rule("default_rule_v6", {
        family = { "ipv6" }, dest_ip = "::/0", use_strategy = "balanced"
}, strategies, network), "valid IPv6 default rule")
expect_ok(validation.rule("default_rule_v4", {
        family = { "ipv4" }, dest_ip = "0.0.0.0/0", use_strategy = "balanced"
}, strategies, network), "plain IPv4 parsing")
expect_ok(validation.rule("ipv6_host", {
        family = { "ipv6" }, dest_ip = "2001:db8::1", use_strategy = "balanced"
}, strategies, network), "plain IPv6 parsing")
expect_bad(validation.rule("mixed_family", {
        src_ip = "192.0.2.1", dest_ip = "2001:db8::1", use_strategy = "balanced"
}, strategies, network), "mixed IPv4 source and IPv6 destination cannot be rendered")
expect_bad(validation.rule("mixed_family", {
        src_ip = "2001:db8::1", dest_ip = "192.0.2.1", use_strategy = "balanced"
}, strategies, network), "mixed IPv6 source and IPv4 destination cannot be rendered")
expect_ok(validation.rule("v6_embed_v4", {
        family = { "ipv6" }, dest_ip = "::ffff:192.0.2.1/128", use_strategy = "balanced"
}, strategies, network), "IPv4-embedded IPv6 CIDR traffic selector")
expect_bad(validation.rule("rule", {
        family = { "ipv4" }, dest_ip = "2001:db8::/32", use_strategy = "balanced"
}, strategies, network), "family mismatch")
expect_bad(validation.rule("rule", {
        family = { "ipv4" }, proto = "all", dest_port = "443", use_strategy = "balanced"
}, strategies, network), "port requires TCP or UDP")
expect_bad(validation.rule("rule", {
        family = { "ipv4" }, dest_ip = "203.0.113.1/", use_strategy = "balanced"
}, strategies, network), "empty prefix")
expect_bad(validation.rule("rule", {
        family = { "ipv4" }, dest_ip = "192..0.2.1/24", use_strategy = "balanced"
}, strategies, network), "empty IPv4 octet in CIDR traffic selector")
expect_bad(validation.rule("rule", {
        family = { "ipv6" }, dest_ip = "::ffff:192..0.2.1/128", use_strategy = "balanced"
}, strategies, network), "malformed embedded IPv4 tail rejected in IPv6 CIDR selector")
expect_bad(validation.rule("rule", {
        family = { "ipv4" }, src_iface = "missing", dest_ip = "203.0.113.1", use_strategy = "balanced"
}, strategies, network), "unknown source interface")
expect_bad(validation.rule("rule", {
        dest_ip = "203.0.113.1", use_strategy = "missing"
}, strategies, network), "unknown strategy")
expect_bad(validation.rule("rule_identifier_too_long", {
        dest_ip = "203.0.113.1", use_strategy = "balanced"
}, strategies, network), "rule ID length")
expect_bad(validation.rule("rule", {
        dest_ip = "203.0.113.1; flush ruleset", use_strategy = "balanced"
}, strategies, network), "nft injection in address")
expect_bad(validation.rule("mwan3_only", {
        dest_ip = "203.0.113.1", ipset_src = "clients", use_strategy = "balanced"
}, strategies, network), "mwan4 rejects mwan3-only source nft set")
expect_bad(validation.rule("mwan3_only", {
        dest_ip = "203.0.113.1", fwmark = "0x100", fwmask = "0xFF00",
        use_strategy = "balanced"
}, strategies, network), "mwan4 rejects external fwmark selectors")
expect_bad(validation.rule("comma_list", {
        dest_ip = "203.0.113.1,198.51.100.1", use_strategy = "balanced"
}, strategies, network), "mwan4 retains single-address selector syntax")

print("mwan4 validation: PASS")
