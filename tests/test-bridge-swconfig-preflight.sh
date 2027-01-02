#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
CORE="$ROOT/packages/stealth-suite-core/files"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
SYS="$TMP/sys/class/net"
mkdir -p "$TMP/bin" "$SYS/br-lan/bridge"
printf '0\n' > "$SYS/br-lan/bridge/vlan_filtering"
printf '1\n' > "$SYS/br-lan/bridge/default_pvid"
printf '0\n' > "$SYS/br-lan/bridge/stp_state"
printf '0\n' > "$SYS/br-lan/bridge/multicast_snooping"

cat > "$TMP/bin/uci" <<'UCI'
#!/bin/sh
case "$*" in
  '-q show network')
    cat <<'SHOW'
network.@device[0]=device
network.@device[0].type='bridge'
network.@device[0].name='br-lan'
network.@switch[0]=switch
network.@switch[0].name='switch0'
network.@switch[0].enable_vlan='1'
network.@switch_vlan[0]=switch_vlan
network.@switch_vlan[0].device='switch0'
network.@switch_vlan[0].vlan='1'
network.@switch_vlan[0].vid='1'
network.@switch_vlan[0].ports='6t 4'
network.@switch_vlan[1]=switch_vlan
network.@switch_vlan[1].device='switch0'
network.@switch_vlan[1].vlan='2'
network.@switch_vlan[1].vid='2'
network.@switch_vlan[1].ports='6t 0'
network.@switch_vlan[2]=switch_vlan
network.@switch_vlan[2].device='switch0'
network.@switch_vlan[2].vlan='3'
network.@switch_vlan[2].vid='3'
network.@switch_vlan[2].ports='6t 1'
SHOW
    ;;
  *) echo "unexpected or mutating UCI call: $*" >> "$TEST_MUTATIONS"; exit 2 ;;
esac
UCI
cat > "$TMP/bin/swconfig" <<'SWCONFIG'
#!/bin/sh
case "$*" in
  list)
    echo 'Found: switch0 - mt7620'
    ;;
  'dev switch0 show')
    cat <<'SHOW'
Port 0:
        pvid: 2
        link: port:0 link:up speed:100baseT full-duplex
Port 1:
        pvid: 3
        link: port:1 link:down
Port 4:
        pvid: 1
        link: port:4 link:up speed:100baseT full-duplex
Port 6:
        pvid: 0
        link: port:6 link:up speed:1000baseT full-duplex
VLAN 1:
        vid: 1
        ports: 4 6t
VLAN 2:
        vid: 2
        ports: 0 6t
VLAN 3:
        vid: 3
        ports: 1 6t
SHOW
    ;;
  *) echo "unexpected or mutating swconfig call: $*" >> "$TEST_MUTATIONS"; exit 2 ;;
esac
SWCONFIG
cat > "$TMP/bin/bridge" <<'BRIDGE'
#!/bin/sh
[ "$*" = 'vlan show' ] || exit 2
echo 'port vlan-id'
BRIDGE
chmod 755 "$TMP/bin/uci" "$TMP/bin/swconfig" "$TMP/bin/bridge"
export TEST_MUTATIONS="$TMP/mutations"
export STEALTH_SUITE_BRIDGE_NETWORK_UCI_BIN="$TMP/bin/uci"
export STEALTH_SUITE_BRIDGE_NETWORK_SWCONFIG_BIN="$TMP/bin/swconfig"
export STEALTH_SUITE_BRIDGE_NETWORK_BRIDGE_BIN="$TMP/bin/bridge"
export STEALTH_SUITE_BRIDGE_NETWORK_SYS_CLASS_NET="$SYS"
. "$CORE/usr/lib/stealth-suite/bridge-network.sh"
ss_bn_vlan_preflight > "$TMP/report"
grep -F 'legacy_switch=switch0' "$TMP/report" >/dev/null
grep -F 'legacy_switch_port=0 pvid=2' "$TMP/report" >/dev/null
grep -F 'legacy_switch_link=0 state=up' "$TMP/report" >/dev/null
grep -F 'legacy_switch_port=1 pvid=3' "$TMP/report" >/dev/null
grep -F 'legacy_switch_port=4 pvid=1' "$TMP/report" >/dev/null
grep -F 'legacy_switch_port=6 pvid=0' "$TMP/report" >/dev/null
grep -F 'legacy_switch_link=6 state=up' "$TMP/report" >/dev/null
grep -F 'legacy_switch_vlan=1 vid=1 ports=4 6t' "$TMP/report" >/dev/null
grep -F 'legacy_switch_vlan=2 vid=2 ports=0 6t' "$TMP/report" >/dev/null
grep -F 'legacy_switch_vlan=3 vid=3 ports=1 6t' "$TMP/report" >/dev/null
grep -F 'legacy_switch_vlan_compare=switch0 vlan=1 result=match' "$TMP/report" >/dev/null
grep -F 'legacy_switch_vlan_compare=switch0 vlan=2 result=match' "$TMP/report" >/dev/null
grep -F 'legacy_switch_vlan_compare=switch0 vlan=3 result=match' "$TMP/report" >/dev/null
grep -F 'legacy_switch_vlan_consistency=switch0 result=match runtime_rows=3 uci_rows=3 matching_rows=3 switch_sections=1 enable_vlan=1' "$TMP/report" >/dev/null
# A deliberate UCI/runtime mismatch must be visible, not silently normalized.
_BAD_UCI=$("$TMP/bin/uci" -q show network | sed "s/ports='6t 0'/ports='6t 5'/")
_RUNTIME=$("$TMP/bin/swconfig" dev switch0 show)
ss_bn_legacy_switch_vlan_compare switch0 "$_RUNTIME" "$_BAD_UCI" > "$TMP/mismatch"
grep -F 'legacy_switch_vlan_compare=switch0 vlan=2 result=mismatch' "$TMP/mismatch" >/dev/null
grep -F 'legacy_switch_vlan_consistency=switch0 result=mismatch' "$TMP/mismatch" >/dev/null
# A switch with VLAN support explicitly disabled must never be reported consistent.
_DISABLED_UCI=$(printf '%s\n' "$_BAD_UCI" | sed "s/enable_vlan='1'/enable_vlan='0'/")
ss_bn_legacy_switch_vlan_compare switch0 "$_RUNTIME" "$_DISABLED_UCI" > "$TMP/disabled"
grep -F 'legacy_switch_global_consistency=switch0 result=disabled' "$TMP/disabled" >/dev/null
grep -F 'legacy_switch_vlan_consistency=switch0 result=mismatch' "$TMP/disabled" >/dev/null
grep -F 'uci_switch_section=@switch[0] type=switch' "$TMP/report" >/dev/null
grep -F 'uci_switch_vlan ports=6t 4' "$TMP/report" >/dev/null
grep -F 'uci_switch_vlan ports=6t 0' "$TMP/report" >/dev/null
grep -F 'uci_switch_vlan ports=6t 1' "$TMP/report" >/dev/null
grep -F 'No CPU-port mapping is inferred.' "$TMP/report" >/dev/null
[ ! -s "$TEST_MUTATIONS" ] || { cat "$TEST_MUTATIONS" >&2; exit 1; }
# Generic fallback fixture: when swconfig is unavailable, preserve selected
# UCI switch/switch_vlan intent but never claim a live hardware match. This
# does not describe the supplied MIR3 snapshot, which has swconfig and matching
# captured switch0 runtime/UCI VLAN rows.
SS_BN_SWCONFIG_BIN="$TMP/bin/swconfig-not-installed"
export SS_BN_SWCONFIG_BIN
ss_bn_vlan_preflight > "$TMP/no-swconfig"
grep -F 'legacy_switch_runtime=unavailable (swconfig utility missing)' "$TMP/no-swconfig" >/dev/null
grep -F 'uci_switch_section=@switch[0] type=switch' "$TMP/no-swconfig" >/dev/null
grep -F 'uci_switch enable_vlan=1' "$TMP/no-swconfig" >/dev/null
grep -F 'uci_switch_vlan ports=6t 4' "$TMP/no-swconfig" >/dev/null
grep -F 'uci_switch_vlan ports=6t 0' "$TMP/no-swconfig" >/dev/null
grep -F 'uci_switch_vlan ports=6t 1' "$TMP/no-swconfig" >/dev/null
! grep -F 'legacy_switch_vlan_consistency=' "$TMP/no-swconfig" >/dev/null
grep -F 'No CPU-port mapping is inferred.' "$TMP/no-swconfig" >/dev/null
[ ! -s "$TEST_MUTATIONS" ] || { cat "$TEST_MUTATIONS" >&2; exit 1; }

printf 'read-only legacy swconfig PVID/VLAN and netifd UCI preflight: PASS\n'
