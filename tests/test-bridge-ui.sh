#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
PAGE="$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/luci/model/cbi/stealth-suite/bridge.lua"
CONTROL_PAGE="$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/luci/model/cbi/stealth-suite/bridge-control.lua"
CONTROLLER="$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/luci/controller/stealth_suite.lua"
CORE="$ROOT/packages/stealth-suite-core/files/usr/sbin/stealth-suite"
[ -r "$PAGE" ]
grep -F 'bridge_firewall' "$PAGE" >/dev/null
grep -F 'bridge_rule' "$PAGE" >/dev/null
grep -F 'prerouting' "$PAGE" >/dev/null
grep -F 'chain:value("postrouting"' "$PAGE" >/dev/null
grep -F 'chain:value("output"' "$PAGE" >/dev/null
grep -F 'Egress bridge port (forward/output/postrouting)' "$PAGE" >/dev/null
grep -F 'Select an existing egress bridge port for output/postrouting.' "$PAGE" >/dev/null
grep -F 'notrack' "$PAGE" >/dev/null
grep -F 'cannot undo connection tracking already performed by the routed IP stack' "$PAGE" >/dev/null
grep -F 'before the forwarding-database decision' "$PAGE" >/dev/null
grep -F 'does not override later base chains' "$PAGE" >/dev/null
grep -F 'physical ingress port' "$PAGE" >/dev/null
grep -F 'Transport protocol (optional)' "$PAGE" >/dev/null
grep -F 'Transport destination port/range' "$PAGE" >/dev/null
grep -F 'valid_port_range' "$PAGE" >/dev/null
grep -F 'src_mac_group' "$PAGE" >/dev/null
grep -F 'dst_mac_group' "$PAGE" >/dev/null
grep -F 'trusted-device MAC group' "$PAGE" >/dev/null
grep -F 'do not inspect TLS/QUIC payloads' "$PAGE" >/dev/null
grep -F 'VLAN ID from 1 to 4094' "$PAGE" >/dev/null
grep -F 'do not replace routed inet firewall rules' "$PAGE" >/dev/null
grep -F 'MAC-based, not authenticated identity' "$PAGE" >/dev/null
grep -F '"bridge"' "$CONTROLLER" >/dev/null
[ -r "$CONTROL_PAGE" ]
grep -F 'NamedSection, "bridge_manager", "module"' "$CONTROL_PAGE" >/dev/null
grep -F 'Enable bridge network manager' "$CONTROL_PAGE" >/dev/null
grep -F 'confirm_timeout' "$CONTROL_PAGE" >/dev/null
grep -F 'seconds < 30 or seconds > 600' "$CONTROL_PAGE" >/dev/null
grep -F 'Enable it explicitly before validating or applying' "$CONTROL_PAGE" >/dev/null
grep -F 'Inspect DSA / swconfig VLAN readiness (read-only)' "$CONTROL_PAGE" >/dev/null
grep -F 'bridge-network status|preflight|validate' "$CORE" >/dev/null
grep -F 'stealth-suite bridge status' "$CORE" >/dev/null
printf 'Bridge firewall LuCI editor, physical-port validation and CLI menu integration: PASS\n'
