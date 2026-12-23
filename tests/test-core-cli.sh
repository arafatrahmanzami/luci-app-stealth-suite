#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
CORE="$ROOT/packages/stealth-suite-core/files"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
mkdir -p "$TMP/bin" "$TMP/proc/sys/net/netfilter" "$TMP/proc/net" "$TMP/sys/module/nf_conntrack/parameters" "$TMP/sys/class/net/eth0" "$TMP/system/usr/share/ucode/mwan3" "$TMP/system/lib/mwan3" "$TMP/system/lib/mwan4" "$TMP/system/usr/sbin" "$TMP/system/var/run/mwan4"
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
  '-4 route show table all') echo 'default via 192.0.2.1 dev eth0' ;;
  '-6 route show table all') echo 'default via 2001:db8::1 dev eth0' ;;
  '-o link show') echo '2: eth0: <UP>' ;;
  '-d -o link show dev eth0') echo '1: eth0: <BROADCAST,UP> mtu 1500 qdisc noop state UP mode DEFAULT group default qlen 1000' ;;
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
  '-a list ruleset')
    printf '%s\n' \
      'table inet pbr {' ' chain pbr_prerouting {' '  meta mark & 0x00ff0000 != 0 return' ' }' '}' \
      'table inet mwan4 {' ' chain mwan4_prerouting {' '  ct mark set meta mark' ' }' '}'
    ;;
  *) echo "unexpected nft mutation/probe: $*" >> "$SS_TEST_MUTATIONS"; exit 90 ;;
esac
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
      *) exit 1 ;;
    esac
    ;;
  get)
    case "$3" in
      pbr.config.fw_mask) echo "$SS_TEST_PBR_MASK" ;;
      pbr.config.uplink_mark) echo "$SS_TEST_PBR_UPLINK_MARK" ;;
      mwan3.globals.mmx_mask) echo "$SS_TEST_MWAN3_MASK" ;;
      mwan4.globals.mmx_mask) echo "$SS_TEST_MWAN4_MASK" ;;
      firewall.@defaults[0].flow_offloading) echo 1 ;;
      firewall.@defaults[0].flow_offloading_hw) echo 0 ;;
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
exit 0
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
: "${SS_TEST_PBR_MASK:=00ff0000}"
: "${SS_TEST_PBR_UPLINK_MARK:=00010000}"
: "${SS_TEST_MWAN3_MASK:=0x3F00}"
: "${SS_TEST_MWAN4_MASK:=0x3F00}"
export SS_TEST_PBR_MASK SS_TEST_PBR_UPLINK_MARK SS_TEST_MWAN3_MASK SS_TEST_MWAN4_MASK
export SS_TEST_PACKAGES="pbr luci-app-pbr mwan3 mwan4 dnsmasq"
: > "$TMP/system/usr/share/ucode/mwan3/common.uc"
: > "$TMP/system/lib/mwan3/mwan3-skeleton.nft"
: > "$TMP/system/lib/mwan4/mwan4.uc"
: > "$TMP/system/usr/sbin/mwan4"
CLI="$CORE/usr/sbin/stealth-suite"
run_cli() {
  if [ "${STEALTH_SUITE_TEST_BUSYBOX:-0}" = 1 ]; then busybox ash "$CLI" "$@"; else "$CLI" "$@"; fi
}

run_cli --help | grep -F 'stealth-suite multiwan inspect' >/dev/null
run_cli --help | grep -F 'stealth-suite devices' >/dev/null
run_cli --help | grep -F 'stealth-suite backup create' >/dev/null
run_cli capabilities --json > "$TMP/capabilities.json"
grep -F '"pbr":true' "$TMP/capabilities.json" >/dev/null
grep -F '"mwan3":true' "$TMP/capabilities.json" >/dev/null
grep -F '"mwan4":true' "$TMP/capabilities.json" >/dev/null
grep -F '"luci_app_pbr":true' "$TMP/capabilities.json" >/dev/null
run_cli interfaces > "$TMP/interfaces.json"
grep -F '"interface":"wan"' "$TMP/interfaces.json" >/dev/null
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
grep -F 'Free mark bits: not inferred' "$TMP/multiwan" >/dev/null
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
grep -F '10-key owned subset; catalogue read-only' "$TMP/status" >/dev/null
grep -F 'conditional UCI editors; external runtime' "$TMP/status" >/dev/null
grep -F 'Conntrack diagnostics' "$TMP/status" >/dev/null
[ ! -s "$TMP/mutations" ] || { cat "$TMP/mutations" >&2; exit 1; }

# Every installed core module must be in the package manifest.
for module in lib capabilities inventory routing tunables conntrack firewall backup; do
  [ -r "$CORE/usr/lib/stealth-suite/$module.sh" ]
  grep -F "files/usr/lib/stealth-suite/$module.sh" "$ROOT/packages/stealth-suite-core/Makefile" >/dev/null
done
[ -x "$CORE/usr/lib/stealth-suite/firewall-watchdog.sh" ]
grep -F 'files/usr/lib/stealth-suite/firewall-watchdog.sh' "$ROOT/packages/stealth-suite-core/Makefile" >/dev/null
[ -r "$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/luci/model/cbi/stealth-suite/core-backup.lua" ]
[ -r "$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/luci/view/stealth-suite/core-backup-output.htm" ]
grep -F 'stealth-suite/core-backup-output' "$ROOT/packages/luci-app-stealth-suite/root/usr/lib/lua/luci/model/cbi/stealth-suite/core-backup.lua" >/dev/null
grep -F '/tmp/stealth-suite-core-restore/*' "$ROOT/packages/luci-app-stealth-suite/root/usr/share/rpcd/acl.d/luci-app-stealth-suite.json" >/dev/null
printf 'core capability, device CLI, backup UI manifest, conflict detection and read-only guard tests: PASS\n'
