#!/bin/sh
set -eu
set -x
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
CORE="$ROOT/packages/stealth-suite-core/files"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
mkdir -p "$TMP/bin" "$TMP/proc/123" "$TMP/proc/124" "$TMP/sys/class/net/wg0" "$TMP/sys/class/net/tun0" "$TMP/sys/class/net/br-lan/bridge"
printf 'openvpn\n' > "$TMP/proc/123/comm"
printf 'dnscrypt-proxy\n' > "$TMP/proc/124/comm"
printf 'up\n' > "$TMP/sys/class/net/wg0/operstate"
printf 'up\n' > "$TMP/sys/class/net/tun0/operstate"
printf '1\n' > "$TMP/sys/class/net/wg0/type"
printf '65534\n' > "$TMP/sys/class/net/tun0/type"
cat > "$TMP/bin/apk" <<'APK'
#!/bin/sh
[ "$1" = info ] && [ "$2" = -e ] || exit 2
case "$3" in https-dns-proxy|wireguard-tools) exit 0;; *) exit 1;; esac
APK
cat > "$TMP/bin/ip" <<'IP'
#!/bin/sh
case "$*" in
  '-d -o link show dev wg0') echo '2: wg0: <POINTOPOINT,UP> mtu 1420 wireguard' ;;
  '-d -o link show dev tun0') echo '3: tun0: <POINTOPOINT,UP> mtu 1500 tun' ;;
  '-d -o link show dev br-lan') echo '4: br-lan: <BROADCAST,UP>' ;;
  *) echo "unexpected ip query: $*" >&2; exit 3 ;;
esac
IP
cat > "$TMP/bin/ss" <<'SS'
#!/bin/sh
[ "$*" = '-H -lntu' ] || exit 2
printf '%s\n' 'udp UNCONN 0 0 127.0.0.1:53 0.0.0.0:*' 'tcp LISTEN 0 128 127.0.0.1:853 0.0.0.0:*' 'tcp LISTEN 0 128 0.0.0.0:443 0.0.0.0:*'
SS
cat > "$TMP/bin/nft" <<'NFT'
#!/bin/sh
case "$*" in
  '-a list ruleset')
    printf '%s\n' 'table inet fw4 {' ' chain forward {' '  tcp dport 853 reject' '  udp dport 53 redirect to :1053' '  tcp dport 443 accept' ' }' '}'
    ;;
  'list flowtables inet')
    cat <<'FLOWTABLES'
table inet fw4 {
 flowtable ft {
  hook ingress priority 0; devices = { br-lan, eth0.2 };
 }
}
FLOWTABLES
    ;;
  *) exit 2 ;;
esac
NFT

cat > "$TMP/bin/uci" <<'UCI'
#!/bin/sh
[ "$1" = -q ] && [ "$2" = get ] || exit 2
case "$3" in
  'firewall.@defaults[0].flow_offloading') echo 1 ;;
  'firewall.@defaults[0].flow_offloading_hw') echo 1 ;;
  stealth-suite.firewall.vpn_tunnel_egress_enabled) echo 1 ;;
  stealth-suite.firewall.vpn_tunnel_egress_client_group) echo lan_devices ;;
  stealth-suite.firewall.vpn_tunnel_egress_tunnel_group) echo vpn_uplinks ;;
  stealth-suite.firewall.vpn_tunnel_egress_action) echo drop ;;
  stealth-suite.firewall.vpn_wan_egress_enabled) echo 1 ;;
  stealth-suite.firewall.vpn_wan_egress_client_group) echo lan_devices ;;
  stealth-suite.firewall.vpn_wan_egress_wan_group) echo wan_guard ;;
  stealth-suite.firewall.vpn_wan_egress_action) echo drop ;;
  stealth-suite.firewall.encrypted_dns_block_tcp53) echo 1 ;;
  stealth-suite.firewall.encrypted_dns_block_udp53) echo 0 ;;
  stealth-suite.firewall.encrypted_dns_block_dot) echo 1 ;;
  stealth-suite.firewall.encrypted_dns_block_doq) echo 0 ;;
  stealth-suite.firewall.encrypted_dns_block_quic) echo 1 ;;
  *) echo "unexpected UCI key: $3" >&2; exit 3 ;;
esac
UCI
cat > "$TMP/bin/conntrack" <<'CONNTRACK'
#!/bin/sh
[ "$*" = "-L" ] || exit 2
printf '%s\n' 'tcp 6 ... [OFFLOAD]' 'udp 17 ...' 'tcp 6 ... [OFFLOAD]'
CONNTRACK
chmod +x "$TMP/bin/"*
export PATH="$TMP/bin:/usr/bin:/bin"
export STEALTH_SUITE_LIB_DIR="$CORE/usr/lib/stealth-suite"
export STEALTH_SUITE_PROC_ROOT="$TMP/proc"
export STEALTH_SUITE_SYS_CLASS_NET="$TMP/sys/class/net"
export STEALTH_SUITE_CONFIG="$CORE/etc/config/stealth-suite"
CLI="$CORE/usr/sbin/stealth-suite"
run_cli() {
  if [ "${STEALTH_SUITE_TEST_BUSYBOX:-0}" = 1 ]; then busybox ash "$CLI" "$@"; else "$CLI" "$@"; fi
}
run_cli --help | grep -F 'stealth-suite dns-bypass inspect' >/dev/null
run_cli dns-bypass inspect > "$TMP/report"
grep -F 'dns-proxy/resolver package: https-dns-proxy' "$TMP/report" >/dev/null
grep -F 'vpn/tunnel package: wireguard-tools' "$TMP/report" >/dev/null
grep -F 'process=openvpn' "$TMP/report" >/dev/null
grep -F 'process=dnscrypt-proxy' "$TMP/report" >/dev/null
grep -F 'tcp/853 listener detected' "$TMP/report" >/dev/null
grep -F 'udp/53 listener detected' "$TMP/report" >/dev/null
grep -F 'tcp/443 listener detected' "$TMP/report" >/dev/null
grep -F 'interface=wg0 kind=wireguard state=up' "$TMP/report" >/dev/null
grep -F 'interface=tun0 kind=tun state=up' "$TMP/report" >/dev/null
grep -F 'destination-port 53 expressions: 1' "$TMP/report" >/dev/null
grep -F 'destination-port 853 expressions: 1' "$TMP/report" >/dev/null
grep -F 'destination-port 443 expressions: 1' "$TMP/report" >/dev/null
grep -F 'Configured Suite standard TCP/53 guard: 1' "$TMP/report" >/dev/null
grep -F 'Configured Suite standard UDP/53 guard: 0' "$TMP/report" >/dev/null
grep -F 'Configured Suite DoT TCP/853 guard: 1' "$TMP/report" >/dev/null
grep -F 'Configured Suite DoQ UDP/853 guard: 0' "$TMP/report" >/dev/null
grep -F 'Configured Suite QUIC UDP/443 guard: 1' "$TMP/report" >/dev/null
grep -F 'Configured Suite router tunnel egress guard: 1' "$TMP/report" >/dev/null
grep -F 'Configured Suite tunnel egress client group: lan_devices' "$TMP/report" >/dev/null
grep -F 'Configured Suite tunnel egress device group: vpn_uplinks' "$TMP/report" >/dev/null
grep -F 'Configured Suite tunnel egress action: drop' "$TMP/report" >/dev/null
grep -F 'Configured Suite physical-WAN egress guard: 1' "$TMP/report" >/dev/null
grep -F 'Configured Suite physical-WAN client group: lan_devices' "$TMP/report" >/dev/null
grep -F 'Configured Suite physical-WAN egress group: wan_guard' "$TMP/report" >/dev/null
grep -F 'firewall UCI flow_offloading: 1' "$TMP/report" >/dev/null
grep -F 'firewall UCI flow_offloading_hw: 1' "$TMP/report" >/dev/null
grep -F 'nft flowtable detected: inet/fw4/ft' "$TMP/report" >/dev/null
grep -F 'conntrack [OFFLOAD] entries observed in first 512 lines: 2' "$TMP/report" >/dev/null
grep -F 'a flowtable hit bypasses the classic forward path' "$TMP/report" >/dev/null
grep -F 'does not block VPN applications on clients' "$TMP/report" >/dev/null
grep -F 'selected TCP/UDP 53 and TCP/UDP 853 guards only match routed client egress' "$TMP/report" >/dev/null
grep -F 'does not identify every remote DoH endpoint' "$TMP/report" >/dev/null
grep -F 'No configuration, firewall rule, route, package or service is modified' "$TMP/report" >/dev/null
printf 'read-only encrypted-DNS/VPN bypass diagnostics: PASS\n'
