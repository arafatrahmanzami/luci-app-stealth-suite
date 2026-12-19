#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
"$ROOT/tests/test-shell-syntax.sh"
"$ROOT/tests/test-cli-entrypoint.sh"
"$ROOT/tests/test-core-cli.sh"
"$ROOT/tests/test-firewall-transaction.sh"
"$ROOT/tests/test-firewall-watchdog.sh"
"$ROOT/tests/test-tunables-transaction.sh"
"$ROOT/tests/test-lua-syntax.sh"
"$ROOT/tests/test-normalize.sh"
"$ROOT/tests/test-compile.sh"
"$ROOT/tests/test-dnsmasq-config.sh"
"$ROOT/tests/test-state-and-schedule.sh"
"$ROOT/tests/test-backup-restore.sh"
"$ROOT/tests/test-network-policy.sh"
"$ROOT/tests/test-init-boot.sh"
"$ROOT/tests/test-engine-mocked.sh"
"$ROOT/tests/test-unbound-mocked.sh"
"$ROOT/tests/test-smartdns-mocked.sh"
"$ROOT/tests/test-unbound-stats.sh"
"$ROOT/tests/test-unbound-dnssec-status.sh"
"$ROOT/tests/test-unbound-config.sh"
printf '\nAll Stealth Suite host tests passed.\n'
