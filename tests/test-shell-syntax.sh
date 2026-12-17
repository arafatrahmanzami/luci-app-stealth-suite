#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
for file in \
  "$ROOT/packages/stealth-adblock/files/usr/lib/stealth-adblock/lib.sh" \
  "$ROOT/packages/stealth-adblock/files/usr/lib/stealth-adblock/backup.sh" \
  "$ROOT/packages/stealth-adblock/files/usr/lib/stealth-adblock/network-policy.sh" \
  "$ROOT/packages/stealth-adblock/files/usr/sbin/stealth-adblock" \
  "$ROOT/packages/stealth-adblock/files/etc/init.d/stealth-adblock"; do
  sh -n "$file"
  if command -v busybox >/dev/null 2>&1; then busybox ash -n "$file"; fi
done
printf 'shell syntax: PASS\n'
