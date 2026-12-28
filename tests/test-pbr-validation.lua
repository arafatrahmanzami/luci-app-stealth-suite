local validation = require "stealth_suite.pbr_validate"

local function expect_ok(ok, message)
        if not ok then
                io.stderr:write("FAIL: ", tostring(message), "\n")
                os.exit(1)
        end
end

local function expect_bad(ok, message)
        if ok then
                io.stderr:write("FAIL: expected rejection: ", tostring(message), "\n")
                os.exit(1)
        end
end

expect_ok(validation.name("Games console"), "valid policy name")
expect_bad(validation.name(""), "empty policy name")
expect_bad(validation.name("bad\nname"), "newline in policy name")
expect_ok(validation.target("wan_2"), "logical interface")
expect_ok(validation.target("mwan4_strategy_balanced"), "mwan4 strategy pseudo-target syntax")
expect_ok(validation.target("ignore"), "PBR ignore target")
expect_bad(validation.target("wan;reboot"), "unsafe target token")
expect_ok(validation.logical_target("wan2"), "logical interface target")
expect_bad(validation.logical_target("mwan4_strategy_balanced"), "strategy target is not a logical interface-list member")

expect_ok(validation.version_at_least("1.2.4-r4", "1.2.4"), "PBR 1.2.4 package release")
expect_ok(validation.version_at_least("1.2.4", "1.2.4"), "PBR upstream version without package release")
expect_ok(validation.version_at_least("1.2.10-r1", "1.2.4"), "numeric patch comparison")
expect_ok(validation.version_at_least("1.10.0-r1", "1.2.4"), "numeric minor comparison")
expect_ok(validation.version_at_least("2.0.0-r1", "1.2.4"), "numeric major comparison")
expect_bad(validation.version_at_least("1.2.3-r99", "1.2.4"), "older PBR release")
expect_bad(validation.version_at_least("1.2.4-rc1", "1.2.4"), "PBR prerelease")
expect_bad(validation.version_at_least("dev-test", "1.2.4"), "unknown PBR development version")
expect_bad(validation.version_at_least("1.2.4-r4\n", "1.2.4"), "malformed PBR version")
expect_bad(validation.version_at_least("1.2.4-r4", "not-a-version"), "malformed minimum version")
local installed_pbr_pkg = "const pkg = { name: 'pbr', version: '1.2.4-r4', compat: '38' }"
expect_ok(validation.extract_installed_version(installed_pbr_pkg) == "1.2.4-r4",
        "installed PBR pkg.uc extracts Makefile-substituted version")
local installed_pbr_double = 'const pkg = { version: "1.2.10-r1" }'
expect_ok(validation.extract_installed_version(installed_pbr_double) == "1.2.10-r1",
        "installed PBR pkg.uc accepts double-quoted version")
expect_bad(validation.version_at_least(validation.extract_installed_version(
        "const pkg = { version: 'dev-test' }"), "1.2.4"),
        "unexpanded PBR source version fails closed")
expect_bad(validation.extract_installed_version("const pkg = { compat: '38' }"),
        "missing installed PBR version fails closed")
expect_ok(validation.mwan4_strategy_target("wan", "1.0.0-r1", false, false, true, {}),
        "ordinary logical WAN target remains available")
expect_ok(validation.mwan4_strategy_target("mwan4_strategy_balanced", "1.2.4-r4",
        true, true, false, { balanced = true }), "supported configured mwan4 strategy")
expect_bad(validation.mwan4_strategy_target("mwan4_strategy_balanced", "1.2.3-r99",
        true, true, false, { balanced = true }), "PBR version below stable support")
expect_bad(validation.mwan4_strategy_target("mwan4_strategy_balanced", "unknown",
        true, true, false, { balanced = true }), "unknown PBR version fails closed")
expect_bad(validation.mwan4_strategy_target("mwan4_strategy_balanced", "1.2.4-r4",
        false, true, false, { balanced = true }), "missing mwan4 config")
expect_bad(validation.mwan4_strategy_target("mwan4_strategy_balanced", "1.2.4-r4",
        true, false, false, { balanced = true }), "missing mwan4 service")
expect_bad(validation.mwan4_strategy_target("mwan4_strategy_balanced", "1.2.4-r4",
        true, true, true, { balanced = true }), "mwan3/mwan4 manager conflict")
expect_bad(validation.mwan4_strategy_target("mwan4_strategy_missing", "1.2.4-r4",
        true, true, false, { balanced = true }), "strategy name not configured")
expect_bad(validation.mwan4_strategy_target("mwan4_strategy_", "1.2.4-r4",
        true, true, false, { balanced = true }), "empty strategy target")
local long_strategy = string.rep("s", 32)
expect_ok(validation.mwan4_strategy_target("mwan4_strategy_" .. long_strategy,
        "1.2.4-r4", true, true, false, { [long_strategy] = true }),
        "full UCI section-name length in mwan4 pseudo-target")
expect_ok(validation.policy({
        name = "Long strategy policy",
        interface = "mwan4_strategy_" .. long_strategy,
        dest_addr = "game.example",
        chain = "forward"
}), "full UCI section-name length through PBR traffic-policy validation")


expect_ok(validation.address_list("192.0.2.1 2001:db8::/32 example.net AA:BB:CC:DD:EE:FF"), "address list")
expect_bad(validation.address_list("example.net\nother.example"), "multiline address list")
expect_ok(validation.port_list("80 443 8000-8100 !8080"), "port list with exclusion")
expect_bad(validation.port_list("65536"), "port out of range")
expect_bad(validation.port_list("9000-8000"), "reversed range")
expect_bad(validation.port_list("!"), "empty exclusion")
expect_bad(validation.port_list("1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16"), "more than 15 entries")

expect_ok(validation.policy({
        name = "Game console",
        interface = "wan",
        dest_addr = "game.example",
        dest_port = "443 5000-5100",
        proto = "udp",
        chain = "forward"
}), "valid traffic policy")
expect_bad(validation.policy({
        name = "Empty match",
        interface = "wan"
}), "traffic policy requires at least one match selector")
expect_ok(validation.policy({
        name = "All protocols",
        interface = "wan",
        dest_addr = "example.net",
        proto = ""
}), "empty selector means all protocols")
expect_ok(validation.policy({
        name = "TCP and UDP",
        interface = "wan",
        dest_port = "443",
        proto = "tcp udp"
}), "combined TCP and UDP selector")
expect_bad(validation.policy({
        name = "Bad chain",
        interface = "wan",
        chain = "postrouting"
}), "unsupported policy chain")
expect_bad(validation.policy({
        name = "Protocol without port",
        interface = "wan",
        proto = "udp"
}), "protocol without a port selector")
expect_bad(validation.policy({
        name = "Invalid protocol",
        interface = "wan",
        dest_port = "443",
        proto = "auto"
}), "non-upstream automatic protocol token")
expect_bad(validation.policy({
        name = "Invalid protocol",
        interface = "wan",
        dest_port = "443",
        proto = "icmp"
}), "unsupported port protocol")

expect_ok(validation.dns_policy({
        name = "Guest DNS",
        src_addr = "192.0.2.0/24",
        dest_dns = "1.1.1.1",
        dest_dns_port = "5353"
}), "valid DNS policy")
expect_bad(validation.dns_policy({
        name = "Missing source",
        dest_dns = "1.1.1.1"
}), "DNS policy requires source")
expect_bad(validation.dns_policy({
        name = "Bad DNS port",
        src_addr = "192.0.2.1",
        dest_dns = "1.1.1.1",
        dest_dns_port = "70000"
}), "DNS port out of range")

print("PBR validation: PASS")
