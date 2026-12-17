#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
LUAC=''
for candidate in luac5.1 luac; do
  if command -v "$candidate" >/dev/null 2>&1; then LUAC=$candidate; break; fi
done
if [ -z "$LUAC" ]; then
  printf 'Lua syntax: SKIP (luac not installed on this host)\n'
  exit 0
fi
find "$ROOT/packages/luci-app-stealth-suite" -type f -name '*.lua' -print | while IFS= read -r file; do
  "$LUAC" -p "$file"
done
printf 'Lua syntax: PASS (%s)\n' "$LUAC"
