local validation = require "stealth_suite.sqm_validate"

local function expect_ok(ok, message)
        if not ok then io.stderr:write("FAIL: ", tostring(message), "\n"); os.exit(1) end
end
local function expect_bad(ok, message)
        if ok then io.stderr:write("FAIL: expected rejection: ", tostring(message), "\n"); os.exit(1) end
end

local interfaces = { eth0 = true, pppoe_wan = true, br_lan = true }
local scripts = { ["piece_of_cake.qos"] = true, ["simple.qos"] = true }

expect_ok(validation.rate("0", "download"), "zero rate disables one direction")
expect_ok(validation.rate("1000000", "upload"), "high rate")
expect_bad(validation.rate("-1", "upload"), "negative rate")
expect_bad(validation.rate("10000001", "download"), "rate over limit")
expect_bad(validation.rate("1; reboot", "download"), "rate injection")
expect_ok(validation.interface("eth0", interfaces), "detected interface")
expect_bad(validation.interface("lo", interfaces), "loopback interface")
expect_bad(validation.interface("eth0;reboot", interfaces), "interface injection")
expect_bad(validation.interface("missing0", interfaces), "unknown interface")

local basic = {
        enabled = "1", interface = "eth0", download = "95000", upload = "18000",
        qdisc = "cake", script = "piece_of_cake.qos", linklayer = "ethernet",
        overhead = "34", tcMTU = "1600", qdisc_advanced = "1",
        squash_dscp = "1", squash_ingress = "1", ingress_ecn = "ECN",
        egress_ecn = "NOECN", debug_logging = "0", verbosity = "5"
}
expect_ok(validation.queue("wan", basic, interfaces, scripts), "valid CAKE queue")

local classified = {}
for key, value in pairs(basic) do classified[key] = value end
classified.eqdisc_opts = "diffserv4 dual-srchost nat no-ack-filter split-gso"
classified.iqdisc_opts = "diffserv4 dual-dsthost nat wash"
expect_ok(validation.queue("wan", classified, interfaces, scripts), "allowlisted CAKE diffserv, host-isolation and shaping options")

local disabled = {
        enabled = "0", interface = "", download = "0", upload = "0",
        qdisc = "fq_codel", script = "", linklayer = "none"
}
expect_ok(validation.queue("@queue[0]", disabled, interfaces, scripts), "disabled anonymous queue")

local copy = {}
for key, value in pairs(basic) do copy[key] = value end
copy.script = "piece_of_cake.qos;reboot"
expect_bad(validation.queue("wan", copy, interfaces, scripts), "script injection")

copy = {}
for key, value in pairs(basic) do copy[key] = value end
copy.script = "missing.qos"
expect_bad(validation.queue("wan", copy, interfaces, scripts), "script must be installed")

copy = {}
for key, value in pairs(basic) do copy[key] = value end
copy.qdisc = "exec"
expect_bad(validation.queue("wan", copy, interfaces, scripts), "unknown qdisc")

copy = {}
for key, value in pairs(basic) do copy[key] = value end
copy.download = "0"
copy.upload = "0"
expect_bad(validation.queue("wan", copy, interfaces, scripts), "both directions disabled")

copy = {}
for key, value in pairs(basic) do copy[key] = value end
copy.enabled = "2"
expect_bad(validation.queue("wan", copy, interfaces, scripts), "boolean range")

copy = {}
for key, value in pairs(basic) do copy[key] = value end
copy.overhead = "9999"
expect_bad(validation.queue("wan", copy, interfaces, scripts), "overhead out of range")

copy = {}
for key, value in pairs(basic) do copy[key] = value end
copy.ingress_ecn = "shell"
expect_bad(validation.queue("wan", copy, interfaces, scripts), "unrecognized ECN setting")

expect_ok(validation.unique_enabled_interfaces({
        { enabled = "1", interface = "eth0" },
        { enabled = "0", interface = "eth0" },
        { enabled = "1", interface = "pppoe_wan" }
}), "different enabled devices")
expect_bad(validation.unique_enabled_interfaces({
        { enabled = "1", interface = "eth0" },
        { enabled = "1", interface = "eth0" }
}), "duplicate enabled device")

local cake_bad = {}
for key, value in pairs(classified) do cake_bad[key] = value end
cake_bad.eqdisc_opts = "diffserv4 diffserv8"
expect_bad(validation.queue("wan", cake_bad, interfaces, scripts), "conflicting CAKE diffserv modes")

cake_bad = {}
for key, value in pairs(classified) do cake_bad[key] = value end
cake_bad.eqdisc_opts = "dual-srchost dual-dsthost"
expect_bad(validation.queue("wan", cake_bad, interfaces, scripts), "conflicting CAKE host-isolation modes")

cake_bad = {}
for key, value in pairs(classified) do cake_bad[key] = value end
cake_bad.iqdisc_opts = "nat nonat"
expect_bad(validation.queue("wan", cake_bad, interfaces, scripts), "conflicting CAKE NAT modes")

cake_bad = {}
for key, value in pairs(classified) do cake_bad[key] = value end
cake_bad.eqdisc_opts = "diffserv4;reboot"
expect_bad(validation.queue("wan", cake_bad, interfaces, scripts), "CAKE option shell-token injection")

cake_bad = {}
for key, value in pairs(classified) do cake_bad[key] = value end
cake_bad.eqdisc_opts = "diffserv4 diffserv4"
expect_bad(validation.queue("wan", cake_bad, interfaces, scripts), "duplicate CAKE option")

print("SQM validation: PASS")
