#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
mkdir -p "$tmp/bin" "$tmp/data" "$tmp/cache" "$tmp/run" "$tmp/crontabs"
cat > "$tmp/bin/uci" <<'EOF'
#!/bin/sh
case "$*" in
  *stealth-adblock.main.enabled*) echo 1 ;;
  *stealth-adblock.main.paused*) echo 0 ;;
  *stealth-adblock.main.refresh_interval*) echo "${TEST_INTERVAL:-28800}" ;;
  *stealth-adblock.main.refresh_on_boot*) echo 1 ;;
  *stealth-adblock.main.boot_delay*) echo 17 ;;
  *) exit 1 ;;
esac
EOF
chmod +x "$tmp/bin/uci"
export PATH="$tmp/bin:$PATH"
export STEALTH_ADBLOCK_DATA_DIR="$tmp/data"
export STEALTH_ADBLOCK_CACHE_DIR="$tmp/cache"
export STEALTH_ADBLOCK_RUNTIME_DIR="$tmp/run"
export STEALTH_ADBLOCK_CRONTAB="$tmp/crontabs/root"
. "$ROOT/packages/stealth-adblock/files/usr/lib/stealth-adblock/lib.sh"

printf 'good.example\n' > "$SA_LOCAL_ALLOW"
printf 'bad.example\n' > "$SA_LOCAL_BLOCK"
printf 'temp.example 9999999999\n' > "$SA_TEMP_ALLOW"
sa_mkdirs
[ "$(cat "$SA_LOCAL_ALLOW")" = 'good.example' ]
[ "$(cat "$SA_LOCAL_BLOCK")" = 'bad.example' ]
[ "$(cat "$SA_TEMP_ALLOW")" = 'temp.example 9999999999' ]

cat > "$SA_CRONTAB" <<'EOF'
# administrator job
*/5 * * * * /usr/bin/keep-this-job
# BEGIN STEALTH-ADBLOCK MANAGED
old managed content
# END STEALTH-ADBLOCK MANAGED
EOF
sa_schedule_update
grep -Fx '# administrator job' "$SA_CRONTAB"
grep -F '/usr/bin/keep-this-job' "$SA_CRONTAB"
grep -F '0 */8 * * * /usr/sbin/stealth-adblock refresh' "$SA_CRONTAB"
! grep -F '@reboot' "$SA_CRONTAB"
TEST_INTERVAL=900
export TEST_INTERVAL
sa_schedule_update
grep -F '*/15 * * * * /usr/sbin/stealth-adblock refresh' "$SA_CRONTAB"
cp "$SA_CRONTAB" "$SA_CRONTAB.before-invalid"
TEST_INTERVAL=3540
export TEST_INTERVAL
if sa_schedule_update 2>/dev/null; then
  echo '59-minute cron interval was incorrectly accepted' >&2
  exit 1
fi
cmp -s "$SA_CRONTAB" "$SA_CRONTAB.before-invalid"
rm -f "$SA_CRONTAB.before-invalid"
TEST_INTERVAL=28800
export TEST_INTERVAL
sa_schedule_remove
grep -Fx '# administrator job' "$SA_CRONTAB"
grep -F '/usr/bin/keep-this-job' "$SA_CRONTAB"
! grep -q 'STEALTH-ADBLOCK MANAGED' "$SA_CRONTAB"
# A live PID lock must reject a second refresh; a dead PID lock is recoverable.
sa_refresh_lock_acquire
if sa_refresh_lock_acquire 2>/dev/null; then
  echo 'second refresh unexpectedly acquired the lock' >&2
  exit 1
fi
sa_refresh_lock_release
mkdir "$SA_RUNTIME_DIR/refresh.lock"
printf '99999999\n' > "$SA_RUNTIME_DIR/refresh.lock/pid"
sa_refresh_lock_acquire
[ -d "$SA_RUNTIME_DIR/refresh.lock" ]
sa_refresh_lock_release
printf 'state preservation, cron scheduling and refresh locking: PASS\n'
