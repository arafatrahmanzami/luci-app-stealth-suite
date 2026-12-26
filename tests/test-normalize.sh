#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
AWK=${AWK:-awk}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
$AWK -v default_action=block -f "$ROOT/packages/stealth-adblock/files/usr/lib/stealth-adblock/normalize.awk" "$ROOT/tests/fixtures/mixed-feed.txt" > "$tmp/out"
grep -Fx 'B ads.example.com' "$tmp/out"
grep -Fx 'B tracker.example.net' "$tmp/out"
grep -Fx 'B malware.example.org' "$tmp/out"
grep -Fx 'B adblock.example' "$tmp/out"
grep -Fx 'A safe.adblock.example' "$tmp/out"
grep -Fx 'B plain-domain.example' "$tmp/out"
grep -Fx 'B dnsmasq-block.example' "$tmp/out"
grep -Fx 'A dnsmasq-allow.example' "$tmp/out"
grep -Fx 'B dot-wildcard.example' "$tmp/out"
! grep -q 'invalid_domain' "$tmp/out"
! grep -q 'not-a-domain' "$tmp/out"
printf 'normalize: PASS (%s normalized rules)\n' "$(wc -l < "$tmp/out" | tr -d ' ')"
