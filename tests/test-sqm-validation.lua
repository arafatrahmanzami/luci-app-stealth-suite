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

local cake_options_copy = {}
for key, value in pairs(basic) do cake_options_copy[key] = value end
cake_options_copy.iqdisc_opts = "dual-dsthost nat diffserv4 wash ack-filter split-gso"
cake_options_copy.eqdisc_opts = "dual-srchost nat diffserv8 nowash ack-filter-aggressive no-split-gso"
expect_ok(validation.queue("wan", cake_options_copy, interfaces, scripts),
        "valid independent ingress/egress CAKE host isolation, Diffserv, wash, ACK and GSO options")
expect_ok(validation.cake_options("dual-srchost nat diffserv4", "CAKE options", "egress", 18000),
        "valid dual-srchost NAT-aware CAKE classification")
expect_ok(validation.cake_options("autorate-ingress", "CAKE ingress options", "ingress", 95000),
        "autorate-ingress on active download queue")
expect_bad(validation.cake_options("fwmark 0x20", "CAKE options", "egress", 18000),
        "CAKE fwmark is excluded from Suite option editor")
expect_bad(validation.cake_options("dual-srchost;reboot", "CAKE options", "egress", 18000),
        "CAKE shell injection")
expect_bad(validation.cake_options("unknown-option", "CAKE options", "egress", 18000),
        "unsupported CAKE token")
expect_bad(validation.cake_options("diffserv3 diffserv8", "CAKE options", "egress", 18000),
        "conflicting Diffserv presets")
expect_bad(validation.cake_options("dual-srchost dual-dsthost", "CAKE options", "egress", 18000),
        "conflicting host-isolation modes")
expect_bad(validation.cake_options("nat nonat", "CAKE options", "egress", 18000),
        "conflicting NAT-awareness flags")
expect_bad(validation.cake_options("wash nowash", "CAKE options", "ingress", 95000),
        "conflicting wash options")
expect_bad(validation.cake_options("ack-filter ack-filter-aggressive", "CAKE options", "egress", 18000),
        "conflicting ACK-filter modes")
expect_bad(validation.cake_options("split-gso no-split-gso", "CAKE options", "egress", 18000),
        "conflicting GSO modes")
expect_bad(validation.cake_options("autorate-ingress", "CAKE egress options", "egress", 18000),
        "autorate-ingress is ingress only")
expect_bad(validation.cake_options("autorate-ingress", "CAKE ingress options", "ingress", 0),
        "autorate-ingress requires active download shaping")
expect_bad(validation.cake_options("dual-srchost nat diffserv3 wash ack-filter split-gso autorate-ingress besteffort",
        "CAKE ingress options", "ingress", 95000),
        "CAKE token count bound")
local non_cake_options = {}
for key, value in pairs(basic) do non_cake_options[key] = value end
non_cake_options.qdisc = "fq_codel"
non_cake_options.eqdisc_opts = "dual-srchost nat"
expect_bad(validation.queue("wan", non_cake_options, interfaces, scripts),
        "CAKE-only options rejected for non-CAKE qdisc")
local legacy_sqm_options = {}
for key, value in pairs(basic) do legacy_sqm_options[key] = value end
legacy_sqm_options.qdisc_advanced = "0"
legacy_sqm_options.iqdisc_opts = "legacy-custom-option 123"
expect_ok(validation.queue("wan", legacy_sqm_options, interfaces, scripts),
        "existing out-of-band SQM advanced options remain untouched when editor is disabled")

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


local dscp_queues = {
        { section = "wan_cake", enabled = "1", interface = "eth0", qdisc = "cake",
          script = "piece_of_cake.qos", download = "50000", upload = "12000",
          squash_dscp = "1", squash_ingress = "1" },
        { section = "wan_layer", enabled = "1", interface = "pppoe_wan", qdisc = "cake",
          script = "layer_cake.qos", download = "50000", upload = "12000",
          squash_dscp = "0", squash_ingress = "0" },
        { section = "wan_fq", enabled = "1", interface = "eth1", qdisc = "fq_codel",
          script = "simple.qos", download = "50000", upload = "12000" },
        { section = "wan_upload_only", enabled = "1", interface = "eth2", qdisc = "cake",
          script = "layer_cake.qos", download = "0", upload = "10000",
          squash_dscp = "1", squash_ingress = "1" }
}
local dscp_policies = {
        { section = "voip", name = "VoIP", enabled = "1", action = "set_dscp", chain = "postrouting", family = "ipv4", oifname = "eth0", value = "46" },
        { section = "bulk", name = "Bulk", enabled = "1", action = "set_dscp", chain = "forward", family = "ipv6", oif_group = "wan_group", value = "8" },
        { section = "inactive", name = "Inactive", enabled = "0", action = "set_dscp", chain = "postrouting", oifname = "eth0", value = "10" },
        { section = "mss", name = "MSS", enabled = "1", action = "clamp_mss", chain = "postrouting", oifname = "eth0", value = "1360" },
        { section = "local", name = "Router input only", enabled = "1", action = "set_dscp", chain = "input", value = "24" }
}
local dscp_groups = { wan_group = { members = { "pppoe_wan" }, networks = {} } }
local dscp_status = validation.dscp_sqm_status(dscp_queues, dscp_policies, dscp_groups)
expect_ok(#dscp_status == 3, "DSCP/SQM report includes enabled CAKE queues only")
expect_ok(dscp_status[1].interface == "eth0" and dscp_status[1].matched_egress_dscp_policies == 1,
        "direct egress DSCP policy is associated with the upload CAKE path")
expect_ok(dscp_status[1].script_mode == "besteffort" and dscp_status[1].egress_dscp_mode == "besteffort"
        and dscp_status[1].ingress_diffserv_mode == "besteffort",
        "piece_of_cake defaults to best-effort in both directions")
expect_ok(dscp_status[1].ingress_dscp_ignored == true,
        "piece_of_cake uses best-effort ingress classification")
expect_ok(dscp_status[1].ingress_dscp_washed == true,
        "squash_dscp is reported as ingress CAKE wash")
expect_ok(dscp_status[2].interface == "pppoe_wan" and dscp_status[2].matched_egress_dscp_policies == 1,
        "static interface-group egress DSCP policy is associated with the CAKE queue")
expect_ok(dscp_status[2].ingress_diffserv_mode == "diffserv3"
        and dscp_status[2].egress_diffserv_mode == "diffserv3",
        "layer_cake defaults to diffserv3 when ingress ignore is disabled")
expect_ok(dscp_status[2].ingress_dscp_ignored == false and dscp_status[2].ingress_dscp_washed == false,
        "layer_cake ingress preserves configured DSCP behavior when squash flags are disabled")
expect_ok(dscp_status[3].matched_egress_dscp_policies == 0,
        "upload-only queue has no false inbound/outbound association")
expect_ok(dscp_status[3].ingress_active == false and dscp_status[3].ingress_dscp_washed == false,
        "zero download rate disables ingress wash reporting")

local logical_status = validation.dscp_sqm_status({
        { enabled = "1", interface = "eth9", qdisc = "cake", script = "layer_cake.qos",
          download = "20000", upload = "5000", squash_dscp = "0", squash_ingress = "0" }
}, {
        { enabled = "1", action = "set_dscp", chain = "postrouting", oif_group = "logical_wan", value = "46" }
}, {
        logical_wan = { members = {}, networks = { "wan" } }
})
expect_ok(#logical_status == 1 and logical_status[1].possible_logical_group_matches == 1,
        "logical-network membership is surfaced as a possible match, not a resolved device match")

local unrelated = validation.dscp_sqm_status({
        { enabled = "1", interface = "eth0", qdisc = "cake", script = "layer_cake.qos",
          download = "0", upload = "10000", squash_dscp = "0", squash_ingress = "0" }
}, {
        { enabled = "1", action = "set_dscp", chain = "postrouting", oifname = "other0", value = "46" }
}, {})
expect_ok(#unrelated == 1 and unrelated[1].matched_egress_dscp_policies == 0,
        "unrelated egress DSCP policy is not associated with this CAKE queue")


local overridden = validation.dscp_sqm_status({
        { section = "wan_override", enabled = "1", interface = "eth0", qdisc = "cake",
          script = "piece_of_cake.qos", download = "10000", upload = "2000",
          squash_dscp = "1", squash_ingress = "1",
          iqdisc_opts = "diffserv4 wash", eqdisc_opts = "diffserv8 nowash" }
}, {}, {})
expect_ok(#overridden == 1
        and overridden[1].ingress_diffserv_mode == "diffserv4"
        and overridden[1].egress_diffserv_mode == "diffserv8",
        "last iqdisc_opts/eqdisc_opts Diffserv token overrides script defaults")
expect_ok(overridden[1].ingress_dscp_washed == true
        and overridden[1].egress_dscp_washed == false,
        "nowash overrides egress wash independently")

local layer_override = validation.dscp_sqm_status({
        { section = "wan_layer_override", enabled = "1", interface = "eth0", qdisc = "cake",
          script = "layer_cake.qos", download = "10000", upload = "2000",
          squash_dscp = "0", squash_ingress = "0",
          iqdisc_opts = "besteffort wash", eqdisc_opts = "diffserv8" }
}, {}, {})
expect_ok(layer_override[1].ingress_diffserv_mode == "besteffort"
        and layer_override[1].egress_diffserv_mode == "diffserv8"
        and layer_override[1].ingress_dscp_washed == true,
        "layer_cake options override ingress and egress independently")

local pcc_map = validation.pcc_sqm_status({
        { section = "wan_a", enabled = "1", network = "wan", weight = "2" },
        { section = "wan_b", enabled = "1", network = "wwan", weight = "1" },
        { section = "wan_off", enabled = "0", network = "lan", weight = "1" }
}, {
        wan = "pppoe-wan",
        wwan = "eth1"
}, {
        { section = "sqm_ppp", enabled = "1", interface = "pppoe-wan",
          qdisc = "cake", download = "50000", upload = "12000" },
        { section = "sqm_lte", enabled = "1", interface = "eth1",
          qdisc = "fq_codel", download = "20000", upload = "5000" }
}, {
        { section = "sqm_ppp", ingress_diffserv_mode = "diffserv4",
          egress_diffserv_mode = "diffserv8" }
})
expect_ok(#pcc_map == 2 and pcc_map[1].match_status == "matched_cake"
        and pcc_map[1].device == "pppoe-wan"
        and pcc_map[1].ingress_diffserv_mode == "diffserv4"
        and pcc_map[1].egress_diffserv_mode == "diffserv8",
        "PCC logical WAN maps to SQM by exact runtime l3_device")
expect_ok(pcc_map[2].match_status == "matched_other_qdisc"
        and pcc_map[2].qdisc == "fq_codel",
        "PCC/SQM mapping reports non-CAKE qdiscs")
expect_ok(math.abs(pcc_map[1].pcc_weight_share_pct - 66.7) < 0.1
        and math.abs(pcc_map[2].pcc_weight_share_pct - 33.3) < 0.1,
        "PCC weight share uses the relative configured 2:1 weights")
expect_ok(math.abs(pcc_map[1].sqm_upload_share_pct - 70.6) < 0.1
        and math.abs(pcc_map[1].sqm_download_share_pct - 71.4) < 0.1,
        "SQM rate shares are calculated independently for upload and download")
local unresolved = validation.pcc_sqm_status({
        { section = "wan_c", enabled = "1", network = "cellular", weight = "1" }
}, {}, {
        { section = "sqm_guess", enabled = "1", interface = "cellular", qdisc = "cake" }
}, {})
expect_ok(#unresolved == 1 and unresolved[1].match_status == "unresolved"
        and unresolved[1].pcc_weight_share_pct == 100
        and unresolved[1].sqm_upload_share_pct == nil,
        "unmatched WAN has a known PCC share but no invented SQM capacity share")
print("SQM validation: PASS")
