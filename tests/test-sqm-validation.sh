#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
LUA=${LUA:-lua5.1}
command -v "$LUA" >/dev/null 2>&1 || { echo "Lua interpreter not found: $LUA" >&2; exit 1; }
LUA_PATH="$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/?.lua;;" \
        "$LUA" "$ROOT/tests/test-sqm-validation.lua"
CONTROLLER="$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/luci/controller/stealth_suite.lua"
ACL="$ROOT/packages/luci-app-stealth-suite/root/usr/share/rpcd/acl.d/luci-app-stealth-suite.json"
PAGE="$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/luci/model/cbi/stealth-suite/sqm.lua"
grep -q 'local has_sqm = fs.access("/etc/config/sqm")' "$CONTROLLER"
grep -q 'cbi("stealth-suite/sqm")' "$CONTROLLER"
grep -q '"sqm"' "$ACL"
grep -q 'm:section(TypedSection, "queue"' "$PAGE"
if grep -Eq 'sys.exec|/etc/init.d/sqm (start|stop|restart|reload)|sqm (start|stop|restart|reload)' "$PAGE"; then
        echo "SQM editor must not control the external SQM runtime service" >&2
        exit 1
fi
printf 'SQM LuCI integration: PASS\n'

grep -F 'Value, "eqdisc_opts"' "$PAGE" >/dev/null
grep -F 'Value, "iqdisc_opts"' "$PAGE" >/dev/null
grep -F 'allowlisted CAKE options' "$PAGE" >/dev/null
printf 'CAKE advanced options UI and allowlist: PASS\\n'
