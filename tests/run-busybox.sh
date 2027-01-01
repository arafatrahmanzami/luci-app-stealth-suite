#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
command -v busybox >/dev/null 2>&1 || { echo 'busybox not found' >&2; exit 1; }
BUSYBOX_TEST_TMP=$(mktemp -d)
trap 'rm -rf "$BUSYBOX_TEST_TMP"' EXIT HUP INT TERM
cat > "$BUSYBOX_TEST_TMP/awk" <<'AWK_WRAPPER'
#!/bin/sh
exec busybox awk "$@"
AWK_WRAPPER
chmod 755 "$BUSYBOX_TEST_TMP/awk"
export AWK="$BUSYBOX_TEST_TMP/awk"
PATH="$BUSYBOX_TEST_TMP:$PATH"
export PATH
export TEST_SHELL='busybox ash'
export TEST_TAR_BUSYBOX=1
export STEALTH_SUITE_TEST_BUSYBOX=1
busybox ash "$ROOT/tests/test-shell-syntax.sh"
busybox ash "$ROOT/tests/test-cli-entrypoint.sh"
busybox ash "$ROOT/tests/test-core-cli.sh"
busybox ash "$ROOT/tests/test-crowdsec-inspect.sh"
busybox ash "$ROOT/tests/test-device-inventory.sh"
busybox ash "$ROOT/tests/test-presence-validation.sh"
busybox ash "$ROOT/tests/test-presence-eval.sh"
busybox ash "$ROOT/tests/test-network-discovery.sh"
busybox ash "$ROOT/tests/test-core-backup-restore.sh"
busybox ash "$ROOT/tests/test-coordinated-recovery.sh"
busybox ash "$ROOT/tests/test-firewall-transaction.sh"
busybox ash "$ROOT/tests/test-bridge-firewall.sh"
busybox ash "$ROOT/tests/test-bridge-ui.sh"
busybox ash "$ROOT/tests/test-bridge-network-manager.sh"
busybox ash "$ROOT/tests/test-bridge-vlan-preflight.sh"
busybox ash "$ROOT/tests/test-bridge-swconfig-preflight.sh"
busybox ash "$ROOT/tests/test-wan-input-policy.sh"
busybox ash "$ROOT/tests/test-wan-zone.sh"
busybox ash "$ROOT/tests/test-wan-zone-watchdog.sh"
busybox ash "$ROOT/tests/fw4-manager-acceptance.sh"
busybox ash "$ROOT/tests/test-firewall-watchdog.sh"
busybox ash "$ROOT/tests/test-tunables-transaction.sh"
busybox ash "$ROOT/tests/test-tunables-interface.sh"
busybox ash "$ROOT/tests/test-tunables-hotplug.sh"
busybox ash "$ROOT/tests/test-tunables-catalog.sh"
busybox ash "$ROOT/tests/test-mwan4-validation.sh"
busybox ash "$ROOT/tests/test-isp-split-compat.sh"
busybox ash "$ROOT/tests/test-sqm-runtime.sh"
LUA=${LUA:-lua5.1}
LUA_PATH="$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/?.lua;;" "$LUA" "$ROOT/tests/test-ownership-validation.lua"
busybox ash "$ROOT/tests/test-normalize.sh"
busybox ash "$ROOT/tests/test-compile.sh"
busybox ash "$ROOT/tests/test-dnsmasq-config.sh"
busybox ash "$ROOT/tests/test-dnsmasq-client-stats.sh"
busybox ash "$ROOT/tests/test-state-and-schedule.sh"
busybox ash "$ROOT/tests/test-backup-restore.sh"
busybox ash "$ROOT/tests/test-network-policy.sh"
busybox ash "$ROOT/tests/test-init-boot.sh"
busybox ash "$ROOT/tests/test-engine-mocked.sh"
"$ROOT/tests/test-unbound-mocked.sh"
"$ROOT/tests/test-smartdns-mocked.sh"
"$ROOT/tests/test-unbound-stats.sh"
"$ROOT/tests/test-unbound-dnssec-status.sh"
busybox ash "$ROOT/tests/test-pcc-mark-allocator.sh"
busybox ash "$ROOT/tests/test-pcc-dataplane.sh"
printf '\nAll BusyBox ash/awk host tests passed.\n'
