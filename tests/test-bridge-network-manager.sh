#!/bin/sh
set -eux
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM

SYS="$TMP/sys/class/net"
STATE="$TMP/state"
mkdir -p "$TMP/bin" "$SYS/br-lan/bridge" "$SYS/br-voucher/bridge" "$SYS/lan2/brport" "$SYS/lan3/brport" "$SYS/eth0.3/brport" \
        "$TMP/state-dir" "$TMP/tmp" "$TMP/lock-parent"
printf 'stp_state=0\nmulticast_snooping=0\nmulticast_querier=0\nmulticast_igmp_version=2\nmulticast_mld_version=1\n' > "$STATE"
printf '0\n' > "$SYS/br-lan/bridge/stp_state"
printf '0\n' > "$SYS/br-lan/bridge/multicast_snooping"
printf '0\n' > "$SYS/br-lan/bridge/multicast_querier"
printf '2\n' > "$SYS/br-lan/bridge/multicast_igmp_version"
printf '1\n' > "$SYS/br-lan/bridge/multicast_mld_version"
printf '0\n' > "$SYS/lan2/brport/isolated"
printf '0\n' > "$SYS/lan3/brport/isolated"
printf '0\n' > "$SYS/eth0.3/brport/isolated"
ln -s ../br-lan "$SYS/lan2/master"
ln -s ../br-lan "$SYS/lan3/master"
ln -s ../br-voucher "$SYS/eth0.3/master"
printf 'original network config\n' > "$TMP/network"
printf "network.@device[0]=device\nnetwork.@device[0].name=br-lan\nnetwork.@device[0].type=bridge\nnetwork.@device[0].ports='lan1'\nnetwork.@device[0].ports='lan2'\nnetwork.@device[0].ports='lan3'\nnetwork.lan2_dev=device\nnetwork.lan2_dev.name=lan2\nnetwork.lan3_dev=device\nnetwork.lan3_dev.name=lan3\nnetwork.@device[3]=device\nnetwork.@device[3].name='br-voucher'\nnetwork.@device[3].type='bridge'\nnetwork.@device[3].ports='eth0.3'\nnetwork.@device[4]=device\nnetwork.@device[4].name='eth0.3'\nnetwork.@device[4].type='8021q'\nnetwork.@device[4].ifname='eth0'\nnetwork.@device[4].vid='3'\nnetwork.macvlan_dev=device\nnetwork.macvlan_dev.name='mv-wan'\nnetwork.macvlan_dev.type='macvlan'\n" > "$TMP/network.show"
printf 'stp=1\nigmp_snooping=1\nmulticast_querier=1\nsnoop_igmp_version=3\nsnoop_mld_version=2\nisolate=1\n' > "$TMP/expected"
: > "$TMP/overrides"

cat > "$TMP/bin/uci" <<'UCI'
#!/bin/sh
[ "${1:-}" = -q ] && shift
cmd=${1:-}; shift 2>/dev/null || :
case "$cmd" in
  show)
    pkg=${1:-}
    if [ "$pkg" = network ]; then
      cat "$MOCK_NETWORK_SHOW"
    elif [ "$pkg" = stealth-suite ]; then
      cat <<'SHOW'
stealth-suite.bridge_manager=module
stealth-suite.lan_control=bridge_control
stealth-suite.guest_ports=bridge_port_policy
stealth-suite.voucher_ports=bridge_port_policy
SHOW
      cat "$MOCK_DEFAULTS"
    else exit 1; fi
    ;;
  get)
    key=${1:-}
    value=$(awk -F= -v k="$key" '$1==k {v=substr($0,index($0,"=")+1)} END {if(v!="") print v}' "$MOCK_OVERRIDES")
    [ -n "$value" ] || value=$(awk -F= -v k="$key" '$1==k {v=substr($0,index($0,"=")+1)} END {if(v!="") print v}' "$MOCK_DEFAULTS")
    [ -n "$value" ] || value=$(awk -F= -v k="$key" '$1==k {v=substr($0,index($0,"=")+1)} END {if(v!="") print v}' "$MOCK_NETWORK_SHOW")
    [ -n "$value" ] || exit 1
    # UCI show serializes scalar values with quotes; uci get returns the raw value.
    case "$value" in
      \'*\') value=${value#\'}; value=${value%\'} ;;
    esac
    printf '%s\n' "$value"
    ;;
  changes)
    if [ "${1:-}" = network ] && [ "${MOCK_NETWORK_STAGED:-0}" = 1 ]; then
      echo 'network.device[0].isolate=1'
    fi
    exit 0
    ;;
  revert)
    : > "$MOCK_OVERRIDES"
    ;;
  set)
    pair=${1:-}
    key=${pair%%=*}; value=${pair#*=}
    [ -n "$key" ] && [ "$key" != "$pair" ] || exit 1
    awk -F= -v k="$key" '$1!=k {print}' "$MOCK_OVERRIDES" > "$MOCK_OVERRIDES.next"
    printf '%s=%s\n' "$key" "$value" >> "$MOCK_OVERRIDES.next"
    mv "$MOCK_OVERRIDES.next" "$MOCK_OVERRIDES"
    ;;
  add) [ "${1:-}" = network ] && [ "${2:-}" = device ] || exit 1; echo unused_cfg ;;
  commit)
    [ "${1:-}" = network ] || exit 1
    cat "$MOCK_OVERRIDES" >> "$MOCK_NETWORK_CONFIG"
    while IFS='=' read -r key value; do
      printf 'commit-key=%s value=%s\\n' "$key" "$value" >> "$MOCK_COMMIT_LOG"
      case "$key" in
        network.@device\[0\].stp) printf '%s\n' "$value" > "$MOCK_SYS/br-lan/bridge/stp_state" ;;
        network.@device\[0\].igmp_snooping) printf '%s\n' "$value" > "$MOCK_SYS/br-lan/bridge/multicast_snooping" ;;
        network.@device\[0\].multicast_querier) printf '%s\n' "$value" > "$MOCK_SYS/br-lan/bridge/multicast_querier" ;;
        network.@device\[0\].snoop_igmp_version) printf '%s\n' "$value" > "$MOCK_SYS/br-lan/bridge/multicast_igmp_version" ;;
        network.@device\[0\].snoop_mld_version) printf '%s\n' "$value" > "$MOCK_SYS/br-lan/bridge/multicast_mld_version" ;;
        network.@device\[4\].isolate) printf '%s\n' "$value" > "$MOCK_SYS/eth0.3/brport/isolated" ;;

      esac
    done < "$MOCK_OVERRIDES"
    if [ "${MOCK_SUITE_DRIFT_ON_NETWORK_COMMIT:-0}" = 1 ]; then
      awk -F= '$1!="stealth-suite.guest_ports.ports" {print} $1=="stealth-suite.guest_ports.ports" {print $1"=lan2"}' "$MOCK_DEFAULTS" > "$MOCK_DEFAULTS.next"
      mv "$MOCK_DEFAULTS.next" "$MOCK_DEFAULTS"
    fi
    ;;
  *) echo "unsupported mock uci command: $cmd $*" >&2; exit 1 ;;
esac
UCI
chmod +x "$TMP/bin/uci"

cat > "$TMP/bin/ubus" <<'UBUS'
#!/bin/sh
[ "${1:-}" = call ] && [ "${2:-}" = network ] && [ "${3:-}" = reload ]
UBUS
chmod +x "$TMP/bin/ubus"

cat > "$TMP/bin/bridge" <<'BRIDGE'
#!/bin/sh
[ "$1" = link ] && [ "$2" = set ] && [ "$3" = dev ] && [ "$5" = isolated ] || exit 2
case "$6" in
        on) _value=1 ;;
        off) _value=0 ;;
        *) exit 2 ;;
esac
[ "${MOCK_BRIDGE_NOOP:-0}" = 1 ] || printf '%s\n' "$_value" > "$MOCK_SYS/$4/brport/isolated"
printf '%s %s\n' "$4" "$_value" >> "$MOCK_BRIDGE_LOG"
BRIDGE
chmod +x "$TMP/bin/bridge"
: > "$TMP/bridge.log"


cat > "$TMP/watchdog.sh" <<'WATCHDOG'
#!/bin/sh
[ "${MOCK_WATCHDOG_FAIL:-0}" != 1 ] || exit 1
printf '%s\n' "$1" > "$3"
WATCHDOG
chmod +x "$TMP/watchdog.sh"

export PATH="$TMP/bin:$PATH"
export MOCK_NETWORK_SHOW="$TMP/network.show" MOCK_NETWORK_CONFIG="$TMP/network"
export MOCK_OVERRIDES="$TMP/overrides" MOCK_DEFAULTS="$TMP/defaults" MOCK_SYS="$SYS" MOCK_BRIDGE_LOG="$TMP/bridge.log"
export MOCK_COMMIT_LOG="$TMP/commit.log"
: > "$MOCK_COMMIT_LOG"
cat > "$TMP/defaults" <<'DEFAULTS'
stealth-suite.bridge_manager.enabled=1
stealth-suite.bridge_manager.confirm_timeout=60
stealth-suite.lan_control.enabled=1
stealth-suite.lan_control.bridge=br-lan
stealth-suite.lan_control.stp=1
stealth-suite.lan_control.igmp_snooping=1
stealth-suite.lan_control.multicast_querier=1
stealth-suite.lan_control.snoop_igmp_version=3
stealth-suite.lan_control.snoop_mld_version=2
stealth-suite.guest_ports.enabled=1
stealth-suite.guest_ports.bridge=br-lan
stealth-suite.guest_ports.ports=lan2,lan3
stealth-suite.guest_ports.isolate=1
stealth-suite.voucher_ports.enabled=1
stealth-suite.voucher_ports.bridge=br-voucher
stealth-suite.voucher_ports.ports=eth0.3
stealth-suite.voucher_ports.isolate=1
DEFAULTS

export STEALTH_SUITE_BRIDGE_NETWORK_UCI_BIN=uci
export STEALTH_SUITE_BRIDGE_NETWORK_UBUS_BIN=ubus
export STEALTH_SUITE_BRIDGE_NETWORK_BRIDGE_BIN=bridge
export STEALTH_SUITE_BRIDGE_NETWORK_CONFIG="$TMP/network"
export STEALTH_SUITE_BRIDGE_NETWORK_SUITE_CONFIG="$TMP/defaults"
export STEALTH_SUITE_BRIDGE_NETWORK_STATE_DIR="$TMP/state-dir"
export STEALTH_SUITE_BRIDGE_NETWORK_TMP="$TMP/tmp"
export STEALTH_SUITE_BRIDGE_NETWORK_LOCK="$TMP/lock-parent/manager.lock"
export STEALTH_SUITE_BRIDGE_NETWORK_PENDING="$TMP/state-dir/pending"
export STEALTH_SUITE_BRIDGE_NETWORK_ACTIVE="$TMP/state-dir/active"
export STEALTH_SUITE_BRIDGE_NETWORK_BACKUP="$TMP/state-dir/network.pending.original"
export STEALTH_SUITE_BRIDGE_NETWORK_ACTIVE_BACKUP="$TMP/state-dir/network.confirmed.original"
export STEALTH_SUITE_BRIDGE_NETWORK_WATCHDOG="$TMP/watchdog.sh"
export STEALTH_SUITE_BRIDGE_NETWORK_SYS_CLASS_NET="$SYS"

. "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/bridge-network.sh"

# Anonymous UCI selectors contain glob metacharacters. A matching filename in
# the caller's working directory must not rewrite @device[n] section names.
mkdir -p "$TMP/glob"
: > "$TMP/glob/@device0"
: > "$TMP/glob/@device3"
: > "$TMP/glob/@device4"
(
        cd "$TMP/glob"
        ss_bn_find_bridge_section br-lan > "$TMP/glob/bridge-lan"
        [ "$(cat "$TMP/glob/bridge-lan")" = '@device[0]' ]
        ss_bn_find_bridge_section br-voucher > "$TMP/glob/bridge-voucher"
        [ "$(cat "$TMP/glob/bridge-voucher")" = '@device[3]' ]
        ss_bn_find_port_section eth0.3 > "$TMP/glob/vlan-port"
        [ "$(cat "$TMP/glob/vlan-port")" = '@device[4]' ]
        ss_bn_lookup_port_section eth0.3 > "$TMP/glob/vlan-restore"
        [ "$(cat "$TMP/glob/vlan-restore")" = '@device[4]' ]
        case $- in *f*) echo 'Bridge manager left pathname expansion disabled' >&2; exit 1 ;; esac
)

# Resolve newline-separated UCI device sections and preserve a pre-existing
# per-port isolate value rather than silently treating an unread section as false.
cp "$TMP/network.show" "$TMP/network.port-isolate"
printf "network.lan2_dev.isolate='1'\n" >> "$TMP/network.port-isolate"
MOCK_NETWORK_SHOW="$TMP/network.port-isolate"
export MOCK_NETWORK_SHOW
[ "$(ss_bn_port_isolate_config lan2)" = 1 ]
[ "$(ss_bn_port_isolate_config lan3)" = 0 ]
MOCK_NETWORK_SHOW="$TMP/network.show"
export MOCK_NETWORK_SHOW

# The manager supports only generic, 802.1Q and 802.1ad bridge-port sections.
if ss_bn_find_port_section mv-wan > "$TMP/unsupported-type.out" 2>&1; then
        echo 'Bridge manager accepted an unsupported typed macvlan device' >&2; exit 1
fi
grep -F 'unsupported UCI device type macvlan' "$TMP/unsupported-type.out" >/dev/null
if ss_bn_lookup_port_section mv-wan; then
        echo 'Bridge manager accepted an unsupported typed device for isolation restore' >&2; exit 1
fi

# The transaction fingerprint covers bridge-manager inputs, not unrelated Suite options.
_before_suite_sum=$(ss_bn_suite_checksum)
printf 'stealth-suite.firewall=module\nstealth-suite.firewall.enabled=1\n' >> "$MOCK_DEFAULTS"
_after_suite_sum=$(ss_bn_suite_checksum)
[ "$_before_suite_sum" = "$_after_suite_sum" ]
awk -F= '$1!="stealth-suite.guest_ports.ports" {print} $1=="stealth-suite.guest_ports.ports" {print $1"=lan2"}' "$MOCK_DEFAULTS" > "$TMP/defaults.next"
mv "$TMP/defaults.next" "$MOCK_DEFAULTS"
_changed_suite_sum=$(ss_bn_suite_checksum)
[ "$_changed_suite_sum" != "$_after_suite_sum" ]
awk -F= '$1!="stealth-suite.guest_ports.ports" {print} $1=="stealth-suite.guest_ports.ports" {print $1"=lan2,lan3"}' "$MOCK_DEFAULTS" > "$TMP/defaults.next"
mv "$TMP/defaults.next" "$MOCK_DEFAULTS"

# Dot and dot-dot are not valid interface identifiers or safe path components.
for _bad_ifname in . ..; do
        if ss_bn_valid_ifname "$_bad_ifname"; then
                echo "Bridge manager accepted unsafe interface name: $_bad_ifname" >&2; exit 1
        fi
done
if ss_bn_valid_ports_csv 'lan2,..'; then
        echo 'Bridge manager accepted dot-dot in a bridge port list' >&2; exit 1
fi
printf 'malformed|:10|60|1\n' > "$TMP/malformed-record"
if ss_bn_read_record "$TMP/malformed-record"; then
        echo 'Bridge manager accepted an empty cksum field' >&2; exit 1
fi
printf 'malformed|10:20|6x|1\n' > "$TMP/malformed-record"
if ss_bn_read_record "$TMP/malformed-record"; then
        echo 'Bridge manager accepted a malformed timeout field' >&2; exit 1
fi
printf 'v2|abc123|10:20|30:40|60|0|\n' > "$TMP/malformed-record"
if ss_bn_read_record "$TMP/malformed-record"; then
        echo 'Bridge manager accepted a truncated v2 port journal' >&2; exit 1
fi
printf 'v2|abc123|10:20|30:40|60|0|lan2\n' > "$TMP/malformed-record"
ss_bn_read_record "$TMP/malformed-record"
[ "$SS_BN_RECORD_VERSION" = 2 ]
printf 'abc123|10:20|60|0\n' > "$TMP/malformed-record"
ss_bn_read_record "$TMP/malformed-record"
[ "$SS_BN_RECORD_VERSION" = 1 ]
printf 'v4|abc123|10:20|30:40|60|0|lan2\n' > "$TMP/malformed-record"
if ss_bn_read_record "$TMP/malformed-record"; then
        echo 'Bridge manager treated an unknown journal version as legacy' >&2; exit 1
fi

# An empty lock directory can be a live process between mkdir and PID write.
# Refuse it rather than racing the process that owns the new directory.
mkdir "$STEALTH_SUITE_BRIDGE_NETWORK_LOCK"
if ss_bn_lock > "$TMP/empty-lock.out" 2>&1; then
        echo 'Bridge manager removed an ownerless lock directory' >&2; exit 1
fi
grep -F 'no safe owner PID' "$TMP/empty-lock.out" >/dev/null
[ -d "$STEALTH_SUITE_BRIDGE_NETWORK_LOCK" ]
rmdir "$STEALTH_SUITE_BRIDGE_NETWORK_LOCK"

# Recover only an unmistakably stale lock; reject a live lock owner.
mkdir "$STEALTH_SUITE_BRIDGE_NETWORK_LOCK"
printf '99999999\n' > "$STEALTH_SUITE_BRIDGE_NETWORK_LOCK/pid"
ss_bn_lock
ss_bn_unlock
[ ! -e "$STEALTH_SUITE_BRIDGE_NETWORK_LOCK" ]
ss_bn_lock
if ss_bn_lock > "$TMP/live-lock.out" 2>&1; then
        echo 'Bridge manager acquired its own live lock twice' >&2; exit 1
fi
grep -F "Another bridge-network transaction is still running (PID $$)." "$TMP/live-lock.out" >/dev/null
ss_bn_unlock
[ ! -e "$STEALTH_SUITE_BRIDGE_NETWORK_LOCK" ] || {
        echo 'Bridge manager failed to remove its released lock directory' >&2
        ls -la "$STEALTH_SUITE_BRIDGE_NETWORK_LOCK" >&2 || :
        exit 1
}

if ! ss_bn_validate > "$TMP/validate.out" 2>&1; then
        echo 'Bridge manager validation unexpectedly failed:' >&2
        cat "$TMP/validate.out" >&2
        exit 1
fi
if ! grep -F '1 bridge setting section(s), 3 bridge-port policy member(s)' "$TMP/validate.out" >/dev/null; then
        echo 'Bridge manager validation returned an unexpected inventory:' >&2
        cat "$TMP/validate.out" >&2
        exit 1
fi

# Reject the entire bridge membership list if any configured port entry is invalid.
cp "$TMP/network.show" "$TMP/network.invalid"
printf "network.@device[0].ports='bad port'\n" >> "$TMP/network.invalid"
MOCK_NETWORK_SHOW="$TMP/network.invalid"
export MOCK_NETWORK_SHOW
_lan_bridge_section=$(ss_bn_find_bridge_section br-lan)
if ss_bn_bridge_ports "$_lan_bridge_section" > "$TMP/invalid-bridge-ports.out" 2>&1; then
        echo 'Bridge network manager accepted a malformed bridge port list' >&2; exit 1
fi
MOCK_NETWORK_SHOW="$TMP/network.show"
export MOCK_NETWORK_SHOW

# A section with no ports must be rejected rather than serialized as a blank space.
if ss_bn_bridge_ports missing_section > "$TMP/empty-bridge-ports.out" 2>&1; then
        echo 'Bridge network manager accepted an empty bridge port list' >&2; exit 1
fi

if ! ss_bn_apply > "$TMP/apply.out" 2>&1; then
        echo 'Bridge Apply diagnostic:'
        cat "$TMP/apply.out"
        echo 'UCI override journal:'
        cat "$MOCK_OVERRIDES"
        echo 'UCI commit keys:'
        cat "$MOCK_COMMIT_LOG"
        echo 'br-lan sysfs state:'
        for _file in stp_state multicast_snooping multicast_querier multicast_igmp_version multicast_mld_version; do
                printf '%s=' "$_file"; cat "$SYS/br-lan/bridge/$_file"
        done
        exit 1
fi
grep -F 'applied with timed rollback' "$TMP/apply.out" >/dev/null
[ "$(cat "$SYS/lan2/brport/isolated")" = 1 ]
[ "$(cat "$SYS/lan3/brport/isolated")" = 1 ]
[ "$(cat "$SYS/eth0.3/brport/isolated")" = 1 ]
grep -F 'lan2 1' "$TMP/bridge.log" >/dev/null
grep -F 'lan3 1' "$TMP/bridge.log" >/dev/null
grep -F 'eth0.3 1' "$TMP/bridge.log" >/dev/null
grep -F 'network.lan2_dev.isolate=1' "$TMP/network" >/dev/null
grep -F 'network.lan3_dev.isolate=1' "$TMP/network" >/dev/null
grep -F 'network.@device[4].isolate=1' "$TMP/network" >/dev/null
grep -F 'network.@device[4].type=8021q' "$TMP/network" >/dev/null
[ -r "$STEALTH_SUITE_BRIDGE_NETWORK_PENDING" ]
grep -F 'v3|' "$STEALTH_SUITE_BRIDGE_NETWORK_PENDING" >/dev/null
[ "$(cat "$SYS/br-lan/bridge/stp_state")" = 1 ]
[ "$(cat "$SYS/br-lan/bridge/multicast_snooping")" = 1 ]
[ "$(cat "$SYS/br-lan/bridge/multicast_querier")" = 1 ]
[ "$(cat "$SYS/br-lan/bridge/multicast_igmp_version")" = 3 ]
[ "$(cat "$SYS/br-lan/bridge/multicast_mld_version")" = 2 ]
[ "$(cat "$SYS/lan2/brport/isolated")" = 1 ]
[ "$(cat "$SYS/lan3/brport/isolated")" = 1 ]
[ "$(cat "$SYS/eth0.3/brport/isolated")" = 1 ]

# Runtime verification must reject a selected port moved to a different bridge.
mv "$SYS/lan2/master" "$TMP/lan2.master.original"
mkdir -p "$SYS/br-other/bridge"
ln -s ../br-other "$SYS/lan2/master"
if ss_bn_verify_runtime > "$TMP/moved-port.out" 2>&1; then
        echo 'Bridge network manager accepted a port moved to another bridge' >&2; exit 1
fi
grep -F 'no longer attached to bridge br-lan' "$TMP/moved-port.out" >/dev/null
rm -f "$SYS/lan2/master"
mv "$TMP/lan2.master.original" "$SYS/lan2/master"

TOKEN=$(awk -F'|' '{if ($1 == "v3") print $2; else print $1}' "$STEALTH_SUITE_BRIDGE_NETWORK_PENDING")
if ss_bn_confirm wrong-token > "$TMP/wrong-token.out" 2>&1; then
        echo 'Bridge network manager accepted a wrong confirmation token' >&2; exit 1
fi
[ -r "$STEALTH_SUITE_BRIDGE_NETWORK_PENDING" ]
# A committed Suite policy edit after Apply must not be confirmed under the old token.
cp "$TMP/defaults" "$TMP/defaults.before-drift"
awk -F= '$1!="stealth-suite.guest_ports.ports" {print} $1=="stealth-suite.guest_ports.ports" {print $1"=lan2"}' "$TMP/defaults" > "$TMP/defaults.next"
mv "$TMP/defaults.next" "$TMP/defaults"
if ss_bn_confirm "$TOKEN" > "$TMP/suite-drift-confirm.out" 2>&1; then
        echo 'Bridge network manager confirmed after the Suite policy changed' >&2; exit 1
fi
grep -F 'Stealth Suite bridge policy changed after Apply' "$TMP/suite-drift-confirm.out" >/dev/null
mv "$TMP/defaults.before-drift" "$TMP/defaults"

ss_bn_confirm "$TOKEN" > "$TMP/confirm.out"
grep -F 'Bridge network settings confirmed' "$TMP/confirm.out" >/dev/null
[ ! -e "$STEALTH_SUITE_BRIDGE_NETWORK_PENDING" ]
grep -F 'v3|' "$STEALTH_SUITE_BRIDGE_NETWORK_ACTIVE" >/dev/null
[ -r "$STEALTH_SUITE_BRIDGE_NETWORK_ACTIVE" ]
[ -r "$STEALTH_SUITE_BRIDGE_NETWORK_ACTIVE_BACKUP" ]
ss_bn_boot > "$TMP/confirmed-boot.out"
grep -F 'Previously confirmed bridge-network settings remain configured' "$TMP/confirmed-boot.out" >/dev/null
ss_bn_status > "$TMP/confirmed-status.out"
grep -F 'Transaction: confirmed; explicit restore available' "$TMP/confirmed-status.out" >/dev/null
# Active v3 records must report bridge policy drift, but retain explicit restore.
cp "$TMP/defaults" "$TMP/defaults.before-active-drift"
awk -F= '$1!="stealth-suite.guest_ports.ports" {print} $1=="stealth-suite.guest_ports.ports" {print $1"=lan2"}' "$TMP/defaults" > "$TMP/defaults.next"
mv "$TMP/defaults.next" "$TMP/defaults"
ss_bn_status > "$TMP/active-suite-drift.out"
grep -F 'Suite policy drift detected; explicit restore remains available' "$TMP/active-suite-drift.out" >/dev/null
mv "$TMP/defaults.before-active-drift" "$TMP/defaults"
[ -r "$STEALTH_SUITE_BRIDGE_NETWORK_ACTIVE" ]
[ -r "$STEALTH_SUITE_BRIDGE_NETWORK_ACTIVE_BACKUP" ]

# Confirmed restore must not overwrite a subsequent administrator edit.
cp "$TMP/network" "$TMP/network.active"
printf 'administrator edit\n' >> "$TMP/network"
ss_bn_boot > "$TMP/drift-boot.out"
grep -F 'config drift detected; preserving administrator changes' "$TMP/drift-boot.out" >/dev/null
ss_bn_status > "$TMP/drift-status.out"
grep -F 'network UCI drift detected; administrator changes preserved' "$TMP/drift-status.out" >/dev/null
grep -F 'administrator edit' "$TMP/network" >/dev/null
if ss_bn_restore > "$TMP/drift-restore.out" 2>&1; then
        echo 'Confirmed restore overwrote network UCI drift' >&2; exit 1
fi
grep -F 'preserving administrator edits' "$TMP/drift-restore.out" >/dev/null
grep -F 'administrator edit' "$TMP/network" >/dev/null
cp "$TMP/network.active" "$TMP/network"

# A damaged restore snapshot must not be copied back or silently accepted.
cp -p "$STEALTH_SUITE_BRIDGE_NETWORK_ACTIVE_BACKUP" "$TMP/active-backup.good"
printf 'tamper\n' >> "$STEALTH_SUITE_BRIDGE_NETWORK_ACTIVE_BACKUP"
if ss_bn_restore > "$TMP/damaged-snapshot.out" 2>&1; then
        echo 'Bridge manager restored from a damaged network snapshot' >&2; exit 1
fi
grep -F 'snapshot checksum mismatch' "$TMP/damaged-snapshot.out" >/dev/null
cmp -s "$TMP/network" "$TMP/network.active"
cp -p "$TMP/active-backup.good" "$STEALTH_SUITE_BRIDGE_NETWORK_ACTIVE_BACKUP"

# Restore must use the journaled port list even if the Suite policy was disabled after confirmation.
cp "$TMP/defaults" "$TMP/defaults.before-restore"
awk -F= '$1!="stealth-suite.guest_ports.enabled" {print} $1=="stealth-suite.guest_ports.enabled" {print $1"=0"}' "$TMP/defaults" > "$TMP/defaults.next"
mv "$TMP/defaults.next" "$TMP/defaults"

ss_bn_restore > "$TMP/restore.out"
grep -F 'Original network UCI configuration restored' "$TMP/restore.out" >/dev/null
mv "$TMP/defaults.before-restore" "$TMP/defaults"
[ "$(cat "$SYS/lan2/brport/isolated")" = 0 ]
[ "$(cat "$SYS/lan3/brport/isolated")" = 0 ]
[ "$(cat "$SYS/eth0.3/brport/isolated")" = 0 ]
grep -F 'lan2 0' "$TMP/bridge.log" >/dev/null
grep -F 'lan3 0' "$TMP/bridge.log" >/dev/null
grep -F 'eth0.3 0' "$TMP/bridge.log" >/dev/null
! grep -F 'network.lan2_dev.isolate=1' "$TMP/network" >/dev/null
! grep -F 'network.lan3_dev.isolate=1' "$TMP/network" >/dev/null
! grep -F 'network.@device[4].isolate=1' "$TMP/network" >/dev/null
printf 'original network config\n' > "$TMP/expected-network"
cmp -s "$TMP/network" "$TMP/expected-network"
[ ! -e "$STEALTH_SUITE_BRIDGE_NETWORK_ACTIVE" ]
[ ! -e "$STEALTH_SUITE_BRIDGE_NETWORK_ACTIVE_BACKUP" ]

# A successful bridge netlink exit is not sufficient: verify the kernel value.
printf '1\n' > "$SYS/lan2/brport/isolated"
MOCK_BRIDGE_NOOP=1
export MOCK_BRIDGE_NOOP
if ss_bn_sync_port_isolation network 'lan2,lan3' > "$TMP/noop-isolation.out" 2>&1; then
        echo 'Bridge manager accepted a bridge netlink no-op without kernel read-back' >&2; exit 1
fi
grep -F 'isolation remained 1 after requesting 0' "$TMP/noop-isolation.out" >/dev/null
unset MOCK_BRIDGE_NOOP
printf '0\n' > "$SYS/lan2/brport/isolated"

# Reboot recovery rolls back an unconfirmed network configuration.
ss_bn_apply > "$TMP/boot-apply.out"
[ -r "$STEALTH_SUITE_BRIDGE_NETWORK_PENDING" ]
ss_bn_boot > "$TMP/boot-rollback.out"
grep -F 'Original network UCI configuration restored' "$TMP/boot-rollback.out" >/dev/null
[ ! -e "$STEALTH_SUITE_BRIDGE_NETWORK_PENDING" ]
cmp -s "$TMP/network" "$TMP/expected-network"

# A failed watchdog handshake must restore the committed network file.
MOCK_WATCHDOG_FAIL=1
export MOCK_WATCHDOG_FAIL
if ss_bn_apply > "$TMP/watchdog-fail.out" 2>&1; then
        echo 'Bridge network manager applied without a ready rollback watchdog' >&2; exit 1
fi
unset MOCK_WATCHDOG_FAIL
printf 'original network config\n' > "$TMP/expected-network"
cmp -s "$TMP/network" "$TMP/expected-network"
[ ! -e "$STEALTH_SUITE_BRIDGE_NETWORK_PENDING" ]
[ ! -e "$STEALTH_SUITE_BRIDGE_NETWORK_BACKUP" ]

# A Suite-side commit racing a network commit must trigger snapshot rollback.
cp "$TMP/defaults" "$TMP/defaults.before-race"
MOCK_SUITE_DRIFT_ON_NETWORK_COMMIT=1
export MOCK_SUITE_DRIFT_ON_NETWORK_COMMIT
if ss_bn_apply > "$TMP/suite-race.out" 2>&1; then
        echo 'Bridge manager accepted a Suite policy change during its network transaction' >&2; exit 1
fi
grep -F 'changed during network commit' "$TMP/suite-race.out" >/dev/null
unset MOCK_SUITE_DRIFT_ON_NETWORK_COMMIT
mv "$TMP/defaults.before-race" "$TMP/defaults"
printf 'original network config\n' > "$TMP/expected-network"
cmp -s "$TMP/network" "$TMP/expected-network"
[ ! -e "$STEALTH_SUITE_BRIDGE_NETWORK_PENDING" ]
[ ! -e "$STEALTH_SUITE_BRIDGE_NETWORK_BACKUP" ]
[ "$(cat "$SYS/lan2/brport/isolated")" = 0 ]
[ "$(cat "$SYS/lan3/brport/isolated")" = 0 ]

# An orphan snapshot must be reported at boot, never silently ignored.
printf 'recovery snapshot\n' > "$STEALTH_SUITE_BRIDGE_NETWORK_BACKUP"
if ss_bn_boot > "$TMP/orphan-boot.out" 2>&1; then
        echo 'Bridge network boot silently ignored an orphaned snapshot' >&2; exit 1
fi
grep -F 'without a matching transaction record' "$TMP/orphan-boot.out" >/dev/null
rm -f "$STEALTH_SUITE_BRIDGE_NETWORK_BACKUP"

# Refuse network writes when a separate administrator UCI edit is staged.
MOCK_NETWORK_STAGED=1
export MOCK_NETWORK_STAGED
if ss_bn_apply > "$TMP/staged-edit.out" 2>&1; then
        echo 'Bridge manager applied over staged network UCI changes' >&2; exit 1
fi
grep -F 'Uncommitted network UCI edits exist' "$TMP/staged-edit.out" >/dev/null
[ ! -e "$STEALTH_SUITE_BRIDGE_NETWORK_PENDING" ]
[ ! -e "$STEALTH_SUITE_BRIDGE_NETWORK_BACKUP" ]
unset MOCK_NETWORK_STAGED

# Fail closed on invalid protocol versions, port membership and isolation values.
awk -F= '$1!="stealth-suite.lan_control.snoop_mld_version" {print} $1=="stealth-suite.lan_control.snoop_mld_version" {print $1"=3"}' "$TMP/defaults" > "$TMP/defaults.next"
mv "$TMP/defaults.next" "$TMP/defaults"
if ss_bn_validate > "$TMP/invalid-version.out" 2>&1; then
        echo 'Invalid MLD version was accepted' >&2; exit 1
fi
grep -F 'MLD snooping version must be 1 or 2' "$TMP/invalid-version.out" >/dev/null
awk -F= '$1!="stealth-suite.lan_control.snoop_mld_version" {print} $1=="stealth-suite.lan_control.snoop_mld_version" {print $1"=2"}' "$TMP/defaults" > "$TMP/defaults.next"
mv "$TMP/defaults.next" "$TMP/defaults"

awk -F= '$1!="stealth-suite.guest_ports.ports" {print} $1=="stealth-suite.guest_ports.ports" {print $1"=lan2,wan0"}' "$TMP/defaults" > "$TMP/defaults.next"
mv "$TMP/defaults.next" "$TMP/defaults"
if ss_bn_validate > "$TMP/invalid-port.out" 2>&1; then
        echo 'Non-member port passed bridge isolation validation' >&2; exit 1
fi
grep -F 'is not a configured member of bridge br-lan' "$TMP/invalid-port.out" >/dev/null

awk -F= '$1!="stealth-suite.guest_ports.ports" && $1!="stealth-suite.guest_ports.isolate" {print} $1=="stealth-suite.guest_ports.ports" {print $1"=lan2,lan3"} $1=="stealth-suite.guest_ports.isolate" {print $1"=2"}' "$TMP/defaults" > "$TMP/defaults.next"
mv "$TMP/defaults.next" "$TMP/defaults"
if ss_bn_validate > "$TMP/invalid-isolate.out" 2>&1; then
        echo 'Invalid isolate value was accepted' >&2; exit 1
fi
grep -F 'isolate must be 0 or 1' "$TMP/invalid-isolate.out" >/dev/null

awk -F= '$1!="stealth-suite.bridge_manager.enabled" {print} $1=="stealth-suite.bridge_manager.enabled" {print $1"=0"}' "$TMP/defaults" > "$TMP/defaults.next"
mv "$TMP/defaults.next" "$TMP/defaults"
if ss_bn_validate > "$TMP/disabled.out" 2>&1; then
        echo 'Disabled bridge network manager validated' >&2; exit 1
fi
grep -F 'manager is disabled' "$TMP/disabled.out" >/dev/null
grep -F 'SS_BRIDGE_NETWORK_ACTIVE=' "$ROOT/packages/stealth-suite-core/files/etc/init.d/stealth-suite" >/dev/null
grep -F '[ -e "$SS_BRIDGE_NETWORK_ACTIVE" ]' "$ROOT/packages/stealth-suite-core/files/etc/init.d/stealth-suite" >/dev/null

# The actual watchdog retries a transient lock/command failure at expiry.
mkdir -p "$TMP/watchdog-bin" "$TMP/watchdog-state" "$TMP/watchdog-tmp"
cat > "$TMP/watchdog-bin/sleep" <<'SLEEP'
#!/bin/sh
exit 0
SLEEP
cat > "$TMP/watchdog-bin/cli" <<'CLI'
#!/bin/sh
[ "$1" = bridge-network ] && [ "$2" = rollback ] && [ "$3" = retrytoken ] || exit 2
_count=$(cat "$MOCK_WATCHDOG_COUNT" 2>/dev/null || echo 0)
_count=$((_count + 1))
printf '%s\n' "$_count" > "$MOCK_WATCHDOG_COUNT"
[ "$_count" -ge 2 ]
CLI
chmod +x "$TMP/watchdog-bin/sleep" "$TMP/watchdog-bin/cli"
printf 'retrytoken|1:2|30|0\n' > "$TMP/watchdog-state/pending"
export MOCK_WATCHDOG_COUNT="$TMP/watchdog-state/count"
PATH="$TMP/watchdog-bin:$PATH" \
STEALTH_SUITE_BRIDGE_NETWORK_PENDING="$TMP/watchdog-state/pending" \
STEALTH_SUITE_BRIDGE_NETWORK_TMP="$TMP/watchdog-tmp" \
STEALTH_SUITE_CLI_BIN="$TMP/watchdog-bin/cli" \
        sh "$ROOT/packages/stealth-suite-core/files/usr/lib/stealth-suite/bridge-network-watchdog.sh" \
        retrytoken 30 "$TMP/watchdog-tmp/ready"
[ "$(cat "$MOCK_WATCHDOG_COUNT")" = 2 ]

printf 'Bridge network manager validation, transactional apply/confirm/restore and fail-closed checks passed.\n'
