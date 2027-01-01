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
  "$ROOT/packages/stealth-adblock/files/etc/init.d/stealth-adblock" \
  "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/lib.sh" \
  "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/capabilities.sh" \
  "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/inventory.sh" \
  "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/discovery.sh" \
  "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/routing.sh" \
  "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/pcc-mark.sh" \
  "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/pcc.sh" \
  "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/pcc-watchdog.sh" \
  "$ROOT/tests/test-pcc-mark-allocator.sh" \
  "$ROOT/tests/test-pcc-dataplane.sh" \
  "$ROOT/tests/test-isp-split-compat.sh" \
  "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/tunables.sh" \
  "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/conntrack.sh" \
  "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/firewall.sh" \
  "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/bridge-network.sh" \
  "$ROOT/tests/test-bridge-vlan-preflight.sh" \
  "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/wan-zone.sh" \
  "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/fw4-manager.sh" \
  "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/fw4-manager-nat.sh" \
  "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/fw4-manager-rule.sh" \
  "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/fw4-manager-watchdog.sh" \
  "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/presence.sh" \
  "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/wan-zone-watchdog.sh" \
  "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/backup.sh" \
  "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/recovery.sh" \
  "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/firewall-watchdog.sh" \
  "$ROOT/packages/stealth-suite-core/files/etc/hotplug.d/iface/95-stealth-suite-firewall" \
  "$ROOT/packages/stealth-suite-core/files/etc/hotplug.d/iface/96-stealth-suite-tunables" \
  "$ROOT/packages/stealth-suite-core/files/etc/hotplug.d/iface/97-stealth-suite-pcc" \
  "$ROOT/packages/stealth-suite-core/files/usr/sbin/stealth-suite" \
  "$ROOT/packages/stealth-suite-core/files/etc/init.d/stealth-suite" \
  "$ROOT/tests/test-presence-eval.sh" \
  "$ROOT/tests/fw4-manager-acceptance.sh" \
  "$ROOT/tests/fw4-manager-watchdog-smoke.sh" \
  "$ROOT/tests/fw4-manager-boot-smoke.sh" \
  "$ROOT/tests/test-bridge-network-manager.sh"; do
  sh -n "$file"
  if command -v busybox >/dev/null 2>&1; then busybox ash -n "$file"; fi
done
printf 'shell syntax: PASS\n'
