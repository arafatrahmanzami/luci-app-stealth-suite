#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
UI="$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/luci/model/cbi/stealth-suite/tunables.lua"
CORE="$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/tunables.sh"
CONFIG="$ROOT/packages/stealth-suite-core/files/etc/config/stealth-suite"

# Every writable UI choice must have a backend mapping, a bounded backend
# validator, and a disabled-by-default sample UCI section.
for key in tcp_fin_timeout tcp_keepalive_time tcp_keepalive_intvl tcp_keepalive_probes; do
  grep -F "section == \"$key\"" "$UI" >/dev/null
  grep -F "net.ipv4.$key) printf '$key' ;;" "$CORE" >/dev/null
  grep -F "net.ipv4.$key)" "$CORE" >/dev/null
  grep -F "config tunable '$key'" "$CONFIG" >/dev/null
  grep -A3 "config tunable '$key'" "$CONFIG" | grep -F "option enabled '0'" >/dev/null
done
for key in arp_notify proxy_arp drop_gratuitous_arp; do
  grep -F "parameter:value(\"$key\"" "$UI" >/dev/null
  grep -F "ipv4:$key" "$CORE" >/dev/null
done
grep -F 'arp_notify|proxy_arp|drop_gratuitous_arp)' "$CORE" >/dev/null
grep -F 'tcp_keepalive_time|7200|3600' "$ROOT/tests/test-tunables-transaction.sh" >/dev/null
grep -F 'net/ipv4/conf/br-lan/arp_notify|0|1' "$ROOT/tests/test-tunables-interface.sh" >/dev/null
printf 'Tunables UI/backend/config/test allowlist consistency: PASS\\n'
