#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
AWK=${AWK:-awk}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
$AWK -f "$ROOT/packages/stealth-adblock/files/usr/lib/stealth-adblock/compile.awk" "$ROOT/tests/fixtures/policy.rules" > "$tmp/out"
# Same-domain local allow beats remote block; remote allow beats remote block.
grep -Eq '^10 A allow\.example local-allow$' "$tmp/out"
grep -Eq '^30 A tie\.example source-exceptions$' "$tmp/out"
# Parent/child exceptions remain distinct for dnsmasq's most-specific matching.
grep -Eq '^40 B parent\.example source-parent$' "$tmp/out"
grep -Eq '^30 A safe\.parent\.example local-allow$' "$tmp/out"
grep -Eq '^20 B child\.safe\.parent\.example local-block$' "$tmp/out"
# Confirm generated dnsmasq semantics: broad block, narrower allow, still narrower block.
$AWK '$2 == "B" { print "address=/" $3 "/0.0.0.0" } $2 == "A" { print "server=/" $3 "/#" }' "$tmp/out" > "$tmp/dnsmasq.conf"
grep -Fx 'address=/parent.example/0.0.0.0' "$tmp/dnsmasq.conf"
grep -Fx 'server=/safe.parent.example/#' "$tmp/dnsmasq.conf"
grep -Fx 'address=/child.safe.parent.example/0.0.0.0' "$tmp/dnsmasq.conf"
printf 'compile: PASS (%s effective exact-domain policies)\n' "$(wc -l < "$tmp/out" | tr -d ' ')"
