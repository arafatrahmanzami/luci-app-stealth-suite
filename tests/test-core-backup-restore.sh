#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
CORE="$ROOT/packages/stealth-suite-core/files"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
mkdir -p "$tmp/bin" "$tmp/etc/config" "$tmp/external" "$tmp/backups" "$tmp/runtime" "$tmp/upload" "$tmp/work"

cat > "$tmp/etc/config/stealth-suite" <<'UCI'
config core 'main'
        option enabled '1'
        option safe_mode '0'
        option diagnostics_retention_days '30'
        option collect_statistics '1'

config module 'firewall'
        option enabled '1'
        option confirm_timeout '90'

config module 'tunables'
        option enabled '1'

config tunable 'tcp_syncookies'
        option name 'net.ipv4.tcp_syncookies'
        option enabled '1'
        option value '1'

config device_label 'phone'
        option mac 'AA:BB:CC:DD:EE:01'
        option label 'Family Phone'

config device_label 'laptop'
        option mac 'AA:BB:CC:DD:EE:02'
        option label 'Work Laptop'

config filter_rule 'guest_ssh'
        option enabled '1'
        option chain 'forward'
        option action 'drop'

config mac_group 'trusted_devices'
        option enabled '1'
        option member '02:00:00:00:00:10'

config ttl_rule 'ttl_wan'
        option enabled '1'
        option chain 'postrouting'
        option value '64'

config mangle_rule 'dscp_voice'
        option enabled '1'
        option chain 'forward'
        option action 'set_dscp'
        option value '46'

config pbr_policy 'video'
        option enabled '1'
        option target 'wan'

config wan_policy 'wan_guard'
        option enabled '1'
        option input_policy 'drop'

config mwan4_strategy 'balanced'
        option enabled '1'
        option method 'weighted'

config sqm_profile 'cake'
        option enabled '1'
        option interface 'wan'

config ownership_ledger 'pbr_ownership'
        option backend 'pbr'
        option object_id 'stealth-suite-video'

config backend_ownership 'mwan4_ownership'
        option enabled '1'
        option backend 'mwan4'
        option owner 'mwan4'
        option resource 'fwmark_mask'
        option object_id 'balanced'
        option value '0x00003F00'
        option notes 'mwan4 native mark mask'
UCI
cat > "$tmp/external/pbr" <<'EXT'
config policy 'keep'
        option name 'external-package-state'
EXT
cat > "$tmp/external/mwan4" <<'EXT'
config globals 'globals'
        option keep 'true'
EXT
cp "$tmp/external/pbr" "$tmp/pbr.before"
cp "$tmp/external/mwan4" "$tmp/mwan4.before"

cat > "$tmp/bin/uci" <<'MOCK_UCI'
#!/bin/sh
[ "${1:-}" = -q ] || exit 2
shift
confdir=
if [ "${1:-}" = -c ]; then confdir=$2; shift 2; fi
cmd=${1:-}; shift || :
file=${STEALTH_SUITE_CONFIG:?}
[ -n "$confdir" ] && file="$confdir/stealth-suite"
case "$cmd" in
  show)
    [ "${1:-}" = stealth-suite ] || exit 2
    awk '
      $1 == "config" {
        type=$2; section=$3; gsub(/\047/, "", section)
        if (section == "") { print "bad anonymous section"; next }
        print "stealth-suite." section "=" type
      }
    ' "$file"
    ;;
  get)
    path=$1
    case "$path" in stealth-suite.*.*) :;; *) exit 1;; esac
    section=${path#stealth-suite.}; section=${section%%.*}
    key=${path##*.}
    awk -v wanted="$section" -v key="$key" '
      $1 == "config" { current=$3; gsub(/\047/, "", current); next }
      $1 == "option" && current == wanted && $2 == key {
        sub(/^[ \t]+/, "")
        sub(/^option[ \t]+[^ \t]+[ \t]+/, "")
        sub(/^\047/, ""); sub(/\047[ \t]*$/, "")
        print; found=1; exit
      }
      END { if (!found) exit 1 }
    ' "$file"
    ;;
  changes)
    [ "${1:-}" = stealth-suite ] || exit 2
    if [ "${TEST_UCI_PENDING:-0}" = 1 ]; then printf '%s\n' "stealth-suite.main.enabled='1'"; fi
    exit 0
    ;;
  set)
    assignment=$1; path=${assignment%%=*}; value=${assignment#*=}
    section=${path#stealth-suite.}; section=${section%%.*}; key=${path##*.}
    awk -v wanted="$section" -v key="$key" -v value="$value" '
      $1 == "config" { current=$3; gsub(/\047/, "", current) }
      $1 == "option" && current == wanted && $2 == key {
        print "        option " key " \047" value "\047"; changed=1; next
      }
      { print }
      END { if (!changed) exit 1 }
    ' "$file" > "$file.new" || { rm -f "$file.new"; exit 1; }
    mv "$file.new" "$file"
    ;;
  commit) :;;
  revert) echo 'unexpected UCI revert would discard pending administrator edits' >&2; exit 2;;
  *) echo "unexpected uci command: $cmd $*" >&2; exit 2;;
esac
MOCK_UCI
chmod +x "$tmp/bin/uci"
if [ "${STEALTH_SUITE_TEST_BUSYBOX:-0}" = 1 ]; then
  cat > "$tmp/bin/awk" <<'BUSYBOX_AWK'
#!/bin/sh
exec busybox awk "$@"
BUSYBOX_AWK
  cat > "$tmp/bin/sha256sum" <<'BUSYBOX_SHA256'
#!/bin/sh
exec busybox sha256sum "$@"
BUSYBOX_SHA256
  chmod +x "$tmp/bin/awk" "$tmp/bin/sha256sum"
fi
export PATH="$tmp/bin:/usr/bin:/bin"
export STEALTH_SUITE_LIB_DIR="$CORE/usr/lib/stealth-suite"
export STEALTH_SUITE_CONFIG="$tmp/etc/config/stealth-suite"
export STEALTH_SUITE_BACKUP_DIR="$tmp/backups"
export STEALTH_SUITE_BACKUP_WORK_DIR="$tmp/work"
export STEALTH_SUITE_BACKUP_UPLOAD_DIR="$tmp/upload"

CLI="$CORE/usr/sbin/stealth-suite"
run_cli() {
  if [ "${STEALTH_SUITE_TEST_BUSYBOX:-0}" = 1 ]; then busybox ash "$CLI" "$@"; else "$CLI" "$@"; fi
}
run_cli backup create stealth-suite-core-test.tar.gz > "$tmp/create.out"
archive="$tmp/backups/stealth-suite-core-test.tar.gz"
[ -s "$archive" ]
cp "$STEALTH_SUITE_CONFIG" "$tmp/core-before-validation"
run_cli backup validate "$archive" > "$tmp/validate.out"
grep -F 'Core backup validated. No live configuration or runtime state was changed.' "$tmp/validate.out" >/dev/null
cmp -s "$tmp/core-before-validation" "$STEALTH_SUITE_CONFIG"
grep -F 'Core backup created:' "$tmp/create.out" >/dev/null
tar -tzf "$archive" > "$tmp/list"
grep -Fqx 'stealth-suite-core/config/stealth-suite' "$tmp/list"
if grep -E '(^|/)(dhcp|firewall|pbr|mwan3|mwan4|sqm)$' "$tmp/list" >/dev/null; then
  echo 'core archive included external package configuration' >&2; exit 1
fi

# Change the live core config and restore. External UCI files are compared byte-for-byte.
cat > "$STEALTH_SUITE_CONFIG" <<'UCI'
config core 'main'
        option enabled '0'
        option safe_mode '1'
        option diagnostics_retention_days '7'
        option collect_statistics '0'
config module 'firewall'
        option enabled '0'
        option confirm_timeout '90'
config module 'tunables'
        option enabled '0'
config tunable 'tcp_syncookies'
        option name 'net.ipv4.tcp_syncookies'
        option enabled '0'
        option value '1'
UCI
run_cli backup restore "$archive" > "$tmp/restore.out"
grep -F 'Core configuration restored.' "$tmp/restore.out" >/dev/null
grep -F 'No DNS, firewall, routing, SQM, presence, tunables or external package service was reloaded or activated.' "$tmp/restore.out" >/dev/null
# All definitions and labels come back, while module activation is disabled.
grep -F "option enabled '0'" "$STEALTH_SUITE_CONFIG" >/dev/null
grep -F "option safe_mode '1'" "$STEALTH_SUITE_CONFIG" >/dev/null
grep -F "option label 'Family Phone'" "$STEALTH_SUITE_CONFIG" >/dev/null
grep -F "option label 'Work Laptop'" "$STEALTH_SUITE_CONFIG" >/dev/null
# Rule and ownership-definition data is retained, but policy enabled flags are off.
grep -F "config pbr_policy 'video'" "$STEALTH_SUITE_CONFIG" >/dev/null
grep -A2 "config pbr_policy 'video'" "$STEALTH_SUITE_CONFIG" | grep -F "option enabled '0'" >/dev/null
grep -A2 "config filter_rule 'guest_ssh'" "$STEALTH_SUITE_CONFIG" | grep -F "option enabled '0'" >/dev/null
grep -A2 "config mac_group 'trusted_devices'" "$STEALTH_SUITE_CONFIG" | grep -F "option enabled '0'" >/dev/null
grep -A2 "config ttl_rule 'ttl_wan'" "$STEALTH_SUITE_CONFIG" | grep -F "option enabled '0'" >/dev/null
grep -A2 "config mangle_rule 'dscp_voice'" "$STEALTH_SUITE_CONFIG" | grep -F "option enabled '0'" >/dev/null
grep -A2 "config wan_policy 'wan_guard'" "$STEALTH_SUITE_CONFIG" | grep -F "option enabled '0'" >/dev/null
grep -A2 "config mwan4_strategy 'balanced'" "$STEALTH_SUITE_CONFIG" | grep -F "option enabled '0'" >/dev/null
grep -A2 "config sqm_profile 'cake'" "$STEALTH_SUITE_CONFIG" | grep -F "option enabled '0'" >/dev/null
grep -A2 "config ownership_ledger 'pbr_ownership'" "$STEALTH_SUITE_CONFIG" | grep -F "option backend 'pbr'" >/dev/null
grep -A3 "config backend_ownership 'mwan4_ownership'" "$STEALTH_SUITE_CONFIG" | grep -F "option backend 'mwan4'" >/dev/null
grep -A10 "config backend_ownership 'mwan4_ownership'" "$STEALTH_SUITE_CONFIG" | grep -F "option enabled '0'" >/dev/null
grep -A10 "config backend_ownership 'mwan4_ownership'" "$STEALTH_SUITE_CONFIG" | grep -F "option value '0x00003F00'" >/dev/null
cmp -s "$tmp/external/pbr" "$tmp/pbr.before"
cmp -s "$tmp/external/mwan4" "$tmp/mwan4.before"
# A staged administrator change must block restore rather than be discarded.
cp "$STEALTH_SUITE_CONFIG" "$tmp/live-before-pending-restore"
TEST_UCI_PENDING=1
export TEST_UCI_PENDING
if run_cli backup restore "$archive" > "$tmp/pending-restore.out" 2>&1; then
  echo 'restore discarded pending administrator UCI changes' >&2; exit 1
fi
grep -F 'Pending Stealth Suite UCI changes exist' "$tmp/pending-restore.out" >/dev/null
cmp -s "$tmp/live-before-pending-restore" "$STEALTH_SUITE_CONFIG"
unset TEST_UCI_PENDING
# Restore must have created a verified pre-restore checkpoint.
find "$tmp/backups" -maxdepth 1 -type f -name 'stealth-suite-core-pre-restore-*.tar.gz' | grep -q .

# Invalid archive checksum must be rejected without modifying live config.
cp "$STEALTH_SUITE_CONFIG" "$tmp/live.before-bad"
mkdir -p "$tmp/tamper"
tar -xzf "$archive" -C "$tmp/tamper"
printf '\n# tamper\n' >> "$tmp/tamper/stealth-suite-core/config/stealth-suite"
tar -czf "$tmp/tamper.tar.gz" -C "$tmp/tamper" stealth-suite-core
if run_cli backup restore "$tmp/tamper.tar.gz" > "$tmp/tamper.out" 2>&1; then
  echo 'tampered core archive unexpectedly restored' >&2; exit 1
fi
grep -F 'checksum verification failed' "$tmp/tamper.out" >/dev/null
cmp -s "$STEALTH_SUITE_CONFIG" "$tmp/live.before-bad"


# Correctly checksummed archives with an invalid ownership-ledger mark mask are rejected.
mkdir -p "$tmp/invalid-ledger"
tar -xzf "$archive" -C "$tmp/invalid-ledger"
sed "s/option value '0x00003F00'/option value '0x100000000'/" \
  "$tmp/invalid-ledger/stealth-suite-core/config/stealth-suite" > "$tmp/invalid-ledger/config.new"
mv "$tmp/invalid-ledger/config.new" "$tmp/invalid-ledger/stealth-suite-core/config/stealth-suite"
# Recreate valid integrity metadata so semantic validation, not checksum validation, is exercised.
sha256sum "$tmp/invalid-ledger/stealth-suite-core/manifest" "$tmp/invalid-ledger/stealth-suite-core/config/stealth-suite" | sed "s|$tmp/invalid-ledger/||" > "$tmp/invalid-ledger/stealth-suite-core/checksums.sha256"
( cd "$tmp/invalid-ledger" && tar -czf "$tmp/invalid-ledger.tar.gz" stealth-suite-core )
cp "$STEALTH_SUITE_CONFIG" "$tmp/live-before-invalid-ledger"
if run_cli backup restore "$tmp/invalid-ledger.tar.gz" > "$tmp/invalid-ledger.out" 2>&1; then
  echo 'invalid backend ownership ledger unexpectedly restored' >&2; exit 1
fi
grep -F 'invalid 32-bit mark mask' "$tmp/invalid-ledger.out" >/dev/null
cmp -s "$tmp/live-before-invalid-ledger" "$STEALTH_SUITE_CONFIG"
# Correctly checksummed archives with duplicate labels are still semantically rejected.
mkdir -p "$tmp/duplicate"
tar -xzf "$archive" -C "$tmp/duplicate"
sed "s/option label 'Work Laptop'/option label 'Family Phone'/" \
  "$tmp/duplicate/stealth-suite-core/config/stealth-suite" > "$tmp/dup-config"
mv "$tmp/dup-config" "$tmp/duplicate/stealth-suite-core/config/stealth-suite"
(
  cd "$tmp/duplicate"
  sha256sum stealth-suite-core/manifest stealth-suite-core/config/stealth-suite > stealth-suite-core/checksums.sha256
)
tar -czf "$tmp/duplicate-label.tar.gz" -C "$tmp/duplicate" stealth-suite-core
if run_cli backup restore "$tmp/duplicate-label.tar.gz" > "$tmp/duplicate.out" 2>&1; then
  echo 'duplicate device labels unexpectedly restored' >&2; exit 1
fi
grep -F 'duplicate MAC addresses or duplicate labels' "$tmp/duplicate.out" >/dev/null
cmp -s "$STEALTH_SUITE_CONFIG" "$tmp/live.before-bad"

# Traversal entries and symlink archives are rejected before extraction.
mkdir -p "$tmp/traversal/stealth-suite-core/config"
cp "$archive" "$tmp/traversal/stealth-suite-core/config/dummy" 2>/dev/null || :
( cd "$tmp/traversal" && tar -czf "$tmp/traversal.tar.gz" --transform='s|stealth-suite-core/config/dummy|../outside|' stealth-suite-core )
if run_cli backup restore "$tmp/traversal.tar.gz" > "$tmp/traversal.out" 2>&1; then
  echo 'traversal core archive unexpectedly restored' >&2; exit 1
fi
[ ! -e "$tmp/outside" ]
ln -s "$archive" "$tmp/symlink.tar.gz"
if run_cli backup restore "$tmp/symlink.tar.gz" > "$tmp/symlink.out" 2>&1; then
  echo 'symlink core archive unexpectedly restored' >&2; exit 1
fi
cmp -s "$STEALTH_SUITE_CONFIG" "$tmp/live.before-bad"

# Invalid duplicate labels in live source must prevent backup creation.
sed "s/option label 'Work Laptop'/option label 'Family Phone'/" \
  "$STEALTH_SUITE_CONFIG" > "$tmp/live-duplicate"
cp "$tmp/live-duplicate" "$STEALTH_SUITE_CONFIG"
if run_cli backup create stealth-suite-core-invalid.tar.gz > "$tmp/invalid-create.out" 2>&1; then
  echo 'invalid duplicate device labels unexpectedly exported' >&2; exit 1
fi
grep -F 'duplicate MAC addresses or duplicate labels' "$tmp/invalid-create.out" >/dev/null
[ ! -e "$tmp/backups/stealth-suite-core-invalid.tar.gz" ]
# A valid restore can repair invalid existing metadata; the raw pre-restore checkpoint preserves it.
run_cli backup restore "$archive" > "$tmp/repair-restore.out"
grep -F 'Core configuration restored.' "$tmp/repair-restore.out" >/dev/null
grep -F "option label 'Family Phone'" "$STEALTH_SUITE_CONFIG" >/dev/null

printf 'core backup export/import, checksums, activation isolation, ownership boundary and label validation: PASS\n'
