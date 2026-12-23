#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
PAGE="$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/luci/model/cbi/stealth-suite/firewall.lua"
grep -q 'nat_proto:value("tcp_udp", translate("TCP + UDP"))' "$PAGE"
grep -q 'Input device (DNAT / redirect)' "$PAGE"
printf 'firewall NAT TCP+UDP LuCI selector: PASS\n'
grep -q 'nat_proto.description = translate("For redirect rules choose TCP, UDP or TCP + UDP.' "$PAGE"
