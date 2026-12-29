#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
CORE="$ROOT/packages/stealth-suite-core/files"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
mkdir -p "$TMP/bin"
cat > "$TMP/bin/nft" <<'NFT'
#!/bin/sh
printf '%s\\n' "$*" >> "$TEST_NFT_LOG"
case "$*" in
  '-a list table inet stealth_suite')
    if [ "${SS_TEST_NFT_ABSENT:-0}" = 1 ]; then
      echo 'Error: table does not exist' >&2
      exit 1
    fi
    cat <<'RULESET'
table inet stealth_suite {
 chain action_mangle_forward {
  iifname "br-lan" ether saddr 02:00:00:00:00:11 ip dscp set 46 counter packets 17 bytes 8500 # handle 12
 }
 chain action_mangle_postrouting {
  oifname "eth0.2" tcp option maxseg size set 1440 counter packets 4 bytes 2100 # handle 13
 }
}
RULESET
    ;;
  *)
    echo "unexpected nftables command: $*" >&2
    exit 2
    ;;
esac
NFT
chmod +x "$TMP/bin/nft"
export PATH="$TMP/bin:/usr/bin:/bin"
export TEST_NFT_LOG="$TMP/nft.log"
: > "$TEST_NFT_LOG"
export STEALTH_SUITE_LIB_DIR="$CORE/usr/lib/stealth-suite"
export STEALTH_SUITE_NFT_BIN=nft
CLI="$CORE/usr/sbin/stealth-suite"
run_cli() {
        if [ "${STEALTH_SUITE_TEST_BUSYBOX:-0}" = 1 ]; then busybox ash "$CLI" "$@"; else "$CLI" "$@"; fi
}
run_cli firewall counters > "$TMP/report"
grep -F 'Live nftables rule counters (inet stealth_suite)' "$TMP/report" >/dev/null
grep -F 'ether saddr 02:00:00:00:00:11 ip dscp set 46 counter packets 17 bytes 8500' "$TMP/report" >/dev/null
grep -F 'tcp option maxseg size set 1440 counter packets 4 bytes 2100' "$TMP/report" >/dev/null
grep -F 'Counter-bearing rules observed: 2' "$TMP/report" >/dev/null
grep -F 'aggregate per-rule packet/byte totals' "$TMP/report" >/dev/null
[ "$(wc -l < "$TEST_NFT_LOG")" -eq 1 ]
[ "$(cat "$TEST_NFT_LOG")" = '-a list table inet stealth_suite' ]

: > "$TEST_NFT_LOG"
SS_TEST_NFT_ABSENT=1 run_cli firewall counters > "$TMP/absent"
grep -F 'owned table inet stealth_suite is not present' "$TMP/absent" >/dev/null
[ "$(wc -l < "$TEST_NFT_LOG")" -eq 1 ]
printf 'read-only bounded firewall packet/byte counters and missing-table handling: PASS\\n'
