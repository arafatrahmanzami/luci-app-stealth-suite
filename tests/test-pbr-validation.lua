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
expect_ok(validation.target("balanced-wan"), "mwan4 strategy")
expect_ok(validation.target("ignore"), "PBR ignore target")
expect_bad(validation.target("wan;reboot"), "unsafe target token")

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
