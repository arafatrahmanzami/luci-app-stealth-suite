#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
LUAC=${LUAC:-}
if [ -n "$LUAC" ]; then
  command -v "$LUAC" >/dev/null 2>&1 || { echo "Lua parser not found: $LUAC" >&2; exit 1; }
else
  for candidate in luac5.1 luac; do
    if command -v "$candidate" >/dev/null 2>&1; then LUAC=$candidate; break; fi
  done
fi
if [ -n "$LUAC" ]; then
  find "$ROOT/packages/luci-app-stealth-suite" -type f -name '*.lua' -print | while IFS= read -r file; do
    "$LUAC" -p "$file"
  done
  printf 'Lua syntax: PASS (%s)\n' "$LUAC"
elif command -v texlua >/dev/null 2>&1; then
  find "$ROOT/packages/luci-app-stealth-suite" -type f -name '*.lua' -print | while IFS= read -r file; do
    texlua "$ROOT/tests/lua-parse.lua" "$file"
  done
  printf 'Lua syntax: PASS (texlua loadfile)\n'
else
  printf 'Lua syntax: SKIP (no luac or texlua parser installed)\n'
fi
