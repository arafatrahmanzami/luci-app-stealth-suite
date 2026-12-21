#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
command -v busybox >/dev/null 2>&1 || { echo 'busybox not found' >&2; exit 1; }
export AWK='busybox awk'
export TEST_SHELL='busybox ash'
export TEST_TAR_BUSYBOX=1
export STEALTH_SUITE_TEST_BUSYBOX=1
busybox ash "$ROOT/tests/test-shell-syntax.sh"
busybox ash "$ROOT/tests/test-cli-entrypoint.sh"
busybox ash "$ROOT/tests/test-core-cli.sh"
busybox ash "$ROOT/tests/test-device-inventory.sh"
busybox ash "$ROOT/tests/test-core-backup-restore.sh"
busybox ash "$ROOT/tests/test-firewall-transaction.sh"
busybox ash "$ROOT/tests/test-firewall-watchdog.sh"
busybox ash "$ROOT/tests/test-tunables-transaction.sh"
busybox ash "$ROOT/tests/test-tunables-catalog.sh"
busybox ash "$ROOT/tests/test-normalize.sh"
busybox ash "$ROOT/tests/test-compile.sh"
busybox ash "$ROOT/tests/test-dnsmasq-config.sh"
busybox ash "$ROOT/tests/test-state-and-schedule.sh"
busybox ash "$ROOT/tests/test-backup-restore.sh"
busybox ash "$ROOT/tests/test-network-policy.sh"
busybox ash "$ROOT/tests/test-init-boot.sh"
busybox ash "$ROOT/tests/test-engine-mocked.sh"
"$ROOT/tests/test-unbound-mocked.sh"
"$ROOT/tests/test-smartdns-mocked.sh"
"$ROOT/tests/test-unbound-stats.sh"
"$ROOT/tests/test-unbound-dnssec-status.sh"
printf '\nAll BusyBox ash/awk host tests passed.\n'
