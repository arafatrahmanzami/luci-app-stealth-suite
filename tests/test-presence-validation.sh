#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
LUA=lua5.1
command -v "$LUA" >/dev/null 2>&1 || {
        echo "Lua interpreter not found: $LUA" >&2
        exit 1
}
LUA_PATH="$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/?.lua;;" \
        "$LUA" "$ROOT/tests/test-presence-validation.lua"
PAGE="$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/luci/model/cbi/stealth-suite/presence.lua"
grep -q 'TypedSection, "device_label"' "$PAGE"
grep -q 'validation.unique_macs(addresses)' "$PAGE"
grep -q 'mac:add_error(duplicate_section, "invalid"' "$PAGE"
if grep -F 'mac:add_error(nil,' "$PAGE" >/dev/null; then
        echo "presence duplicate validation must attach to a concrete row" >&2
        exit 1
fi
grep -q 'Presence inputs' "$PAGE"
grep -q 'does not enforce network access policy' "$PAGE"
grep -q 'TypedSection, "presence_anchor"' "$PAGE"
grep -q 'DynamicList, "members"' "$PAGE"
grep -q 'at most 64 member MAC addresses' "$PAGE"
grep -q 'override:value("force_present"' "$PAGE"
grep -q 'presence evaluate' "$PAGE"
grep -q 'presence history' "$PAGE"
printf 'presence LuCI integration: PASS\n'
