#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
PAGE="$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/luci/model/cbi/stealth-suite/firewall.lua"
grep -q 'nat_proto:value("tcp_udp", translate("TCP + UDP"))' "$PAGE"
grep -q 'Input device (DNAT / redirect)' "$PAGE"
printf 'firewall NAT TCP+UDP LuCI selector: PASS\n'
grep -q 'nat_proto.description = translate("For redirect rules choose TCP, UDP or TCP + UDP.' "$PAGE"

grep -q 'fw4 WAN-zone input policy' "$PAGE"
grep -q 'DROP/REJECT can interrupt remote administration' "$PAGE"
grep -q 'wan_zone_operation("apply"' "$PAGE"
grep -q 'stealth-suite wan-zone status' "$PAGE"
printf 'fw4 WAN-zone LuCI editor wiring: PASS\\n'
