#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
LUA=${LUA:-lua5.1}
command -v "$LUA" >/dev/null 2>&1 || { echo "Lua interpreter not found: $LUA" >&2; exit 1; }
LUA_PATH="$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/?.lua;;" \
        "$LUA" "$ROOT/tests/test-ownership-validation.lua"
PAGE="$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/luci/model/cbi/stealth-suite/multiwan.lua"
grep -q 'm:section(TypedSection, "backend_ownership"' "$PAGE"
grep -q 'local parse_ownership_ledger = ledger.parse' "$PAGE"
grep -q 'validation.entry(section, values, seen)' "$PAGE"
if grep -Eq 'sys.exec.*(ip |nft|uci)|/etc/init.d/(pbr|mwan3|mwan4|sqm)' "$PAGE"; then
        echo 'Ownership ledger UI must not execute runtime-changing commands' >&2
        exit 1
fi
printf 'ownership ledger UI integration: PASS\n'
