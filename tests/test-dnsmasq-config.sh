#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
DNSMASQ_BIN=${DNSMASQ_BIN:-dnsmasq}
command -v "$DNSMASQ_BIN" >/dev/null 2>&1 || {
  printf 'dnsmasq parser: SKIP (%s not installed)\n' "$DNSMASQ_BIN"
  exit 0
}
AWK=${AWK:-awk}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
"$AWK" -f "$ROOT/packages/stealth-adblock/files/usr/lib/stealth-adblock/compile.awk" \
  "$ROOT/tests/fixtures/policy.rules" > "$tmp/compiled.rules"
{
  printf '%s\n' 'port=0' 'no-resolv' 'no-hosts'
  "$AWK" '
    $2 == "B" { print "address=/" $3 "/0.0.0.0"; print "address=/" $3 "/::"; next }
    $2 == "A" { print "server=/" $3 "/#" }
  ' "$tmp/compiled.rules"
} > "$tmp/stealth-policy.conf"
"$DNSMASQ_BIN" --test --conf-file="$tmp/stealth-policy.conf" > "$tmp/output" 2>&1 || {
  cat "$tmp/output" >&2
  echo 'dnsmasq rejected generated policy directives' >&2
  exit 1
}
grep -F 'address=/parent.example/0.0.0.0' "$tmp/stealth-policy.conf" >/dev/null
grep -F 'address=/parent.example/::' "$tmp/stealth-policy.conf" >/dev/null
grep -F 'server=/safe.parent.example/#' "$tmp/stealth-policy.conf" >/dev/null
printf 'real dnsmasq parser: PASS (%s)\n' "$($DNSMASQ_BIN --version 2>&1 | sed -n '1p')"
