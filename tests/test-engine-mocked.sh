#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
mkdir -p "$tmp/bin" "$tmp/init.d" "$tmp/etc/config" "$tmp/dnsmasq.d" "$tmp/data" "$tmp/cache" "$tmp/run" "$tmp/crontabs"
: > "$tmp/etc/config/dhcp"
printf 'ads.test.example\ntracker.test.example\n' > "$tmp/feed.txt"

cat > "$tmp/bin/uci" <<'MOCK_UCI'
#!/bin/sh
case "$*" in
  "-q show dhcp") printf 'dhcp.cfg001=dnsmasq\n';;
  "-q get dhcp.cfg001.confdir") printf '%s\n' "$TEST_DNSMASQ_DIR";;
  "-q get stealth-adblock.main.enabled") cat "$TEST_ENABLED_FILE" 2>/dev/null || printf '0\n';;
  "-q get stealth-adblock.main.paused") printf '0\n';;
  "-q get stealth-adblock.main.refresh_interval") printf '28800\n';;
  "-q get stealth-adblock.main.refresh_on_boot") printf '1\n';;
  "-q get stealth-adblock.main.boot_delay") printf '20\n';;
  "-q get stealth-adblock.main.timeout") printf '30\n';;
  "-q get stealth-adblock.main.retries") printf '1\n';;
  "-q get stealth-adblock.main.max_source_bytes") printf '2097152\n';;
  "-q get stealth-adblock.main.max_total_bytes") printf '8388608\n';;
  "-q get stealth-adblock.main.max_entries") printf '100000\n';;
  "-q get stealth-adblock.main.min_valid_entries") printf '1\n';;
  "-q get stealth-adblock.main.block_ipv6") printf '1\n';;
  "-q get stealth-adblock.main.require_wan") printf '0\n';;
  "-q set stealth-adblock.main.enabled=1") printf '1\n' > "$TEST_ENABLED_FILE";;
  "-q set stealth-adblock.main.enabled=0") printf '0\n' > "$TEST_ENABLED_FILE";;
  "-q set stealth-adblock.main.paused=0"|"-q set stealth-adblock.main.paused=1") :;;
  "-q commit stealth-adblock") :;;
  *) echo "unexpected uci invocation: $*" >&2; exit 2;;
esac
MOCK_UCI
chmod +x "$tmp/bin/uci"

cat > "$tmp/bin/dnsmasq-mock" <<'MOCK_DNSMASQ'
#!/bin/sh
case "$1" in
  --version) printf 'Dnsmasq version 2.90\nCompile time options: IPv6 DHCP\n'; exit 0;;
  --test)
    for arg in "$@"; do
      case "$arg" in --conf-file=*) file=${arg#--conf-file=};; esac
    done
    if [ -n "${file:-}" ]; then
      [ "$file" = /dev/null ] || [ -s "$file" ] || exit 1
      ! grep -E '^(address|server)=/[^/]+/$' "$file" >/dev/null 2>&1 || exit 1
    fi
    exit 0;;
  *) exit 0;;
esac
MOCK_DNSMASQ
chmod +x "$tmp/bin/dnsmasq-mock"

cat > "$tmp/bin/curl" <<'MOCK_CURL'
#!/bin/sh
out=''
while [ "$#" -gt 0 ]; do
  case "$1" in
    -o) shift; out=$1;;
  esac
  shift
done
[ -n "$out" ] || exit 2
cp "$TEST_FEED_FILE" "$out"
MOCK_CURL
chmod +x "$tmp/bin/curl"

cat > "$tmp/init.d/dnsmasq" <<'MOCK_INIT'
#!/bin/sh
[ ! -f "$TEST_FAIL_RELOAD" ] || exit 1
exit 0
MOCK_INIT
chmod +x "$tmp/init.d/dnsmasq"

cat > "$tmp/lib-functions.sh" <<'MOCK_UCI_FUNCTIONS'
config_load() { return 0; }
config_foreach() { "$1" source_test; }
config_get() {
  var=$1; section=$2; option=$3; default=$4
  case "$option" in
    name) value='Mock feed';;
    url) value='https://feed.invalid/mock.txt';;
    action) value='block';;
    enabled) value='1';;
    timeout) value='';;
    retries) value='';;
    sha256) value='';;
    *) value=$default;;
  esac
  eval "$var=\$value"
}
MOCK_UCI_FUNCTIONS

export PATH="$tmp/bin:$PATH"
export TEST_DNSMASQ_DIR="$tmp/dnsmasq.d"
export TEST_ENABLED_FILE="$tmp/enabled"
export TEST_FEED_FILE="$tmp/feed.txt"
export TEST_FAIL_RELOAD="$tmp/fail-reload"
export STEALTH_ADBLOCK_DATA_DIR="$tmp/data"
export STEALTH_ADBLOCK_CACHE_DIR="$tmp/cache"
export STEALTH_ADBLOCK_RUNTIME_DIR="$tmp/run"
export STEALTH_ADBLOCK_CRONTAB="$tmp/crontabs/root"
export STEALTH_ADBLOCK_LIB_DIR="$ROOT/packages/stealth-adblock/files/usr/lib/stealth-adblock"
export STEALTH_ADBLOCK_DNSMASQ_BIN=dnsmasq-mock
export STEALTH_ADBLOCK_DNSMASQ_INIT="$tmp/init.d/dnsmasq"
export STEALTH_ADBLOCK_DHCP_CONFIG="$tmp/etc/config/dhcp"
export STEALTH_ADBLOCK_UCI_FUNCTIONS="$tmp/lib-functions.sh"
printf '0\n' > "$TEST_ENABLED_FILE"
# Seed a full source-history window. New events must retain only the latest 500.
now=$(date +%s)
: > "$tmp/data/history.tsv"
i=1
while [ "$i" -le 500 ]; do
  printf '%s\tseed%s\tok\t1\n' "$now" "$i" >> "$tmp/data/history.tsv"
  i=$((i + 1))
done

CLI="$ROOT/packages/stealth-adblock/files/usr/sbin/stealth-adblock"
run_cli() {
  if [ -n "${TEST_SHELL:-}" ]; then $TEST_SHELL "$CLI" "$@"; else "$CLI" "$@"; fi
}
run_cli enable > "$tmp/enable.out"
[ "$(cat "$TEST_ENABLED_FILE")" = '1' ]
fragment="$TEST_DNSMASQ_DIR/stealth-adblock-managed.conf"
grep -Fx '# managed by Stealth AdBlock; do not edit' "$fragment" >/dev/null
grep -Fx 'address=/ads.test.example/0.0.0.0' "$fragment" >/dev/null
grep -Fx 'address=/ads.test.example/::' "$fragment" >/dev/null
grep -Fx 'address=/tracker.test.example/0.0.0.0' "$fragment" >/dev/null
cp "$fragment" "$tmp/first-good.conf"
cp "$tmp/cache/source_test.rules" "$tmp/first-cache.rules"
[ -s "$tmp/data/history.tsv" ]
[ "$(wc -l < "$tmp/data/history.tsv" | tr -d ' ')" = 500 ]
grep -F "source_test" "$tmp/data/history.tsv" | grep -F "ok" >/dev/null
! grep -F 'seed1' "$tmp/data/history.tsv" >/dev/null
! grep -F 'https://feed.invalid' "$tmp/data/history.tsv" >/dev/null
! grep -F 'https://feed.invalid' "$tmp/data/source.source_test.status" >/dev/null

# Exercise local permanent and expiring exceptions through the real CLI.
run_cli rule add allow ads.test.example
 grep -Fx 'server=/ads.test.example/#' "$fragment" >/dev/null
! grep -Fx 'address=/ads.test.example/0.0.0.0' "$fragment" >/dev/null
run_cli rule add block manual-block.test.example
grep -Fx 'address=/manual-block.test.example/0.0.0.0' "$fragment" >/dev/null
run_cli rule add allow temporary.test.example 3600
grep -F 'temporary.test.example ' "$tmp/data/temporary.allow" >/dev/null
run_cli rule remove block manual-block.test.example
! grep -Fx 'address=/manual-block.test.example/0.0.0.0' "$fragment" >/dev/null
run_cli rule remove allow ads.test.example
grep -Fx 'address=/ads.test.example/0.0.0.0' "$fragment" >/dev/null
cp "$fragment" "$tmp/pre-failed-rule.conf"
cp "$tmp/data/local.block" "$tmp/local-block-before-failure"
touch "$TEST_FAIL_RELOAD"
if run_cli rule add block failed-rule.test.example > "$tmp/failed-rule.out" 2>&1; then
  echo 'rule change unexpectedly succeeded despite resolver reload failure' >&2
  exit 1
fi
cmp -s "$fragment" "$tmp/pre-failed-rule.conf"
cmp -s "$tmp/data/local.block" "$tmp/local-block-before-failure"
rm -f "$TEST_FAIL_RELOAD"
cp "$fragment" "$tmp/pre-failed-refresh.conf"

# A failed reload while replacing a feed must restore the prior fragment.
printf 'new.test.example\n' > "$TEST_FEED_FILE"
touch "$TEST_FAIL_RELOAD"
if run_cli refresh > "$tmp/failed-refresh.out" 2>&1; then
  echo 'refresh unexpectedly succeeded despite resolver reload failure' >&2
  exit 1
fi
cmp -s "$fragment" "$tmp/pre-failed-refresh.conf"
cmp -s "$tmp/cache/source_test.rules" "$tmp/first-cache.rules"
grep -F "source_test" "$tmp/data/history.tsv" | grep -F "ok" >/dev/null
grep -F "policy" "$tmp/data/history.tsv" | grep -F "activation-error" >/dev/null
[ ! -d "$tmp/data/cache-transaction" ]
rm -f "$TEST_FAIL_RELOAD"

# A later refresh succeeds and atomically replaces the policy.
run_cli refresh > "$tmp/second-refresh.out"
grep -Fx 'address=/new.test.example/0.0.0.0' "$fragment" >/dev/null
! grep -Fx 'address=/ads.test.example/0.0.0.0' "$fragment" >/dev/null
cp "$fragment" "$tmp/pre-failed-disable.conf"

# Rollback restores only an owned, syntax-valid previous policy and swaps the
# current policy into the previous slot so the operation is reversible.
run_cli rollback > "$tmp/rollback.out"
grep -Fx 'address=/ads.test.example/0.0.0.0' "$fragment" >/dev/null
! grep -Fx 'address=/new.test.example/0.0.0.0' "$fragment" >/dev/null
run_cli rollback > "$tmp/rollback-again.out"
grep -Fx 'address=/new.test.example/0.0.0.0' "$fragment" >/dev/null
cp "$fragment" "$tmp/before-invalid-rollback.conf"
printf 'not-a-managed-policy\n' > "$tmp/data/previous.conf"
if run_cli rollback > "$tmp/invalid-rollback.out" 2>&1; then
  echo 'rollback unexpectedly accepted an unowned or invalid previous policy' >&2
  exit 1
fi
cmp -s "$fragment" "$tmp/before-invalid-rollback.conf"
# Restore the known previous file for subsequent lifecycle checks.
cp "$tmp/before-invalid-rollback.conf" "$tmp/data/previous.conf"

# The CLI history is source-level only and never stores feed URLs or queried domains.
run_cli history > "$tmp/history.out"
grep -F 'source_id' "$tmp/history.out" >/dev/null
grep -F 'source_test' "$tmp/history.out" >/dev/null
! grep -F 'new.test.example' "$tmp/history.out" >/dev/null

# A failed disable reload must restore the last active file and leave enabled state intact.
touch "$TEST_FAIL_RELOAD"
if run_cli disable > "$tmp/failed-disable.out" 2>&1; then
  echo 'disable unexpectedly succeeded despite resolver reload failure' >&2
  exit 1
fi
cmp -s "$fragment" "$tmp/pre-failed-disable.conf"
[ "$(cat "$TEST_ENABLED_FILE")" = '1' ]
rm -f "$TEST_FAIL_RELOAD"

# Disable removes only our owned fragment and turns protection off.
run_cli disable
[ ! -e "$fragment" ]
[ "$(cat "$TEST_ENABLED_FILE")" = '0' ]

# An unowned file at the managed path is never overwritten or removed.
printf 'administrator-owned\n' > "$fragment"
if run_cli enable > "$tmp/unowned-enable.out" 2>&1; then
  echo 'enable unexpectedly overwrote an unowned dnsmasq fragment' >&2
  exit 1
fi
[ "$(cat "$fragment")" = 'administrator-owned' ]
[ "$(cat "$TEST_ENABLED_FILE")" = '0' ]
printf 'mocked engine lifecycle, exception rules, rollback and ownership safety: PASS\n'
