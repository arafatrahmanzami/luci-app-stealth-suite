#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
for file in \
  "$ROOT/packages/stealth-adblock/files/usr/lib/stealth-adblock/lib.sh" \
  "$ROOT/packages/stealth-adblock/files/usr/lib/stealth-adblock/backup.sh" \
  "$ROOT/packages/stealth-adblock/files/usr/lib/stealth-adblock/network-policy.sh" \
  "$ROOT/packages/stealth-adblock/files/usr/lib/stealth-adblock/cli-core.sh" \
  "$ROOT/packages/stealth-adblock/files/usr/lib/stealth-adblock/cli-unbound.sh" \
  "$ROOT/packages/stealth-adblock/files/usr/lib/stealth-adblock/cli-feed-build.sh" \
  "$ROOT/packages/stealth-adblock/files/usr/lib/stealth-adblock/cli-dnsmasq.sh" \
  "$ROOT/packages/stealth-adblock/files/usr/lib/stealth-adblock/cli-smartdns.sh" \
  "$ROOT/packages/stealth-adblock/files/usr/lib/stealth-adblock/cli-refresh.sh" \
  "$ROOT/packages/stealth-adblock/files/usr/lib/stealth-adblock/cli-explain.sh" \
  "$ROOT/packages/stealth-adblock/files/usr/lib/stealth-adblock/cli-stats.sh" \
  "$ROOT/packages/stealth-adblock/files/usr/lib/stealth-adblock/cli-rules.sh" \
  "$ROOT/packages/stealth-adblock/files/usr/lib/stealth-adblock/cli-state.sh" \
  "$ROOT/packages/stealth-adblock/files/usr/lib/stealth-adblock/cli-main.sh" \
  "$ROOT/packages/stealth-adblock/files/usr/sbin/stealth-adblock" \
  "$ROOT/packages/stealth-adblock/files/etc/init.d/stealth-adblock"; do
  sh -n "$file"
  if command -v busybox >/dev/null 2>&1; then busybox ash -n "$file"; fi
done
printf 'shell syntax: PASS\n'
