#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
LUA=lua5.1
command -v "$LUA" >/dev/null 2>&1 || {
        echo "Lua interpreter not found: $LUA" >&2
        exit 1
}
LUA_PATH="$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/?.lua;;" \
        "$LUA" "$ROOT/tests/test-pbr-validation.lua"

CONTROLLER="$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/luci/controller/stealth_suite.lua"
ACL="$ROOT/packages/luci-app-stealth-suite/root/usr/share/rpcd/acl.d/luci-app-stealth-suite.json"
grep -q 'local has_pbr = fs.access("/etc/config/pbr")' "$CONTROLLER"
grep -q 'cbi("stealth-suite/pbr")' "$CONTROLLER"
grep -q '"pbr"' "$ACL"
PBR_PAGE="$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/luci/model/cbi/stealth-suite/pbr.lua"
grep -q 'policies.anonymous = true' "$PBR_PAGE"
grep -q 'local parse_traffic_policies = policies.parse' "$PBR_PAGE"
grep -q 'proto:value("tcp udp"' "$PBR_PAGE"
grep -q 'configured_names("mwan4", "strategy")' "$PBR_PAGE"
grep -q 'pbr_version = validation.extract_installed_version(pbr_pkg_source)' "$PBR_PAGE"
grep -q 'validation.version_at_least(pbr_version, validation.MWAN4_STRATEGY_MIN_VERSION)' "$PBR_PAGE"
grep -q 'validation.mwan4_strategy_target(value, pbr_version' "$PBR_PAGE"
grep -q 'fs.access("/etc/init.d/mwan4")' "$PBR_PAGE"
grep -q 'validate_policy_target' "$PBR_PAGE"
grep -q 'mwan4_strategy_balanced' "$PBR_PAGE"
grep -q 'validation.logical_target(item)' "$PBR_PAGE"
grep -q 'Saved mwan4 strategy names (read-only' "$PBR_PAGE"
grep -q 'Both mwan3 and mwan4 configs are present' "$PBR_PAGE"
if grep -Eq 'sys.exec|/etc/init.d/pbr (start|stop|restart|reload)|pbr (start|stop|restart|reload)' "$PBR_PAGE"; then
        echo "PBR editor must not control the external runtime service" >&2
        exit 1
fi

printf 'PBR UI integration checks: PASS\n'
