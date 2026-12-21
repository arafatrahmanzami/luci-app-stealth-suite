#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
mkdir -p "$tmp/bin" "$tmp/init.d" "$tmp/etc/unbound" "$tmp/var/lib/unbound" "$tmp/usr/lib/unbound" "$tmp/data" "$tmp/cache" "$tmp/run" "$tmp/crontabs"
: > "$tmp/etc/unbound/unbound_ext.conf"
cat > "$tmp/etc/unbound/unbound_ext.conf" <<'USER_EXT'
# administrator-owned Unbound extension; must survive every operation
server:
  local-zone: "home.arpa." transparent
USER_EXT
cat > "$tmp/usr/lib/unbound/defaults.sh" <<'DEFAULTS'
UB_EXT_CONF=$UB_VARDIR/unbound_ext.conf
DEFAULTS
cat > "$tmp/usr/lib/unbound/unbound.sh" <<'GENERATOR'
# The OpenWrt UCI generator includes the extension file.
echo "include: $UB_EXT_CONF"
GENERATOR

cat > "$tmp/bin/uci" <<'MOCK_UCI'
#!/bin/sh
case "$*" in
  "-q get stealth-adblock.main.resolver") printf 'unbound\n';;
  "-q get stealth-adblock.main.enabled") cat "$TEST_ENABLED_FILE" 2>/dev/null || printf '0\n';;
  "-q get stealth-adblock.main.paused") printf '0\n';;
  "-q get stealth-adblock.main.refresh_interval") printf '28800\n';;
  "-q get stealth-adblock.main.refresh_on_boot") printf '1\n';;
  "-q get stealth-adblock.main.boot_delay") printf '20\n';;
  "-q get stealth-adblock.main.timeout") printf '30\n';;
  "-q get stealth-adblock.main.retries") printf '1\n';;
  "-q get stealth-adblock.main.max_sources") printf '32\n';;
  "-q get stealth-adblock.main.max_source_bytes") printf '4194304\n';;
  "-q get stealth-adblock.main.max_total_bytes") printf '8388608\n';;
  "-q get stealth-adblock.main.max_entries") printf '250000\n';;
  "-q get stealth-adblock.main.min_valid_entries") printf '1\n';;
  "-q get stealth-adblock.main.block_ipv6") printf '1\n';;
  "-q get stealth-adblock.main.require_wan") printf '0\n';;
  "-q get unbound.@unbound[0].manual_conf") printf '0\n';;
  "-q get unbound.@unbound[0].listen_port") printf '53\n';;
  "-q set stealth-adblock.main.enabled=1") printf '1\n' > "$TEST_ENABLED_FILE";;
  "-q set stealth-adblock.main.enabled=0") printf '0\n' > "$TEST_ENABLED_FILE";;
  "-q set stealth-adblock.main.paused=0"|"-q set stealth-adblock.main.paused=1") :;;
  "-q commit stealth-adblock") :;;
  "-q show dhcp") exit 0;;
  *) echo "unexpected uci invocation: $*" >&2; exit 2;;
esac
MOCK_UCI
chmod +x "$tmp/bin/uci"

cat > "$tmp/bin/pidof" <<'PIDOF'
#!/bin/sh
[ "$1" = unbound ] && { printf '123\n'; exit 0; }
exit 1
PIDOF
chmod +x "$tmp/bin/pidof"

cat > "$tmp/bin/unbound-checkconf" <<'CHECKCONF'
#!/bin/sh
file=$1
[ -f "$file" ] || exit 1
! grep -qi 'INVALID_UNBOUND_DIRECTIVE' "$file" || exit 1
# Validate the syntax shape emitted by the adapter and reject malformed domains.
if grep -E '^[[:space:]]*local-zone:' "$file" | grep -Ev '^[[:space:]]*local-zone: "[A-Za-z0-9.-]+\." (transparent|always_nxdomain)$' >/dev/null; then
  exit 1
fi
exit 0
CHECKCONF
chmod +x "$tmp/bin/unbound-checkconf"

cat > "$tmp/init.d/unbound" <<'UNBOUND_INIT'
#!/bin/sh
case "$1" in
  enabled) exit 0;;
  restart)
    [ ! -f "$TEST_FAIL_UNBOUND_RESTART" ] || exit 1
    [ -f "$TEST_UNBOUND_EXT" ] || : > "$TEST_UNBOUND_EXT"
    cp "$TEST_UNBOUND_EXT" "$TEST_UNBOUND_ACTIVE_EXT" || exit 1
    {
      printf 'server:\n  port: 53\n'
      printf 'include: %s\n' "$TEST_UNBOUND_ACTIVE_EXT"
    } > "$TEST_UNBOUND_ACTIVE_CONF"
    exit 0
    ;;
  *) exit 0;;
esac
UNBOUND_INIT
chmod +x "$tmp/init.d/unbound"

cat > "$tmp/bin/curl" <<'MOCK_CURL'
#!/bin/sh
out=''
while [ "$#" -gt 0 ]; do
  case "$1" in -o) shift; out=$1;; esac
  shift
done
[ -n "$out" ] || exit 2
cp "$TEST_FEED_FILE" "$out"
MOCK_CURL
chmod +x "$tmp/bin/curl"

cat > "$tmp/lib-functions.sh" <<'MOCK_UCI_FUNCTIONS'
config_load() { return 0; }
config_foreach() { "$1" source_test; }
config_get() {
  var=$1; section=$2; option=$3; default=$4
  case "$option" in
    name) value='Mock feed';;
    url) value='https://feed.invalid/mock.txt';;
    action) value='block';;
    enabled) value=1;;
    timeout|retries|sha256) value='';;
    *) value=$default;;
  esac
  eval "$var=\$value"
}
MOCK_UCI_FUNCTIONS

export PATH="$tmp/bin:$PATH"
export TEST_ENABLED_FILE="$tmp/enabled"
export TEST_FAIL_UNBOUND_RESTART="$tmp/fail-unbound-restart"
export TEST_UNBOUND_EXT="$tmp/etc/unbound/unbound_ext.conf"
export TEST_UNBOUND_ACTIVE_EXT="$tmp/var/lib/unbound/unbound_ext.conf"
export TEST_UNBOUND_ACTIVE_CONF="$tmp/var/lib/unbound/unbound.conf"
export TEST_FEED_FILE="$tmp/feed.txt"
export STEALTH_ADBLOCK_DATA_DIR="$tmp/data"
export STEALTH_ADBLOCK_CACHE_DIR="$tmp/cache"
export STEALTH_ADBLOCK_RUNTIME_DIR="$tmp/run"
export STEALTH_ADBLOCK_CRONTAB="$tmp/crontabs/root"
export STEALTH_ADBLOCK_LIB_DIR="$ROOT/packages/stealth-adblock/files/usr/lib/stealth-adblock"
export STEALTH_ADBLOCK_UCI_FUNCTIONS="$tmp/lib-functions.sh"
export STEALTH_ADBLOCK_UNBOUND_INIT="$tmp/init.d/unbound"
export STEALTH_ADBLOCK_UNBOUND_ETC="$tmp/etc/unbound"
export STEALTH_ADBLOCK_UNBOUND_EXT="$tmp/etc/unbound/unbound_ext.conf"
export STEALTH_ADBLOCK_UNBOUND_VARDIR="$tmp/var/lib/unbound"
export STEALTH_ADBLOCK_UNBOUND_ACTIVE_CONF="$tmp/var/lib/unbound/unbound.conf"
export STEALTH_ADBLOCK_UNBOUND_ACTIVE_EXT="$tmp/var/lib/unbound/unbound_ext.conf"
export STEALTH_ADBLOCK_UNBOUND_CHECKCONF=unbound-checkconf
export STEALTH_ADBLOCK_UNBOUND_DEFAULTS="$tmp/usr/lib/unbound/defaults.sh"
export STEALTH_ADBLOCK_UNBOUND_GENERATOR="$tmp/usr/lib/unbound/unbound.sh"
printf '0\n' > "$TEST_ENABLED_FILE"
printf 'ads.unbound.test\ntracker.unbound.test\n' > "$TEST_FEED_FILE"
printf 'server:\n  port: 53\n' > "$TEST_UNBOUND_ACTIVE_CONF"
cp "$TEST_UNBOUND_EXT" "$TEST_UNBOUND_ACTIVE_EXT"

CLI="$ROOT/packages/stealth-adblock/files/usr/sbin/stealth-adblock"
run_cli() { if [ -n "${TEST_SHELL:-}" ]; then $TEST_SHELL "$CLI" "$@"; else "$CLI" "$@"; fi; }

run_cli detect > "$tmp/detect.out"
grep -Fx 'unbound_adapter=available' "$tmp/detect.out" >/dev/null
run_cli status > "$tmp/status.out"
grep -Fx 'cname_target_filtering=unverified' "$tmp/status.out" >/dev/null
grep -Fx 'cname_target_verification=requires-live-cname-chain-test' "$tmp/status.out" >/dev/null
grep -F 'has not been verified on a live resolver' "$tmp/status.out" >/dev/null
run_cli enable > "$tmp/enable.out"
[ "$(cat "$TEST_ENABLED_FILE")" = 1 ]
grep -F 'local-zone: "ads.unbound.test." always_nxdomain' "$TEST_UNBOUND_EXT" >/dev/null
grep -F 'local-zone: "tracker.unbound.test." always_nxdomain' "$TEST_UNBOUND_EXT" >/dev/null
grep -F 'local-zone: "home.arpa." transparent' "$TEST_UNBOUND_EXT" >/dev/null
grep -Fx '# BEGIN STEALTH-ADBLOCK MANAGED' "$TEST_UNBOUND_EXT" >/dev/null
cmp -s "$TEST_UNBOUND_EXT" "$TEST_UNBOUND_ACTIVE_EXT"

# Local allow rules become more-specific transparent zones; update must retain
# the previous extension for a real resolver rollback.
run_cli rule add allow ads.unbound.test >/dev/null
grep -F 'local-zone: "ads.unbound.test." transparent' "$TEST_UNBOUND_EXT" >/dev/null
[ "$(cat "$tmp/data/previous-kind")" = unbound ]
run_cli rollback > "$tmp/rollback.out"
grep -F 'local-zone: "ads.unbound.test." always_nxdomain' "$TEST_UNBOUND_EXT" >/dev/null
! grep -F 'local-zone: "ads.unbound.test." transparent' "$TEST_UNBOUND_EXT" >/dev/null
cmp -s "$TEST_UNBOUND_EXT" "$TEST_UNBOUND_ACTIVE_EXT"

# A failed Unbound restart restores the persistent extension and does not
# update its last-known-good state.
cp "$TEST_UNBOUND_EXT" "$tmp/pre-failure.ext"
touch "$TEST_FAIL_UNBOUND_RESTART"
if run_cli rule add block failed.unbound.test > "$tmp/failure.out" 2>&1; then
  echo 'rule update unexpectedly succeeded despite Unbound restart failure' >&2
  exit 1
fi
cmp -s "$TEST_UNBOUND_EXT" "$tmp/pre-failure.ext"
rm -f "$TEST_FAIL_UNBOUND_RESTART"

# Disable removes only the managed block and preserves the administrator's
# original Unbound extension, then confirms the generated runtime copy agrees.
run_cli disable > "$tmp/disable.out"
[ "$(cat "$TEST_ENABLED_FILE")" = 0 ]
! grep -F '# BEGIN STEALTH-ADBLOCK MANAGED' "$TEST_UNBOUND_EXT" >/dev/null
grep -F 'local-zone: "home.arpa." transparent' "$TEST_UNBOUND_EXT" >/dev/null
cmp -s "$TEST_UNBOUND_EXT" "$TEST_UNBOUND_ACTIVE_EXT"
[ ! -f "$tmp/data/active-resolver" ]
printf 'Unbound adapter lifecycle, preservation, rollback and disable: PASS\n'

# If an administrator removes the persistent extension while protection is
# active, disable must not leave the old /var/lib (tmpfs) copy effective.
run_cli enable > "$tmp/re-enable.out"
grep -F '# BEGIN STEALTH-ADBLOCK MANAGED' "$TEST_UNBOUND_EXT" >/dev/null
rm -f "$TEST_UNBOUND_EXT"
[ -s "$TEST_UNBOUND_ACTIVE_EXT" ]
run_cli disable > "$tmp/disable-missing-source.out"
[ -f "$TEST_UNBOUND_EXT" ]
[ ! -s "$TEST_UNBOUND_EXT" ]
[ -f "$TEST_UNBOUND_ACTIVE_EXT" ]
[ ! -s "$TEST_UNBOUND_ACTIVE_EXT" ]
[ "$(cat "$TEST_ENABLED_FILE")" = 0 ]
printf 'Unbound disable clears stale runtime extension when persistent source was removed: PASS\n'
