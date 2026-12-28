#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
mkdir -p "$tmp/bin" "$tmp/init.d" "$tmp/etc/config" "$tmp/dnsmasq.d" "$tmp/data" "$tmp/cache" "$tmp/run" "$tmp/crontabs"
: > "$tmp/etc/config/dhcp"
printf 'ads.test.example\ntracker.test.example\n' > "$tmp/feed.txt"
printf '||doh.test.example^\n||resolver.test.example^\n' > "$tmp/doh-feed.txt"

cat > "$tmp/bin/uci" <<'MOCK_UCI'
#!/bin/sh
case "$*" in
  "-q show dhcp")
    [ "${TEST_NO_DNSMASQ:-0}" = 1 ] && exit 0
    printf 'dhcp.cfg001=dnsmasq\n'
    [ "${TEST_MULTI_DNSMASQ:-0}" = 1 ] && printf 'dhcp.cfg002=dnsmasq\n'
    ;;
  "-q get stealth-adblock.main.dnsmasq_section") cat "$TEST_DNSMASQ_SECTION_FILE" 2>/dev/null || :;;
  "-q get dhcp.cfg001.confdir") printf '%s\n' "$TEST_DNSMASQ_DIR";;
  "-q get dhcp.cfg002.confdir") printf '%s\n' "$TEST_DNSMASQ_DIR_2";;
  "-q get dhcp.cfg001.port"|"-q get dhcp.cfg002.port") cat "$TEST_DNSMASQ_PORT_FILE" 2>/dev/null || :;;
  "-q get stealth-adblock.main.enabled") cat "$TEST_ENABLED_FILE" 2>/dev/null || printf '0\n';;
  "-q get stealth-adblock.main.paused") printf '0\n';;
  "-q get stealth-adblock.main.refresh_interval") printf '28800\n';;
  "-q get stealth-adblock.main.refresh_on_boot") printf '1\n';;
  "-q get stealth-adblock.main.boot_delay") printf '20\n';;
  "-q get stealth-adblock.main.timeout") printf '30\n';;
  "-q get stealth-adblock.main.retries") printf '1\n';;
  "-q get stealth-adblock.main.max_sources") cat "$TEST_MAX_SOURCES_FILE" 2>/dev/null || printf '32\n';;
  "-q get stealth-adblock.main.max_source_bytes") printf '4194304\n';;
  "-q get stealth-adblock.main.max_total_bytes") printf '8388608\n';;
  "-q get stealth-adblock.main.max_entries") printf '250000\n';;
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
url=''
while [ "$#" -gt 0 ]; do
  case "$1" in
    -o) shift; out=$1;;
    http://*|https://*) url=$1;;
  esac
  shift
done
[ -n "$out" ] && [ -n "$url" ] || exit 2
printf '%s\n' "$url" >> "$TEST_CURL_LOG"
case "$url" in
  */adblock/doh.txt) cp "$TEST_DOH_FEED_FILE" "$out";;
  *) cp "$TEST_FEED_FILE" "$out";;
esac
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
config_foreach() {
  "$1" source_test
  [ "${TEST_SOURCE_COUNT:-1}" -lt 2 ] || "$1" source_extra
  "$1" doh_only_default
}
config_get() {
  var=$1; section=$2; option=$3; default=$4
  case "$option" in
    name)
      case "$section" in
        doh_only_default) value='Mock DoH-only feed';;
        *) value='Mock feed';;
      esac
      ;;
    url)
      case "$section" in
        doh_only_default) value='https://raw.githubusercontent.com/hagezi/dns-blocklists/main/adblock/doh.txt';;
        *) value='https://feed.invalid/mock.txt';;
      esac
      ;;
    action) value='block';;
    enabled)
      case "$section" in
        doh_only_default) value="${TEST_DOH_SOURCE_ENABLED:-0}";;
        *) value="${TEST_SOURCE_ENABLED:-1}";;
      esac
      ;;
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
export TEST_DNSMASQ_DIR_2="$tmp/dnsmasq.2.d"
export TEST_DNSMASQ_SECTION_FILE="$tmp/dnsmasq-section"
export TEST_DNSMASQ_PORT_FILE="$tmp/dnsmasq-port"
export TEST_MAX_SOURCES_FILE="$tmp/max-sources"
export TEST_SOURCE_COUNT=1
export TEST_MULTI_DNSMASQ=0
mkdir -p "$TEST_DNSMASQ_DIR_2"
export TEST_ENABLED_FILE="$tmp/enabled"
export TEST_FEED_FILE="$tmp/feed.txt"
export TEST_DOH_FEED_FILE="$tmp/doh-feed.txt"
export TEST_CURL_LOG="$tmp/curl.log"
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
# The shipped DoH endpoint feed is explicitly disabled by default: no download,
# cache entry or active policy contribution is allowed before opt-in.
grep -Fqx 'source_test' "$tmp/run/enabled.sources"
! grep -Fqx 'doh_only_default' "$tmp/run/enabled.sources"
[ ! -e "$tmp/cache/doh_only_default.rules" ]
! grep -F '/adblock/doh.txt' "$TEST_CURL_LOG"
! grep -F 'doh.test.example' "$fragment"
# Enabling this source explicitly fetches and enforces its Adblock-formatted
# endpoint domains through the existing normalized feed pipeline.
TEST_DOH_SOURCE_ENABLED=1
export TEST_DOH_SOURCE_ENABLED
run_cli refresh > "$tmp/doh-source-enabled.out"
grep -Fqx 'doh_only_default' "$tmp/run/enabled.sources"
[ -s "$tmp/cache/doh_only_default.rules" ]
grep -F '/adblock/doh.txt' "$TEST_CURL_LOG" >/dev/null
run_cli explain doh.test.example > "$tmp/doh-source-explain.out"
grep -Fx 'decision=block' "$tmp/doh-source-explain.out" >/dev/null
grep -Fx 'source_ids=doh_only_default' "$tmp/doh-source-explain.out" >/dev/null
# Turning the source back off removes its policy contribution, without
# disturbing the other enabled feed or the resolver transaction.
TEST_DOH_SOURCE_ENABLED=0
export TEST_DOH_SOURCE_ENABLED
run_cli refresh > "$tmp/doh-source-disabled.out"
! grep -Fqx 'doh_only_default' "$tmp/run/enabled.sources"
! grep -F 'doh.test.example' "$fragment"

run_cli status > "$tmp/dnsmasq-status.out"
grep -Fx 'cname_target_filtering=not-implemented' "$tmp/dnsmasq-status.out" >/dev/null
grep -Fx 'cname_target_verification=not-supported-by-current-adapter' "$tmp/dnsmasq-status.out" >/dev/null
grep -F 'does not inspect upstream CNAME answers' "$tmp/dnsmasq-status.out" >/dev/null
fragment="$TEST_DNSMASQ_DIR/stealth-adblock-managed.conf"
grep -Fx '# managed by Stealth AdBlock; do not edit' "$fragment" >/dev/null
grep -Fx 'address=/ads.test.example/0.0.0.0' "$fragment" >/dev/null
grep -Fx 'address=/ads.test.example/::' "$fragment" >/dev/null
grep -Fx 'address=/tracker.test.example/0.0.0.0' "$fragment" >/dev/null
# On-demand explanation resolves the effective suffix rule and identifies the
# winning feed or local rule without recording queried names in history.
run_cli explain ads.test.example > "$tmp/explain-feed.out"
grep -Fx 'decision=block' "$tmp/explain-feed.out" >/dev/null
grep -Fx 'scope=exact' "$tmp/explain-feed.out" >/dev/null
grep -Fx 'source_ids=source_test' "$tmp/explain-feed.out" >/dev/null
# A stale cache from a deleted/unknown source must never be merged.
printf 'B orphaned-feed.example\n' > "$tmp/cache/orphan.rules"
run_cli apply > "$tmp/apply-orphan-cache.out"
! grep -Fx 'address=/orphaned-feed.example/0.0.0.0' "$fragment" >/dev/null
[ ! -e "$tmp/cache/orphan.rules" ]
cp "$fragment" "$tmp/first-good.conf"
cp "$tmp/cache/source_test.rules" "$tmp/first-cache.rules"
# The source ceiling is checked before feed download or cache replacement.
printf '1\n' > "$TEST_MAX_SOURCES_FILE"
TEST_SOURCE_COUNT=2
export TEST_SOURCE_COUNT
if run_cli refresh > "$tmp/source-limit.out" 2>&1; then
  echo 'refresh unexpectedly accepted more enabled sources than configured' >&2
  exit 1
fi
grep -F 'feed count exceeds configured source limit' "$tmp/source-limit.out" >/dev/null
cmp -s "$fragment" "$tmp/first-good.conf"
cmp -s "$tmp/cache/source_test.rules" "$tmp/first-cache.rules"
rm -f "$TEST_MAX_SOURCES_FILE"
TEST_SOURCE_COUNT=1
export TEST_SOURCE_COUNT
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
run_cli explain ads.test.example > "$tmp/explain-local.out"
grep -Fx 'decision=allow' "$tmp/explain-local.out" >/dev/null
grep -Fx 'source_ids=local-allow' "$tmp/explain-local.out" >/dev/null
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

# Disabling a source removes its cached contribution after a successful apply.
run_cli rule add block local-keep.test.example >/dev/null
grep -Fx 'address=/local-keep.test.example/0.0.0.0' "$fragment" >/dev/null
TEST_SOURCE_ENABLED=0
export TEST_SOURCE_ENABLED
run_cli apply > "$tmp/apply-disabled-source.out"
! grep -Fx 'address=/new.test.example/0.0.0.0' "$fragment" >/dev/null
[ ! -e "$tmp/cache/source_test.rules" ]
TEST_SOURCE_ENABLED=1
export TEST_SOURCE_ENABLED
# Re-enable with no cache: the enable action must fetch the feed instead of
# trying to apply the disabled source's old cache.
run_cli enable > "$tmp/re-enabled-source.out"
grep -Fx 'address=/new.test.example/0.0.0.0' "$fragment" >/dev/null
cp "$fragment" "$tmp/pre-failed-disable.conf"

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

# A disabled installation without a dnsmasq frontend can remove its scheduler
# and package safely because no dnsmasq-owned policy is active.
TEST_NO_DNSMASQ=1
export TEST_NO_DNSMASQ
run_cli disable > "$tmp/disable-without-dnsmasq.out"
TEST_NO_DNSMASQ=0
export TEST_NO_DNSMASQ

# Multiple dnsmasq instances are never guessed. Diagnostics show the full
# configured count, and enforcement stays untouched until an exact section is selected.
TEST_MULTI_DNSMASQ=1
export TEST_MULTI_DNSMASQ
: > "$TEST_DNSMASQ_SECTION_FILE"
run_cli detect > "$tmp/multi-detect-ambiguous.out"
grep -Fx 'uci_dnsmasq_sections=2' "$tmp/multi-detect-ambiguous.out" >/dev/null
grep -Fx 'dnsmasq_selected_instances=2' "$tmp/multi-detect-ambiguous.out" >/dev/null
if run_cli enable > "$tmp/multi-enable-ambiguous.out" 2>&1; then
  echo 'enable unexpectedly guessed between multiple dnsmasq instances' >&2
  exit 1
fi
[ ! -e "$TEST_DNSMASQ_DIR/stealth-adblock-managed.conf" ]
[ ! -e "$TEST_DNSMASQ_DIR_2/stealth-adblock-managed.conf" ]

# Explicit selection safely targets one dnsmasq instance when several exist.
printf 'cfg002\n' > "$TEST_DNSMASQ_SECTION_FILE"
run_cli detect > "$tmp/multi-detect.out"
grep -Fx 'uci_dnsmasq_sections=2' "$tmp/multi-detect.out" >/dev/null
grep -Fx 'dnsmasq_selection=explicit' "$tmp/multi-detect.out" >/dev/null
grep -Fx 'dnsmasq_section=cfg002' "$tmp/multi-detect.out" >/dev/null
multi_status=$(run_cli status)
printf '%s\n' "$multi_status" | grep -Fx 'dnsmasq_instances_configured=2' >/dev/null
printf '%s\n' "$multi_status" | grep -Fx 'dnsmasq_section=cfg002' >/dev/null
[ "$(printf '%s\n' "$multi_status" | sed -n 's/^dnsmasq_confdir=//p')" = "$TEST_DNSMASQ_DIR_2" ]
# Do not apply to a dnsmasq instance configured as a secondary resolver on a
# nonstandard port (e.g. dnsmasq behind Unbound on 1053).
printf '1053\n' > "$TEST_DNSMASQ_PORT_FILE"
run_cli detect > "$tmp/nonstandard-port.out"
grep -Fx 'dnsmasq_client_dns_port=nonstandard' "$tmp/nonstandard-port.out" >/dev/null
if run_cli enable > "$tmp/nonstandard-port-enable.out" 2>&1; then
  echo 'enable unexpectedly targeted a dnsmasq instance on port 1053' >&2
  exit 1
fi
[ ! -e "$TEST_DNSMASQ_DIR_2/stealth-adblock-managed.conf" ]
rm -f "$TEST_DNSMASQ_PORT_FILE"
run_cli enable > "$tmp/multi-enable.out"
[ -f "$TEST_DNSMASQ_DIR_2/stealth-adblock-managed.conf" ]
[ ! -e "$TEST_DNSMASQ_DIR/stealth-adblock-managed.conf" ]
[ ! -e "$TEST_DNSMASQ_DIR_2/stealth-adblock-managed.conf.unexpected" ]
run_cli disable
[ ! -e "$TEST_DNSMASQ_DIR_2/stealth-adblock-managed.conf" ]
# A stale/incorrect explicit selector must fail closed and leave both instances untouched.
printf 'cfg999\n' > "$TEST_DNSMASQ_SECTION_FILE"
if run_cli enable > "$tmp/invalid-instance.out" 2>&1; then
  echo 'invalid dnsmasq section was unexpectedly accepted' >&2
  exit 1
fi
[ ! -e "$TEST_DNSMASQ_DIR/stealth-adblock-managed.conf" ]
[ ! -e "$TEST_DNSMASQ_DIR_2/stealth-adblock-managed.conf" ]
[ "$(cat "$TEST_ENABLED_FILE")" = '0' ]
rm -f "$TEST_DNSMASQ_SECTION_FILE"
TEST_MULTI_DNSMASQ=0
export TEST_MULTI_DNSMASQ

# An unowned file at the managed path is never overwritten or removed.
printf 'administrator-owned\n' > "$fragment"
if run_cli enable > "$tmp/unowned-enable.out" 2>&1; then
  echo 'enable unexpectedly overwrote an unowned dnsmasq fragment' >&2
  exit 1
fi
[ "$(cat "$fragment")" = 'administrator-owned' ]
[ "$(cat "$TEST_ENABLED_FILE")" = '0' ]
printf 'mocked engine lifecycle, exception rules, rollback and ownership safety: PASS\n'
