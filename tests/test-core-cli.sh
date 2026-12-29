#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
CORE="$ROOT/packages/stealth-suite-core/files"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
mkdir -p "$TMP/bin" "$TMP/proc/sys/net/netfilter" "$TMP/proc/net" "$TMP/sys/module/nf_conntrack/parameters" "$TMP/sys/class/net/eth0" "$TMP/sys/class/net/eth0.2" "$TMP/system/usr/share/ucode/mwan3" "$TMP/system/lib/mwan3" "$TMP/system/lib/mwan4" "$TMP/system/usr/sbin" "$TMP/system/var/run/mwan4" "$TMP/system/etc/config" "$TMP/system/etc/iproute2/rt_tables.d"
printf "1\\n" > "$TMP/sys/class/net/eth0/ifindex"
printf "1\\n" > "$TMP/sys/class/net/eth0/iflink"
printf "1\\n" > "$TMP/sys/class/net/eth0/type"
printf "up\\n" > "$TMP/sys/class/net/eth0/operstate"
printf "1\\n" > "$TMP/sys/class/net/eth0/carrier"
printf "1500\\n" > "$TMP/sys/class/net/eth0/mtu"
printf "02:00:00:00:00:01\\n" > "$TMP/sys/class/net/eth0/address"
: > "$TMP/mutations"
cat > "$TMP/bin/apk" <<'STUB'
#!/bin/sh
case "$1:$2" in
  info:-e) case " ${SS_TEST_PACKAGES:-pbr luci-app-pbr mwan3 mwan4 dnsmasq} " in *" $3 "*) exit 0;; *) exit 1;; esac ;;
  info:-v) printf '%s\n' "$3-9.9-r1" ;;
  *) exit 1 ;;
esac
STUB
cat > "$TMP/bin/ip" <<'STUB'
#!/bin/sh
case "$*" in
  '-4 rule show') echo '0: from all lookup local'; echo '1000: from all fwmark 0x00010000/0x00ff0000 lookup 100' ;;
  '-6 rule show') echo '0: from all lookup local'; echo '1100: from all fwmark 0x00010000/0x00ff0000 lookup 100' ;;
  '-4 route show table 100') echo 'default via 198.51.100.1 dev eth1' ;;
  '-6 route show table 100') echo 'default via 2001:db8:1::1 dev eth1' ;;
  '-4 route show table all') echo 'default via 192.0.2.1 dev eth0'; echo 'default via 198.51.100.1 dev eth1 table 100' ;;
  '-6 route show table all') echo 'default via 2001:db8::1 dev eth0'; echo 'default via 2001:db8:1::1 dev eth1 table 100' ;;
  '-o link show') echo '2: eth0: <UP>' ;;
  '-d -o link show dev eth0') echo '1: eth0: <BROADCAST,UP> mtu 1500 qdisc noop state UP mode DEFAULT group default qlen 1000' ;;
  '-d -o link show dev eth0.2') echo '3: eth0.2@eth0: <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 1500 qdisc cake state UP mode DEFAULT group default qlen 1000' ;;
  '-4 route show default'|'-6 route show default'|'-4 route show table all default'|'-6 route show table all default'|'-4 rule show'|'-6 rule show') : ;;
  '-o -4 addr show') echo '2: eth0 inet 192.0.2.2/24' ;;
  '-o -6 addr show') echo '2: eth0 inet6 2001:db8::2/64' ;;
  'neigh show') echo '192.0.2.1 dev eth0 lladdr 02:00:00:00:00:01 REACHABLE' ;;
  *) echo "unexpected ip call: $*" >> "$SS_TEST_MUTATIONS"; exit 90 ;;
esac
STUB
cat > "$TMP/bin/nft" <<'STUB'
#!/bin/sh
case "$*" in
  --version) echo 'nftables v1.1.1' ;;
  'list tables') echo 'table inet fw4' ;;
  'list table inet fw4') printf '%s\\n' 'table inet fw4 {' '}' ;;
  'list table inet stealth_suite_pcc') exit 1 ;; # read-only probe: table absent
  'list table ip crowdsec') echo 'table ip crowdsec' ;;
  'list table ip6 crowdsec6') echo 'table ip6 crowdsec6' ;;
  'list chain ip crowdsec crowdsec-chain') echo 'chain crowdsec-chain { ip saddr @crowdsec-blacklists drop }' ;;
  'list chain ip6 crowdsec6 crowdsec6-chain') echo 'chain crowdsec6-chain { ip6 saddr @crowdsec6-blacklists drop }' ;;
  'list set ip crowdsec crowdsec-blacklists') echo 'set crowdsec-blacklists { type ipv4_addr; flags timeout; }' ;;
  'list set ip6 crowdsec6 crowdsec6-blacklists') echo 'set crowdsec6-blacklists { type ipv6_addr; flags timeout; }' ;;
  '-a list ruleset')
    printf '%s\n' \
      'table inet pbr {' ' chain pbr_prerouting {' '  meta mark & 0x00ff0000 != 0 return' ' }' '}' \
      'table inet mwan4 {' ' chain mwan4_prerouting {' '  ct mark set meta mark' ' }' '}'
    ;;
  *) echo "unexpected nft mutation/probe: $*" >> "$SS_TEST_MUTATIONS"; exit 90 ;;
esac
STUB
cat > "$TMP/bin/pidof" <<'STUB'
#!/bin/sh
case "$1" in
  crowdsec) [ "${SS_TEST_CROWDSEC_AGENT_RUNNING:-1}" = 1 ] && { echo 1234; exit 0; };;
  crowdsec-firewall-bouncer) [ "${SS_TEST_CROWDSEC_BOUNCER_RUNNING:-1}" = 1 ] && { echo 2345; exit 0; };;
esac
exit 1
STUB
cat > "$TMP/bin/iptables-save" <<'STUB'
#!/bin/sh
printf '%s\n' '*mangle' '-A pbr_prerouting -m mark --mark 0x10000/0xff0000 -j RETURN'
STUB
cat > "$TMP/bin/ip6tables-save" <<'STUB'
#!/bin/sh
printf '%s\n' '*mangle' '-A mwan3_prerouting -m connmark --mark 0x100/0x3f00 -j ACCEPT'
STUB
cat > "$TMP/bin/fw4" <<'STUB'
#!/bin/sh
[ "$1" = '-V' ] && { echo 'fw4 2026.1'; exit 0; }
echo "unexpected fw4 call: $*" >> "$SS_TEST_MUTATIONS"; exit 90
STUB
cat > "$TMP/bin/sysctl" <<'STUB'
#!/bin/sh
[ "$1" = '-n' ] || { echo "unexpected sysctl write/list: $*" >> "$SS_TEST_MUTATIONS"; exit 90; }
case "$2" in
 net.ipv4.tcp_syncookies) echo 1 ;;
 net.ipv4.conf.all.accept_redirects|net.ipv6.conf.all.accept_redirects) echo 0 ;;
 net.ipv4.icmp_ratelimit) echo 1000 ;;
 net.core.rmem_max|net.core.wmem_max) echo 212992 ;;
 *) exit 1 ;;
esac
STUB
cat > "$TMP/bin/ubus" <<'STUB'
#!/bin/sh
[ "$1" = call ] && [ "$2" = network.interface ] && [ "$3" = dump ] && {
  printf '{"interface":[{"interface":"wan","device":"eth0","up":true}]}'
  exit 0
}
exit 1
STUB
cat > "$TMP/bin/uci" <<'STUB'
#!/bin/sh
[ "$1" = -q ] || exit 1
case "$2" in
  show)
    case "$3" in
      network)
        echo 'network.wan=interface'
        echo 'network.wan.proto=dhcp'
        echo 'network.wan.device=eth0'
        echo 'network.lan=device'
        echo 'network.lan.name=br-lan'
        echo 'network.lan.type=bridge'
        ;;
      mwan3)
        printf '%s\n' 'mwan3.globals=globals' 'mwan3.wan=interface' 'mwan3.member_wan=member' 'mwan3.balanced=policy' 'mwan3.https=rule'
        ;;
      mwan4)
        printf '%s\n' 'mwan4.globals=globals' 'mwan4.wan=interface' 'mwan4.wan_default=route' 'mwan4.balanced=strategy' 'mwan4.https=rule'
        ;;
      stealth-suite)
        printf '%s\n' 'stealth-suite.custom_vpn_mark=backend_ownership' 'stealth-suite.custom_vpn_table=backend_ownership' 'stealth-suite.custom_vpn_priority=backend_ownership' 'stealth-suite.custom_wan_interface=backend_ownership' 'stealth-suite.custom_wan_qdisc=backend_ownership' 'stealth-suite.pbr_declared_mark=backend_ownership'
        ;;
      sqm)
        printf '%s\n' 'sqm.upload=queue'
        ;;
      *) exit 1 ;;
    esac
    ;;
  get)
    case "$3" in
      pbr.config.fw_mask) echo "$SS_TEST_PBR_MASK" ;;
      pbr.config.uplink_mark) echo "$SS_TEST_PBR_UPLINK_MARK" ;;
      mwan3.globals.mmx_mask) echo "$SS_TEST_MWAN3_MASK" ;;
      mwan4.globals.mmx_mask) echo "$SS_TEST_MWAN4_MASK" ;;
      stealth-suite.custom_vpn_mark.enabled) echo 1 ;;
      stealth-suite.custom_vpn_mark.backend) echo custom ;;
      stealth-suite.custom_vpn_mark.owner) echo wireguard_policy ;;
      stealth-suite.custom_vpn_mark.resource) echo fwmark_mask ;;
      stealth-suite.custom_vpn_mark.object_id) echo vpn_route_mark ;;
      stealth-suite.custom_vpn_mark.value) echo 0x00001000 ;;
      stealth-suite.custom_vpn_mark.notes) echo WireGuard route mark ;;
      stealth-suite.custom_vpn_table.enabled) echo 1 ;;
      stealth-suite.custom_vpn_table.backend) echo netifd ;;
      stealth-suite.custom_vpn_table.owner) echo custom_static_route ;;
      stealth-suite.custom_vpn_table.resource) echo routing_table ;;
      stealth-suite.custom_vpn_table.object_id) echo vpn_route_table ;;
      stealth-suite.custom_vpn_table.value) echo 100 ;;
      stealth-suite.custom_vpn_table.notes) echo VPN route table ;;
      stealth-suite.custom_vpn_priority.enabled) echo 1 ;;
      stealth-suite.custom_vpn_priority.backend) echo custom ;;
      stealth-suite.custom_vpn_priority.owner) echo vpn_policy ;;
      stealth-suite.custom_vpn_priority.resource) echo rule_priority ;;
      stealth-suite.custom_vpn_priority.object_id) echo vpn_rule_priority ;;
      stealth-suite.custom_vpn_priority.value) echo 1000 ;;
      stealth-suite.custom_vpn_priority.notes) echo VPN policy rule priority ;;
      stealth-suite.custom_wan_interface.enabled) echo 1 ;;
      stealth-suite.custom_wan_interface.backend) echo netifd ;;
      stealth-suite.custom_wan_interface.owner) echo netifd ;;
      stealth-suite.custom_wan_interface.resource) echo interface ;;
      stealth-suite.custom_wan_interface.object_id) echo wan_device ;;
      stealth-suite.custom_wan_interface.value) echo eth0.2 ;;
      stealth-suite.custom_wan_interface.notes) echo Logical WAN device ;;
      stealth-suite.custom_wan_qdisc.enabled) echo 1 ;;
      stealth-suite.custom_wan_qdisc.backend) echo sqm ;;
      stealth-suite.custom_wan_qdisc.owner) echo sqm-scripts ;;
      stealth-suite.custom_wan_qdisc.resource) echo qdisc ;;
      stealth-suite.custom_wan_qdisc.object_id) echo wan_upload ;;
      stealth-suite.custom_wan_qdisc.value) echo cake ;;
      stealth-suite.custom_wan_qdisc.notes) echo SQM upload qdisc ;;
      stealth-suite.pbr_declared_mark.enabled) echo 1 ;;
      stealth-suite.pbr_declared_mark.backend) echo pbr ;;
      stealth-suite.pbr_declared_mark.owner) echo custom_pbr_extension ;;
      stealth-suite.pbr_declared_mark.resource) echo fwmark_mask ;;
      stealth-suite.pbr_declared_mark.object_id) echo pbr_extension_mask ;;
      stealth-suite.pbr_declared_mark.value) echo 0x00001000 ;;
      stealth-suite.pbr_declared_mark.notes) echo Declared PBR extension mark ;;
      'firewall.@defaults[0].flow_offloading') echo 1 ;;
      'firewall.@defaults[0].flow_offloading_hw') echo 0 ;;
      stealth-suite.main.enabled) echo 0 ;;
      stealth-suite.main.safe_mode) echo 1 ;;
      *) exit 1 ;;
    esac
    ;;
  *) exit 1 ;;
esac
STUB
cat > "$TMP/bin/iw" <<'STUB'
#!/bin/sh
case "$*" in 'dev') echo 'phy#0'; echo 'Interface wlan0' ;;
 'dev wlan0 station dump') echo 'Station 02:00:00:00:00:02 (on wlan0)' ;;
 *) exit 0 ;;
esac
STUB
cat > "$TMP/bin/tc" <<'STUB'
#!/bin/sh
case "$*" in
  '-s qdisc show') printf '%s\n' 'qdisc cake 8011: dev eth0 root refcnt 2 bandwidth 100Mbit' 'qdisc fq_codel 8012: dev eth1 root refcnt 2' ;;
  *) exit 0 ;;
esac
STUB
chmod +x "$TMP/bin/"*
export PATH="$TMP/bin:/usr/bin:/bin"
export SS_TEST_MUTATIONS="$TMP/mutations"
export STEALTH_SUITE_LIB_DIR="$CORE/usr/lib/stealth-suite"
export STEALTH_SUITE_CONFIG="$CORE/etc/config/stealth-suite"
export STEALTH_SUITE_SYSCTL_BIN=sysctl
export STEALTH_SUITE_PROC_ROOT="$TMP/proc"
export STEALTH_SUITE_SYS_CLASS_NET="$TMP/sys/class/net"
export STEALTH_SUITE_SYS_ROOT="$TMP/sys"
export STEALTH_SUITE_SYSTEM_ROOT="$TMP/system"
export STEALTH_SUITE_CROWDSEC_CONFIG="$TMP/crowdsec-firewall-bouncer.yaml"
cat > "$TMP/crowdsec-firewall-bouncer.yaml" <<'CROWDSEC'
mode: nftables
api_key: TEST_SECRET_NEVER_OUTPUT
blacklists_ipv4: crowdsec-blacklists
blacklists_ipv6: crowdsec6-blacklists
nftables:
  ipv4:
    enabled: true
    set-only: false
    table: crowdsec
    chain: crowdsec-chain
  ipv6:
    enabled: true
    set-only: false
    table: crowdsec6
    chain: crowdsec6-chain
CROWDSEC
# The documented .local overlay overrides only specified non-secret fields.
cat > "$TMP/crowdsec-firewall-bouncer.yaml.local" <<'CROWDSECLOCAL'
nftables:
  ipv6:
    set-only: true
CROWDSECLOCAL
export STEALTH_SUITE_BRIDGE_STATE_DIR="$TMP/bridge-state"
export STEALTH_SUITE_BRIDGE_TMP="$TMP/bridge-run"
export STEALTH_SUITE_BRIDGE_LOCK="$TMP/bridge-lock"
export STEALTH_SUITE_BRIDGE_PENDING="$TMP/bridge-state/pending"
export STEALTH_SUITE_BRIDGE_ACTIVE="$TMP/bridge-state/active"
printf '100 pbr_wan\n' > "$TMP/system/etc/iproute2/rt_tables"
printf '200 vpn_route\n' > "$TMP/system/etc/iproute2/rt_tables.d/custom.conf"
: "${SS_TEST_PBR_MASK:=00ff0000}"
: "${SS_TEST_PBR_UPLINK_MARK:=00010000}"
: "${SS_TEST_MWAN3_MASK:=0x3F00}"
: "${SS_TEST_MWAN4_MASK:=0x3F00}"
export SS_TEST_PBR_MASK SS_TEST_PBR_UPLINK_MARK SS_TEST_MWAN3_MASK SS_TEST_MWAN4_MASK
export SS_TEST_PACKAGES="pbr luci-app-pbr mwan3 mwan4 dnsmasq sqm-scripts crowdsec crowdsec-firewall-bouncer"
: > "$TMP/system/etc/config/sqm"
: > "$TMP/system/usr/share/ucode/mwan3/common.uc"
: > "$TMP/system/lib/mwan3/mwan3-skeleton.nft"
: > "$TMP/system/lib/mwan4/mwan4.uc"
: > "$TMP/system/usr/sbin/mwan4"
CLI="$CORE/usr/sbin/stealth-suite"
run_cli() {
  if [ "${STEALTH_SUITE_TEST_BUSYBOX:-0}" = 1 ]; then busybox ash "$CLI" "$@"; else "$CLI" "$@"; fi
}

run_cli --help | grep -F 'stealth-suite multiwan inspect' >/dev/null
run_cli --help | grep -F 'stealth-suite bridge status' >/dev/null
run_cli --help | grep -F 'stealth-suite bridge-network status' >/dev/null
run_cli bridge status > "$TMP/bridge-status"
grep -F 'Bridge-family table: absent' "$TMP/bridge-status" >/dev/null
run_cli --help | grep -F 'stealth-suite devices' >/dev/null
run_cli --help | grep -F 'stealth-suite backup create' >/dev/null
run_cli capabilities --json > "$TMP/capabilities.json"
grep -F '"pbr":true' "$TMP/capabilities.json" >/dev/null
grep -F '"mwan3":true' "$TMP/capabilities.json" >/dev/null
grep -F '"mwan4":true' "$TMP/capabilities.json" >/dev/null
grep -F '"luci_app_pbr":true' "$TMP/capabilities.json" >/dev/null
grep -F '"crowdsec":true' "$TMP/capabilities.json" >/dev/null
run_cli --help | grep -F 'stealth-suite crowdsec inspect' >/dev/null
run_cli crowdsec inspect > "$TMP/crowdsec"
grep -Fx 'inspection=read-only' "$TMP/crowdsec" >/dev/null
grep -Fx 'crowdsec_agent_package=installed' "$TMP/crowdsec" >/dev/null
grep -Fx 'crowdsec_bouncer_package=installed' "$TMP/crowdsec" >/dev/null
grep -Fx 'crowdsec_agent_process=running' "$TMP/crowdsec" >/dev/null
grep -Fx 'crowdsec_bouncer_process=running' "$TMP/crowdsec" >/dev/null
grep -Fx 'crowdsec_bouncer_config=present' "$TMP/crowdsec" >/dev/null
grep -Fx 'crowdsec_bouncer_mode=nftables' "$TMP/crowdsec" >/dev/null
grep -Fx 'crowdsec_ipv4_enabled=enabled' "$TMP/crowdsec" >/dev/null
grep -Fx 'crowdsec_ipv4_mode=managed' "$TMP/crowdsec" >/dev/null
grep -Fx 'crowdsec_ipv4_table=crowdsec' "$TMP/crowdsec" >/dev/null
grep -Fx 'crowdsec_ipv4_chain=crowdsec-chain' "$TMP/crowdsec" >/dev/null
grep -Fx 'crowdsec_ipv4_set=crowdsec-blacklists' "$TMP/crowdsec" >/dev/null
grep -Fx 'crowdsec_ipv6_enabled=enabled' "$TMP/crowdsec" >/dev/null
grep -Fx 'crowdsec_ipv4_enabled=enabled' "$TMP/crowdsec" >/dev/null
grep -Fx 'crowdsec_ipv4_mode=managed' "$TMP/crowdsec" >/dev/null
grep -Fx 'crowdsec_ipv4_table=crowdsec' "$TMP/crowdsec" >/dev/null
grep -Fx 'crowdsec_ipv4_chain=crowdsec-chain' "$TMP/crowdsec" >/dev/null
grep -Fx 'crowdsec_ipv4_set=crowdsec-blacklists' "$TMP/crowdsec" >/dev/null
grep -Fx 'crowdsec_ipv4_table_state=present' "$TMP/crowdsec" >/dev/null
grep -Fx 'crowdsec_ipv4_chain_state=present' "$TMP/crowdsec" >/dev/null
grep -Fx 'crowdsec_ipv4_set_state=present' "$TMP/crowdsec" >/dev/null
grep -Fx 'crowdsec_ipv4_chain_set_reference=references_configured_set' "$TMP/crowdsec" >/dev/null
grep -Fx 'crowdsec_ipv6_mode=set_only' "$TMP/crowdsec" >/dev/null
grep -Fx 'crowdsec_ipv6_chain_set_reference=references_configured_set' "$TMP/crowdsec" >/dev/null
! grep -F 'TEST_SECRET_NEVER_OUTPUT' "$TMP/crowdsec" >/dev/null
grep -Fx 'crowdsec_policy_activity=not_verified' "$TMP/crowdsec" >/dev/null
grep -Fx 'api_credentials_read=0' "$TMP/crowdsec" >/dev/null
grep -Fx 'crowdsec_config_modified=0' "$TMP/crowdsec" >/dev/null
grep -Fx 'firewall_modified=0' "$TMP/crowdsec" >/dev/null
run_cli interfaces > "$TMP/interfaces.json" 2> "$TMP/interfaces.err" || {
  echo 'stealth-suite interfaces command failed in core CLI regression' >&2
  cat "$TMP/interfaces.err" >&2
  exit 1
}
if ! grep -F '"interface":"wan"' "$TMP/interfaces.json" >/dev/null; then
  echo 'missing logical WAN in core CLI interface inventory' >&2
  grep -E 'interface|wan|flow|offload|fw4' "$TMP/interfaces.json" >&2 || :
  exit 1
fi
for expected in \
  'uci_flow_offloading_software=enabled' \
  'uci_flow_offloading_hardware=disabled' \
  'fw4_flowtable_state=present' \
  'fw4_flowtable_declarations=0' \
  'fw4_flow_offload_rules=0' \
  'fw4_flow_offload_flags=0'; do
  if ! grep -Fx "$expected" "$TMP/interfaces.json" >/dev/null; then
    echo "missing core CLI interface inventory field: $expected" >&2
    grep -E 'flow|offload|nft|fw4|interface' "$TMP/interfaces.json" >&2 || :
    exit 1
  fi
done
printf '880\n' > "$TMP/proc/sys/net/netfilter/nf_conntrack_count"
printf '1000\n' > "$TMP/proc/sys/net/netfilter/nf_conntrack_max"
printf '256\n' > "$TMP/sys/module/nf_conntrack/parameters/hashsize"
printf '432000\n' > "$TMP/proc/sys/net/netfilter/nf_conntrack_tcp_timeout_established"
printf '30\n' > "$TMP/proc/sys/net/netfilter/nf_conntrack_udp_timeout"
: > "$TMP/proc/net/nf_conntrack"
run_cli conntrack inspect > "$TMP/conntrack"
grep -F 'Current entries:                    880' "$TMP/conntrack" >/dev/null
grep -F 'Configured maximum:                 1000' "$TMP/conntrack" >/dev/null
grep -F 'Table occupancy:                    88%' "$TMP/conntrack" >/dev/null
grep -F 'Hash buckets:                       256' "$TMP/conntrack" >/dev/null
grep -F 'Connection table interface:         present (not enumerated)' "$TMP/conntrack" >/dev/null
grep -E 'TCP established timeout +432000' "$TMP/conntrack" >/dev/null
grep -E 'UDP timeout +30' "$TMP/conntrack" >/dev/null
grep -F 'No conntrack entries are flushed' "$TMP/conntrack" >/dev/null
# Malformed counters are reported unavailable rather than interpreted as shell arithmetic.
printf 'unknown\n' > "$TMP/proc/sys/net/netfilter/nf_conntrack_count"
run_cli conntrack inspect > "$TMP/conntrack-unavailable"
grep -F 'count/max unavailable' "$TMP/conntrack-unavailable" >/dev/null
printf '880\n' > "$TMP/proc/sys/net/netfilter/nf_conntrack_count"
run_cli multiwan inspect > "$TMP/multiwan"
grep -F 'CONFLICT: mwan3 and mwan4' "$TMP/multiwan" >/dev/null
grep -F 'mwan3 implementation: community-nft' "$TMP/multiwan" >/dev/null
grep -F 'mwan3 UCI section types: globals,interface,member,policy,rule' "$TMP/multiwan" >/dev/null
grep -F 'mwan4 implementation: native ucode/nftables markers found' "$TMP/multiwan" >/dev/null
grep -F 'mwan4 UCI section types: globals,interface,route,rule,strategy' "$TMP/multiwan" >/dev/null
grep -F 'SQM package: installed' "$TMP/multiwan" >/dev/null
grep -F 'SQM configuration: present (section types: queue)' "$TMP/multiwan" >/dev/null
grep -F 'PBR fw_mask: 00ff0000' "$TMP/multiwan" >/dev/null
grep -F 'PBR uplink_mark: 00010000 (subset of fw_mask: yes)' "$TMP/multiwan" >/dev/null
grep -F 'mwan3 mmx_mask: 0x3F00' "$TMP/multiwan" >/dev/null
grep -F 'mwan4 mmx_mask: 0x3F00' "$TMP/multiwan" >/dev/null
grep -F 'PBR vs mwan3 mask overlap: no' "$TMP/multiwan" >/dev/null
grep -F 'PBR vs mwan4 mask overlap: no' "$TMP/multiwan" >/dev/null
grep -F 'mwan3 vs mwan4 mask overlap: yes' "$TMP/multiwan" >/dev/null
grep -F 'IPv4 fwmark rule selectors:' "$TMP/multiwan" >/dev/null
grep -F 'IPv6 fwmark rule selectors:' "$TMP/multiwan" >/dev/null
grep -F 'nftables meta/ct mark-expression lines: 2' "$TMP/multiwan" >/dev/null
grep -F 'table inet pbr / chain pbr_prerouting :: meta mark & 0x00ff0000 != 0 return' "$TMP/multiwan" >/dev/null
grep -F 'table inet mwan4 / chain mwan4_prerouting :: ct mark set meta mark' "$TMP/multiwan" >/dev/null
grep -F 'iptables-save mark-expression lines: 1' "$TMP/multiwan" >/dev/null
grep -F 'iptables-save :: -A pbr_prerouting -m mark --mark 0x10000/0xff0000 -j RETURN' "$TMP/multiwan" >/dev/null
grep -F 'ip6tables-save mark-expression lines: 1' "$TMP/multiwan" >/dev/null
grep -F 'ip6tables-save :: -A mwan3_prerouting -m connmark --mark 0x100/0x3f00 -j ACCEPT' "$TMP/multiwan" >/dev/null
grep -F 'Observed runtime resource inventory (read-only; observations are not reservations)' "$TMP/multiwan" >/dev/null
grep -F 'IPv4 policy-rule resources:' "$TMP/multiwan" >/dev/null
grep -F 'priority=1000 table=100 fwmark=0x00010000 effective-mask=0x00ff0000 (explicit)' "$TMP/multiwan" >/dev/null
grep -F 'distinct non-main route tables observed: 1' "$TMP/multiwan" >/dev/null
grep -F 'id=100 name=pbr_wan' "$TMP/multiwan" >/dev/null
grep -F 'id=200 name=vpn_route' "$TMP/multiwan" >/dev/null
grep -F 'nftables runtime mark-mask observations:' "$TMP/multiwan" >/dev/null
grep -F 'explicit-mask=0x00ff0000' "$TMP/multiwan" >/dev/null
grep -F 'iptables-save explicit-mask=0xff0000 option=--mark value=0x10000/0xff0000' "$TMP/multiwan" >/dev/null
grep -F 'ip6tables-save explicit-mask=0x3f00 option=--mark value=0x100/0x3f00' "$TMP/multiwan" >/dev/null
grep -F 'interface=eth0 qdisc=cake handle=8011:' "$TMP/multiwan" >/dev/null
grep -F 'interface=eth1 qdisc=fq_codel handle=8012:' "$TMP/multiwan" >/dev/null
grep -F 'no free resource is inferred' "$TMP/multiwan" >/dev/null
grep -F 'Free mark bits: not inferred' "$TMP/multiwan" >/dev/null
grep -F 'Declared backend ownership ledger (administrator declarations; runtime use is not verified)' "$TMP/multiwan" >/dev/null
grep -F 'custom_vpn_mark: backend=custom owner=wireguard_policy resource=fwmark_mask object=vpn_route_mark value=0x00001000 state=declared-only' "$TMP/multiwan" >/dev/null
grep -F 'overlap with PBR mask: no' "$TMP/multiwan" >/dev/null
grep -F 'overlap with mwan3 mask: yes' "$TMP/multiwan" >/dev/null
grep -F 'custom_vpn_table: backend=netifd owner=custom_static_route resource=routing_table object=vpn_route_table value=100 state=declared-only' "$TMP/multiwan" >/dev/null
grep -F 'runtime evidence: IPv4 routes=present rules=referenced; IPv6 routes=present rules=referenced (not a reservation or exclusivity proof)' "$TMP/multiwan" >/dev/null
grep -F 'custom_vpn_priority: backend=custom owner=vpn_policy resource=rule_priority object=vpn_rule_priority value=1000 state=declared-only' "$TMP/multiwan" >/dev/null
grep -F 'runtime evidence: IPv4=present; IPv6=not-observed (priority may be shared by multiple rules; not a reservation)' "$TMP/multiwan" >/dev/null
grep -F 'custom_wan_interface: backend=netifd owner=netifd resource=interface object=wan_device value=eth0.2 state=declared-only' "$TMP/multiwan" >/dev/null
grep -F 'runtime evidence: interface-present (link state and owner not verified)' "$TMP/multiwan" >/dev/null
grep -F 'custom_wan_qdisc: backend=sqm owner=sqm-scripts resource=qdisc object=wan_upload value=cake state=declared-only' "$TMP/multiwan" >/dev/null
grep -F 'runtime evidence: kind-observed-on-1-qdisc-entry/entries (interface and owner not verified)' "$TMP/multiwan" >/dev/null
# A backend-class match does not claim that the record owner is the detected runtime owner.
SS_TEST_PBR_MASK=00001000 SS_TEST_PBR_UPLINK_MARK=00000010 run_cli multiwan inspect > "$TMP/multiwan-same-backend-class"
grep -F 'overlap with PBR mask: same-backend-class; mask-overlap=yes (owner identity not verified)' "$TMP/multiwan-same-backend-class" >/dev/null
# Zero mark masks are invalid and must never be compared as available/free space.
SS_TEST_PBR_MASK=00000000 run_cli multiwan inspect > "$TMP/multiwan-zero-manager-mask"
grep -F 'PBR fw_mask: invalid/unavailable' "$TMP/multiwan-zero-manager-mask" >/dev/null
grep -F 'overlap with PBR mask: unknown-invalid-manager-mask' "$TMP/multiwan-zero-manager-mask" >/dev/null
# Custom masks that overlap are identified; no allocation or route mutation occurs.
SS_TEST_PBR_MASK=00003f00 SS_TEST_PBR_UPLINK_MARK=00000010 run_cli multiwan inspect > "$TMP/multiwan-overlap"
grep -F 'PBR vs mwan3 mask overlap: yes' "$TMP/multiwan-overlap" >/dev/null
grep -F 'PBR vs mwan4 mask overlap: yes' "$TMP/multiwan-overlap" >/dev/null
# Malformed masks are not treated as empty/free space.
SS_TEST_PBR_MASK=not-hex run_cli multiwan inspect > "$TMP/multiwan-invalid-mask"
grep -F 'PBR fw_mask: invalid/unavailable' "$TMP/multiwan-invalid-mask" >/dev/null
# PBR by itself is policy routing, not a weighted multi-WAN manager.
SS_TEST_PACKAGES='pbr luci-app-pbr dnsmasq' STEALTH_SUITE_SYSTEM_ROOT= "$CLI" multiwan inspect > "$TMP/pbr-only"
grep -F 'PBR supplies policy routing; PBR alone does not establish weighted multi-WAN balancing' "$TMP/pbr-only" >/dev/null
run_cli firewall inspect > "$TMP/firewall"
grep -F 'table inet fw4' "$TMP/firewall" >/dev/null
run_cli tunables list > "$TMP/tunables"
grep -F 'net.ipv4.tcp_syncookies' "$TMP/tunables" >/dev/null
run_cli presence inspect > "$TMP/presence"
grep -F 'not identity proof' "$TMP/presence" >/dev/null
run_cli status > "$TMP/status"
grep -F 'global + interface allowlists' "$TMP/status" >/dev/null
grep -F 'conditional UCI editors; external runtime' "$TMP/status" >/dev/null
grep -F 'Conntrack diagnostics' "$TMP/status" >/dev/null
grep -F 'CrowdSec bouncer' "$TMP/status" >/dev/null
[ ! -s "$TMP/mutations" ] || { cat "$TMP/mutations" >&2; exit 1; }

# Every installed core module must be in the package manifest.
for module in lib capabilities inventory routing tunables conntrack firewall bridge bridge-network backup; do
  [ -r "$CORE/usr/lib/stealth-suite/$module.sh" ]
  grep -F "files/usr/lib/stealth-suite/$module.sh" "$ROOT/packages/stealth-suite-core/Makefile" >/dev/null
done
[ -x "$CORE/usr/lib/stealth-suite/firewall-watchdog.sh" ]
[ -x "$CORE/usr/lib/stealth-suite/bridge-watchdog.sh" ]
[ -x "$CORE/usr/lib/stealth-suite/bridge-network-watchdog.sh" ]
grep -F 'files/usr/lib/stealth-suite/bridge-watchdog.sh' "$ROOT/packages/stealth-suite-core/Makefile" >/dev/null
grep -F 'files/usr/lib/stealth-suite/bridge-network-watchdog.sh' "$ROOT/packages/stealth-suite-core/Makefile" >/dev/null
grep -F 'files/usr/lib/stealth-suite/firewall-watchdog.sh' "$ROOT/packages/stealth-suite-core/Makefile" >/dev/null
[ -r "$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/luci/model/cbi/stealth-suite/core-backup.lua" ]
[ -r "$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/luci/view/stealth-suite/core-backup-output.htm" ]
grep -F 'stealth-suite/core-backup-output' "$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/luci/model/cbi/stealth-suite/core-backup.lua" >/dev/null
grep -F '/tmp/stealth-suite-core-restore/*' "$ROOT/packages/luci-app-stealth-suite/root/usr/share/rpcd/acl.d/luci-app-stealth-suite.json" >/dev/null
printf 'core capability, device CLI, backup UI manifest, conflict detection and read-only guard tests: PASS\n'
