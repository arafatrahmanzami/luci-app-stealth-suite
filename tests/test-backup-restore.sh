#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
mkdir -p "$tmp/bin" "$tmp/etc/config" "$tmp/data/cache" "$tmp/run" "$tmp/backups" "$tmp/crontabs"
if [ "${TEST_TAR_BUSYBOX:-0}" = 1 ]; then
  real_tar=$(command -v tar)
  cat > "$tmp/bin/tar" <<'TAR_WRAPPER'
#!/bin/sh
case "$*" in
  *--transform*) exec "$TEST_GNU_TAR" "$@";;
  *) exec busybox tar "$@";;
esac
TAR_WRAPPER
  chmod +x "$tmp/bin/tar"
  export TEST_GNU_TAR="$real_tar"
  export PATH="$tmp/bin:$PATH"
fi
export TEST_UCI_CONFIG="$tmp/etc/config/stealth-adblock"
export STEALTH_ADBLOCK_UCI_CONFIG="$TEST_UCI_CONFIG"
export STEALTH_ADBLOCK_DATA_DIR="$tmp/data"
export STEALTH_ADBLOCK_CACHE_DIR="$tmp/data/cache"
export STEALTH_ADBLOCK_RUNTIME_DIR="$tmp/run"
export STEALTH_ADBLOCK_BACKUP_DIR="$tmp/backups"
export STEALTH_ADBLOCK_CRONTAB="$tmp/crontabs/root"
export STEALTH_ADBLOCK_LIB_DIR="$ROOT/packages/stealth-adblock/files/usr/lib/stealth-adblock"
export STEALTH_ADBLOCK_DHCP_CONFIG="$tmp/etc/config/dhcp"
: > "$tmp/etc/config/dhcp"

cat > "$TEST_UCI_CONFIG" <<'UCI'
config core 'main'
        option enabled '0'
        option paused '1'
        option resolver 'smartdns'
        option refresh_interval '28800'
        option refresh_on_boot '1'
        option boot_delay '20'
        option statistics_enabled '0'

config source 'ads_main'
        option name 'Original Ads Feed'
        option url 'https://feeds.invalid/original.txt'
        option category 'ads'
        option action 'block'
        option enabled '1'
UCI

cat > "$tmp/bin/mv" <<'MOCK_MV'
#!/bin/sh
last=''
for arg do last=$arg; done
if [ -n "${TEST_FAIL_MV_DEST:-}" ] && [ "$last" = "$TEST_FAIL_MV_DEST" ] && [ -f "${TEST_FAIL_MV_ONCE:-}" ]; then
  rm -f "$TEST_FAIL_MV_ONCE"
  exit 1
fi
exec /bin/mv "$@"
MOCK_MV
chmod +x "$tmp/bin/mv"

cat > "$tmp/bin/uci" <<'MOCK_UCI'
#!/bin/sh
quiet=0
[ "${1:-}" = -q ] && { quiet=1; shift; }
confdir="$TEST_UCI_CONFIG"
if [ "${1:-}" = -c ]; then confdir="$2/stealth-adblock"; shift 2; fi
cmd=${1:-}; shift || :
case "$cmd" in
  show)
    [ "${1:-}" = stealth-adblock ] || exit 2
    printf 'stealth-adblock.main=core\n'
    grep -q "config source" "$confdir" && printf 'stealth-adblock.ads_main=source\n'
    ;;
  get)
    path=$1; key=${path##*.}; section=${path#stealth-adblock.}; section=${section%%.*}
    awk -v wanted_section="$section" -v key="$key" '
      $1 == "config" { current=$2; named=$3; gsub(/\047/, "", named); if (named == "") named=current; next }
      $1 == "option" && named == wanted_section && $2 == key { gsub(/\047/, "", $3); print $3; exit }
    ' "$confdir"
    ;;
  set)
    assignment=$1; path=${assignment%%=*}; value=${assignment#*=}; key=${path##*.}
    tmpfile="$confdir.new"
    awk -v key="$key" -v value="$value" '$1 == "option" && $2 == key { print "        option " key " \047" value "\047"; replaced=1; next } { print } END { if (!replaced) print "        option " key " \047" value "\047" }' "$confdir" > "$tmpfile"
    mv "$tmpfile" "$confdir"
    ;;
  commit|revert) :;;
  *) echo "unexpected uci call: $cmd $*" >&2; exit 2;;
esac
MOCK_UCI
chmod +x "$tmp/bin/uci"
export PATH="$tmp/bin:$PATH"

printf 'allow.example.test\n' > "$tmp/data/local.allow"
printf 'block.example.test\n' > "$tmp/data/local.block"
printf 'temp.example.test 1999999999\n' > "$tmp/data/temporary.allow"
printf 'B ads.example.test\nA safe.ads.example.test\n' > "$tmp/data/cache/ads_main.rules"

CLI="$ROOT/packages/stealth-adblock/files/usr/sbin/stealth-adblock"
"$CLI" backup create stealth-suite-test.tar.gz > "$tmp/create.out"
archive="$tmp/backups/stealth-suite-test.tar.gz"
[ -s "$archive" ]
cp "$TEST_UCI_CONFIG" "$tmp/dns-config-before-validation"
cp "$tmp/data/local.allow" "$tmp/dns-allow-before-validation"
cp "$tmp/data/local.block" "$tmp/dns-block-before-validation"
cp "$tmp/data/temporary.allow" "$tmp/dns-temp-before-validation"
"$CLI" backup validate "$archive" > "$tmp/validate.out"
grep -F 'DNS backup validated. No live configuration, local rules, cache or resolver state was changed.' "$tmp/validate.out" >/dev/null
cmp -s "$tmp/dns-config-before-validation" "$TEST_UCI_CONFIG"
cmp -s "$tmp/dns-allow-before-validation" "$tmp/data/local.allow"
cmp -s "$tmp/dns-block-before-validation" "$tmp/data/local.block"
cmp -s "$tmp/dns-temp-before-validation" "$tmp/data/temporary.allow"
# Validation must not initialize missing live DNS data/config directories.
rm -rf "$tmp/validation-data" "$tmp/validation-config" "$tmp/validation-runtime"
STEALTH_ADBLOCK_DATA_DIR="$tmp/validation-data" \
STEALTH_ADBLOCK_CACHE_DIR="$tmp/validation-data/cache" \
STEALTH_ADBLOCK_RUNTIME_DIR="$tmp/validation-runtime" \
STEALTH_ADBLOCK_UCI_CONFIG="$tmp/validation-config/stealth-adblock" \
  "$CLI" backup validate "$archive" > "$tmp/validate-no-init.out"
[ ! -e "$tmp/validation-data" ] && [ ! -e "$tmp/validation-config" ]
[ -d "$tmp/validation-runtime" ]
[ -z "$(find "$tmp/validation-runtime" -mindepth 1 -print -quit)" ]
# The archive cache member is recognized by basename and checked against the feed ID.
grep -F 'DNS backup validated. No live configuration, local rules, cache or resolver state was changed.' "$tmp/validate-no-init.out" >/dev/null
grep -F 'Backup created:' "$tmp/create.out" >/dev/null
tar -tzf "$archive" | grep -Fqx 'stealth-suite/config/stealth-adblock'
tar -tzf "$archive" | grep -Fqx 'stealth-suite/data/cache/ads_main.rules'

# Change the current configuration and every restored data class. Runtime
# enable/pause/resolver controls are expected to remain as currently configured.
cat > "$TEST_UCI_CONFIG" <<'UCI'
config core 'main'
        option enabled '0'
        option paused '1'
        option resolver 'smartdns'
        option refresh_interval '3600'
        option refresh_on_boot '0'
        option boot_delay '5'
        option statistics_enabled '0'
UCI
printf 'changed.allow.example\n' > "$tmp/data/local.allow"
printf 'changed.block.example\n' > "$tmp/data/local.block"
printf 'changed.example.test 1999999999\n' > "$tmp/data/temporary.allow"
printf 'B stale.example.test\n' > "$tmp/data/cache/stale.rules"
printf 'active policy marker\n' > "$tmp/data/active.conf"
printf 'do not delete this unrelated backup\n' > "$tmp/backups/keep-me.txt"
"$CLI" backup restore "$archive" > "$tmp/restore.out"
grep -F 'Backup restored.' "$tmp/restore.out" >/dev/null
grep -F "option refresh_interval '28800'" "$TEST_UCI_CONFIG" >/dev/null
grep -F "option refresh_on_boot '1'" "$TEST_UCI_CONFIG" >/dev/null
# Runtime control settings are deliberately preserved from the live router.
grep -F "option enabled '0'" "$TEST_UCI_CONFIG" >/dev/null
grep -F "option paused '1'" "$TEST_UCI_CONFIG" >/dev/null
grep -F "option resolver 'smartdns'" "$TEST_UCI_CONFIG" >/dev/null
grep -Fx 'allow.example.test' "$tmp/data/local.allow" >/dev/null
grep -Fx 'block.example.test' "$tmp/data/local.block" >/dev/null
grep -Fx 'temp.example.test 1999999999' "$tmp/data/temporary.allow" >/dev/null
grep -Fx 'B ads.example.test' "$tmp/data/cache/ads_main.rules" >/dev/null
[ ! -e "$tmp/data/cache/stale.rules" ]
grep -Fx 'active policy marker' "$tmp/data/active.conf" >/dev/null
grep -Fx 'do not delete this unrelated backup' "$tmp/backups/keep-me.txt" >/dev/null

# Force one mid-transaction replacement failure. Every earlier replacement
# must be rolled back to its pre-restore state.
cat > "$TEST_UCI_CONFIG" <<'UCI'
config core 'main'
        option enabled '0'
        option paused '1'
        option resolver 'smartdns'
        option refresh_interval '1800'
        option refresh_on_boot '0'
        option boot_delay '7'
        option statistics_enabled '0'
UCI
printf 'rollback.allow.example\n' > "$tmp/data/local.allow"
printf 'rollback.block.example\n' > "$tmp/data/local.block"
printf 'rollback.temp.example 1999999999\n' > "$tmp/data/temporary.allow"
printf 'B rollback-cache.example\n' > "$tmp/data/cache/rollback.rules"
cp "$TEST_UCI_CONFIG" "$tmp/config.before-rollback"
cp "$tmp/data/local.allow" "$tmp/allow.before-rollback"
cp "$tmp/data/local.block" "$tmp/block.before-rollback"
cp "$tmp/data/temporary.allow" "$tmp/temp.before-rollback"
cp "$tmp/data/cache/rollback.rules" "$tmp/cache.before-rollback"
export TEST_FAIL_MV_DEST="$tmp/data/local.block"
export TEST_FAIL_MV_ONCE="$tmp/fail-mv-once"
: > "$TEST_FAIL_MV_ONCE"
if "$CLI" backup restore "$archive" > "$tmp/rollback.out" 2>&1; then
  echo 'restore unexpectedly succeeded despite simulated replacement failure' >&2; exit 1
fi
unset TEST_FAIL_MV_DEST TEST_FAIL_MV_ONCE
cmp -s "$TEST_UCI_CONFIG" "$tmp/config.before-rollback"
cmp -s "$tmp/data/local.allow" "$tmp/allow.before-rollback"
cmp -s "$tmp/data/local.block" "$tmp/block.before-rollback"
cmp -s "$tmp/data/temporary.allow" "$tmp/temp.before-rollback"
cmp -s "$tmp/data/cache/rollback.rules" "$tmp/cache.before-rollback"

# Invalid/corrupt archives must be rejected before any live file is changed.
cp "$TEST_UCI_CONFIG" "$tmp/config.after-good-restore"
cp "$tmp/data/local.allow" "$tmp/allow.after-good-restore"
if "$CLI" backup restore "$tmp/missing.tar.gz" > "$tmp/missing.out" 2>&1; then
  echo 'missing archive unexpectedly restored' >&2; exit 1
fi
cmp -s "$TEST_UCI_CONFIG" "$tmp/config.after-good-restore"
cmp -s "$tmp/data/local.allow" "$tmp/allow.after-good-restore"

# A valid tar/gzip whose content no longer matches its SHA-256 manifest is
# rejected before any live file is changed.
mkdir -p "$tmp/checksum-tamper"
tar -xzf "$archive" -C "$tmp/checksum-tamper"
printf 'tampered.allow.example\n' >> "$tmp/checksum-tamper/stealth-suite/data/local.allow"
tar -czf "$tmp/checksum-tamper.tar.gz" -C "$tmp/checksum-tamper" stealth-suite
if "$CLI" backup restore "$tmp/checksum-tamper.tar.gz" > "$tmp/checksum-tamper.out" 2>&1; then
  echo 'backup with a mismatched checksum unexpectedly restored' >&2; exit 1
fi
grep -F 'checksum verification failed' "$tmp/checksum-tamper.out" >/dev/null
cmp -s "$TEST_UCI_CONFIG" "$tmp/config.after-good-restore"
cmp -s "$tmp/data/local.allow" "$tmp/allow.after-good-restore"

# A repacked and correctly checksummed archive can still be semantically
# invalid. A file:// feed URL must not enter the restored feed registry.
mkdir -p "$tmp/invalid-source"
tar -xzf "$archive" -C "$tmp/invalid-source"
sed 's#https://feeds.invalid/original.txt#file:///etc/passwd#' \
  "$tmp/invalid-source/stealth-suite/config/stealth-adblock" > "$tmp/invalid-source/config.new"
mv "$tmp/invalid-source/config.new" "$tmp/invalid-source/stealth-suite/config/stealth-adblock"
(
  cd "$tmp/invalid-source"
  sha256sum stealth-suite/manifest stealth-suite/config/stealth-adblock \
    stealth-suite/data/local.allow stealth-suite/data/local.block \
    stealth-suite/data/temporary.allow stealth-suite/data/cache/ads_main.rules \
    > stealth-suite/checksums.sha256
)
tar -czf "$tmp/invalid-source.tar.gz" -C "$tmp/invalid-source" stealth-suite
if "$CLI" backup restore "$tmp/invalid-source.tar.gz" > "$tmp/invalid-source.out" 2>&1; then
  echo 'backup with a non-HTTP(S) feed URL unexpectedly restored' >&2; exit 1
fi
grep -F 'must use an HTTP(S) URL' "$tmp/invalid-source.out" >/dev/null
cmp -s "$TEST_UCI_CONFIG" "$tmp/config.after-good-restore"
cmp -s "$tmp/data/local.allow" "$tmp/allow.after-good-restore"

mkdir -p "$tmp/evil/stealth-suite/config" "$tmp/evil/stealth-suite/data"
cp "$TEST_UCI_CONFIG" "$tmp/evil/stealth-suite/config/stealth-adblock"
: > "$tmp/evil/stealth-suite/data/local.allow"
: > "$tmp/evil/stealth-suite/data/local.block"
: > "$tmp/evil/stealth-suite/data/temporary.allow"
: > "$tmp/evil/stealth-suite/manifest"
: > "$tmp/evil/stealth-suite/checksums.sha256"
printf 'attack\n' > "$tmp/evil/outside"
# A traversal member is rejected without extraction.
( cd "$tmp/evil" && tar -czf "$tmp/traversal.tar.gz" stealth-suite --transform='s|stealth-suite/manifest|../escape|' )
if "$CLI" backup restore "$tmp/traversal.tar.gz" > "$tmp/traversal.out" 2>&1; then
  echo 'path-traversal archive unexpectedly restored' >&2; exit 1
fi
[ ! -e "$tmp/escape" ]
cmp -s "$TEST_UCI_CONFIG" "$tmp/config.after-good-restore"
cmp -s "$tmp/data/local.allow" "$tmp/allow.after-good-restore"

# Even an allowed member path is rejected when its tar type is a symlink.
mkdir -p "$tmp/link-archive/stealth-suite/config" "$tmp/link-archive/stealth-suite/data"
cp "$TEST_UCI_CONFIG" "$tmp/link-archive/stealth-suite/config/stealth-adblock"
: > "$tmp/link-archive/stealth-suite/data/local.block"
: > "$tmp/link-archive/stealth-suite/data/temporary.allow"
: > "$tmp/link-archive/stealth-suite/manifest"
: > "$tmp/link-archive/stealth-suite/checksums.sha256"
ln -s /etc/passwd "$tmp/link-archive/stealth-suite/data/local.allow"
( cd "$tmp/link-archive" && tar -czf "$tmp/symlink-member.tar.gz" stealth-suite )
if "$CLI" backup restore "$tmp/symlink-member.tar.gz" > "$tmp/symlink-member.out" 2>&1; then
  echo 'archive with a symlink member unexpectedly restored' >&2; exit 1
fi

# A symlinked archive path is rejected even if its target is otherwise valid.
ln -s "$archive" "$tmp/symlink.tar.gz"
if "$CLI" backup restore "$tmp/symlink.tar.gz" > "$tmp/symlink.out" 2>&1; then
  echo 'symlink archive unexpectedly restored' >&2; exit 1
fi

printf 'backup creation, checksum validation, safe restore and failure isolation: PASS\n'
