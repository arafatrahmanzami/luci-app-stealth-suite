#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
CORE="$ROOT/packages/stealth-suite-core/files"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
SYS="$TMP/sys/class/net"
mkdir -p "$TMP/bin" "$SYS/br-lan/bridge" "$SYS/br-lan/brif" "$SYS/lan1" "$SYS/lan2"
ln -s "$SYS/lan1" "$SYS/br-lan/brif/lan1"
ln -s "$SYS/lan2" "$SYS/br-lan/brif/lan2"
printf '1\n' > "$SYS/br-lan/bridge/vlan_filtering"
printf '1\n' > "$SYS/br-lan/bridge/default_pvid"
printf '1\n' > "$SYS/br-lan/bridge/stp_state"
printf '1\n' > "$SYS/br-lan/bridge/multicast_snooping"
printf 'lan1\n' > "$SYS/lan1/phys_port_name"
printf '0x1\n' > "$SYS/lan1/phys_switch_id"
printf 'lan2\n' > "$SYS/lan2/phys_port_name"
printf '0x1\n' > "$SYS/lan2/phys_switch_id"
cat > "$TMP/bin/uci" <<'UCI'
#!/bin/sh
case "$*" in
  '-q show network')
    cat <<'SHOW'
network.@device[0]=device
network.@device[0].type='bridge'
network.@device[0].name='br-lan'
network.@device[0].ports='lan1' 'lan2'
network.@bridge-vlan[0]=bridge-vlan
network.@bridge-vlan[0].device='br-lan'
network.@bridge-vlan[0].vlan='1'
network.@bridge-vlan[0].local='1'
network.@bridge-vlan[0].local_pvid='1'
network.@bridge-vlan[0].ports='lan1:*' 'lan2:t'
SHOW
    ;;
  '-q get network.@bridge-vlan[0].device') echo br-lan ;;
  '-q get network.@bridge-vlan[0].vlan') echo 1 ;;
  '-q get network.@bridge-vlan[0].local') echo 1 ;;
  '-q get network.@bridge-vlan[0].local_pvid') echo 1 ;;
  '-q get network.@bridge-vlan[0].ports') echo "'lan1:*' 'lan2:t'" ;;
  *) echo "unexpected or mutating UCI call: $*" >> "$TEST_MUTATIONS"; exit 2 ;;
esac
UCI
cat > "$TMP/bin/bridge" <<'BRIDGE'
#!/bin/sh
[ "$*" = 'vlan show' ] || exit 2
cat <<'VLAN'
port              vlan-id
br-lan             1 PVID Egress Untagged
lan1               1 PVID Egress Untagged
lan2               1
VLAN
BRIDGE
chmod +x "$TMP/bin/uci" "$TMP/bin/bridge"
export PATH="$TMP/bin:$PATH"
export TEST_MUTATIONS="$TMP/mutations"
export STEALTH_SUITE_BRIDGE_NETWORK_UCI_BIN=uci
export STEALTH_SUITE_BRIDGE_NETWORK_BRIDGE_BIN=bridge
export STEALTH_SUITE_BRIDGE_NETWORK_SYS_CLASS_NET="$SYS"
. "$CORE/usr/lib/stealth-suite/bridge-network.sh"
ss_bn_vlan_preflight > "$TMP/report"
grep -F 'bridge=br-lan vlan_filtering=1 default_pvid=1' "$TMP/report" >/dev/null
grep -F 'bridge_port=lan1 kind=dsa-user-port phys_port_name=lan1 phys_switch_id=0x1' "$TMP/report" >/dev/null
grep -F 'bridge_port=lan2 kind=dsa-user-port phys_port_name=lan2 phys_switch_id=0x1' "$TMP/report" >/dev/null
grep -F 'switch_profile=dsa-switch-evidence dsa_user_ports=2 switch_id=0x1 total_bridge_ports=2' "$TMP/report" >/dev/null
grep -F 'lan1               1 PVID Egress Untagged' "$TMP/report" >/dev/null
grep -F 'section=@bridge-vlan[0] bridge=br-lan vlan=1 local=1 local_pvid=1 ports=lan1:* lan2:t' "$TMP/report" >/dev/null
grep -F 'No CPU-port mapping is inferred.' "$TMP/report" >/dev/null
[ ! -s "$TEST_MUTATIONS" ] || { cat "$TEST_MUTATIONS" >&2; exit 1; }
printf 'read-only DSA identity, bridge VLAN filtering, live membership and UCI preflight: PASS\n'
