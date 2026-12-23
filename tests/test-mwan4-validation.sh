#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
LUA=lua5.1
command -v "$LUA" >/dev/null 2>&1 || {
        echo "Lua interpreter not found: $LUA" >&2
        exit 1
}
LUA_PATH="$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/?.lua;;" \
        "$LUA" "$ROOT/tests/test-mwan4-validation.lua"
CONTROLLER="$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/luci/controller/stealth_suite.lua"
ACL="$ROOT/packages/luci-app-stealth-suite/root/usr/share/rpcd/acl.d/luci-app-stealth-suite.json"
PAGE="$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/luci/model/cbi/stealth-suite/mwan4.lua"
grep -q 'local has_mwan4 = fs.access("/etc/config/mwan4")' "$CONTROLLER"
grep -q 'cbi("stealth-suite/mwan4")' "$CONTROLLER"
grep -q 'if fs.access("/etc/config/mwan3") then' "$PAGE"
grep -q 'Both mwan3 and mwan4 configurations are present' "$PAGE"
grep -q 'Multi-WAN ownership conflict' "$PAGE"
grep -q '"mwan4"' "$ACL"
grep -q 'm:section(TypedSection, "interface"' "$PAGE"
grep -q 'm:section(TypedSection, "route"' "$PAGE"
grep -q 'm:section(TypedSection, "strategy"' "$PAGE"
grep -q 'm:section(TypedSection, "rule"' "$PAGE"
grep -q 'same metric across WANs to balance them together' "$PAGE"
grep -q 'higher metric to a backup WAN' "$PAGE"
grep -q 'relative per-connection distribution' "$PAGE"
grep -q 'per-rule sticky map' "$PAGE"
grep -q 'validation.masks_overlap(value, pbr_mask)' "$PAGE"
grep -q 'validation.masks_overlap(value, mwan3_mask)' "$PAGE"
if grep -Eq 'sys.exec|/etc/init.d/mwan4 (start|stop|restart|reload)|mwan4 (start|stop|restart|reload)' "$PAGE"; then
        echo "mwan4 editor must not control the external runtime service" >&2
        exit 1
fi
printf 'mwan4 LuCI integration: PASS\n'
