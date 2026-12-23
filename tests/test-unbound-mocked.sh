#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
cleanup_unbound_test() {
  rc=$?
  trap - EXIT HUP INT TERM
  if [ "$rc" -ne 0 ] && [ -n "${TEST_CHECKCONF_LOG:-}" ]; then
    printf '%s\\n' 'Unbound test failed; checker invocations follow:' >&2
    cat "$TEST_CHECKCONF_LOG" >&2 || :
    for debug_file in "$TEST_UNBOUND_ACTIVE_CONF" "$TEST_UNBOUND_EXT" "$TEST_UNBOUND_ACTIVE_EXT" "$TEST_UNBOUND_RPZ" "$TEST_UNBOUND_ACTIVE_RPZ"; do
      [ -n "$debug_file" ] && [ -e "$debug_file" ] || continue
      printf '%s\\n' "--- $debug_file ---" >&2
      ls -l "$debug_file" >&2 || :
      sed -n '1,100p' "$debug_file" >&2 || :
    done
  fi
  rm -rf "$tmp"
  exit "$rc"
}
trap cleanup_unbound_test EXIT
trap 'exit 1' HUP INT TERM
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
printf 'checker=%s arg=%s exists=%s mode=%s cwd=%s\n' "$0" "$file" "$([ -f "$file" ] && printf yes || printf no)" "$(stat -c '%a' "$file" 2>/dev/null || printf missing)" "$PWD" >> "$TEST_CHECKCONF_LOG"
[ -f "$file" ] || { printf 'missing input: %s\n' "$file" >> "$TEST_CHECKCONF_LOG"; exit 1; }
! grep -qi 'INVALID_UNBOUND_DIRECTIVE' "$file" || { printf 'invalid directive in: %s\n' "$file" >> "$TEST_CHECKCONF_LOG"; exit 1; }
if grep -Fq 'zonefile:' "$file"; then
  grep -Fq 'name: "stealth-adblock.rpz."' "$file" || exit 1
fi
include=$(sed -n 's/^[[:space:]]*include: //p' "$file" | sed -n '1p')
if [ -n "$include" ] && [ -f "$include" ] && grep -Fq 'zonefile: "stealth-adblock.rpz.conf"' "$include"; then
  [ -f "$TEST_UNBOUND_ACTIVE_RPZ" ] || { printf 'FAIL active RPZ missing: %s\\n' "$TEST_UNBOUND_ACTIVE_RPZ" >> "$TEST_CHECKCONF_LOG"; exit 1; }
  [ -f "$TEST_UNBOUND_RPZ" ] || { printf 'FAIL persistent RPZ missing: %s\\n' "$TEST_UNBOUND_RPZ" >> "$TEST_CHECKCONF_LOG"; exit 1; }
  cmp -s "$TEST_UNBOUND_RPZ" "$TEST_UNBOUND_ACTIVE_RPZ" || { printf 'FAIL persistent/runtime RPZ mismatch\\n' >> "$TEST_CHECKCONF_LOG"; exit 1; }
  IFS= read -r marker < "$TEST_UNBOUND_ACTIVE_RPZ" || { printf 'FAIL cannot read runtime RPZ marker\\n' >> "$TEST_CHECKCONF_LOG"; exit 1; }
  [ "$marker" = '; managed by Stealth AdBlock; do not edit' ] || { printf 'FAIL unexpected runtime RPZ marker: %s\\n' "$marker" >> "$TEST_CHECKCONF_LOG"; exit 1; }
fi
# The production adapter checks respip capability separately from syntax parsing.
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
    if [ -f "$TEST_UNBOUND_RPZ" ]; then
      cp "$TEST_UNBOUND_RPZ" "$TEST_UNBOUND_ACTIVE_RPZ" || exit 1
    else
      rm -f "$TEST_UNBOUND_ACTIVE_RPZ"
    fi
    {
      printf 'server:\n  port: 53\n  module-config: "respip iterator"\n'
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
export TEST_UNBOUND_RPZ="$tmp/etc/unbound/stealth-adblock.rpz.conf"
export TEST_UNBOUND_ACTIVE_RPZ="$tmp/var/lib/unbound/stealth-adblock.rpz.conf"
export TEST_UNBOUND_ACTIVE_CONF="$tmp/var/lib/unbound/unbound.conf"
export TEST_CHECKCONF_LOG="$tmp/checkconf.calls"
: > "$TEST_CHECKCONF_LOG"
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
export STEALTH_ADBLOCK_UNBOUND_RPZ="$TEST_UNBOUND_RPZ"
export STEALTH_ADBLOCK_UNBOUND_VARDIR="$tmp/var/lib/unbound"
export STEALTH_ADBLOCK_UNBOUND_ACTIVE_CONF="$tmp/var/lib/unbound/unbound.conf"
export STEALTH_ADBLOCK_UNBOUND_ACTIVE_EXT="$tmp/var/lib/unbound/unbound_ext.conf"
export STEALTH_ADBLOCK_UNBOUND_ACTIVE_RPZ="$TEST_UNBOUND_ACTIVE_RPZ"
export STEALTH_ADBLOCK_UNBOUND_CHECKCONF="$tmp/bin/unbound-checkconf"
export STEALTH_ADBLOCK_UNBOUND_DEFAULTS="$tmp/usr/lib/unbound/defaults.sh"
export STEALTH_ADBLOCK_UNBOUND_GENERATOR="$tmp/usr/lib/unbound/unbound.sh"
printf '0\n' > "$TEST_ENABLED_FILE"
printf 'ads.unbound.test\ntracker.unbound.test\n' > "$TEST_FEED_FILE"
printf 'server:\n  port: 53\n  module-config: "respip iterator"\n' > "$TEST_UNBOUND_ACTIVE_CONF"
cp "$TEST_UNBOUND_EXT" "$TEST_UNBOUND_ACTIVE_EXT"

CLI="$ROOT/packages/stealth-adblock/files/usr/sbin/stealth-adblock"
run_cli() { if [ -n "${TEST_SHELL:-}" ]; then $TEST_SHELL "$CLI" "$@"; else "$CLI" "$@"; fi; }

grep -Fq 'module-config: "respip iterator"' "$TEST_UNBOUND_ACTIVE_CONF"
if ! unbound-checkconf "$TEST_UNBOUND_ACTIVE_CONF" > "$tmp/preflight-checkconf.log" 2>&1; then
  printf 'Preflight mock unbound-checkconf failed: path=%s\\n' "$TEST_UNBOUND_ACTIVE_CONF" >&2
  ls -l "$TEST_UNBOUND_ACTIVE_CONF" >&2 || :
  cat "$TEST_UNBOUND_ACTIVE_CONF" >&2 || :
  cat "$tmp/preflight-checkconf.log" >&2 || :
  exit 1
fi
run_cli detect > "$tmp/detect.out"
grep -Fx 'unbound_adapter=available' "$tmp/detect.out" >/dev/null
run_cli status > "$tmp/status.out"
if ! grep -Fx 'cname_target_filtering=not-active' "$tmp/status.out" >/dev/null ||
   ! grep -Fx 'cname_target_verification=unbound-rpz-not-active' "$tmp/status.out" >/dev/null ||
   ! grep -F 'requires an active managed RPZ zone' "$tmp/status.out" >/dev/null; then
  printf '%s\\n' 'Unbound status assertions failed:' >&2
  cat "$tmp/status.out" >&2 || :
  printf '%s\\n' 'Mock checkconf calls:' >&2
  cat "$TEST_CHECKCONF_LOG" >&2 || :
  exit 1
fi
if ! run_cli enable > "$tmp/enable.out" 2> "$tmp/enable.err"; then
  printf '%s\\n' 'Unbound enable failed:' >&2
  cat "$tmp/enable.err" >&2 || :
  cat "$tmp/enable.out" >&2 || :
  printf '%s\\n' 'Mock checkconf invocations:' >&2
  cat "$TEST_CHECKCONF_LOG" >&2 || :
  printf '%s\\n' 'Active Unbound configuration:' >&2
  cat "$TEST_UNBOUND_ACTIVE_CONF" >&2 || :
  printf '%s\\n' 'Persistent extension:' >&2
  cat "$TEST_UNBOUND_EXT" >&2 || :
  printf '%s\\n' 'Persistent RPZ:' >&2
  cat "$TEST_UNBOUND_RPZ" >&2 || :
  exit 1
fi
[ "$(cat "$TEST_ENABLED_FILE")" = 1 ]
grep -F 'rpz:' "$TEST_UNBOUND_EXT" >/dev/null
grep -F 'name: "stealth-adblock.rpz."' "$TEST_UNBOUND_EXT" >/dev/null
grep -F 'zonefile: "stealth-adblock.rpz.conf"' "$TEST_UNBOUND_EXT" >/dev/null
grep -F 'ads.unbound.test IN CNAME .' "$TEST_UNBOUND_RPZ" >/dev/null
grep -F '*.ads.unbound.test IN CNAME .' "$TEST_UNBOUND_RPZ" >/dev/null
grep -F 'tracker.unbound.test IN CNAME .' "$TEST_UNBOUND_RPZ" >/dev/null
grep -F 'local-zone: "home.arpa." transparent' "$TEST_UNBOUND_EXT" >/dev/null
grep -Fx '# BEGIN STEALTH-ADBLOCK MANAGED' "$TEST_UNBOUND_EXT" >/dev/null
cmp -s "$TEST_UNBOUND_EXT" "$TEST_UNBOUND_ACTIVE_EXT"
cmp -s "$TEST_UNBOUND_RPZ" "$TEST_UNBOUND_ACTIVE_RPZ"
run_cli status > "$tmp/enabled-status.out"
grep -Fx 'cname_target_filtering=configured' "$tmp/enabled-status.out" >/dev/null

# RPZ PASSTHRU makes a more-specific allow exception survive a blocked parent.
run_cli rule add allow ads.unbound.test >/dev/null
grep -F 'ads.unbound.test IN CNAME rpz-passthru.' "$TEST_UNBOUND_RPZ" >/dev/null
[ "$(cat "$tmp/data/previous-kind")" = unbound ]

# A failed rollback restart must retain the currently running managed files.
cp "$TEST_UNBOUND_EXT" "$tmp/pre-rollback.ext"
cp "$TEST_UNBOUND_ACTIVE_EXT" "$tmp/pre-rollback.active.ext"
cp "$TEST_UNBOUND_RPZ" "$tmp/pre-rollback.rpz"
cp "$TEST_UNBOUND_ACTIVE_RPZ" "$tmp/pre-rollback.active.rpz"
touch "$TEST_FAIL_UNBOUND_RESTART"
if run_cli rollback > "$tmp/rollback-failure.out" 2>&1; then
  echo 'rollback unexpectedly succeeded despite Unbound restart failure' >&2
  exit 1
fi
cmp -s "$TEST_UNBOUND_EXT" "$tmp/pre-rollback.ext"
cmp -s "$TEST_UNBOUND_ACTIVE_EXT" "$tmp/pre-rollback.active.ext"
cmp -s "$TEST_UNBOUND_RPZ" "$tmp/pre-rollback.rpz"
cmp -s "$TEST_UNBOUND_ACTIVE_RPZ" "$tmp/pre-rollback.active.rpz"
rm -f "$TEST_FAIL_UNBOUND_RESTART"

run_cli rollback > "$tmp/rollback.out"
grep -F 'ads.unbound.test IN CNAME .' "$TEST_UNBOUND_RPZ" >/dev/null
! grep -F 'ads.unbound.test IN CNAME rpz-passthru.' "$TEST_UNBOUND_RPZ" >/dev/null
cmp -s "$TEST_UNBOUND_EXT" "$TEST_UNBOUND_ACTIVE_EXT"
cmp -s "$TEST_UNBOUND_RPZ" "$TEST_UNBOUND_ACTIVE_RPZ"

# A failed Unbound restart restores the persistent extension and does not
# update its last-known-good state.
cp "$TEST_UNBOUND_EXT" "$tmp/pre-failure.ext"
cp "$TEST_UNBOUND_ACTIVE_EXT" "$tmp/pre-failure.active.ext"
cp "$TEST_UNBOUND_RPZ" "$tmp/pre-failure.rpz"
cp "$TEST_UNBOUND_ACTIVE_RPZ" "$tmp/pre-failure.active.rpz"
touch "$TEST_FAIL_UNBOUND_RESTART"
if run_cli rule add block failed.unbound.test > "$tmp/failure.out" 2>&1; then
  echo 'rule update unexpectedly succeeded despite Unbound restart failure' >&2
  exit 1
fi
cmp -s "$TEST_UNBOUND_EXT" "$tmp/pre-failure.ext"
cmp -s "$TEST_UNBOUND_ACTIVE_EXT" "$tmp/pre-failure.active.ext"
cmp -s "$TEST_UNBOUND_RPZ" "$tmp/pre-failure.rpz"
cmp -s "$TEST_UNBOUND_ACTIVE_RPZ" "$tmp/pre-failure.active.rpz"
rm -f "$TEST_FAIL_UNBOUND_RESTART"

# A failed disable restart must restore both persistent and runtime copies.
cp "$TEST_UNBOUND_EXT" "$tmp/pre-disable.ext"
cp "$TEST_UNBOUND_ACTIVE_EXT" "$tmp/pre-disable.active.ext"
cp "$TEST_UNBOUND_RPZ" "$tmp/pre-disable.rpz"
cp "$TEST_UNBOUND_ACTIVE_RPZ" "$tmp/pre-disable.active.rpz"
touch "$TEST_FAIL_UNBOUND_RESTART"
if run_cli disable > "$tmp/disable-failure.out" 2>&1; then
  echo 'disable unexpectedly succeeded despite Unbound restart failure' >&2
  exit 1
fi
[ "$(cat "$TEST_ENABLED_FILE")" = 1 ]
cmp -s "$TEST_UNBOUND_EXT" "$tmp/pre-disable.ext"
cmp -s "$TEST_UNBOUND_ACTIVE_EXT" "$tmp/pre-disable.active.ext"
cmp -s "$TEST_UNBOUND_RPZ" "$tmp/pre-disable.rpz"
cmp -s "$TEST_UNBOUND_ACTIVE_RPZ" "$tmp/pre-disable.active.rpz"
rm -f "$TEST_FAIL_UNBOUND_RESTART"

# Disable removes only our RPZ include and owned zonefile, preserving user config.
run_cli disable > "$tmp/disable.out"
[ "$(cat "$TEST_ENABLED_FILE")" = 0 ]
! grep -F '# BEGIN STEALTH-ADBLOCK MANAGED' "$TEST_UNBOUND_EXT" >/dev/null
grep -F 'local-zone: "home.arpa." transparent' "$TEST_UNBOUND_EXT" >/dev/null
[ ! -e "$TEST_UNBOUND_RPZ" ]
[ ! -e "$TEST_UNBOUND_ACTIVE_RPZ" ]
cmp -s "$TEST_UNBOUND_EXT" "$TEST_UNBOUND_ACTIVE_EXT"
[ ! -f "$tmp/data/active-resolver" ]
printf 'Unbound RPZ lifecycle, preservation, rollback and disable: PASS\n'

# If an administrator removes the persistent extension while protection is
# active, disable must not leave the old /var/lib (tmpfs) copy effective.
run_cli enable > "$tmp/re-enable.out"
grep -F '# BEGIN STEALTH-ADBLOCK MANAGED' "$TEST_UNBOUND_EXT" >/dev/null
rm -f "$TEST_UNBOUND_EXT" "$TEST_UNBOUND_RPZ"
[ -s "$TEST_UNBOUND_ACTIVE_EXT" ]
[ -s "$TEST_UNBOUND_ACTIVE_RPZ" ]
run_cli disable > "$tmp/disable-missing-source.out"
[ -f "$TEST_UNBOUND_EXT" ]
[ ! -s "$TEST_UNBOUND_EXT" ]
[ -f "$TEST_UNBOUND_ACTIVE_EXT" ]
[ ! -s "$TEST_UNBOUND_ACTIVE_EXT" ]
[ ! -e "$TEST_UNBOUND_ACTIVE_RPZ" ]
[ "$(cat "$TEST_ENABLED_FILE")" = 0 ]
printf 'Unbound disable clears stale runtime extension when persistent source was removed: PASS\n'
