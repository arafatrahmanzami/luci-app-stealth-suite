#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
LIB="$ROOT/packages/stealth-adblock/files/usr/lib/stealth-adblock"
CLI="$ROOT/packages/stealth-adblock/files/usr/sbin/stealth-adblock"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
mkdir -p "$TMP/data" "$TMP/cache" "$TMP/runtime"
: > "$TMP/config"
STEALTH_ADBLOCK_LIB_DIR="$LIB" \
STEALTH_ADBLOCK_DATA_DIR="$TMP/data" \
STEALTH_ADBLOCK_CACHE_DIR="$TMP/cache" \
STEALTH_ADBLOCK_RUNTIME_DIR="$TMP/runtime" \
STEALTH_ADBLOCK_UCI_CONFIG="$TMP/config" \
"$CLI" --help > "$TMP/help"
grep -F 'stealth-adblock network-policy inspect' "$TMP/help" >/dev/null
grep -F 'stealth-adblock backup create' "$TMP/help" >/dev/null
# The core package must ship the recovery CLI module and its public commands.
grep -F 'stealth-suite recovery create' "$ROOT/packages/stealth-suite-core/files/usr/sbin/stealth-suite" >/dev/null
grep -F 'files/usr/lib/stealth-suite/recovery.sh' "$ROOT/packages/stealth-suite-core/Makefile" >/dev/null
[ -r "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/recovery.sh" ]
grep -F "stealth-suite fw4-manager" "$ROOT/packages/stealth-suite-core/files/usr/sbin/stealth-suite" >/dev/null
grep -F "fw4-manager.sh" "$ROOT/packages/stealth-suite-core/Makefile" >/dev/null
grep -F "fw4-manager-watchdog.sh" "$ROOT/packages/stealth-suite-core/Makefile" >/dev/null
[ -r "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/fw4-manager.sh" ]
[ -r "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/fw4-manager-nat.sh" ]
[ -r "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/fw4-manager-rule.sh" ]
[ -r "$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/luci/model/cbi/stealth-suite/fw4-manager.lua" ]
grep -F "fw4-manager" "$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/luci/controller/stealth_suite.lua" >/dev/null
grep -F "util.shellquote" "$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/luci/model/cbi/stealth-suite/fw4-manager.lua" >/dev/null
grep -F "fw4-manager-rule.sh" "$ROOT/packages/stealth-suite-core/Makefile" >/dev/null
grep -F "fw4-manager-nat.sh" "$ROOT/packages/stealth-suite-core/Makefile" >/dev/null
[ -r "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/fw4-manager-watchdog.sh" ]
grep -F 'stealth-adblock explain DOMAIN' "$TMP/help" >/dev/null
# Every module sourced by the entrypoint must also be installed by the package.
for module in \
  cli-core cli-unbound cli-feed-build cli-dnsmasq cli-smartdns cli-refresh \
  cli-explain cli-stats cli-rules cli-state cli-main; do
  grep -F "files/usr/lib/stealth-adblock/$module.sh" "$ROOT/packages/stealth-adblock/Makefile" >/dev/null
  [ -r "$LIB/$module.sh" ]
done
printf 'modular CLI entrypoint load and package-install manifest: PASS\n'
