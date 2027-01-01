#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
CORE="$ROOT/packages/stealth-suite-core/files"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
SYS="$TMP/sys/class/net"
mkdir -p "$TMP/bin" "$SYS"
mkdir -p "$TMP/sys/class/net/eth0" "$TMP/sys/class/net/br-lan/bridge" "$TMP/sys/class/net/br-lan/brif"
mkdir -p "$TMP/sys/class/net/lan1/brport" "$TMP/sys/class/net/lan2/brport"
mkdir -p "$TMP/sys/class/net/wlan0/wireless" "$TMP/sys/class/net/bat0/batman_adv"
mkdir -p "$TMP/sys/class/net/eth0.10" "$TMP/sys/class/net/eth0.20" "$TMP/sys/class/net/mv-wan" "$TMP/sys/class/net/mv-wan-fallback" "$TMP/sys/class/net/wwan0" "$TMP/sys/class/net/pppoe-wan" "$TMP/sys/class/net/veth0"
mkdir -p "$TMP/sys/class/net/vxlan100" "$TMP/sys/class/net/geneve100" "$TMP/sys/class/net/gretap0" "$TMP/sys/class/net/vrf-blue" "$TMP/sys/class/net/ifb0"
mkdir -p "$TMP/devices/usb1/1-1" "$TMP/drivers/qmi_wwan" "$TMP/devices/pci0000:00/0000:00:02.0" "$TMP/drivers/e1000"
mkdir -p "$TMP/sys/bus/usb/devices/1-1" "$TMP/sys/bus/usb/devices/1-1:1.0" "$TMP/sys/class/usbmisc/cdc-wdm0" "$TMP/sys/class/tty"
printf '2c7c\n' > "$TMP/sys/bus/usb/devices/1-1/idVendor"
printf '0125\n' > "$TMP/sys/bus/usb/devices/1-1/idProduct"
printf 'Quectel\n' > "$TMP/sys/bus/usb/devices/1-1/manufacturer"
printf 'RM5xx Cellular Modem\n' > "$TMP/sys/bus/usb/devices/1-1/product"
ln -s "$TMP/drivers/qmi_wwan" "$TMP/sys/bus/usb/devices/1-1:1.0/driver"
ln -s "$TMP/devices/usb1/1-1" "$TMP/sys/bus/usb/devices/1-1:1.0/device"
ln -s "$TMP/sys/bus/usb/devices/1-1:1.0" "$TMP/sys/class/usbmisc/cdc-wdm0/device"
printf '1\n' > "$TMP/sys/class/net/br-lan/bridge/stp_state"
printf '1\n' > "$TMP/sys/class/net/br-lan/bridge/vlan_filtering"
printf '1\n' > "$TMP/sys/class/net/br-lan/bridge/multicast_snooping"
printf '0\n' > "$TMP/sys/class/net/br-lan/bridge/multicast_querier"
printf '1\n' > "$TMP/sys/class/net/br-lan/bridge/default_pvid"
for pair in "eth0 1 1" "lan1 2 1" "br-lan 3 3" "eth0.10 4 1" "eth0.20 16 1" "mv-wan 5 1" "mv-wan-fallback 17 1" "veth0 18 2" "wlan0 6 6" "bat0 7 7" "wwan0 8 8" "pppoe-wan 9 9" "lan2 10 1" "vxlan100 11 1" "geneve100 12 1" "gretap0 13 1" "vrf-blue 14 14" "ifb0 15 15"; do
  set -- $pair
  printf '%s\n' "$2" > "$TMP/sys/class/net/$1/ifindex"
  printf '%s\n' "$3" > "$TMP/sys/class/net/$1/iflink"
  printf '1\n' > "$TMP/sys/class/net/$1/type"
  printf 'up\n' > "$TMP/sys/class/net/$1/operstate"
  printf '1\n' > "$TMP/sys/class/net/$1/carrier"
  printf '1500\n' > "$TMP/sys/class/net/$1/mtu"
  printf '02:00:00:00:00:01\n' > "$TMP/sys/class/net/$1/address"
done
printf '3\n' > "$TMP/sys/class/net/lan1/brport/state"
printf '0\n' > "$TMP/sys/class/net/lan1/brport/hairpin_mode"
printf '0\n' > "$TMP/sys/class/net/lan1/brport/isolated"
printf '1\n' > "$TMP/sys/class/net/lan1/brport/learning"
printf '0\n' > "$TMP/sys/class/net/lan1/brport/bpdu_guard"
printf '0\n' > "$TMP/sys/class/net/lan1/brport/root_block"
printf '1\n' > "$TMP/sys/class/net/lan1/brport/multicast_flood"
printf '0\n' > "$TMP/sys/class/net/lan1/brport/multicast_fast_leave"
printf '1\n' > "$TMP/sys/class/net/lan1/brport/multicast_router"
printf '4\n' > "$TMP/sys/class/net/lan2/brport/state"
printf '1\n' > "$TMP/sys/class/net/lan2/brport/isolated"
printf 'lan1\n' > "$TMP/sys/class/net/lan1/phys_port_name"
printf '0x1\n' > "$TMP/sys/class/net/lan1/phys_switch_id"
ln -s "$TMP/sys/class/net/br-lan" "$TMP/sys/class/net/lan1/master"
ln -s "$TMP/sys/class/net/lan1" "$TMP/sys/class/net/br-lan/brif/lan1"
ln -s "$TMP/sys/class/net/br-lan" "$TMP/sys/class/net/lan2/master"
ln -s "$TMP/sys/class/net/lan2" "$TMP/sys/class/net/br-lan/brif/lan2"
ln -s "$TMP/devices/pci0000:00/0000:00:02.0" "$TMP/sys/class/net/lan2/device"
ln -s "$TMP/drivers/e1000" "$TMP/devices/pci0000:00/0000:00:02.0/driver"
printf '512\n' > "$TMP/sys/class/net/pppoe-wan/type"
ln -s "$TMP/devices/usb1/1-1" "$TMP/sys/class/net/wwan0/device"
ln -s "$TMP/drivers/qmi_wwan" "$TMP/devices/usb1/1-1/driver"
cat > "$TMP/bin/ip" <<'IP'
#!/bin/sh
case "$*" in
  '-d -o link show dev eth0.10') echo '4: eth0.10@eth0: <BROADCAST,UP> mtu 1500 vlan protocol 802.1Q id 10 <REORDER_HDR>' ;;
  '-d -o link show dev eth0.20') echo '16: eth0.20@eth0: <BROADCAST,UP> mtu 1500 vlan protocol 802.1ad id 20 <REORDER_HDR>' ;;
  '-d -o link show dev lan1') echo '2: lan1@eth0: <BROADCAST,UP> mtu 1500' ;;
  '-d -o link show dev lan2') echo '10: lan2@eth0: <BROADCAST,UP> mtu 1500' ;;
  '-d -o link show dev lan3') echo '3: lan3@eth0: <BROADCAST,UP> mtu 1500' ;;
  '-d -o link show dev eth1macvlan0') echo '47: eth1macvlan0@eth1: <BROADCAST,UP> mtu 1500 macvlan mode bridge' ;;
  '-d -o link show dev eth1macvlan1') echo '48: eth1macvlan1@eth1: <BROADCAST,UP> mtu 1500 macvlan mode bridge' ;;
  '-d -o link show dev lan1macvlan0') echo '49: lan1macvlan0@lan1: <BROADCAST,UP> mtu 1500 macvlan mode bridge' ;;
  '-d -o link show dev lan1macvlan1') echo '50: lan1macvlan1@lan1: <BROADCAST,UP> mtu 1500 macvlan mode bridge' ;;
  '-d -o link show dev mv-wan') echo '5: mv-wan@eth0: <BROADCAST,UP> mtu 1500 macvlan mode bridge' ;;
  # Older iproute2 output may omit @parent; discovery falls back to sysfs iflink.
  '-d -o link show dev mv-wan-fallback') echo '17: mv-wan-fallback: <BROADCAST,UP> mtu 1500 macvlan mode bridge' ;;
  # iproute2 uses @ifN for a peer ifindex, not an interface-name parent.
  '-d -o link show dev veth0') echo '18: veth0@if2: <BROADCAST,UP> mtu 1500 veth addrgenmode eui64' ;;
  '-d -o link show dev vxlan100') echo '11: vxlan100: <BROADCAST,UP> mtu 1500 vxlan id 100 dev eth0' ;;
  '-d -o link show dev geneve100') echo '12: geneve100: <BROADCAST,UP> mtu 1500 geneve id 100 remote 192.0.2.1' ;;
  '-d -o link show dev gretap0') echo '13: gretap0: <BROADCAST,UP> mtu 1500 gretap remote 192.0.2.1' ;;
  '-d -o link show dev vrf-blue') echo '14: vrf-blue: <NOARP,MASTER> mtu 1500 vrf table 100' ;;
  '-d -o link show dev '*) echo "1: $6: <UP> mtu 1500" ;;
  '-4 route show default') echo 'default via 198.51.100.1 dev pppoe-wan proto static metric 10' ;;
  '-6 route show default') echo 'default via 2001:db8::1 dev wwan0 proto static metric 20' ;;
  '-4 route show table all default')
    printf '%s\n' \
      'default via 198.51.100.1 dev pppoe-wan table 100 proto static metric 10' \
      'default proto static metric 5 table 101 nexthop via 203.0.113.1 dev eth0 weight 1 nexthop via 203.0.113.2 dev lan2 weight 2 nexthop via 203.0.113.3 dev mv-wan-fallback weight 3'
    ;;
  '-6 route show table all default') echo 'default via 2001:db8::1 dev wwan0 table 200 proto static metric 20' ;;
  '-4 rule show') echo '1000: from all lookup 100' ;;
  '-6 rule show') echo '1000: from all lookup 200' ;;
  *) echo "unexpected ip discovery probe: $*" >> "$TEST_DISCOVERY_MUTATIONS"; exit 2 ;;
esac
IP
TEST_IPROUTE2_SHIM="$TMP/bin/ip"
export TEST_IPROUTE2_SHIM
# The captured Imou BusyBox ip rejects detailed link queries.
cat > "$TMP/bin/ip-busybox" <<'IP_BUSYBOX'
#!/bin/sh
case "$*" in
  '-d -o link show dev '*) echo 'unsupported ip detail' >&2; exit 1 ;;
  *) exec "$TEST_IPROUTE2_SHIM" "$@" ;;
esac
IP_BUSYBOX
cat > "$TMP/bin/ip-imou-busybox" <<'IP_IMOU_BUSYBOX'
#!/bin/sh
case "$*" in
  '-d -o link show dev '*) echo 'unsupported ip detail' >&2; exit 1 ;;
  '-4 route show table all default')
    echo 'default via 192.0.2.1 dev eth1macvlan0 table 100 proto static metric 10'
    ;;
  *) exec "$TEST_IPROUTE2_SHIM" "$@" ;;
esac
IP_IMOU_BUSYBOX
chmod 755 "$TMP/bin/ip-busybox" "$TMP/bin/ip-imou-busybox"
cat > "$TMP/bin/ubus" <<'UBUS'
#!/bin/sh
[ "$1" = call ] && [ "$2" = network.interface ] && [ "$3" = dump ] || exit 2
printf '%s\n' '{"interface":[{"interface":"wan","proto":"pppoe","l3_device":"pppoe-wan","up":true}]}'
UBUS
cat > "$TMP/bin/uci" <<'UCI'
#!/bin/sh
case "$*" in
  '-q show network') cat "$TEST_NETWORK_UCI" ;;
  '-q get firewall.@defaults[0].flow_offloading') [ -n "$SS_TEST_FLOW_OFFLOADING" ] && printf '%s\n' "$SS_TEST_FLOW_OFFLOADING" || printf '1\n' ;;
  '-q get firewall.@defaults[0].flow_offloading_hw') [ -n "$SS_TEST_FLOW_OFFLOADING_HW" ] && printf '%s\n' "$SS_TEST_FLOW_OFFLOADING_HW" || printf '1\n' ;;
  '-q show mwan3'|'-q show mwan4'|'-q show pbr') printf '%s\n' 'mwan4.wan=interface' ;;
  *) echo "unexpected UCI access: $*" >> "$TEST_DISCOVERY_MUTATIONS"; exit 2 ;;
esac
UCI
cat > "$TMP/bin/nft" <<'NFT'
#!/bin/sh
[ "$*" = 'list table inet fw4' ] || { echo "unexpected nft discovery probe: $*" >> "$TEST_DISCOVERY_MUTATIONS"; exit 2; }
if [ "$SS_TEST_NFT_MODE" = unavailable ]; then
  echo 'Operation not permitted' >&2
  exit 1
fi
cat <<'NFT_TABLE'
table inet fw4 {
        flowtable ft {
                hook ingress priority filter
                devices = { eth0, lan1 }
                flags offload
        }
        chain forward {
                type filter hook forward priority filter; policy drop;
                meta l4proto { tcp, udp } flow offload @ft;
        }
}
NFT_TABLE
NFT
cat > "$TMP/bin/iw" <<'IW'
#!/bin/sh
case "$*" in
  dev) printf '%s\n' 'phy#0' 'Interface wlan0' '  type mesh point' ;;
  'dev wlan0 info') printf '%s\n' 'Interface wlan0' '  type mesh point' ;;
  *) exit 0 ;;
esac
IW
cat > "$TMP/bin/bridge" <<'BRIDGE'
#!/bin/sh
case "$*" in
  'vlan show') printf '%s\\n' 'port              vlan-id' 'br-lan             1 PVID Egress Untagged' 'eth0.1             1 PVID Egress Untagged' 'br-voucher         1 PVID Egress Untagged' 'eth0.3             1 PVID Egress Untagged' 'lan1               10' ;;
  '-d link show')
    cat <<'LINK'
4: lan1@eth0: <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 1500 master br-lan state forwarding priority 32 cost 5
    hairpin off guard off root_block off fastleave off learning on flood on mcast_flood on bcast_flood on mcast_router 1 mcast_to_unicast off neigh_suppress off neigh_vlan_suppress off vlan_tunnel off isolated off locked off mab off
5: lan2@eth0: <NO-CARRIER,BROADCAST,MULTICAST,UP> mtu 1500 master br-pppoe state disabled priority 32 cost 100
    hairpin off guard off root_block off fastleave off learning on flood on mcast_flood on bcast_flood on mcast_router 1 mcast_to_unicast off neigh_suppress off neigh_vlan_suppress off vlan_tunnel off isolated off locked off mab off
6: lan3@eth0: <NO-CARRIER,BROADCAST,MULTICAST,UP> mtu 1500 master br-lan state disabled priority 32 cost 19
    hairpin off guard off root_block off fastleave off learning on flood on mcast_flood on bcast_flood on mcast_router 1 mcast_to_unicast off neigh_suppress off neigh_vlan_suppress off vlan_tunnel off isolated off locked off mab off
LINK
    ;;
  'mdb show') printf '%s\n' 'dev br-lan port lan1 grp 239.1.1.1 temp' 'dev br-lan port lan2 grp ff3e::1234 temp' ;;
  *) exit 2 ;;
esac
BRIDGE
cat > "$TMP/bin/swconfig" <<'SWCONFIG'
#!/bin/sh
case "$*" in
  list) echo 'Found: switch0 - mt7620' ;;
  'dev switch0 show')
    printf '%s\n' 'Global attributes:' 'arl_table: address resolution table' 'Port 0: MAC de:ad:be:ef:00:01' 'Port 4: MAC de:ad:be:ef:00:04'
    printf 'Port 0:\n'
    i=0
    while [ "$i" -lt 115 ]; do
      printf 'MIB_PRIVATE_COUNTER_%s: 0\n' "$i"
      i=$((i + 1))
    done
    cat <<'SHOW'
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
  *) exit 2 ;;
esac
SWCONFIG
cat > "$TMP/bin/batctl" <<'BATCTL'
#!/bin/sh
[ "$*" = if ] || exit 2
echo 'meshif bat0 interface lan1: active'
BATCTL
chmod +x "$TMP/bin/"*
mkdir -p "$TMP/sys/module/nft_flow_offload"
cat > "$TMP/network" <<'NETWORK'
network.wan=interface
network.wan.proto='pppoe'
network.wan.device='eth0.10'
network.wan.metric='10'
network.lte=interface
network.@interface[0]=interface
network.@interface[0].proto='dhcp'
network.@interface[0].device='eth1'
network.@interface[0].defaultroute='1'
network.@interface[1]=interface
network.@interface[1].proto='dhcp'
network.@interface[1].device='eth2'
network.@interface[1].defaultroute='0'
network.imou_wan=interface
network.imou_wan.proto='pppoe'
network.imou_wan.device='eth1'
network.bat0=interface
network.bat0.proto='batadv'
network.LAN2=interface
network.LAN2.proto='static'
network.LAN2.device='br-lan2'
network.@device[1]=device
network.@device[1].type='bridge'
network.@device[1].name='br-lan2'
network.@device[13]=device
network.@device[13].name='br-pppoe'
network.@device[13].ports='lan2'
network.@interface[2]=interface
network.@interface[2].proto='mbim'
network.@interface[2].ifname='/dev/cdc-wdm1'
network.lte.proto='qmi'
network.lte.device='/dev/cdc-wdm0'
network.@device[0]=device
network.@device[0].name='br-lan'
network.@device[0].type='bridge'
network.@device[0].ports='bat0' 'lan1' 'lan3'
network.@device[0].stp='1'
network.@device[0].igmp_snooping='1'
network.@device[0].multicast_querier='0'
network.@device[0].vlan_filtering='1'
network.@device[0].snoop_igmp_version='3'
network.@device[0].snoop_mld_version='2'
network.@bridge-vlan[0]=bridge-vlan
network.@bridge-vlan[0].device='br-lan'
network.@bridge-vlan[0].vlan='10'
network.@bridge-vlan[0].mcast_snooping='1'
network.@bridge-vlan[0].mcast_querier='0'
network.vlan10=device
network.vlan10.name='br-lan.10'
network.vlan10.type='8021q'
network.vlan10.ifname='br-lan'
network.vlan10.vid='10'
network.switch0=switch
network.@switch_vlan[0]=switch_vlan
network.@switch_vlan[0].device='switch0'
network.@switch_vlan[0].vlan='10'
network.@switch_vlan[0].ports='0t 1'
network.@switch_vlan[1]=switch_vlan
network.@switch_vlan[1].device='switch0'
network.@switch_vlan[1].vlan='1'
network.@switch_vlan[1].vid='1'
network.@switch_vlan[1].ports='6t 4'
network.@switch_vlan[2]=switch_vlan
network.@switch_vlan[2].device='switch0'
network.@switch_vlan[2].vlan='2'
network.@switch_vlan[2].vid='2'
network.@switch_vlan[2].ports='6t 0'
network.@switch_vlan[3]=switch_vlan
network.@switch_vlan[3].device='switch0'
network.@switch_vlan[3].vlan='3'
network.@switch_vlan[3].vid='3'
network.@switch_vlan[3].ports='6t 1'
network.wan.password='never-print-this-secret'
NETWORK
export PATH="$TMP/bin:$PATH"
export TEST_NETWORK_UCI="$TMP/network"
export TEST_DISCOVERY_MUTATIONS="$TMP/mutations"
export STEALTH_SUITE_LIB_DIR="$CORE/usr/lib/stealth-suite"
export STEALTH_SUITE_SYS_CLASS_NET="$TMP/sys/class/net"
export STEALTH_SUITE_SYS_BUS_USB="$TMP/sys/bus/usb/devices"
export STEALTH_SUITE_SYS_CLASS_USBMISC="$TMP/sys/class/usbmisc"
export STEALTH_SUITE_SYS_CLASS_TTY="$TMP/sys/class/tty"
export STEALTH_SUITE_IP_BIN="$TMP/bin/ip"
export STEALTH_SUITE_UCI_BIN="$TMP/bin/uci"
export STEALTH_SUITE_UBUS_BIN="$TMP/bin/ubus"
export STEALTH_SUITE_IW_BIN="$TMP/bin/iw"
export STEALTH_SUITE_BRIDGE_BIN="$TMP/bin/bridge"
export STEALTH_SUITE_SWCONFIG_BIN="$TMP/bin/swconfig"
export STEALTH_SUITE_BATCTL_BIN="$TMP/bin/batctl"
export STEALTH_SUITE_NFT_BIN="$TMP/bin/nft"
export STEALTH_SUITE_SYS_MODULE="$TMP/sys/module"
CLI="$CORE/usr/sbin/stealth-suite"
"$CLI" interfaces > "$TMP/interfaces"
grep -F '"interface":"wan"' "$TMP/interfaces" >/dev/null
grep -F 'logical=wan proto=pppoe device=eth0.10' "$TMP/interfaces" >/dev/null
grep -F 'logical=imou_wan proto=pppoe device=eth1' "$TMP/interfaces" >/dev/null
grep -F 'logical=bat0 proto=batadv' "$TMP/interfaces" >/dev/null
grep -F 'logical=lte proto=qmi device=/dev/cdc-wdm0' "$TMP/interfaces" >/dev/null
grep -F 'section=@device[0] type=device name=br-lan device=- ports=bat0 lan1 lan3 parent=- vid=- vlan=- stp=1 igmp_snooping=1 multicast_querier=0 vlan_filtering=1 snoop_igmp_version=3 snoop_mld_version=2 mcast_snooping=- mcast_querier=-' "$TMP/interfaces" >/dev/null
grep -F 'section=@device[13] type=device name=br-pppoe device=- ports=lan2 parent=- vid=- vlan=- stp=- igmp_snooping=- multicast_querier=- vlan_filtering=- snoop_igmp_version=- snoop_mld_version=- mcast_snooping=- mcast_querier=-' "$TMP/interfaces" >/dev/null
grep -F 'section=@bridge-vlan[0] type=bridge-vlan name=- device=br-lan ports=- parent=- vid=- vlan=10 stp=- igmp_snooping=- multicast_querier=- vlan_filtering=- snoop_igmp_version=- snoop_mld_version=- mcast_snooping=1 mcast_querier=0' "$TMP/interfaces" >/dev/null
grep -F 'name=br-lan kind=bridge' "$TMP/interfaces" >/dev/null
grep -F 'name=lan1 kind=dsa-switch-port' "$TMP/interfaces" >/dev/null
grep -F 'bridge_link_detail name=lan1 lower=eth0 state=forwarding hairpin=off isolated=off learning=on mcast_flood=on mcast_to_unicast=off neigh_suppress=off neigh_vlan_suppress=off vlan_tunnel=off locked=off mab=off mcast_router=1' "$TMP/interfaces" >/dev/null
grep -F 'bridge_link_detail name=lan2 lower=eth0 state=disabled' "$TMP/interfaces" >/dev/null
grep -F 'name=lan2 kind=bridge-port' "$TMP/interfaces" >/dev/null
grep -F 'name=vxlan100 kind=vxlan' "$TMP/interfaces" >/dev/null
grep -F 'name=geneve100 kind=geneve' "$TMP/interfaces" >/dev/null
grep -F 'name=gretap0 kind=gretap' "$TMP/interfaces" >/dev/null
grep -F 'name=vrf-blue kind=vrf' "$TMP/interfaces" >/dev/null
grep -F 'name=ifb0 kind=ifb' "$TMP/interfaces" >/dev/null
grep -F 'name=eth0.10 kind=802.1q-vlan' "$TMP/interfaces" >/dev/null
grep -F 'name=eth0.20 kind=802.1ad-vlan' "$TMP/interfaces" >/dev/null
grep -F 'parent=eth0' "$TMP/interfaces" >/dev/null
grep -F 'vlan_id=10' "$TMP/interfaces" >/dev/null
grep -F 'name=mv-wan kind=macvlan' "$TMP/interfaces" >/dev/null
grep -F 'name=mv-wan-fallback kind=macvlan state=up carrier=1 ifindex=17 iflink=1 parent=eth0' "$TMP/interfaces" >/dev/null
# A tunnel's iflink is not a trustworthy lower-device parent; leave it unknown.
grep -F 'name=gretap0 kind=gretap state=up carrier=1 ifindex=13 iflink=1 parent=-' "$TMP/interfaces" >/dev/null
grep -F 'name=veth0 kind=veth state=up carrier=1 ifindex=18 iflink=2 parent=-' "$TMP/interfaces" >/dev/null

grep -F 'name=wlan0 kind=wireless-mesh' "$TMP/interfaces" >/dev/null
grep -F 'name=bat0 kind=batman-adv' "$TMP/interfaces" >/dev/null
grep -F 'name=wwan0 kind=cellular-modem-netdev' "$TMP/interfaces" >/dev/null
grep -F 'usb-device=1-1 vendor=2c7c product=0125' "$TMP/interfaces" >/dev/null
grep -F 'manufacturer=Quectel product_name=RM5xx Cellular Modem drivers=qmi_wwan' "$TMP/interfaces" >/dev/null
grep -F 'modem-node=cdc-wdm0' "$TMP/interfaces" >/dev/null
grep -F 'serial/IMEI/SIM data is not read' "$TMP/interfaces" >/dev/null
grep -F 'switch_vlan' "$TMP/interfaces" >/dev/null
grep -F 'Found: switch0 - mt7620' "$TMP/interfaces" >/dev/null
grep -F 'switch_port=0 pvid=2 link=up speed=100baseT' "$TMP/interfaces" >/dev/null
grep -F 'switch_port=4 pvid=1 link=up speed=100baseT' "$TMP/interfaces" >/dev/null
grep -F 'switch_port=1 pvid=3 link=down speed=-' "$TMP/interfaces" >/dev/null
grep -F 'switch_port=6 pvid=0 link=up speed=1000baseT' "$TMP/interfaces" >/dev/null
grep -F 'switch_vlan=1 vid=1 ports=4 6t' "$TMP/interfaces" >/dev/null
grep -F 'switch_vlan=2 vid=2 ports=0 6t' "$TMP/interfaces" >/dev/null
grep -F 'switch_vlan=3 vid=3 ports=1 6t' "$TMP/interfaces" >/dev/null
if grep -F 'de:ad:be:ef:00:01' "$TMP/interfaces" >/dev/null; then
  echo "swconfig ARL MAC data leaked into discovery output" >&2
  exit 1
fi
if grep -F 'MIB_PRIVATE_COUNTER_' "$TMP/interfaces" >/dev/null; then
  echo "swconfig MIB counter data leaked into discovery output" >&2
  exit 1
fi
grep -F 'section=switch0 type=switch' "$TMP/interfaces" >/dev/null
grep -F 'section=@switch_vlan[1] type=switch_vlan name=- device=switch0 ports=6t 4 parent=- vid=1 vlan=1 stp=- igmp_snooping=- multicast_querier=- vlan_filtering=- snoop_igmp_version=- snoop_mld_version=- mcast_snooping=- mcast_querier=-' "$TMP/interfaces" >/dev/null
grep -F 'section=@switch_vlan[2] type=switch_vlan name=- device=switch0 ports=6t 0 parent=- vid=2 vlan=2 stp=- igmp_snooping=- multicast_querier=- vlan_filtering=- snoop_igmp_version=- snoop_mld_version=- mcast_snooping=- mcast_querier=-' "$TMP/interfaces" >/dev/null
grep -F 'section=@switch_vlan[3] type=switch_vlan name=- device=switch0 ports=6t 1 parent=- vid=3 vlan=3 stp=- igmp_snooping=- multicast_querier=- vlan_filtering=- snoop_igmp_version=- snoop_mld_version=- mcast_snooping=- mcast_querier=-' "$TMP/interfaces" >/dev/null
grep -F 'eth0.1             1 PVID Egress Untagged' "$TMP/interfaces" >/dev/null
grep -F 'eth0.3             1 PVID Egress Untagged' "$TMP/interfaces" >/dev/null
grep -F 'device=switch0' "$TMP/interfaces" >/dev/null
grep -F 'lan1               10' "$TMP/interfaces" >/dev/null
grep -F 'bridge=br-lan stp_state=1 vlan_filtering=1 multicast_snooping_igmp_mld=1 multicast_querier=0 default_pvid=1' "$TMP/interfaces" >/dev/null
grep -F 'bridge_port=lan1 bridge=br-lan state=3(forwarding) hairpin_mode=0 isolated=0 learning=1 bpdu_guard=0 root_block=0 multicast_flood=1 multicast_fast_leave=0 multicast_router=1' "$TMP/interfaces" >/dev/null
grep -F 'bridge_port=lan2 bridge=br-lan state=4(blocking) hairpin_mode=unknown isolated=1' "$TMP/interfaces" >/dev/null
grep -F 'dev br-lan port lan1 grp 239.1.1.1 temp' "$TMP/interfaces" >/dev/null
grep -F 'dev br-lan port lan2 grp ff3e::1234 temp' "$TMP/interfaces" >/dev/null
grep -F 'default via 198.51.100.1 dev pppoe-wan' "$TMP/interfaces" >/dev/null
grep -F 'uci_flow_offloading_software=enabled' "$TMP/interfaces" >/dev/null
grep -F 'uci_flow_offloading_hardware=enabled' "$TMP/interfaces" >/dev/null
grep -F 'nft_flow_offload_module=present' "$TMP/interfaces" >/dev/null
grep -F 'fw4_flowtable_state=present' "$TMP/interfaces" >/dev/null
grep -F 'fw4_flowtable_declarations=1' "$TMP/interfaces" >/dev/null
grep -F 'fw4_flow_offload_rules=1' "$TMP/interfaces" >/dev/null
grep -F 'fw4_flow_offload_flags=1' "$TMP/interfaces" >/dev/null
grep -F 'devices = { eth0, lan1 }' "$TMP/interfaces" >/dev/null
if grep -F 'never-print-this-secret' "$TMP/interfaces" >/dev/null; then
  echo 'network password leaked into topology report' >&2; exit 1
fi
"$CLI" wan discover > "$TMP/wan"
grep -F 'default via 198.51.100.1 dev pppoe-wan' "$TMP/wan" >/dev/null
grep -F 'default via 2001:db8::1 dev wwan0' "$TMP/wan" >/dev/null
grep -F 'wan_route_candidate family=ipv4 dev=pppoe-wan gateway=198.51.100.1 table=100 proto=static metric=10 src=- weight=- link_kind=ppp operstate=up carrier=1 parent=- master=- evidence=active-kernel-default-route' "$TMP/wan" >/dev/null
grep -F 'wan_route_candidate family=ipv4 dev=eth0 gateway=203.0.113.1 table=101 proto=static metric=5 src=- weight=1 link_kind=ethernet-or-virtual operstate=up carrier=1 parent=- master=- evidence=active-kernel-default-route' "$TMP/wan" >/dev/null
grep -F 'wan_route_candidate family=ipv4 dev=lan2 gateway=203.0.113.2 table=101 proto=static metric=5 src=- weight=2 link_kind=bridge-port operstate=up carrier=1 parent=eth0 master=br-lan evidence=active-kernel-default-route' "$TMP/wan" >/dev/null
grep -F 'wan_route_candidate family=ipv4 dev=mv-wan-fallback gateway=203.0.113.3 table=101 proto=static metric=5 src=- weight=3 link_kind=macvlan operstate=up carrier=1 parent=eth0 master=- evidence=active-kernel-default-route' "$TMP/wan" >/dev/null
# If iflink resolves to more than one netdev (invalid/ambiguous sysfs evidence),
# neither the interface inventory nor WAN candidate report may guess a parent.
mkdir -p "$TMP/sys/class/net/eth0-shadow"
printf '1\n' > "$TMP/sys/class/net/eth0-shadow/ifindex"
"$CLI" interfaces > "$TMP/interfaces-ambiguous"
grep -F 'name=mv-wan-fallback kind=macvlan state=up carrier=1 ifindex=17 iflink=1 parent=ambiguous' "$TMP/interfaces-ambiguous" >/dev/null
"$CLI" wan discover > "$TMP/wan-ambiguous"
grep -F 'wan_route_candidate family=ipv4 dev=mv-wan-fallback gateway=203.0.113.3 table=101 proto=static metric=5 src=- weight=3 link_kind=macvlan operstate=up carrier=1 parent=ambiguous master=- evidence=active-kernel-default-route' "$TMP/wan-ambiguous" >/dev/null
rm -rf "$TMP/sys/class/net/eth0-shadow"

grep -F 'wan_route_candidate family=ipv6 dev=wwan0 gateway=2001:db8::1 table=200 proto=static metric=20 src=- weight=- link_kind=cellular-modem-netdev operstate=up carrier=1 parent=- master=- evidence=active-kernel-default-route' "$TMP/wan" >/dev/null
grep -F 'fw4_flowtable_state=present' "$TMP/wan" >/dev/null
SS_TEST_NFT_MODE=unavailable
SS_TEST_FLOW_OFFLOADING=0
SS_TEST_FLOW_OFFLOADING_HW=0
export SS_TEST_NFT_MODE SS_TEST_FLOW_OFFLOADING SS_TEST_FLOW_OFFLOADING_HW
"$CLI" wan discover > "$TMP/wan-unavailable"
grep -F 'uci_flow_offloading_software=disabled' "$TMP/wan-unavailable" >/dev/null
grep -F 'uci_flow_offloading_hardware=disabled' "$TMP/wan-unavailable" >/dev/null
grep -F 'fw4_flowtable_state=unavailable_or_absent' "$TMP/wan-unavailable" >/dev/null
grep -F 'fw4_flowtable_runtime=unknown' "$TMP/wan-unavailable" >/dev/null
if grep -F 'fw4_flow_add_rules=0' "$TMP/wan-unavailable" >/dev/null; then
  echo 'unreadable fw4 table was misreported as an empty flowtable' >&2; exit 1
fi
unset SS_TEST_NFT_MODE SS_TEST_FLOW_OFFLOADING SS_TEST_FLOW_OFFLOADING_HW
grep -F 'logical=wan proto=pppoe device=eth0.10' "$TMP/wan" >/dev/null
grep -F 'logical=lte proto=qmi device=/dev/cdc-wdm0' "$TMP/wan" >/dev/null
grep -F 'logical=anonymous-interface-0 proto=dhcp device=eth1 ifname=- metric=- defaultroute=1' "$TMP/wan" >/dev/null
grep -F 'logical=anonymous-interface-2 proto=mbim device=- ifname=/dev/cdc-wdm1 metric=- defaultroute=-' "$TMP/wan" >/dev/null
! grep -F 'logical=anonymous-interface-1 ' "$TMP/wan" >/dev/null
grep -F 'Candidate selection is advisory' "$TMP/wan" >/dev/null
if [ -s "$TEST_DISCOVERY_MUTATIONS" ]; then
  cat "$TEST_DISCOVERY_MUTATIONS" >&2
  echo 'unexpected or mutating discovery tool invocation' >&2
  exit 1
fi
# Exercise the captured Imou LC-HX3001 topology as a separate profile. The
# fixture mirrors the supplied network UCI and current bridge attachments:
# eth1 PPPoE, macvlan WAN candidates, three DSA LAN ports, two Wi-Fi bridges,
# a dedicated PPPoE bridge and batman-adv on br-lan. This remains read-only.
mkdir -p "$SYS/br-lan2/bridge" "$SYS/br-pppoe/bridge" "$SYS/br-pppoe/brif" "$SYS/br-lan3/bridge" \
  "$SYS/br-guest/bridge" "$SYS/br-guest2/bridge" "$SYS/br-travelmate/bridge"
for pair in "lan3 39 1" "br-lan2 40 40" "br-pppoe 41 41" "br-lan3 42 42" "br-guest 43 43" "br-guest2 44 44" \
  "br-travelmate 45 45" "eth1 46 46" "eth1macvlan0 47 46" "eth1macvlan1 48 46" \
  "lan1macvlan0 49 2" "lan1macvlan1 50 2" "phy1-ap0 51 51" "phy1-ap1 52 52" \
  "phy1-ap2 53 53" "phy1-ap3 54 54" "phy0-ap0 55 55" "phy0-ap1 56 56"; do
  set -- $pair
  mkdir -p "$SYS/$1"
  printf '%s\n' "$2" > "$SYS/$1/ifindex"
  printf '%s\n' "$3" > "$SYS/$1/iflink"
  printf '1\n' > "$SYS/$1/type"
  printf 'up\n' > "$SYS/$1/operstate"
  printf '1\n' > "$SYS/$1/carrier"
  printf '1500\n' > "$SYS/$1/mtu"
  printf '02:00:00:00:00:02\n' > "$SYS/$1/address"
done
for ap in phy1-ap0 phy1-ap2 phy0-ap0 phy0-ap1; do
  mkdir -p "$SYS/$ap/wireless" "$SYS/br-lan/brif"
  ln -sf "$SYS/br-lan" "$SYS/$ap/master"
  ln -sf "$SYS/$ap" "$SYS/br-lan/brif/$ap"
done
for ap in phy1-ap1 phy1-ap3; do
  mkdir -p "$SYS/$ap/wireless" "$SYS/br-lan2/brif"
  ln -sf "$SYS/br-lan2" "$SYS/$ap/master"
  ln -sf "$SYS/$ap" "$SYS/br-lan2/brif/$ap"
done
rm -f "$SYS/lan1/master" "$SYS/lan2/master" "$SYS/lan3/master"
rm -f "$SYS/br-lan/brif/lan2"
ln -sf "$SYS/br-lan" "$SYS/lan1/master"
ln -sf "$SYS/lan1" "$SYS/br-lan/brif/lan1"
ln -sf "$SYS/br-pppoe" "$SYS/lan2/master"
ln -sf "$SYS/lan2" "$SYS/br-pppoe/brif/lan2"
ln -sf "$SYS/br-lan" "$SYS/lan3/master"
ln -sf "$SYS/lan3" "$SYS/br-lan/brif/lan3"
printf 'lan2\n' > "$SYS/lan2/phys_port_name"
printf '0x1\n' > "$SYS/lan2/phys_switch_id"
printf 'lan3\n' > "$SYS/lan3/phys_port_name"
printf '0x1\n' > "$SYS/lan3/phys_switch_id"
printf '1\n' > "$SYS/br-lan/bridge/vlan_filtering"
printf '1\n' > "$SYS/br-lan2/bridge/vlan_filtering"
printf '1\n' > "$SYS/br-pppoe/bridge/vlan_filtering"
cat > "$TMP/network.imou" <<'IMOU'
network.wan=interface
network.wan.proto='pppoe'
network.wan.device='eth1'
network.wanb=interface
network.wanb.proto='dhcp'
network.wanb.device='lan1macvlan0'
network.wandhcp=interface
network.wandhcp.proto='dhcp'
network.wandhcp.device='eth1macvlan1'
network.wanbpppoe=interface
network.wanbpppoe.proto='pppoe'
network.wanbpppoe.device='lan1'
network.LAN2=interface
network.LAN2.proto='static'
network.LAN2.device='br-lan2'
network.pppoe_server=interface
network.pppoe_server.proto='static'
network.pppoe_server.device='br-pppoe'
network.bat0=interface
network.bat0.proto='batadv'
network.nwi_mesh_radio0=interface
network.nwi_mesh_radio0.proto='batadv_hardif'
network.nwi_mesh_radio1=interface
network.nwi_mesh_radio1.proto='batadv_hardif'
network.guest=interface
network.guest.proto='static'
network.guest.device='br-guest'
network.guest_2=interface
network.guest_2.proto='static'
network.guest_2.device='br-guest2'
network.lanb=interface
network.lanb.proto='static'
network.lanb.device='br-lan3'
network.travelmate_lan=interface
network.travelmate_lan.proto='static'
network.travelmate_lan.device='br-travelmate'
network.@device[0]=device
network.@device[0].type='bridge'
network.@device[0].name='br-lan'
network.@device[0].ports='bat0' 'lan1' 'lan3'
network.@device[1]=device
network.@device[1].type='bridge'
network.@device[1].name='br-lan2'
network.@device[1].ports='phy1-ap1' 'phy1-ap3'
network.@device[2]=device
network.@device[2].type='bridge'
network.@device[2].name='br-lan3'
network.@device[3]=device
network.@device[3].type='macvlan'
network.@device[3].ifname='eth1'
network.@device[3].name='eth1macvlan0'
network.@device[4]=device
network.@device[4].type='macvlan'
network.@device[4].ifname='eth1'
network.@device[4].name='eth1macvlan1'
network.@device[5]=device
network.@device[5].type='macvlan'
network.@device[5].ifname='lan1'
network.@device[5].name='lan1macvlan0'
network.@device[6]=device
network.@device[6].type='macvlan'
network.@device[6].ifname='lan1'
network.@device[6].name='lan1macvlan1'
network.@device[13]=device
network.@device[13].type='bridge'
network.@device[13].name='br-pppoe'
network.@device[13].ports='lan2'
network.@device[14]=device
network.@device[14].type='bridge'
network.@device[14].name='br-guest'
network.@device[15]=device
network.@device[15].type='bridge'
network.@device[15].name='br-guest2'
network.@device[16]=device
network.@device[16].type='bridge'
network.@device[16].name='br-travelmate'
IMOU
TEST_NETWORK_UCI="$TMP/network.imou"
export TEST_NETWORK_UCI
"$CLI" interfaces > "$TMP/interfaces-imou"
grep -F 'logical=wan proto=pppoe device=eth1 ifname=-' "$TMP/interfaces-imou" >/dev/null
grep -F 'logical=wanb proto=dhcp device=lan1macvlan0 ifname=-' "$TMP/interfaces-imou" >/dev/null
grep -F 'logical=wandhcp proto=dhcp device=eth1macvlan1 ifname=-' "$TMP/interfaces-imou" >/dev/null
grep -F 'logical=wanbpppoe proto=pppoe device=lan1 ifname=-' "$TMP/interfaces-imou" >/dev/null
grep -F 'logical=bat0 proto=batadv' "$TMP/interfaces-imou" >/dev/null
grep -F 'logical=nwi_mesh_radio0 proto=batadv_hardif' "$TMP/interfaces-imou" >/dev/null
grep -F 'section=@device[13] type=device name=br-pppoe device=- ports=lan2' "$TMP/interfaces-imou" >/dev/null
grep -F 'name=lan1 kind=dsa-switch-port' "$TMP/interfaces-imou" >/dev/null
grep -F 'bridge_link_detail name=lan1 lower=eth0 state=forwarding' "$TMP/interfaces-imou" >/dev/null
grep -F 'bridge_link_detail name=lan2 lower=eth0 state=disabled' "$TMP/interfaces-imou" >/dev/null
grep -F 'bridge_link_detail name=lan3 lower=eth0 state=disabled' "$TMP/interfaces-imou" >/dev/null
grep -F 'name=lan2 kind=dsa-switch-port' "$TMP/interfaces-imou" >/dev/null
grep -F 'name=lan3 kind=dsa-switch-port' "$TMP/interfaces-imou" >/dev/null
grep -F 'name=phy1-ap0 kind=wireless' "$TMP/interfaces-imou" >/dev/null
grep -F 'name=phy1-ap1 kind=wireless' "$TMP/interfaces-imou" >/dev/null
grep -F 'name=eth1macvlan0 kind=macvlan' "$TMP/interfaces-imou" >/dev/null
grep -F 'name=lan1macvlan0 kind=macvlan' "$TMP/interfaces-imou" >/dev/null
grep -F 'name=br-lan2 kind=bridge' "$TMP/interfaces-imou" >/dev/null
grep -F 'name=br-pppoe kind=bridge' "$TMP/interfaces-imou" >/dev/null
if grep -F 'never-print-this-secret' "$TMP/interfaces-imou" >/dev/null; then
  echo 'Imou network password leaked into topology report' >&2; exit 1
fi
if [ -s "$TEST_DISCOVERY_MUTATIONS" ]; then
  cat "$TEST_DISCOVERY_MUTATIONS" >&2
  echo 'Imou topology discovery unexpectedly mutated network state' >&2
  exit 1
fi

# Reproduce the Imou firmware's BusyBox limitation. Netifd declares these
# macvlan types; sysfs ifindex/iflink must still identify their live parents.
STEALTH_SUITE_IP_BIN="$TMP/bin/ip-busybox" "$CLI" interfaces > "$TMP/interfaces-imou-busybox"
grep -F 'name=eth1macvlan0 kind=macvlan state=up carrier=1 ifindex=47 iflink=46 parent=eth1' "$TMP/interfaces-imou-busybox" >/dev/null
grep -F 'name=eth1macvlan1 kind=macvlan state=up carrier=1 ifindex=48 iflink=46 parent=eth1' "$TMP/interfaces-imou-busybox" >/dev/null
grep -F 'name=lan1macvlan0 kind=macvlan state=up carrier=1 ifindex=49 iflink=2 parent=lan1' "$TMP/interfaces-imou-busybox" >/dev/null
grep -F 'name=lan1macvlan1 kind=macvlan state=up carrier=1 ifindex=50 iflink=2 parent=lan1' "$TMP/interfaces-imou-busybox" >/dev/null
! grep -F 'never-print-this-secret' "$TMP/interfaces-imou-busybox" >/dev/null

STEALTH_SUITE_IP_BIN="$TMP/bin/ip-imou-busybox" "$CLI" wan discover > "$TMP/wan-imou-busybox"
grep -F 'wan_route_candidate family=ipv4 dev=eth1macvlan0 gateway=192.0.2.1 table=100 proto=static metric=10 src=- weight=- link_kind=macvlan operstate=up carrier=1 parent=eth1 master=- evidence=active-kernel-default-route' "$TMP/wan-imou-busybox" >/dev/null
[ ! -s "$TEST_DISCOVERY_MUTATIONS" ] || { cat "$TEST_DISCOVERY_MUTATIONS" >&2; exit 1; }

printf 'on-demand read-only netdev, bridge/DSA/VLAN, macvlan, Wi-Fi mesh, batman-adv, modem and WAN candidate discovery: PASS\n'
