#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
command -v busybox >/dev/null 2>&1 || { echo 'busybox not found' >&2; exit 1; }
export AWK='busybox awk'
export TEST_SHELL='busybox ash'
busybox ash "$ROOT/tests/test-shell-syntax.sh"
busybox ash "$ROOT/tests/test-normalize.sh"
busybox ash "$ROOT/tests/test-compile.sh"
busybox ash "$ROOT/tests/test-state-and-schedule.sh"
busybox ash "$ROOT/tests/test-init-boot.sh"
busybox ash "$ROOT/tests/test-engine-mocked.sh"
"$ROOT/tests/test-unbound-mocked.sh"
"$ROOT/tests/test-smartdns-mocked.sh"
"$ROOT/tests/test-unbound-stats.sh"
printf '\nAll BusyBox ash/awk host tests passed.\n'
