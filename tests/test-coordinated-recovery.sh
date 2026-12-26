#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
CORE="$ROOT/packages/stealth-suite-core/files"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
mkdir -p "$tmp/bin" "$tmp/dns-runtime" "$tmp/backups" "$tmp/state" "$tmp/work"

cat > "$tmp/bin/uci" <<'UCI'
#!/bin/sh
case "$1:$2" in
  -q:changes) exit 0 ;;
  *) exit 2 ;;
esac
UCI
cat > "$tmp/core-cli" <<'CORE'
#!/bin/sh
case "$1:$2" in
  backup:create)
    mkdir -p "$STEALTH_SUITE_BACKUP_DIR"
    printf 'core snapshot %s\n' "$3" > "$STEALTH_SUITE_BACKUP_DIR/$3"
    ;;
  backup:validate) [ -s "$3" ] ;;
  backup:restore)
    printf '%s\n' "$3" >> "$RECOVERY_TEST_CORE_LOG"
    [ "${RECOVERY_TEST_FAIL_CORE:-0}" != 1 ]
    ;;
  *) exit 2 ;;
esac
CORE
cat > "$tmp/dns-cli" <<'DNS'
#!/bin/sh
case "$1:$2" in
  backup:create)
    mkdir -p "$STEALTH_ADBLOCK_BACKUP_DIR"
    printf 'dns snapshot %s\n' "$3" > "$STEALTH_ADBLOCK_BACKUP_DIR/$3"
    ;;
  backup:validate) [ -s "$3" ] ;;
  backup:restore)
    _count=0
    [ ! -f "$RECOVERY_TEST_DNS_COUNT" ] || _count=$(cat "$RECOVERY_TEST_DNS_COUNT")
    _count=$((_count + 1))
    printf '%s\n' "$_count" > "$RECOVERY_TEST_DNS_COUNT"
    printf '%s\n' "$3" >> "$RECOVERY_TEST_DNS_LOG"
    [ "$_count" != "${RECOVERY_TEST_FAIL_DNS_CALL:-0}" ]
    ;;
  *) exit 2 ;;
esac
DNS
chmod +x "$tmp/bin/uci" "$tmp/core-cli" "$tmp/dns-cli"
if [ "${TEST_TAR_BUSYBOX:-0}" = 1 ]; then
  cat > "$tmp/bin/tar" <<'TAR'
#!/bin/sh
exec busybox tar "$@"
TAR
  chmod +x "$tmp/bin/tar"
fi
export PATH="$tmp/bin:/usr/bin:/bin"
export STEALTH_SUITE_CLI="$tmp/core-cli"
export STEALTH_ADBLOCK_CLI="$tmp/dns-cli"
export STEALTH_SUITE_RECOVERY_BACKUP_DIR="$tmp/backups"
export STEALTH_SUITE_RECOVERY_STATE_DIR="$tmp/state"
export STEALTH_SUITE_RECOVERY_WORK_DIR="$tmp/work"
export STEALTH_SUITE_RECOVERY_LOCK="$tmp/recovery.lock"
export STEALTH_SUITE_FW_PENDING="$tmp/firewall/pending"
export STEALTH_SUITE_FW_LOCK="$tmp/firewall.lock"
export STEALTH_SUITE_TUNABLE_LOCK="$tmp/tunables.lock"
export STEALTH_ADBLOCK_RUNTIME_DIR="$tmp/dns-runtime"
export STEALTH_SUITE_RECOVERY_MAX_BYTES=16777216
export RECOVERY_TEST_CORE_LOG="$tmp/core-restores.log"
export RECOVERY_TEST_DNS_LOG="$tmp/dns-restores.log"
export RECOVERY_TEST_DNS_COUNT="$tmp/dns-restore-count"

ss_backup_hash() { sha256sum "$1" | awk '{ print tolower($1) }'; }
. "$CORE/usr/lib/stealth-suite/recovery.sh"
_token_one=$(ss_recovery_token)
_token_two=$(ss_recovery_token)
[ "$_token_one" != "$_token_two" ]

ss_recovery_dispatch create stealth-suite-recovery-test.tar.gz > "$tmp/create.out"
archive="$tmp/backups/stealth-suite-recovery-test.tar.gz"
[ -s "$archive" ]
tar -tzf "$archive" > "$tmp/members"
grep -Fqx 'stealth-suite-recovery/components/core.tar.gz' "$tmp/members"
grep -Fqx 'stealth-suite-recovery/components/dns.tar.gz' "$tmp/members"
if grep -E 'core-build|dns-build|core-work|dns-runtime|validation' "$tmp/members" >/dev/null; then
  echo 'recovery bundle leaked temporary staging files' >&2; exit 1
fi
tar -xOzf "$archive" stealth-suite-recovery/runtime-policy > "$tmp/runtime-policy"
grep -Fqx 'firewall_runtime=preserve-current-not-imported' "$tmp/runtime-policy"
grep -Fqx 'tunables_runtime=preserve-current-not-imported' "$tmp/runtime-policy"
grep -Fqx 'active_resolver_fragments=preserve-current-not-imported' "$tmp/runtime-policy"
grep -Fqx 'external_package_configuration=excluded' "$tmp/runtime-policy"
grep -Fqx 'service_activation=never' "$tmp/runtime-policy"

ss_recovery_dispatch validate "$archive" > "$tmp/validate.out"
grep -F 'Recovery archive validated; no live configuration was changed.' "$tmp/validate.out" >/dev/null
[ ! -s "$RECOVERY_TEST_CORE_LOG" ] && [ ! -s "$RECOVERY_TEST_DNS_LOG" ]

# Full successful coordinated restore: DNS then core, with a retained checkpoint.
ss_recovery_dispatch restore "$archive" > "$tmp/restore-success.out"
grep -F 'Coordinated DNS/core restore completed.' "$tmp/restore-success.out" >/dev/null
[ ! -e "$SS_RECOVERY_PENDING" ]
grep -F '/components/dns.tar.gz' "$RECOVERY_TEST_DNS_LOG" >/dev/null
grep -F '/components/core.tar.gz' "$RECOVERY_TEST_CORE_LOG" >/dev/null
find "$SS_RECOVERY_STATE_DIR" -maxdepth 1 -type f -name 'checkpoint-*.tar.gz' | grep -q .

# Inject a failed core restore followed by failed automatic DNS rollback.
# The journal must remain, status must identify the phase, and manual rollback
# must restore the pre-transaction core and DNS snapshots on retry.
rm -f "$RECOVERY_TEST_CORE_LOG" "$RECOVERY_TEST_DNS_LOG" "$RECOVERY_TEST_DNS_COUNT"
export RECOVERY_TEST_FAIL_CORE=1
export RECOVERY_TEST_FAIL_DNS_CALL=2
if ss_recovery_dispatch restore "$archive" > "$tmp/restore-failure.out" 2>&1; then
  echo 'coordinated restore unexpectedly succeeded despite injected failures' >&2; exit 1
fi
[ -s "$SS_RECOVERY_PENDING" ]
ss_recovery_dispatch status > "$tmp/status.out"
grep -F 'phase=rollback-required' "$tmp/status.out" >/dev/null
unset RECOVERY_TEST_FAIL_CORE RECOVERY_TEST_FAIL_DNS_CALL
ss_recovery_dispatch rollback > "$tmp/rollback.out"
grep -F 'Pre-restore checkpoint rolled back.' "$tmp/rollback.out" >/dev/null
[ ! -e "$SS_RECOVERY_PENDING" ]
[ -s "$RECOVERY_TEST_CORE_LOG" ] && [ -s "$RECOVERY_TEST_DNS_LOG" ]

printf 'coordinated recovery bundle validation, success, journal retention and rollback: PASS\n'
