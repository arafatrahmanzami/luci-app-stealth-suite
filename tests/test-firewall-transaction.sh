#!/bin/sh
set -eu
# Resolve the real parser for both standalone runs and tests/run.sh.
# The UCI/nft command stubs below are isolated; this variable always points to
# the host nftables executable used for independent check-only parsing.
if [ -z "${STEALTH_SUITE_REAL_NFT_BIN:-}" ]; then
  if [ -x /usr/sbin/nft ]; then
    STEALTH_SUITE_REAL_NFT_BIN=/usr/sbin/nft
  else
    STEALTH_SUITE_REAL_NFT_BIN=$(command -v nft 2>/dev/null || true)
  fi
fi
export STEALTH_SUITE_REAL_NFT_BIN
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
CORE="$ROOT/packages/stealth-suite-core/files"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
mkdir -p "$TMP/bin" "$TMP/state" "$TMP/run" "$TMP/lock"
: > "$TMP/nft.log"

cat > "$TMP/bin/uci" <<'STUB'
#!/bin/sh
[ "${1:-}" = -q ] || exit 2
shift
case "${1:-}" in
  changes)
    [ "${2:-}" = stealth-suite ] || exit 2
    [ "${SS_TEST_UCI_CHANGES_FAIL:-0}" != 1 ] || exit 1
    [ -z "${SS_TEST_UCI_CHANGES:-}" ] || printf '%s\n' "$SS_TEST_UCI_CHANGES"
    ;;
  export)
    [ "${2:-}" = stealth-suite ] || exit 2
    _enabled=1
    [ ! -r "$SS_TEST_UCI_ENABLED_FILE" ] || _enabled=$(cat "$SS_TEST_UCI_ENABLED_FILE")
    cat <<CONFIG
config module 'firewall'
        option enabled '$_enabled'
        option auto_reconcile '${SS_TEST_AUTO_RECONCILE:-0}'
        option confirm_timeout '90'
        option encrypted_dns_enabled '${SS_TEST_ENCRYPTED_DNS_ENABLED:-0}'
        option encrypted_dns_group '${SS_TEST_ENCRYPTED_DNS_GROUP:-lan_devices}'
        option encrypted_dns_router_output_enabled '${SS_TEST_ENCRYPTED_DNS_ROUTER_OUTPUT:-0}'
        option encrypted_dns_router_output_group '${SS_TEST_ENCRYPTED_DNS_ROUTER_OUTPUT_GROUP:-wan_devices}'
        option encrypted_dns_forward_egress_enabled '${SS_TEST_ENCRYPTED_DNS_FORWARD_EGRESS:-0}'
        option encrypted_dns_forward_egress_group '${SS_TEST_ENCRYPTED_DNS_FORWARD_EGRESS_GROUP:-}'
        option encrypted_dns_block_dot '${SS_TEST_ENCRYPTED_DNS_DOT:-0}'
        option encrypted_dns_block_doq '${SS_TEST_ENCRYPTED_DNS_DOQ:-0}'
        option encrypted_dns_block_doq_alt '${SS_TEST_ENCRYPTED_DNS_DOQ_ALT:-0}'
        option encrypted_dns_extra_tcp_ports '${SS_TEST_ENCRYPTED_DNS_EXTRA_TCP_PORTS:-}'
        option encrypted_dns_extra_udp_ports '${SS_TEST_ENCRYPTED_DNS_EXTRA_UDP_PORTS:-}'
        option encrypted_dns_action '${SS_TEST_ENCRYPTED_DNS_ACTION:-reject}'
config module 'fixture'
        option tag '${SS_TEST_UCI_EXPORT_TAG:-stable}'
CONFIG
    ;;
  show)
    [ "${2:-}" = stealth-suite ] || exit 2
    cat <<'CONFIG'
stealth-suite.firewall=module
stealth-suite.blocked_v4=address_list
stealth-suite.blocked_entry=address_entry
stealth-suite.drop_guest_ssh=filter_rule
stealth-suite.allow_lan_dns=filter_rule
stealth-suite.filter_input_early=filter_rule
stealth-suite.masq_wan=masquerade_rule
stealth-suite.masq_guest=masquerade_rule
stealth-suite.dnat_https=nat_rule
stealth-suite.snat_static=nat_rule
stealth-suite.snat_pool=nat_rule
stealth-suite.redirect_dns=nat_rule
stealth-suite.raw_drop_telnet=raw_rule
stealth-suite.raw_input_early=raw_rule
stealth-suite.blocked_v6=address_list
stealth-suite.blocked_v6_entry=address_entry
stealth-suite.blocked_v6_full_entry=address_entry
stealth-suite.icmpv4_ping=filter_rule
stealth-suite.icmpv6_nd=filter_rule
stealth-suite.raw_icmpv6_echo=raw_rule
stealth-suite.raw_router_input=raw_rule
stealth-suite.raw_routed_forward=raw_rule
stealth-suite.raw_egress_post=raw_rule
stealth-suite.ttl_v4=ttl_rule
stealth-suite.ttl_v6=ttl_rule
stealth-suite.dscp_egress=mangle_rule
stealth-suite.mss_egress=mangle_rule
stealth-suite.police_voice=mangle_rule
stealth-suite.dscp_device_class=mangle_rule
stealth-suite.filter_pre_dnat=filter_rule
stealth-suite.filter_postrouting=filter_rule
stealth-suite.lan_devices=interface_group
stealth-suite.wan_devices=interface_group
stealth-suite.vpn_devices=interface_group
stealth-suite.wan_logical=interface_group
stealth-suite.wan_alias=interface_group
stealth-suite.wan_input=wan_input_policy
stealth-suite.wan_input_overlap=wan_input_policy
stealth-suite.portal_fas=portal_input_exception
stealth-suite.trusted_devices=mac_group
CONFIG
    if [ "${SS_TEST_COLLIDE_GROUP:-0}" = 1 ]; then
      echo 'stealth-suite.if_lan_devices=address_list'
    fi
    case "${SS_TEST_BAD_LAN_GROUP:-}" in
      duplicate) printf "%s\n" \
        "stealth-suite.lan_devices.member='br-lan'" \
        "stealth-suite.lan_devices.member='br-lan'" ;;
      invalid) printf "%s\n" "stealth-suite.lan_devices.member='br-lan;delete'" ;;
      equals) printf "%s\n" "stealth-suite.lan_devices.member='br-lan=delete'" ;;
      empty) : ;;
      *) printf "%s\n" \
        "stealth-suite.lan_devices.member='br-lan'" \
        "stealth-suite.lan_devices.member='br-guest'" ;;
    esac
    printf "%s\n" \
      "stealth-suite.wan_devices.member='eth0.2'" \
      "stealth-suite.wan_devices.member='pppoe-wan'" \
      "stealth-suite.wan_logical.network='wan'" \
      "stealth-suite.wan_logical.network='lte'" \
      "stealth-suite.wan_alias.member='eth0.2'" \
      "stealth-suite.vpn_devices.member='wg0'"
    case "${SS_TEST_BAD_MAC_GROUP:-}" in
      duplicate) printf "%s\n" \
        "stealth-suite.trusted_devices.member='02:00:00:00:00:10'" \
        "stealth-suite.trusted_devices.member='02:00:00:00:00:10'" ;;
      invalid) printf "%s\n" "stealth-suite.trusted_devices.member='02:00:00:00:00:zz'" ;;
      empty) : ;;
      *) printf "%s\n" \
        "stealth-suite.trusted_devices.member='02:00:00:00:00:10'" \
        "stealth-suite.trusted_devices.member='02:00:00:00:00:11'" ;;
    esac
    if [ "${SS_TEST_MAC_SET_COLLISION:-0}" = 1 ]; then
      echo 'stealth-suite.mac_trusted_devices=address_list'
    fi
    ;;
  get)
    case "${2:-}" in
      stealth-suite.firewall.enabled)
        if [ -r "$SS_TEST_UCI_ENABLED_FILE" ]; then cat "$SS_TEST_UCI_ENABLED_FILE"; else echo "${SS_TEST_FIREWALL_ENABLED:-1}"; fi
        ;;
      stealth-suite.firewall.confirm_timeout) echo 90 ;;
      stealth-suite.firewall.auto_reconcile) echo "${SS_TEST_AUTO_RECONCILE:-0}" ;;
      stealth-suite.firewall.encrypted_dns_enabled) echo "${SS_TEST_ENCRYPTED_DNS_ENABLED:-0}" ;;
      stealth-suite.firewall.encrypted_dns_group) echo "${SS_TEST_ENCRYPTED_DNS_GROUP:-lan_devices}" ;;
      stealth-suite.firewall.encrypted_dns_router_output_enabled) echo "${SS_TEST_ENCRYPTED_DNS_ROUTER_OUTPUT:-0}" ;;
      stealth-suite.firewall.encrypted_dns_router_output_group) echo "${SS_TEST_ENCRYPTED_DNS_ROUTER_OUTPUT_GROUP:-wan_devices}" ;;
      stealth-suite.firewall.encrypted_dns_forward_egress_enabled) echo "${SS_TEST_ENCRYPTED_DNS_FORWARD_EGRESS:-0}" ;;
      stealth-suite.firewall.encrypted_dns_forward_egress_group) echo "${SS_TEST_ENCRYPTED_DNS_FORWARD_EGRESS_GROUP:-}" ;;
      stealth-suite.firewall.encrypted_dns_block_dot) echo "${SS_TEST_ENCRYPTED_DNS_DOT:-0}" ;;
      stealth-suite.firewall.encrypted_dns_block_doq) echo "${SS_TEST_ENCRYPTED_DNS_DOQ:-0}" ;;
      stealth-suite.firewall.encrypted_dns_block_doq_alt) echo "${SS_TEST_ENCRYPTED_DNS_DOQ_ALT:-0}" ;;
      stealth-suite.firewall.encrypted_dns_extra_tcp_ports) echo "${SS_TEST_ENCRYPTED_DNS_EXTRA_TCP_PORTS:-}" ;;
      stealth-suite.firewall.encrypted_dns_extra_udp_ports) echo "${SS_TEST_ENCRYPTED_DNS_EXTRA_UDP_PORTS:-}" ;;
      stealth-suite.firewall.encrypted_dns_action) echo "${SS_TEST_ENCRYPTED_DNS_ACTION:-reject}" ;;
      stealth-suite.blocked_v4.enabled) echo 1 ;;
      stealth-suite.blocked_v4.family) echo ipv4 ;;
      stealth-suite.blocked_entry.enabled) echo 1 ;;
      stealth-suite.blocked_entry.list) echo blocked_v4 ;;
      stealth-suite.blocked_entry.address) echo 203.0.113.0/24 ;;
      stealth-suite.lan_devices.enabled) echo "${SS_TEST_DISABLE_LAN_GROUP:-1}" ;;
      stealth-suite.trusted_devices.enabled) echo "${SS_TEST_MAC_GROUP_ENABLED:-1}" ;;
      stealth-suite.wan_devices.enabled) echo 1 ;;
      stealth-suite.vpn_devices.enabled) echo 1 ;;
      stealth-suite.wan_logical.enabled) echo 1 ;;
      stealth-suite.wan_alias.enabled) echo "${SS_TEST_WAN_ALIAS_ENABLED:-0}" ;;
      stealth-suite.wan_input.enabled) echo "${SS_TEST_WAN_POLICY_ENABLED:-0}" ;;
      stealth-suite.wan_input.iif_group) echo "${SS_TEST_WAN_POLICY_GROUP:-wan_devices}" ;;
      stealth-suite.wan_input.allow_dhcp4) echo "${SS_TEST_WAN_ALLOW_DHCP4:-1}" ;;
      stealth-suite.wan_input.allow_dhcp6) echo 1 ;;
      stealth-suite.wan_input.allow_ping4) echo "${SS_TEST_WAN_ALLOW_PING4:-0}" ;;
      stealth-suite.wan_input.allow_ping6) echo "${SS_TEST_WAN_ALLOW_PING6:-0}" ;;
      stealth-suite.wan_input.action) echo "${SS_TEST_WAN_ACTION:-drop}" ;;
      stealth-suite.wan_input.log) echo "${SS_TEST_WAN_LOG:-0}" ;;
      stealth-suite.wan_input.log_rate) echo 5 ;;
      stealth-suite.wan_input.log_burst) echo 10 ;;
      stealth-suite.wan_input_overlap.enabled) echo "${SS_TEST_WAN_OVERLAP_ENABLED:-0}" ;;
      stealth-suite.wan_input_overlap.iif_group) echo wan_alias ;;
      stealth-suite.wan_input_overlap.allow_dhcp4) echo 1 ;;
      stealth-suite.wan_input_overlap.allow_dhcp6) echo 1 ;;
      stealth-suite.wan_input_overlap.allow_ping4) echo 0 ;;
      stealth-suite.wan_input_overlap.allow_ping6) echo 0 ;;
      stealth-suite.wan_input_overlap.action) echo drop ;;
      stealth-suite.wan_input_overlap.log) echo 0 ;;
      stealth-suite.wan_input_overlap.log_rate) echo 5 ;;
      stealth-suite.wan_input_overlap.log_burst) echo 10 ;;
      stealth-suite.portal_fas.enabled) echo "${SS_TEST_PORTAL_ENABLED:-0}" ;;
      stealth-suite.portal_fas.iif_group) echo "${SS_TEST_PORTAL_GROUP:-lan_devices}" ;;
      stealth-suite.portal_fas.family) echo "${SS_TEST_PORTAL_FAMILY:-any}" ;;
      stealth-suite.portal_fas.protocol) echo "${SS_TEST_PORTAL_PROTOCOL:-tcp}" ;;
      stealth-suite.portal_fas.dport) echo "${SS_TEST_PORTAL_DPORT:-7891}" ;;
      stealth-suite.drop_guest_ssh.enabled) echo 1 ;;
      stealth-suite.drop_guest_ssh.chain) echo "${SS_TEST_FILTER_CHAIN:-forward}" ;;
      stealth-suite.drop_guest_ssh.family) echo ipv4 ;;
      stealth-suite.drop_guest_ssh.iifname) echo "${SS_TEST_FILTER_DIRECT_IIF:-}" ;;
      stealth-suite.drop_guest_ssh.iif_group) echo lan_devices ;;
      stealth-suite.drop_guest_ssh.oifname) echo '' ;;
      stealth-suite.drop_guest_ssh.src_addr) echo '' ;;
      stealth-suite.drop_guest_ssh.dst_addr) echo '' ;;
      stealth-suite.drop_guest_ssh.src_list) echo blocked_v4 ;;
      stealth-suite.drop_guest_ssh.src_mac) echo "${SS_TEST_FILTER_SRC_MAC:-}" ;;
      stealth-suite.drop_guest_ssh.src_mac_group) echo "${SS_TEST_FILTER_SRC_MAC_GROUP-trusted_devices}" ;;
      stealth-suite.drop_guest_ssh.dst_list) echo '' ;;
      stealth-suite.drop_guest_ssh.protocol) echo tcp ;;
      stealth-suite.drop_guest_ssh.sport) echo '' ;;
      stealth-suite.drop_guest_ssh.dport) echo "${SS_TEST_DPORT:-22}" ;;
      stealth-suite.drop_guest_ssh.ct_state) echo established,related ;;
      stealth-suite.drop_guest_ssh.action) echo "${SS_TEST_ACTION:-drop}" ;;
      stealth-suite.drop_guest_ssh.log) echo 1 ;;
      stealth-suite.drop_guest_ssh.log_rate) echo 5 ;;
      stealth-suite.drop_guest_ssh.log_burst) echo 10 ;;
      stealth-suite.allow_lan_dns.enabled) echo 1 ;;
      stealth-suite.allow_lan_dns.order) echo "${SS_TEST_ALLOW_ORDER:-20}" ;;
      stealth-suite.allow_lan_dns.chain) echo input ;;
      stealth-suite.allow_lan_dns.family) echo ipv4 ;;
      stealth-suite.allow_lan_dns.iifname) echo br-lan ;;
      stealth-suite.allow_lan_dns.oifname) echo '' ;;
      stealth-suite.allow_lan_dns.src_addr) echo 192.0.2.0/24 ;;
      stealth-suite.allow_lan_dns.dst_addr) echo '' ;;
      stealth-suite.allow_lan_dns.src_list) echo '' ;;
      stealth-suite.allow_lan_dns.dst_list) echo '' ;;
      stealth-suite.allow_lan_dns.protocol) echo udp ;;
      stealth-suite.allow_lan_dns.sport) echo '' ;;
      stealth-suite.allow_lan_dns.dport) echo 53 ;;
      stealth-suite.allow_lan_dns.ct_state) echo '' ;;
      stealth-suite.allow_lan_dns.action) echo accept ;;
      stealth-suite.allow_lan_dns.log) echo 0 ;;
      stealth-suite.filter_input_early.enabled) echo 1 ;;
      stealth-suite.filter_input_early.order) echo "${SS_TEST_EARLY_ORDER:-10}" ;;
      stealth-suite.filter_input_early.chain) echo input ;;
      stealth-suite.filter_input_early.family) echo ipv4 ;;
      stealth-suite.filter_input_early.iifname) echo br-guest ;;
      stealth-suite.filter_input_early.iif_group) echo '' ;;
      stealth-suite.filter_input_early.oifname) echo '' ;;
      stealth-suite.filter_input_early.oif_group) echo '' ;;
      stealth-suite.filter_input_early.src_addr) echo '' ;;
      stealth-suite.filter_input_early.dst_addr) echo '' ;;
      stealth-suite.filter_input_early.src_list) echo '' ;;
      stealth-suite.filter_input_early.dst_list) echo '' ;;
      stealth-suite.filter_input_early.protocol) echo tcp ;;
      stealth-suite.filter_input_early.sport) echo '' ;;
      stealth-suite.filter_input_early.dport) echo 2222 ;;
      stealth-suite.filter_input_early.ct_state) echo '' ;;
      stealth-suite.filter_input_early.action) echo drop ;;
      stealth-suite.filter_input_early.log) echo 0 ;;
      stealth-suite.masq_wan.enabled) echo 1 ;;
      stealth-suite.masq_wan.family) echo "${SS_TEST_MASQ_FAMILY:-ipv4}" ;;
      stealth-suite.masq_wan.order) echo 20 ;;
      stealth-suite.masq_wan.oifname) echo '' ;;
      stealth-suite.masq_wan.oif_group) echo wan_devices ;;
      stealth-suite.masq_wan.iifname) echo '' ;;
      stealth-suite.masq_wan.iif_group) echo lan_devices ;;
      stealth-suite.masq_wan.src_addr) echo "${SS_TEST_MASQ_SRC_ADDR:-192.0.2.0/24}" ;;
      stealth-suite.masq_wan.src_list) echo "${SS_TEST_MASQ_SRC_LIST:-blocked_v4}" ;;
      stealth-suite.masq_guest.enabled) echo 1 ;;
      stealth-suite.masq_guest.order) echo "${SS_TEST_MASQ_GUEST_ORDER:-10}" ;;
      stealth-suite.masq_guest.oifname) echo wwan0 ;;
      stealth-suite.masq_guest.oif_group) echo '' ;;
      stealth-suite.masq_guest.iifname) echo '' ;;
      stealth-suite.masq_guest.iif_group) echo '' ;;
      stealth-suite.masq_guest.src_addr) echo '' ;;
      stealth-suite.masq_guest.src_list) echo '' ;;
      stealth-suite.dnat_https.enabled) echo 1 ;;
      stealth-suite.dnat_https.order) echo 20 ;;
      stealth-suite.dnat_https.family) echo "${SS_TEST_DNAT_FAMILY:-ipv4}" ;;
      stealth-suite.dnat_https.action) echo dnat ;;
      stealth-suite.dnat_https.iifname) echo '' ;;
      stealth-suite.dnat_https.iif_group) echo wan_devices ;;
      stealth-suite.dnat_https.oifname) echo '' ;;
      stealth-suite.dnat_https.oif_group) echo '' ;;
      stealth-suite.dnat_https.src_addr) echo '' ;;
      stealth-suite.dnat_https.dst_addr) echo '' ;;
      stealth-suite.dnat_https.src_list) echo '' ;;
      stealth-suite.dnat_https.dst_list) echo '' ;;
      stealth-suite.dnat_https.protocol) echo tcp ;;
      stealth-suite.dnat_https.sport) echo '' ;;
      stealth-suite.dnat_https.dport) echo 443 ;;
      stealth-suite.dnat_https.ct_state) echo '' ;;
      stealth-suite.dnat_https.to_addr) echo "${SS_TEST_DNAT_TARGET:-192.0.2.10}" ;;
      stealth-suite.dnat_https.to_port) echo 8443 ;;
      stealth-suite.dnat_https.to_addr_end) echo "${SS_TEST_DNAT_POOL_ADDR_END:-}" ;;
      stealth-suite.dnat_https.to_port_end) echo "${SS_TEST_DNAT_POOL_PORT_END:-}" ;;
      stealth-suite.dnat_https.hairpin_enabled) echo "${SS_TEST_DNAT_HAIRPIN:-0}" ;;
      stealth-suite.dnat_https.hairpin_iif_group) echo "${SS_TEST_HAIRPIN_IIF_GROUP:-lan_devices}" ;;
      stealth-suite.dnat_https.hairpin_oif_group) echo "${SS_TEST_HAIRPIN_OIF_GROUP:-lan_devices}" ;;
      stealth-suite.snat_static.enabled) echo 1 ;;
      stealth-suite.snat_static.order) echo "${SS_TEST_SNAT_ORDER:-30}" ;;
      stealth-suite.snat_static.family) echo "${SS_TEST_SNAT_FAMILY:-ipv4}" ;;
      stealth-suite.snat_static.action) echo snat ;;
      stealth-suite.snat_static.iifname) echo '' ;;
      stealth-suite.snat_static.oifname) echo '' ;;
      stealth-suite.snat_static.oif_group) echo wan_devices ;;
      stealth-suite.snat_static.iif_group) echo '' ;;
      stealth-suite.snat_static.src_addr) echo "${SS_TEST_SNAT_SRC:-192.0.2.0/24}" ;;
      stealth-suite.snat_static.dst_addr) echo '' ;;
      stealth-suite.snat_static.src_list) echo '' ;;
      stealth-suite.snat_static.dst_list) echo '' ;;
      stealth-suite.snat_static.protocol) echo all ;;
      stealth-suite.snat_static.sport) echo '' ;;
      stealth-suite.snat_static.dport) echo '' ;;
      stealth-suite.snat_static.ct_state) echo '' ;;
      stealth-suite.snat_static.to_addr) echo "${SS_TEST_SNAT_TARGET:-198.51.100.10}" ;;
      stealth-suite.snat_static.to_port) echo '' ;;
      stealth-suite.snat_pool.enabled) echo 1 ;;
      stealth-suite.snat_pool.order) echo 35 ;;
      stealth-suite.snat_pool.family) echo ipv4 ;;
      stealth-suite.snat_pool.action) echo snat ;;
      stealth-suite.snat_pool.iifname) echo '' ;;
      stealth-suite.snat_pool.oifname) echo '' ;;
      stealth-suite.snat_pool.oif_group) echo wan_devices ;;
      stealth-suite.snat_pool.iif_group) echo '' ;;
      stealth-suite.snat_pool.src_addr) echo '192.0.2.0/24' ;;
      stealth-suite.snat_pool.dst_addr) echo '' ;;
      stealth-suite.snat_pool.src_list) echo '' ;;
      stealth-suite.snat_pool.dst_list) echo '' ;;
      stealth-suite.snat_pool.protocol) echo tcp_udp ;;
      stealth-suite.snat_pool.sport) echo '' ;;
      stealth-suite.snat_pool.dport) echo '' ;;
      stealth-suite.snat_pool.ct_state) echo '' ;;
      stealth-suite.snat_pool.to_addr) echo "${SS_TEST_SNAT_POOL_START:-198.51.100.20}" ;;
      stealth-suite.snat_pool.to_addr_end) echo "${SS_TEST_SNAT_POOL_END:-198.51.100.30}" ;;
      stealth-suite.snat_pool.to_port) echo "${SS_TEST_SNAT_POOL_PORT_START:-10000}" ;;
      stealth-suite.snat_pool.to_port_end) echo "${SS_TEST_SNAT_POOL_PORT_END:-20000}" ;;
      stealth-suite.redirect_dns.enabled) echo 1 ;;
      stealth-suite.redirect_dns.order) echo 10 ;;
      stealth-suite.redirect_dns.family) echo "${SS_TEST_REDIRECT_FAMILY:-ipv4}" ;;
      stealth-suite.redirect_dns.action) echo redirect ;;
      stealth-suite.redirect_dns.iifname) echo '' ;;
      stealth-suite.redirect_dns.iif_group) echo lan_devices ;;
      stealth-suite.redirect_dns.oifname) echo '' ;;
      stealth-suite.redirect_dns.oif_group) echo '' ;;
      stealth-suite.redirect_dns.src_addr) echo '' ;;
      stealth-suite.redirect_dns.dst_addr) echo '' ;;
      stealth-suite.redirect_dns.src_list) echo '' ;;
      stealth-suite.redirect_dns.dst_list) echo '' ;;
      stealth-suite.redirect_dns.protocol) echo "${SS_TEST_REDIRECT_PROTOCOL:-tcp_udp}" ;;
      stealth-suite.redirect_dns.sport) echo '' ;;
      stealth-suite.redirect_dns.dport) echo 53 ;;
      stealth-suite.redirect_dns.ct_state) echo '' ;;
      stealth-suite.redirect_dns.to_addr) echo '' ;;
      stealth-suite.redirect_dns.to_port) echo 1053 ;;
      stealth-suite.raw_drop_telnet.enabled) echo 1 ;;
      stealth-suite.raw_drop_telnet.order) echo 20 ;;
      stealth-suite.raw_drop_telnet.chain) echo "${SS_TEST_RAW_CT_CHAIN:-prerouting}" ;;
      stealth-suite.raw_drop_telnet.family) echo ipv4 ;;
      stealth-suite.raw_drop_telnet.iifname) echo '' ;;
      stealth-suite.raw_drop_telnet.iif_group) echo wan_devices ;;
      stealth-suite.raw_drop_telnet.oifname) echo '' ;;
      stealth-suite.raw_drop_telnet.src_addr) echo '' ;;
      stealth-suite.raw_drop_telnet.dst_addr) echo '' ;;
      stealth-suite.raw_drop_telnet.src_list) echo '' ;;
      stealth-suite.raw_drop_telnet.dst_list) echo '' ;;
      stealth-suite.raw_drop_telnet.protocol) echo tcp ;;
      stealth-suite.raw_drop_telnet.sport) echo '' ;;
      stealth-suite.raw_drop_telnet.dport) echo 23 ;;
      stealth-suite.raw_drop_telnet.ct_state) echo "${SS_TEST_RAW_CT_STATE:-}" ;;
      stealth-suite.raw_drop_telnet.action) echo drop ;;
      stealth-suite.raw_drop_telnet.log) echo 0 ;;
      stealth-suite.raw_drop_telnet.log_rate) echo 5 ;;
      stealth-suite.raw_drop_telnet.log_burst) echo 10 ;;
      stealth-suite.raw_input_early.enabled) echo 1 ;;
      stealth-suite.raw_input_early.order) echo "${SS_TEST_RAW_EARLY_ORDER:-10}" ;;
      stealth-suite.raw_input_early.chain) echo prerouting ;;
      stealth-suite.raw_input_early.family) echo ipv4 ;;
      stealth-suite.raw_input_early.iifname) echo br-guest ;;
      stealth-suite.raw_input_early.iif_group) echo '' ;;
      stealth-suite.raw_input_early.oifname) echo '' ;;
      stealth-suite.raw_input_early.oif_group) echo '' ;;
      stealth-suite.raw_input_early.src_addr) echo '' ;;
      stealth-suite.raw_input_early.dst_addr) echo '' ;;
      stealth-suite.raw_input_early.src_list) echo '' ;;
      stealth-suite.raw_input_early.dst_list) echo '' ;;
      stealth-suite.raw_input_early.protocol) echo udp ;;
      stealth-suite.raw_input_early.sport) echo '' ;;
      stealth-suite.raw_input_early.dport) echo 5353 ;;
      stealth-suite.raw_input_early.ct_state) echo '' ;;
      stealth-suite.raw_input_early.action) echo drop ;;
      stealth-suite.raw_input_early.log) echo 0 ;;
      stealth-suite.raw_router_input.enabled) echo 1 ;;
      stealth-suite.raw_router_input.order) echo 15 ;;
      stealth-suite.raw_router_input.chain) echo input ;;
      stealth-suite.raw_router_input.family) echo ipv4 ;;
      stealth-suite.raw_router_input.iifname) echo br-guest ;;
      stealth-suite.raw_router_input.iif_group) echo '' ;;
      stealth-suite.raw_router_input.oifname) echo "${SS_TEST_RAW_INPUT_OIF:-}" ;;
      stealth-suite.raw_router_input.oif_group) echo '' ;;
      stealth-suite.raw_router_input.src_addr) echo '' ;;
      stealth-suite.raw_router_input.dst_addr) echo '' ;;
      stealth-suite.raw_router_input.src_list) echo '' ;;
      stealth-suite.raw_router_input.dst_list) echo '' ;;
      stealth-suite.raw_router_input.protocol) echo tcp ;;
      stealth-suite.raw_router_input.sport) echo '' ;;
      stealth-suite.raw_router_input.dport) echo 8443 ;;
      stealth-suite.raw_router_input.ct_state) echo '' ;;
      stealth-suite.raw_router_input.action) echo drop ;;
      stealth-suite.raw_router_input.log) echo 0 ;;
      stealth-suite.raw_routed_forward.enabled) echo 1 ;;
      stealth-suite.raw_routed_forward.order) echo 15 ;;
      stealth-suite.raw_routed_forward.chain) echo forward ;;
      stealth-suite.raw_routed_forward.family) echo ipv4 ;;
      stealth-suite.raw_routed_forward.iifname) echo br-guest ;;
      stealth-suite.raw_routed_forward.iif_group) echo '' ;;
      stealth-suite.raw_routed_forward.oifname) echo eth0.2 ;;
      stealth-suite.raw_routed_forward.oif_group) echo '' ;;
      stealth-suite.raw_routed_forward.src_addr) echo '' ;;
      stealth-suite.raw_routed_forward.dst_addr) echo '' ;;
      stealth-suite.raw_routed_forward.src_list) echo '' ;;
      stealth-suite.raw_routed_forward.dst_list) echo '' ;;
      stealth-suite.raw_routed_forward.protocol) echo udp ;;
      stealth-suite.raw_routed_forward.sport) echo '' ;;
      stealth-suite.raw_routed_forward.dport) echo 5354 ;;
      stealth-suite.raw_routed_forward.ct_state) echo '' ;;
      stealth-suite.raw_routed_forward.action) echo drop ;;
      stealth-suite.raw_routed_forward.log) echo 0 ;;
      stealth-suite.raw_egress_post.enabled) echo 1 ;;
      stealth-suite.raw_egress_post.order) echo 15 ;;
      stealth-suite.raw_egress_post.chain) echo postrouting ;;
      stealth-suite.raw_egress_post.family) echo ipv6 ;;
      stealth-suite.raw_egress_post.iifname) echo br-lan ;;
      stealth-suite.raw_egress_post.iif_group) echo '' ;;
      stealth-suite.raw_egress_post.oifname) echo eth0.2 ;;
      stealth-suite.raw_egress_post.oif_group) echo '' ;;
      stealth-suite.raw_egress_post.src_addr) echo '' ;;
      stealth-suite.raw_egress_post.dst_addr) echo '' ;;
      stealth-suite.raw_egress_post.src_list) echo '' ;;
      stealth-suite.raw_egress_post.dst_list) echo '' ;;
      stealth-suite.raw_egress_post.protocol) echo icmpv6 ;;
      stealth-suite.raw_egress_post.icmp_type) echo 128 ;;
      stealth-suite.raw_egress_post.icmp_code) echo 0 ;;
      stealth-suite.raw_egress_post.sport) echo '' ;;
      stealth-suite.raw_egress_post.dport) echo '' ;;
      stealth-suite.raw_egress_post.ct_state) echo '' ;;
      stealth-suite.raw_egress_post.action) echo drop ;;
      stealth-suite.raw_egress_post.log) echo 0 ;;
      stealth-suite.ttl_v4.enabled) echo "${SS_TEST_TTL_V4_ENABLED:-0}" ;;
      stealth-suite.ttl_v4.order) echo "${SS_TEST_TTL_V4_ORDER:-20}" ;;
      stealth-suite.ttl_v4.chain) echo "${SS_TEST_TTL_V4_CHAIN:-forward}" ;;
      stealth-suite.ttl_v4.family) echo ipv4 ;;
      stealth-suite.ttl_v4.iifname) [ "${SS_TEST_TTL_V4_NO_INTERFACES:-0}" = 1 ] && echo '' || echo br-guest ;;
      stealth-suite.ttl_v4.iif_group) echo '' ;;
      stealth-suite.ttl_v4.oifname) [ "${SS_TEST_TTL_V4_NO_INTERFACES:-0}" = 1 ] && echo '' || echo eth0.2 ;;
      stealth-suite.ttl_v4.oif_group) echo '' ;;
      stealth-suite.ttl_v4.src_addr) echo '' ;;
      stealth-suite.ttl_v4.dst_addr) echo '' ;;
      stealth-suite.ttl_v4.src_list) echo '' ;;
      stealth-suite.ttl_v4.dst_list) echo '' ;;
      stealth-suite.ttl_v4.protocol) echo all ;;
      stealth-suite.ttl_v4.sport) echo '' ;;
      stealth-suite.ttl_v4.dport) echo '' ;;
      stealth-suite.ttl_v4.ct_state) echo '' ;;
      stealth-suite.ttl_v4.match_value) echo "${SS_TEST_TTL_V4_MATCH_VALUE:-}" ;;
      stealth-suite.ttl_v4.value) echo "${SS_TEST_TTL_V4_VALUE:-64}" ;;
      stealth-suite.ttl_v6.enabled) echo "${SS_TEST_TTL_V6_ENABLED:-0}" ;;
      stealth-suite.ttl_v6.order) echo "${SS_TEST_TTL_V6_ORDER:-10}" ;;
      stealth-suite.ttl_v6.chain) echo forward ;;
      stealth-suite.ttl_v6.family) echo ipv6 ;;
      stealth-suite.ttl_v6.iifname) echo br-lan ;;
      stealth-suite.ttl_v6.iif_group) echo '' ;;
      stealth-suite.ttl_v6.oifname) echo eth0.2 ;;
      stealth-suite.ttl_v6.oif_group) echo '' ;;
      stealth-suite.ttl_v6.src_addr) echo '' ;;
      stealth-suite.ttl_v6.dst_addr) echo '' ;;
      stealth-suite.ttl_v6.src_list) echo '' ;;
      stealth-suite.ttl_v6.dst_list) echo '' ;;
      stealth-suite.ttl_v6.protocol) echo all ;;
      stealth-suite.ttl_v6.sport) echo '' ;;
      stealth-suite.ttl_v6.dport) echo '' ;;
      stealth-suite.ttl_v6.ct_state) echo '' ;;
      stealth-suite.ttl_v6.match_value) echo "${SS_TEST_TTL_V6_MATCH_VALUE:-}" ;;
      stealth-suite.ttl_v6.value) echo "${SS_TEST_TTL_V6_VALUE:-65}" ;;
      stealth-suite.dscp_egress.enabled) echo "${SS_TEST_DSCP_ENABLED:-0}" ;;
      stealth-suite.dscp_egress.order) echo "${SS_TEST_DSCP_ORDER:-10}" ;;
      stealth-suite.dscp_egress.chain) echo "${SS_TEST_DSCP_CHAIN:-postrouting}" ;;
      stealth-suite.dscp_egress.family) echo "${SS_TEST_DSCP_FAMILY:-ipv4}" ;;
      stealth-suite.dscp_egress.iifname) [ "${SS_TEST_DSCP_NO_INTERFACES:-0}" = 1 ] && echo '' || echo br-lan ;;
      stealth-suite.dscp_egress.iif_group) echo '' ;;
      stealth-suite.dscp_egress.oifname) [ "${SS_TEST_DSCP_NO_INTERFACES:-0}" = 1 ] && echo '' || echo eth0.2 ;;
      stealth-suite.dscp_egress.oif_group) echo '' ;;
      stealth-suite.dscp_egress.src_addr) echo '' ;;
      stealth-suite.dscp_egress.dst_addr) echo '' ;;
      stealth-suite.dscp_egress.src_list) echo '' ;;
      stealth-suite.dscp_egress.dst_list) echo '' ;;
      stealth-suite.dscp_egress.protocol) echo udp ;;
      stealth-suite.dscp_egress.sport) echo '' ;;
      stealth-suite.dscp_egress.dport) echo 5060 ;;
      stealth-suite.dscp_egress.ct_state) echo '' ;;
      stealth-suite.dscp_egress.action) echo set_dscp ;;
      stealth-suite.dscp_egress.value) echo "${SS_TEST_DSCP_VALUE:-46}" ;;
      stealth-suite.mss_egress.enabled) echo "${SS_TEST_MSS_ENABLED:-0}" ;;
      stealth-suite.mss_egress.order) echo "${SS_TEST_MSS_ORDER:-20}" ;;
      stealth-suite.mss_egress.chain) echo "${SS_TEST_MSS_CHAIN:-postrouting}" ;;
      stealth-suite.mss_egress.family) echo ipv4 ;;
      stealth-suite.mss_egress.iifname) echo br-lan ;;
      stealth-suite.mss_egress.iif_group) echo '' ;;
      stealth-suite.mss_egress.oifname) echo eth0.2 ;;
      stealth-suite.mss_egress.oif_group) echo '' ;;
      stealth-suite.mss_egress.src_addr) echo '' ;;
      stealth-suite.mss_egress.dst_addr) echo '' ;;
      stealth-suite.mss_egress.src_list) echo '' ;;
      stealth-suite.mss_egress.dst_list) echo '' ;;
      stealth-suite.mss_egress.protocol) echo "${SS_TEST_MSS_PROTOCOL:-tcp}" ;;
      stealth-suite.mss_egress.sport) echo '' ;;
      stealth-suite.mss_egress.dport) echo 443 ;;
      stealth-suite.mss_egress.ct_state) echo '' ;;
      stealth-suite.mss_egress.action) echo clamp_mss ;;
      stealth-suite.mss_egress.value) echo "${SS_TEST_MSS_VALUE:-1360}" ;;
      stealth-suite.police_voice.enabled) echo "${SS_TEST_POLICE_ENABLED:-0}" ;;
      stealth-suite.police_voice.order) echo "${SS_TEST_POLICE_ORDER:-30}" ;;
      stealth-suite.police_voice.chain) echo "${SS_TEST_POLICE_CHAIN:-forward}" ;;
      stealth-suite.police_voice.family) echo "${SS_TEST_POLICE_FAMILY:-ipv4}" ;;
      stealth-suite.police_voice.iifname) echo '' ;;
      stealth-suite.police_voice.iif_group) [ "${SS_TEST_POLICE_NO_INTERFACES:-0}" = 1 ] && echo '' || echo lan_devices ;;
      stealth-suite.police_voice.oifname) echo '' ;;
      stealth-suite.police_voice.oif_group) [ "${SS_TEST_POLICE_NO_INTERFACES:-0}" = 1 ] && echo '' || echo wan_devices ;;
      stealth-suite.police_voice.src_addr) echo '' ;;
      stealth-suite.police_voice.dst_addr) echo '' ;;
      stealth-suite.police_voice.src_list) echo '' ;;
      stealth-suite.police_voice.dst_list) echo '' ;;
      stealth-suite.police_voice.protocol) echo udp ;;
      stealth-suite.police_voice.sport) echo '' ;;
      stealth-suite.police_voice.dport) echo 5060 ;;
      stealth-suite.police_voice.ct_state) echo '' ;;
      stealth-suite.police_voice.action) echo police_dscp ;;
      stealth-suite.police_voice.value) echo "${SS_TEST_POLICE_VALUE:-46}" ;;
      stealth-suite.police_voice.police_rate_kbytes) echo "${SS_TEST_POLICE_RATE:-256}" ;;
      stealth-suite.police_voice.police_burst_kbytes) echo "${SS_TEST_POLICE_BURST:-128}" ;;
      stealth-suite.dscp_device_class.enabled) echo "${SS_TEST_DSCP_DEVICE_ENABLED:-0}" ;;
      stealth-suite.dscp_device_class.order) echo "${SS_TEST_DSCP_DEVICE_ORDER:-5}" ;;
      stealth-suite.dscp_device_class.chain) echo "${SS_TEST_DSCP_DEVICE_CHAIN:-forward}" ;;
      stealth-suite.dscp_device_class.family) echo ipv4 ;;
      stealth-suite.dscp_device_class.iifname) echo '' ;;
      stealth-suite.dscp_device_class.iif_group) echo lan_devices ;;
      stealth-suite.dscp_device_class.oifname) echo '' ;;
      stealth-suite.dscp_device_class.oif_group)
        case "${SS_TEST_DSCP_DEVICE_CHAIN:-forward}" in prerouting|input) echo '' ;; *) echo wan_devices ;; esac
        ;;
      stealth-suite.dscp_device_class.src_mac) echo "${SS_TEST_DSCP_DEVICE_SRC_MAC:-}" ;;
      stealth-suite.dscp_device_class.src_mac_group) echo "${SS_TEST_DSCP_DEVICE_SRC_MAC_GROUP:-}" ;;
      stealth-suite.dscp_device_class.src_addr) echo '' ;;
      stealth-suite.dscp_device_class.dst_addr) echo '' ;;
      stealth-suite.dscp_device_class.src_list) echo '' ;;
      stealth-suite.dscp_device_class.dst_list) echo '' ;;
      stealth-suite.dscp_device_class.protocol) echo udp ;;
      stealth-suite.dscp_device_class.sport) echo '' ;;
      stealth-suite.dscp_device_class.dport) echo 5060 ;;
      stealth-suite.dscp_device_class.ct_state) echo '' ;;
      stealth-suite.dscp_device_class.action) echo "${SS_TEST_DSCP_DEVICE_ACTION:-set_dscp}" ;;
      stealth-suite.dscp_device_class.value) echo "${SS_TEST_DSCP_DEVICE_VALUE:-34}" ;;
      stealth-suite.dscp_device_class.police_rate_kbytes) echo 128 ;;
      stealth-suite.dscp_device_class.police_burst_kbytes) echo 64 ;;
      stealth-suite.blocked_v6.enabled) echo 1 ;;
      stealth-suite.blocked_v6.family) echo "${SS_TEST_BLOCKED_V6_FAMILY:-ipv6}" ;;
      stealth-suite.blocked_v6_entry.enabled) echo 1 ;;
      stealth-suite.blocked_v6_entry.list) echo blocked_v6 ;;
      stealth-suite.blocked_v6_entry.address) echo "${SS_TEST_BAD_IPV6_PREFIX:-2001:db8:1234::/48}" ;;
      stealth-suite.blocked_v6_full_entry.enabled) echo 1 ;;
      stealth-suite.blocked_v6_full_entry.list) echo blocked_v6 ;;
      stealth-suite.blocked_v6_full_entry.address) echo 2001:0db8:0000:0000:0000:0000:0000:0001/128 ;;
      stealth-suite.icmpv4_ping.enabled) echo 1 ;;
      stealth-suite.icmpv4_ping.chain) echo input ;;
      stealth-suite.icmpv4_ping.family) echo ipv4 ;;
      stealth-suite.icmpv4_ping.iifname) echo br-lan ;;
      stealth-suite.icmpv4_ping.iif_group) echo '' ;;
      stealth-suite.icmpv4_ping.oifname) echo '' ;;
      stealth-suite.icmpv4_ping.oif_group) echo '' ;;
      stealth-suite.icmpv4_ping.src_addr) echo '' ;;
      stealth-suite.icmpv4_ping.dst_addr) echo '' ;;
      stealth-suite.icmpv4_ping.src_list) echo '' ;;
      stealth-suite.icmpv4_ping.dst_list) echo '' ;;
      stealth-suite.icmpv4_ping.protocol) echo icmp ;;
      stealth-suite.icmpv4_ping.icmp_type) echo "${SS_TEST_ICMPV4_TYPE:-8}" ;;
      stealth-suite.icmpv4_ping.icmp_code) echo "${SS_TEST_ICMPV4_CODE:-0}" ;;
      stealth-suite.icmpv4_ping.sport) echo '' ;;
      stealth-suite.icmpv4_ping.dport) echo '' ;;
      stealth-suite.icmpv4_ping.ct_state) echo '' ;;
      stealth-suite.icmpv4_ping.action) echo drop ;;
      stealth-suite.icmpv4_ping.log) echo 0 ;;
      stealth-suite.icmpv6_nd.enabled) echo 1 ;;
      stealth-suite.icmpv6_nd.chain) echo input ;;
      stealth-suite.icmpv6_nd.family) echo "${SS_TEST_ICMPV6_FAMILY:-ipv6}" ;;
      stealth-suite.icmpv6_nd.iifname) echo br-lan ;;
      stealth-suite.icmpv6_nd.iif_group) echo '' ;;
      stealth-suite.icmpv6_nd.oifname) echo '' ;;
      stealth-suite.icmpv6_nd.oif_group) echo '' ;;
      stealth-suite.icmpv6_nd.src_addr) echo "${SS_TEST_ICMPV6_SRC_ADDR:-fe80::/10}" ;;
      stealth-suite.icmpv6_nd.dst_addr) echo '' ;;
      stealth-suite.icmpv6_nd.src_list) echo "${SS_TEST_ICMPV6_SRC_LIST:-blocked_v6}" ;;
      stealth-suite.icmpv6_nd.dst_list) echo '' ;;
      stealth-suite.icmpv6_nd.protocol) echo "${SS_TEST_ICMPV6_PROTOCOL:-icmpv6}" ;;
      stealth-suite.icmpv6_nd.icmp_type) echo "${SS_TEST_ICMPV6_TYPE:-135}" ;;
      stealth-suite.icmpv6_nd.icmp_code) echo "${SS_TEST_ICMPV6_CODE:-0}" ;;
      stealth-suite.icmpv6_nd.sport) echo '' ;;
      stealth-suite.icmpv6_nd.dport) echo '' ;;
      stealth-suite.icmpv6_nd.ct_state) echo '' ;;
      stealth-suite.icmpv6_nd.action) echo accept ;;
      stealth-suite.icmpv6_nd.log) echo 0 ;;
      stealth-suite.raw_icmpv6_echo.enabled) echo 1 ;;
      stealth-suite.raw_icmpv6_echo.chain) echo "${SS_TEST_RAW_OUTPUT_CHAIN:-prerouting}" ;;
      stealth-suite.raw_icmpv6_echo.family) echo ipv6 ;;
      stealth-suite.raw_icmpv6_echo.iifname) echo "${SS_TEST_RAW_OUTPUT_IIF:-}" ;;
      stealth-suite.raw_icmpv6_echo.iif_group) echo wan_devices ;;
      stealth-suite.raw_icmpv6_echo.oifname) echo '' ;;
      stealth-suite.raw_icmpv6_echo.oif_group) echo '' ;;
      stealth-suite.raw_icmpv6_echo.src_addr) echo '' ;;
      stealth-suite.raw_icmpv6_echo.dst_addr) echo '' ;;
      stealth-suite.raw_icmpv6_echo.src_list) echo '' ;;
      stealth-suite.raw_icmpv6_echo.dst_list) echo '' ;;
      stealth-suite.raw_icmpv6_echo.protocol) echo icmpv6 ;;
      stealth-suite.raw_icmpv6_echo.icmp_type) echo 128 ;;
      stealth-suite.raw_icmpv6_echo.icmp_code) echo '' ;;
      stealth-suite.raw_icmpv6_echo.sport) echo '' ;;
      stealth-suite.raw_icmpv6_echo.dport) echo '' ;;
      stealth-suite.raw_icmpv6_echo.ct_state) echo '' ;;
      stealth-suite.raw_icmpv6_echo.action) echo drop ;;
      stealth-suite.raw_icmpv6_echo.log) echo 0 ;;
      stealth-suite.filter_pre_dnat.enabled) echo 1 ;;
      stealth-suite.filter_pre_dnat.chain) echo prerouting ;;
      stealth-suite.filter_pre_dnat.family) echo ipv4 ;;
      stealth-suite.filter_pre_dnat.iifname) echo eth0.2 ;;
      stealth-suite.filter_pre_dnat.iif_group) echo '' ;;
      stealth-suite.filter_pre_dnat.oifname) echo "${SS_TEST_PREROUTING_OIF:-}" ;;
      stealth-suite.filter_pre_dnat.oif_group) echo '' ;;
      stealth-suite.filter_pre_dnat.src_addr) echo '' ;;
      stealth-suite.filter_pre_dnat.dst_addr) echo '' ;;
      stealth-suite.filter_pre_dnat.src_list) echo '' ;;
      stealth-suite.filter_pre_dnat.dst_list) echo '' ;;
      stealth-suite.filter_pre_dnat.protocol) echo tcp ;;
      stealth-suite.filter_pre_dnat.sport) echo '' ;;
      stealth-suite.filter_pre_dnat.dport) echo 8080 ;;
      stealth-suite.filter_pre_dnat.ct_state) echo '' ;;
      stealth-suite.filter_pre_dnat.action) echo reject ;;
      stealth-suite.filter_pre_dnat.log) echo 0 ;;
      stealth-suite.filter_postrouting.enabled) echo 1 ;;
      stealth-suite.filter_postrouting.chain) echo postrouting ;;
      stealth-suite.filter_postrouting.family) echo ipv6 ;;
      stealth-suite.filter_postrouting.iifname) echo br-lan ;;
      stealth-suite.filter_postrouting.iif_group) echo '' ;;
      stealth-suite.filter_postrouting.oifname) echo eth0.2 ;;
      stealth-suite.filter_postrouting.oif_group) echo '' ;;
      stealth-suite.filter_postrouting.src_addr) echo 2001:db8::/64 ;;
      stealth-suite.filter_postrouting.dst_addr) echo '' ;;
      stealth-suite.filter_postrouting.src_list) echo '' ;;
      stealth-suite.filter_postrouting.dst_list) echo '' ;;
      stealth-suite.filter_postrouting.protocol) echo tcp ;;
      stealth-suite.filter_postrouting.sport) echo '' ;;
      stealth-suite.filter_postrouting.dport) echo 443 ;;
      stealth-suite.filter_postrouting.ct_state) echo '' ;;
      stealth-suite.filter_postrouting.action) echo "${SS_TEST_POSTROUTING_ACTION:-drop}" ;;
      stealth-suite.filter_postrouting.log) echo 0 ;;
      *) exit 1 ;;
    esac
    ;;
  set)
    case "${2:-}" in
      stealth-suite.firewall.enabled=0) echo 0 > "$SS_TEST_UCI_ENABLED_FILE" ;;
      stealth-suite.firewall.enabled=1) echo 1 > "$SS_TEST_UCI_ENABLED_FILE" ;;
      *) exit 2 ;;
    esac
    ;;
  commit)
    [ "${2:-}" = stealth-suite ] || exit 2
    ;;
  *) exit 2 ;;
esac
STUB

cat > "$TMP/bin/ubus" <<'STUB'
#!/bin/sh
[ "$1" = call ] && [ "$3" = status ] || exit 2
case "$2" in
  network.interface.wan) printf '%s\n' '{"l3_device":"pppoe-wan","up":true}' ;;
  network.interface.lte)
    if [ "${SS_TEST_LTE_DOWN:-0}" = 1 ]; then printf '%s\n' '{"l3_device":"wwan0","up":false}'; else printf '%s\n' '{"l3_device":"wwan0","up":true}'; fi
    ;;
  *) exit 1 ;;
esac
STUB
cat > "$TMP/bin/jsonfilter" <<'STUB'
#!/bin/sh
[ "$1" = -s ] && [ "$3" = -e ] || exit 2
_json=$2
case "$4" in
  @.up)
    case "$_json" in *'"up":true'*) echo true ;; *) echo false ;; esac
    ;;
  @.l3_device)
    printf '%s\n' "$_json" | awk -F'"l3_device":"' 'NF > 1 { value = $2; sub(/".*/, "", value); print value; exit }'
    ;;
  *) exit 2 ;;
esac
STUB

cat > "$TMP/bin/nft" <<'STUB'
#!/bin/sh
printf '%s\n' "$*" >> "$SS_TEST_NFT_LOG"
case "$*" in
  --version) echo 'nftables v1.1.1' ;;
  'list tables')
    echo 'table inet fw4'
    [ ! -s "$SS_TEST_NFT_STATE" ] || echo 'table inet stealth_suite'
    ;;
  'list table inet stealth_suite')
    [ -s "$SS_TEST_NFT_STATE" ] || exit 1
    if [ "${SS_TEST_NFT_STATS:-0}" = 1 ] && [ -r "${SS_TEST_NFT_STATS_FILE:-}" ]; then
      cat "$SS_TEST_NFT_STATS_FILE"
    else
      cat "$SS_TEST_NFT_STATE"
    fi
    ;;
  '-c -f '* )
    file=${3}
    [ -r "$file" ] || exit 1
    grep -q 'INVALID_TEST_SYNTAX' "$file" && exit 1
    # A real check-only operation must replace an existing owned table before
    # adding it; a bare add would fail with EEXIST on a live ruleset.
    if [ -s "$SS_TEST_NFT_STATE" ] && grep -q '^table inet stealth_suite' "$file" && ! grep -q '^delete table inet stealth_suite$' "$file"; then
      exit 1
    fi
    [ "${SS_TEST_NFT_FAIL_CHECK:-0}" != 1 ] || exit 1
    exit 0
    ;;
  '-f '* )
    file=${2}
    [ -r "$file" ] || exit 1
    [ "${SS_TEST_NFT_FAIL_APPLY:-0}" != 1 ] || exit 1
    awk '$0 != "delete table inet stealth_suite" && $0 !~ /^# STEALTH-SUITE-CONFIRMED-.*CHECKSUM=/ { print }' "$file" > "$SS_TEST_NFT_STATE.tmp"
    if grep -q '^table inet stealth_suite' "$SS_TEST_NFT_STATE.tmp"; then
      mv "$SS_TEST_NFT_STATE.tmp" "$SS_TEST_NFT_STATE"
    elif [ -s "$SS_TEST_NFT_STATE.tmp" ]; then
      rm -f "$SS_TEST_NFT_STATE.tmp"
      exit 1
    else
      rm -f "$SS_TEST_NFT_STATE.tmp" "$SS_TEST_NFT_STATE"
    fi
    ;;
  *) echo "unexpected nft invocation: $*" >&2; exit 90 ;;
esac
STUB
cat > "$TMP/bin/mv" <<'STUB'
#!/bin/sh
_target=${2:-}
if [ "${SS_TEST_FAIL_PENDING_UPDATE:-0}" = 1 ] && [ "$_target" = "${SS_TEST_UCI_PENDING_TARGET:-}" ]; then
  exit 1
fi
case "$_target" in
  */completed-*) [ "${SS_TEST_FAIL_RETIRE:-0}" != 1 ] || exit 1 ;;
esac
exec /bin/mv "$@"
STUB
chmod +x "$TMP/bin/uci" "$TMP/bin/nft" "$TMP/bin/mv" "$TMP/bin/ubus" "$TMP/bin/jsonfilter"

export PATH="$TMP/bin:/usr/bin:/bin"
export SS_TEST_NFT_LOG="$TMP/nft.log"
export SS_TEST_UCI_ENABLED_FILE="$TMP/state/firewall-enabled"
export SS_TEST_NFT_STATE="$TMP/state/table.nft"
export STEALTH_SUITE_LIB_DIR="$CORE/usr/lib/stealth-suite"
export STEALTH_SUITE_CONFIG="$CORE/etc/config/stealth-suite"
export STEALTH_SUITE_NFT_BIN=nft
export STEALTH_SUITE_UCI_BIN=uci
export STEALTH_SUITE_UBUS_BIN=ubus
export STEALTH_SUITE_JSONFILTER_BIN=jsonfilter
export STEALTH_SUITE_FW_STATE_DIR="$TMP/state"
export STEALTH_SUITE_FW_TMP="$TMP/run"
export STEALTH_SUITE_FW_LOCK="$TMP/lock/transaction.lock"
export STEALTH_SUITE_FW_DISABLE_WATCHDOG=1
CLI="$CORE/usr/sbin/stealth-suite"
run_cli() {
  if [ "${STEALTH_SUITE_TEST_BUSYBOX:-0}" = 1 ]; then busybox ash "$CLI" "$@"; else "$CLI" "$@"; fi
}

run_cli firewall render > "$TMP/render.nft"
grep -F 'table inet stealth_suite' "$TMP/render.nft" >/dev/null
! grep -E '(tcp|udp) dport 853' "$TMP/render.nft" >/dev/null
grep -F 'chain filter_prerouting { type filter hook prerouting priority -5; policy accept;' "$TMP/render.nft" >/dev/null
grep -F 'chain filter_postrouting { type filter hook postrouting priority -5; policy accept;' "$TMP/render.nft" >/dev/null
grep -F 'chain mangle_prerouting { type filter hook prerouting priority mangle; policy accept;' "$TMP/render.nft" >/dev/null
grep -F 'chain mangle_input { type filter hook input priority mangle; policy accept;' "$TMP/render.nft" >/dev/null
grep -F 'chain mangle_forward { type filter hook forward priority mangle; policy accept;' "$TMP/render.nft" >/dev/null
grep -F 'chain mangle_output { type filter hook output priority mangle; policy accept;' "$TMP/render.nft" >/dev/null
grep -F 'chain mangle_postrouting { type filter hook postrouting priority mangle; policy accept;' "$TMP/render.nft" >/dev/null
grep -F 'meta nfproto ipv4 iifname "eth0.2" meta l4proto tcp tcp dport 8080 counter reject' "$TMP/render.nft" >/dev/null
grep -F 'meta nfproto ipv6 iifname "br-lan" oifname "eth0.2" ip6 saddr 2001:db8::/64 meta l4proto tcp tcp dport 443 counter drop' "$TMP/render.nft" >/dev/null
grep -F 'set ss_blocked_v4 { type ipv4_addr; flags interval; elements = { 203.0.113.0/24 }; }' "$TMP/render.nft" >/dev/null
grep -F 'set ss_blocked_v6 { type ipv6_addr; flags interval; elements = { 2001:db8:1234::/48, 2001:0db8:0000:0000:0000:0000:0000:0001/128 }; }' "$TMP/render.nft" >/dev/null
grep -F 'meta nfproto ipv4 iifname "br-lan" meta l4proto icmp icmp type 8 icmp code 0 counter drop' "$TMP/render.nft" >/dev/null
grep -F 'meta nfproto ipv6 iifname "br-lan" ip6 saddr fe80::/10 ip6 saddr @ss_blocked_v6 meta l4proto ipv6-icmp icmpv6 type 135 icmpv6 code 0 counter accept' "$TMP/render.nft" >/dev/null
grep -F 'meta nfproto ipv6 iifname @ss_if_wan_devices meta l4proto ipv6-icmp icmpv6 type 128 counter drop' "$TMP/render.nft" >/dev/null
grep -F 'set ss_if_lan_devices { type ifname; elements = { "br-lan", "br-guest" }; }' "$TMP/render.nft" >/dev/null
grep -F 'set ss_if_wan_devices { type ifname; elements = { "eth0.2", "pppoe-wan" }; }' "$TMP/render.nft" >/dev/null
grep -F 'set ss_if_wan_logical { type ifname; elements = { "pppoe-wan", "wwan0" }; }' "$TMP/render.nft" >/dev/null
SS_TEST_LTE_DOWN=1
export SS_TEST_LTE_DOWN
run_cli firewall render > "$TMP/render-lte-down.nft"
grep -F 'set ss_if_wan_logical { type ifname; elements = { "pppoe-wan" }; }' "$TMP/render-lte-down.nft" >/dev/null
! grep -F 'set ss_if_wan_logical { type ifname; elements = { "pppoe-wan", "wwan0" }; }' "$TMP/render-lte-down.nft" >/dev/null
unset SS_TEST_LTE_DOWN
SS_TEST_WAN_POLICY_ENABLED=1
SS_TEST_WAN_POLICY_GROUP=wan_logical
export SS_TEST_WAN_POLICY_ENABLED SS_TEST_WAN_POLICY_GROUP
run_cli firewall render > "$TMP/render-logical-wan-guard.nft"
grep -F 'iifname @ss_if_wan_logical ct state established,related counter accept' "$TMP/render-logical-wan-guard.nft" >/dev/null
unset SS_TEST_WAN_POLICY_ENABLED SS_TEST_WAN_POLICY_GROUP
grep -F 'iifname @ss_if_lan_devices' "$TMP/render.nft" >/dev/null
grep -F 'ip saddr @ss_blocked_v4' "$TMP/render.nft" >/dev/null
grep -F 'limit rate 5/second burst 10 packets log prefix "StealthSuite: " level info' "$TMP/render.nft" >/dev/null
grep -F 'ip saddr @ss_blocked_v4 ip saddr 192.0.2.0/24 iifname @ss_if_lan_devices meta nfproto ipv4 oifname @ss_if_wan_devices counter masquerade' "$TMP/render.nft" >/dev/null
grep -F 'chain raw_prerouting { type filter hook prerouting priority raw; policy accept;' "$TMP/render.nft" >/dev/null
grep -F 'chain raw_input { type filter hook input priority raw; policy accept;' "$TMP/render.nft" >/dev/null
grep -F 'chain raw_forward { type filter hook forward priority raw; policy accept;' "$TMP/render.nft" >/dev/null
grep -F 'chain raw_postrouting { type filter hook postrouting priority raw; policy accept;' "$TMP/render.nft" >/dev/null
grep -F 'meta nfproto ipv4 iifname "br-guest" meta l4proto tcp tcp dport 8443 counter drop' "$TMP/render.nft" >/dev/null
grep -F 'meta nfproto ipv4 iifname "br-guest" oifname "eth0.2" meta l4proto udp udp dport 5354 counter drop' "$TMP/render.nft" >/dev/null
grep -F 'meta nfproto ipv6 iifname "br-lan" oifname "eth0.2" meta l4proto ipv6-icmp icmpv6 type 128 icmpv6 code 0 counter drop' "$TMP/render.nft" >/dev/null
grep -F 'meta nfproto ipv4 iifname @ss_if_wan_devices meta l4proto tcp tcp dport 23 counter drop' "$TMP/render.nft" >/dev/null
grep -F 'meta nfproto ipv4 iifname @ss_if_wan_devices meta l4proto tcp tcp dport 443 counter dnat ip to 192.0.2.10:8443' "$TMP/render.nft" >/dev/null
grep -F 'meta nfproto ipv4 oifname @ss_if_wan_devices ip saddr 192.0.2.0/24 counter snat ip to 198.51.100.10' "$TMP/render.nft" >/dev/null
grep -F 'meta nfproto ipv4 iifname @ss_if_lan_devices meta l4proto { tcp, udp } th dport 53 counter redirect to :1053' "$TMP/render.nft" >/dev/null
grep -F 'meta l4proto { tcp, udp } th dport 53' "$TMP/render.nft" >/dev/null
# Optional captive-portal exceptions are scoped to a declared client group
# and router-local input listener, with no effect while disabled.
! grep -F 'tcp dport 7891 counter accept' "$TMP/render.nft" >/dev/null
SS_TEST_WAN_POLICY_ENABLED=1 SS_TEST_PORTAL_ENABLED=1 run_cli firewall render > "$TMP/portal-input.nft"
grep -F 'iifname @ss_if_lan_devices meta l4proto tcp tcp dport 7891 counter accept' "$TMP/portal-input.nft" >/dev/null
portal_line=$(grep -nF 'tcp dport 7891 counter accept' "$TMP/portal-input.nft" | cut -d: -f1)
wan_guard_line=$(grep -nF 'iifname @ss_if_wan_devices ct state established,related counter accept' "$TMP/portal-input.nft" | cut -d: -f1)
[ -n "$portal_line" ] && [ -n "$wan_guard_line" ] && [ "$portal_line" -lt "$wan_guard_line" ]
# Explicit Suite input drops retain precedence over this WAN-guard exception.
SS_TEST_WAN_POLICY_ENABLED=1 SS_TEST_PORTAL_ENABLED=1 SS_TEST_FILTER_CHAIN=input SS_TEST_FILTER_SRC_MAC_GROUP= run_cli firewall render > "$TMP/portal-input-filter-order.nft"
filter_drop_line=$(grep -nF 'tcp dport 22 ct state { established, related } counter drop' "$TMP/portal-input-filter-order.nft" | cut -d: -f1)
portal_line=$(grep -nF 'tcp dport 7891 counter accept' "$TMP/portal-input-filter-order.nft" | cut -d: -f1)
wan_guard_line=$(grep -nF 'iifname @ss_if_wan_devices ct state established,related counter accept' "$TMP/portal-input-filter-order.nft" | cut -d: -f1)
[ -n "$filter_drop_line" ] && [ -n "$portal_line" ] && [ -n "$wan_guard_line" ]
[ "$filter_drop_line" -lt "$portal_line" ] && [ "$portal_line" -lt "$wan_guard_line" ]
SS_TEST_PORTAL_ENABLED=1 SS_TEST_PORTAL_PROTOCOL=tcp_udp SS_TEST_PORTAL_DPORT=8000-8010 run_cli firewall render > "$TMP/portal-dual.nft"
grep -F 'iifname @ss_if_lan_devices meta l4proto { tcp, udp } th dport 8000-8010 counter accept' "$TMP/portal-dual.nft" >/dev/null
SS_TEST_PORTAL_ENABLED=1 SS_TEST_PORTAL_FAMILY=ipv4 run_cli firewall render > "$TMP/portal-v4.nft"
grep -F 'meta nfproto ipv4 iifname @ss_if_lan_devices meta l4proto tcp tcp dport 7891 counter accept' "$TMP/portal-v4.nft" >/dev/null
SS_TEST_PORTAL_ENABLED=1 SS_TEST_PORTAL_FAMILY=ipv6 run_cli firewall render > "$TMP/portal-v6.nft"
grep -F 'meta nfproto ipv6 iifname @ss_if_lan_devices meta l4proto tcp tcp dport 7891 counter accept' "$TMP/portal-v6.nft" >/dev/null
if SS_TEST_PORTAL_ENABLED=1 SS_TEST_PORTAL_GROUP=missing_group run_cli firewall render > "$TMP/portal-invalid-group.log" 2>&1; then
  echo 'portal exception accepted a missing interface group' >&2; exit 1
fi
if SS_TEST_PORTAL_ENABLED=1 SS_TEST_PORTAL_DPORT=0 run_cli firewall render > "$TMP/portal-invalid-port.log" 2>&1; then
  echo 'portal exception accepted an invalid listener port' >&2; exit 1
fi
if SS_TEST_PORTAL_ENABLED=1 SS_TEST_PORTAL_PROTOCOL=all run_cli firewall render > "$TMP/portal-invalid-protocol.log" 2>&1; then
  echo 'portal exception accepted an invalid transport' >&2; exit 1
fi
if SS_TEST_PORTAL_ENABLED=1 SS_TEST_PORTAL_FAMILY=inet run_cli firewall render > "$TMP/portal-invalid-family.log" 2>&1; then
  echo 'portal exception accepted an invalid address family' >&2; exit 1
fi
! grep -F 'iifname @ss_if_lan_devices meta l4proto udp udp dport 53 counter redirect to :1053' "$TMP/render.nft" >/dev/null
if SS_TEST_REDIRECT_PROTOCOL=all run_cli firewall render > "$TMP/redirect-invalid-protocol.log" 2>&1; then
  echo 'DNS redirect accepted a protocol without TCP/UDP ports' >&2; exit 1
fi
grep -F 'Ports require TCP, UDP or TCP+UDP in redirect_dns.' "$TMP/redirect-invalid-protocol.log" >/dev/null
! grep -F 'ip ttl set ' "$TMP/render.nft" >/dev/null
! grep -F 'ip6 hoplimit set ' "$TMP/render.nft" >/dev/null
! grep -F 'dscp set ' "$TMP/render.nft" >/dev/null
! grep -F 'maxseg size set ' "$TMP/render.nft" >/dev/null
! grep -F 'limit rate over ' "$TMP/render.nft" >/dev/null
! grep -F 'limit rate over ' "$TMP/render.nft" >/dev/null
# WAN input protection is opt-in, group-scoped and placed after explicit
# input rules so user-added service exceptions remain possible.
SS_TEST_WAN_POLICY_ENABLED=1 run_cli firewall render > "$TMP/wan-input.nft"
grep -F 'iifname @ss_if_wan_devices ct state established,related counter accept' "$TMP/wan-input.nft" >/dev/null
grep -F 'iifname @ss_if_wan_devices meta nfproto ipv4 udp sport 67 udp dport 68 counter accept' "$TMP/wan-input.nft" >/dev/null
grep -F 'iifname @ss_if_wan_devices meta nfproto ipv6 udp sport 547 udp dport 546 counter accept' "$TMP/wan-input.nft" >/dev/null
grep -F 'iifname @ss_if_wan_devices meta nfproto ipv4 icmp type { 3, 11, 12 } counter accept' "$TMP/wan-input.nft" >/dev/null
grep -F 'iifname @ss_if_wan_devices meta nfproto ipv6 icmpv6 type { 1, 2, 3, 4, 130, 131, 132, 133, 134, 135, 136, 143 } counter accept' "$TMP/wan-input.nft" >/dev/null
grep -F 'iifname @ss_if_wan_devices counter drop' "$TMP/wan-input.nft" >/dev/null
! grep -F 'iifname @ss_if_wan_devices meta nfproto ipv4 icmp type 8 counter accept' "$TMP/wan-input.nft" >/dev/null
! grep -F 'iifname @ss_if_wan_devices meta nfproto ipv6 icmpv6 type 128 counter accept' "$TMP/wan-input.nft" >/dev/null
SS_TEST_WAN_POLICY_ENABLED=1 SS_TEST_WAN_ALLOW_PING4=1 SS_TEST_WAN_ALLOW_PING6=1 SS_TEST_WAN_ACTION=reject SS_TEST_WAN_LOG=1 run_cli firewall render > "$TMP/wan-input-options.nft"
grep -F 'iifname @ss_if_wan_devices meta nfproto ipv4 icmp type 8 counter accept' "$TMP/wan-input-options.nft" >/dev/null
grep -F 'iifname @ss_if_wan_devices meta nfproto ipv6 icmpv6 type 128 counter accept' "$TMP/wan-input-options.nft" >/dev/null
grep -F 'iifname @ss_if_wan_devices counter reject' "$TMP/wan-input-options.nft" >/dev/null
grep -F 'limit rate 5/second burst 10 packets log prefix "StealthSuite WAN input: " level info' "$TMP/wan-input-options.nft" >/dev/null
if SS_TEST_WAN_POLICY_ENABLED=1 SS_TEST_WAN_POLICY_GROUP=missing_wan run_cli firewall render > "$TMP/wan-input-missing-group.log" 2>&1; then
  echo 'WAN input policy accepted a missing interface group' >&2; exit 1
fi
if SS_TEST_WAN_POLICY_ENABLED=1 SS_TEST_WAN_ALLOW_DHCP4=maybe run_cli firewall render > "$TMP/wan-input-invalid-flag.log" 2>&1; then
  echo 'WAN input policy accepted an invalid boolean' >&2; exit 1
fi
if SS_TEST_WAN_POLICY_ENABLED=1 SS_TEST_WAN_ACTION=accept run_cli firewall render > "$TMP/wan-input-invalid-action.log" 2>&1; then
  echo 'WAN input policy accepted an unsafe terminal accept action' >&2; exit 1
fi
if SS_TEST_WAN_POLICY_ENABLED=1 SS_TEST_WAN_OVERLAP_ENABLED=1 SS_TEST_WAN_ALIAS_ENABLED=1 run_cli firewall render > "$TMP/wan-input-overlap.log" 2>&1; then
  echo 'WAN input policies accepted overlapping interface membership' >&2; exit 1
fi
# Mangle rules are optional, family-specific, interface-scoped and ordered.
SS_TEST_TTL_V4_ENABLED=1 SS_TEST_TTL_V6_ENABLED=1 SS_TEST_TTL_V4_MATCH_VALUE=1 SS_TEST_TTL_V6_MATCH_VALUE=2 SS_TEST_DSCP_ENABLED=1 SS_TEST_MSS_ENABLED=1 run_cli firewall render > "$TMP/ttl-render.nft"
grep -F 'meta nfproto ipv4 iifname "br-guest" oifname "eth0.2" ip ttl 1 counter ip ttl set 64' "$TMP/ttl-render.nft" >/dev/null
grep -F 'meta nfproto ipv6 iifname "br-lan" oifname "eth0.2" ip6 hoplimit 2 counter ip6 hoplimit set 65' "$TMP/ttl-render.nft" >/dev/null
grep -F 'chain action_mangle_prerouting { type filter hook prerouting priority -149; policy accept;' "$TMP/ttl-render.nft" >/dev/null
grep -F 'chain action_mangle_postrouting { type filter hook postrouting priority -149; policy accept;' "$TMP/ttl-render.nft" >/dev/null
grep -F 'chain action_mangle_forward { type filter hook forward priority -149; policy accept;' "$TMP/ttl-render.nft" >/dev/null
grep -F 'meta nfproto ipv4 iifname "br-lan" oifname "eth0.2" meta l4proto udp udp dport 5060 counter ip dscp set 46' "$TMP/ttl-render.nft" >/dev/null
SS_TEST_DSCP_ENABLED=1 SS_TEST_DSCP_FAMILY=ipv6 run_cli firewall render > "$TMP/dscp-v6-render.nft"
grep -F 'meta nfproto ipv6 iifname "br-lan" oifname "eth0.2" meta l4proto udp udp dport 5060 counter ip6 dscp set 46' "$TMP/dscp-v6-render.nft" >/dev/null

# Forward DSCP classification may target one explicit source MAC or a
# previously configured, enabled static MAC group.
SS_TEST_DSCP_DEVICE_ENABLED=1
SS_TEST_DSCP_DEVICE_SRC_MAC_GROUP=trusted_devices
export SS_TEST_DSCP_DEVICE_ENABLED SS_TEST_DSCP_DEVICE_SRC_MAC_GROUP
run_cli firewall render > "$TMP/dscp-device-mac-group.nft"
grep -F 'meta nfproto ipv4 iifname @ss_if_lan_devices oifname @ss_if_wan_devices meta l4proto udp udp dport 5060 ether saddr @ss_mac_trusted_devices counter ip dscp set 34' "$TMP/dscp-device-mac-group.nft" >/dev/null

SS_TEST_DSCP_DEVICE_SRC_MAC=02:00:00:00:00:10
SS_TEST_DSCP_DEVICE_SRC_MAC_GROUP=
export SS_TEST_DSCP_DEVICE_SRC_MAC SS_TEST_DSCP_DEVICE_SRC_MAC_GROUP
run_cli firewall render > "$TMP/dscp-device-explicit-mac.nft"
grep -F 'ether saddr 02:00:00:00:00:10 counter ip dscp set 34' "$TMP/dscp-device-explicit-mac.nft" >/dev/null

# The MAC selector also scopes the shared DSCP-class policer; this is not
# individual per-device bandwidth fairness.
SS_TEST_DSCP_DEVICE_SRC_MAC=
SS_TEST_DSCP_DEVICE_SRC_MAC_GROUP=trusted_devices
SS_TEST_DSCP_DEVICE_ACTION=police_dscp
export SS_TEST_DSCP_DEVICE_SRC_MAC SS_TEST_DSCP_DEVICE_SRC_MAC_GROUP SS_TEST_DSCP_DEVICE_ACTION
run_cli firewall render > "$TMP/dscp-device-police.nft"
grep -F 'ether saddr @ss_mac_trusted_devices ip dscp 34 limit rate over 128 kbytes/second burst 64 kbytes counter drop comment "stealth-suite-policer:dscp_device_class"' "$TMP/dscp-device-police.nft" >/dev/null
SS_TEST_DSCP_DEVICE_ACTION=set_dscp

# Conflicting, invalid, unknown and non-forward selectors fail closed.
SS_TEST_DSCP_DEVICE_SRC_MAC=02:00:00:00:00:10
SS_TEST_DSCP_DEVICE_SRC_MAC_GROUP=trusted_devices
export SS_TEST_DSCP_DEVICE_SRC_MAC SS_TEST_DSCP_DEVICE_SRC_MAC_GROUP
if run_cli firewall render > "$TMP/dscp-device-ambiguous.log" 2>&1; then
        echo 'DSCP classifier accepted both explicit MAC and MAC-group selectors' >&2
        exit 1
fi
grep -F 'cannot select both an explicit source MAC and a MAC group' "$TMP/dscp-device-ambiguous.log" >/dev/null

SS_TEST_DSCP_DEVICE_SRC_MAC=02:00:00:00:00:zz
SS_TEST_DSCP_DEVICE_SRC_MAC_GROUP=
export SS_TEST_DSCP_DEVICE_SRC_MAC SS_TEST_DSCP_DEVICE_SRC_MAC_GROUP
if run_cli firewall render > "$TMP/dscp-device-invalid-mac.log" 2>&1; then
        echo 'DSCP classifier accepted an invalid source MAC' >&2
        exit 1
fi
grep -F 'Invalid source MAC address in mangle rule' "$TMP/dscp-device-invalid-mac.log" >/dev/null

SS_TEST_DSCP_DEVICE_SRC_MAC=
SS_TEST_DSCP_DEVICE_SRC_MAC_GROUP=missing_devices
export SS_TEST_DSCP_DEVICE_SRC_MAC SS_TEST_DSCP_DEVICE_SRC_MAC_GROUP
if run_cli firewall render > "$TMP/dscp-device-unknown-group.log" 2>&1; then
        echo 'DSCP classifier accepted an unknown MAC group' >&2
        exit 1
fi
grep -F 'Unknown, disabled or invalid source MAC group' "$TMP/dscp-device-unknown-group.log" >/dev/null

SS_TEST_DSCP_DEVICE_SRC_MAC_GROUP=trusted_devices
SS_TEST_DSCP_DEVICE_CHAIN=input
export SS_TEST_DSCP_DEVICE_SRC_MAC_GROUP SS_TEST_DSCP_DEVICE_CHAIN
if run_cli firewall render > "$TMP/dscp-device-input.log" 2>&1; then
        echo 'DSCP classifier accepted a source MAC selector outside forward' >&2
        exit 1
fi
grep -F 'supported only in forward mangle rules' "$TMP/dscp-device-input.log" >/dev/null

SS_TEST_DSCP_DEVICE_ACTION=clamp_mss
SS_TEST_DSCP_DEVICE_CHAIN=forward
export SS_TEST_DSCP_DEVICE_ACTION SS_TEST_DSCP_DEVICE_CHAIN
if run_cli firewall render > "$TMP/dscp-device-mss.log" 2>&1; then
        echo 'TCP MSS rule accepted a source-MAC selector' >&2
        exit 1
fi
grep -F 'supported only for DSCP marking/policing' "$TMP/dscp-device-mss.log" >/dev/null

unset SS_TEST_DSCP_DEVICE_ENABLED SS_TEST_DSCP_DEVICE_SRC_MAC SS_TEST_DSCP_DEVICE_SRC_MAC_GROUP SS_TEST_DSCP_DEVICE_ACTION SS_TEST_DSCP_DEVICE_CHAIN
grep -F 'meta nfproto ipv4 iifname "br-lan" oifname "eth0.2" meta l4proto tcp tcp dport 443 tcp flags syn tcp option maxseg size > 1360 counter tcp option maxseg size set 1360' "$TMP/ttl-render.nft" >/dev/null
_dscp_line=$(grep -nF 'counter ip dscp set 46' "$TMP/ttl-render.nft" | cut -d: -f1)
_mss_line=$(grep -nF 'tcp option maxseg size > 1360 counter tcp option maxseg size set 1360' "$TMP/ttl-render.nft" | cut -d: -f1)
[ -n "$_dscp_line" ] && [ -n "$_mss_line" ] && [ "$_dscp_line" -lt "$_mss_line" ]
_ttl_v6_line=$(grep -nF 'counter ip6 hoplimit set 65' "$TMP/ttl-render.nft" | cut -d: -f1)
_ttl_v4_line=$(grep -nF 'counter ip ttl set 64' "$TMP/ttl-render.nft" | cut -d: -f1)
[ -n "$_ttl_v6_line" ] && [ -n "$_ttl_v4_line" ] && [ "$_ttl_v6_line" -lt "$_ttl_v4_line" ]
! grep -F 'delete table inet fw4' "$TMP/render.nft" >/dev/null
# Explicit per-rule order is scoped to each generated hook. Lower numbers
# run first even when their UCI sections appear later; equal order values
# preserve the original UCI section order.
_filter_early_line=$(grep -nF 'meta nfproto ipv4 iifname "br-guest" meta l4proto tcp tcp dport 2222 counter drop' "$TMP/render.nft" | cut -d: -f1)
_filter_later_line=$(grep -nF 'meta nfproto ipv4 iifname "br-lan" ip saddr 192.0.2.0/24 meta l4proto udp udp dport 53 counter accept' "$TMP/render.nft" | cut -d: -f1)
[ -n "$_filter_early_line" ] && [ -n "$_filter_later_line" ] && [ "$_filter_early_line" -lt "$_filter_later_line" ]
_raw_early_line=$(grep -nF 'meta nfproto ipv4 iifname "br-guest" meta l4proto udp udp dport 5353 counter drop' "$TMP/render.nft" | cut -d: -f1)
_raw_later_line=$(grep -nF 'meta nfproto ipv4 iifname @ss_if_wan_devices meta l4proto tcp tcp dport 23 counter drop' "$TMP/render.nft" | cut -d: -f1)
[ -n "$_raw_early_line" ] && [ -n "$_raw_later_line" ] && [ "$_raw_early_line" -lt "$_raw_later_line" ]
_nat_early_line=$(grep -nF 'meta nfproto ipv4 iifname @ss_if_lan_devices meta l4proto { tcp, udp } th dport 53 counter redirect to :1053' "$TMP/render.nft" | cut -d: -f1)
_nat_later_line=$(grep -nF 'meta nfproto ipv4 iifname @ss_if_wan_devices meta l4proto tcp tcp dport 443 counter dnat ip to 192.0.2.10:8443' "$TMP/render.nft" | cut -d: -f1)
[ -n "$_nat_early_line" ] && [ -n "$_nat_later_line" ] && [ "$_nat_early_line" -lt "$_nat_later_line" ]

# DNAT address/port pools use the same typed bounds as SNAT pools. The base
# static target remains the default; pool fields are entirely opt-in.
SS_TEST_DNAT_POOL_ADDR_END=192.0.2.20
SS_TEST_DNAT_POOL_PORT_END=8444
export SS_TEST_DNAT_POOL_ADDR_END SS_TEST_DNAT_POOL_PORT_END
run_cli firewall render > "$TMP/dnat-pool.nft"
grep -F 'meta nfproto ipv4 iifname @ss_if_wan_devices meta l4proto tcp tcp dport 443 counter dnat ip to 192.0.2.10-192.0.2.20:8443-8444' "$TMP/dnat-pool.nft" >/dev/null
unset SS_TEST_DNAT_POOL_ADDR_END SS_TEST_DNAT_POOL_PORT_END

SS_TEST_DNAT_POOL_ADDR_END=192.0.2.1
export SS_TEST_DNAT_POOL_ADDR_END
if run_cli firewall render > "$TMP/dnat-pool-bad-address.nft" 2> "$TMP/dnat-pool-bad-address.err"; then
  echo 'DNAT accepted a descending IPv4 address pool' >&2
  exit 1
fi
grep -F 'DNAT IPv4 pool start must be lower than its end' "$TMP/dnat-pool-bad-address.err" >/dev/null
unset SS_TEST_DNAT_POOL_ADDR_END

SS_TEST_DNAT_POOL_PORT_END=8442
export SS_TEST_DNAT_POOL_PORT_END
if run_cli firewall render > "$TMP/dnat-pool-bad-port.nft" 2> "$TMP/dnat-pool-bad-port.err"; then
  echo 'DNAT accepted a descending target-port range' >&2
  exit 1
fi
grep -F 'DNAT target port range start must be lower than its end' "$TMP/dnat-pool-bad-port.err" >/dev/null
unset SS_TEST_DNAT_POOL_PORT_END

# IPv6 DNAT address pools use host-address endpoints and preserve range
# semantics in both the DNAT target and optional hairpin postrouting match.
SS_TEST_DNAT_FAMILY=ipv6
SS_TEST_DNAT_TARGET=2001:db8::10
SS_TEST_DNAT_POOL_ADDR_END=2001:db8::20
export SS_TEST_DNAT_FAMILY SS_TEST_DNAT_TARGET SS_TEST_DNAT_POOL_ADDR_END
run_cli firewall render > "$TMP/dnat-pool-v6.nft"
grep -F 'meta nfproto ipv6 iifname @ss_if_wan_devices meta l4proto tcp tcp dport 443 counter dnat ip6 to 2001:db8::10-2001:db8::20:8443' "$TMP/dnat-pool-v6.nft" >/dev/null

SS_TEST_DNAT_HAIRPIN=1
SS_TEST_HAIRPIN_IIF_GROUP=lan_devices
SS_TEST_HAIRPIN_OIF_GROUP=lan_devices
export SS_TEST_DNAT_HAIRPIN SS_TEST_HAIRPIN_IIF_GROUP SS_TEST_HAIRPIN_OIF_GROUP
run_cli firewall render > "$TMP/dnat-pool-v6-hairpin.nft"
grep -F 'meta nfproto ipv6 iifname @ss_if_wan_devices meta l4proto tcp tcp dport 443 counter dnat ip6 to 2001:db8::10-2001:db8::20:8443' "$TMP/dnat-pool-v6-hairpin.nft" >/dev/null
grep -F 'meta nfproto ipv6 iifname @ss_if_lan_devices oifname @ss_if_lan_devices ct status dnat ip6 daddr 2001:db8::10-2001:db8::20 counter masquerade' "$TMP/dnat-pool-v6-hairpin.nft" >/dev/null

SS_TEST_DNAT_HAIRPIN=0
SS_TEST_DNAT_POOL_PORT_END=8444
export SS_TEST_DNAT_HAIRPIN SS_TEST_DNAT_POOL_PORT_END
if run_cli firewall render > "$TMP/dnat-pool-v6-port-range.nft" 2> "$TMP/dnat-pool-v6-port-range.err"; then
        echo 'IPv6 DNAT accepted a target-port range on an address pool' >&2
        exit 1
fi
grep -F 'IPv6 DNAT address pools support a single target port only' "$TMP/dnat-pool-v6-port-range.err" >/dev/null
unset SS_TEST_DNAT_POOL_PORT_END

SS_TEST_DNAT_POOL_ADDR_END=2001:db8::10
export SS_TEST_DNAT_HAIRPIN SS_TEST_DNAT_POOL_ADDR_END
if run_cli firewall render > "$TMP/dnat-pool-v6-equal.nft" 2> "$TMP/dnat-pool-v6-equal.err"; then
        echo 'IPv6 DNAT accepted equal address-pool endpoints' >&2
        exit 1
fi
grep -F 'DNAT IPv6 pool start must be lower than its end' "$TMP/dnat-pool-v6-equal.err" >/dev/null

SS_TEST_DNAT_POOL_ADDR_END=2001:db8::1
export SS_TEST_DNAT_POOL_ADDR_END
if run_cli firewall render > "$TMP/dnat-pool-v6-descending.nft" 2> "$TMP/dnat-pool-v6-descending.err"; then
        echo 'IPv6 DNAT accepted a descending address pool' >&2
        exit 1
fi
grep -F 'DNAT IPv6 pool start must be lower than its end' "$TMP/dnat-pool-v6-descending.err" >/dev/null

SS_TEST_DNAT_POOL_ADDR_END=2001:db8::gg
export SS_TEST_DNAT_POOL_ADDR_END
if run_cli firewall render > "$TMP/dnat-pool-v6-malformed.nft" 2> "$TMP/dnat-pool-v6-malformed.err"; then
        echo 'IPv6 DNAT accepted a malformed pool endpoint' >&2
        exit 1
fi
grep -F 'Invalid DNAT target pool end IPv6 address' "$TMP/dnat-pool-v6-malformed.err" >/dev/null

SS_TEST_DNAT_POOL_ADDR_END=2001:db8::20/128
export SS_TEST_DNAT_POOL_ADDR_END
if run_cli firewall render > "$TMP/dnat-pool-v6-prefix.nft" 2> "$TMP/dnat-pool-v6-prefix.err"; then
        echo 'IPv6 DNAT accepted a prefix as pool endpoint' >&2
        exit 1
fi
grep -F 'DNAT IPv6 pool end must be one host address' "$TMP/dnat-pool-v6-prefix.err" >/dev/null

unset SS_TEST_DNAT_FAMILY SS_TEST_DNAT_TARGET SS_TEST_DNAT_POOL_ADDR_END SS_TEST_DNAT_POOL_PORT_END
unset SS_TEST_DNAT_HAIRPIN SS_TEST_HAIRPIN_IIF_GROUP SS_TEST_HAIRPIN_OIF_GROUP

# Hairpin SNAT is a separate postrouting rule. It matches only conntrack
# entries that were DNATed and is restricted to the selected LAN-side groups.
SS_TEST_DNAT_HAIRPIN=1
SS_TEST_HAIRPIN_IIF_GROUP=lan_devices
SS_TEST_HAIRPIN_OIF_GROUP=lan_devices
export SS_TEST_DNAT_HAIRPIN SS_TEST_HAIRPIN_IIF_GROUP SS_TEST_HAIRPIN_OIF_GROUP
run_cli firewall render > "$TMP/dnat-hairpin.nft"
grep -F 'meta nfproto ipv4 iifname @ss_if_lan_devices oifname @ss_if_lan_devices ct status dnat ip daddr 192.0.2.10 counter masquerade' "$TMP/dnat-hairpin.nft" >/dev/null
unset SS_TEST_DNAT_HAIRPIN SS_TEST_HAIRPIN_IIF_GROUP SS_TEST_HAIRPIN_OIF_GROUP

SS_TEST_DNAT_HAIRPIN=1
SS_TEST_HAIRPIN_IIF_GROUP=missing_group
export SS_TEST_DNAT_HAIRPIN SS_TEST_HAIRPIN_IIF_GROUP
if run_cli firewall render > "$TMP/dnat-hairpin-bad-group.nft" 2> "$TMP/dnat-hairpin-bad-group.err"; then
  echo 'hairpin SNAT accepted an unknown ingress group' >&2
  exit 1
fi
grep -F 'requires an enabled, non-empty hairpin ingress interface group' "$TMP/dnat-hairpin-bad-group.err" >/dev/null
unset SS_TEST_DNAT_HAIRPIN SS_TEST_HAIRPIN_IIF_GROUP

# IPv6 hairpin SNAT uses the same explicit client/server groups and
# matches the post-DNAT IPv6 address in the inet postrouting chain.
SS_TEST_DNAT_FAMILY=ipv6
SS_TEST_DNAT_TARGET=2001:db8::10
SS_TEST_DNAT_HAIRPIN=1
SS_TEST_HAIRPIN_IIF_GROUP=lan_devices
SS_TEST_HAIRPIN_OIF_GROUP=lan_devices
export SS_TEST_DNAT_FAMILY SS_TEST_DNAT_TARGET SS_TEST_DNAT_HAIRPIN
export SS_TEST_HAIRPIN_IIF_GROUP SS_TEST_HAIRPIN_OIF_GROUP
run_cli firewall render > "$TMP/dnat-hairpin-v6.nft"
grep -F 'meta nfproto ipv6 iifname @ss_if_wan_devices meta l4proto tcp tcp dport 443 counter dnat ip6 to [2001:db8::10]:8443' "$TMP/dnat-hairpin-v6.nft" >/dev/null
grep -F 'meta nfproto ipv6 iifname @ss_if_lan_devices oifname @ss_if_lan_devices ct status dnat ip6 daddr 2001:db8::10 counter masquerade' "$TMP/dnat-hairpin-v6.nft" >/dev/null
unset SS_TEST_DNAT_FAMILY SS_TEST_DNAT_TARGET SS_TEST_DNAT_HAIRPIN
unset SS_TEST_HAIRPIN_IIF_GROUP SS_TEST_HAIRPIN_OIF_GROUP

# Family mismatch still fails before any apply.
SS_TEST_DNAT_FAMILY=ipv6
SS_TEST_DNAT_TARGET=192.0.2.10
SS_TEST_DNAT_HAIRPIN=1
export SS_TEST_DNAT_FAMILY SS_TEST_DNAT_TARGET SS_TEST_DNAT_HAIRPIN
if run_cli firewall render > "$TMP/dnat-hairpin-v6-bad-target.nft" 2> "$TMP/dnat-hairpin-v6-bad-target.err"; then
  echo 'IPv6 DNAT accepted an IPv4 hairpin target' >&2
  exit 1
fi
grep -F 'Invalid DNAT target IPv6 address' "$TMP/dnat-hairpin-v6-bad-target.err" >/dev/null
unset SS_TEST_DNAT_FAMILY SS_TEST_DNAT_TARGET SS_TEST_DNAT_HAIRPIN

_masq_early_line=$(grep -nF 'meta nfproto ipv4 oifname "wwan0" counter masquerade' "$TMP/render.nft" | cut -d: -f1)
_masq_later_line=$(grep -nF 'ip saddr @ss_blocked_v4 ip saddr 192.0.2.0/24 iifname @ss_if_lan_devices meta nfproto ipv4 oifname @ss_if_wan_devices counter masquerade' "$TMP/render.nft" | cut -d: -f1)
[ -n "$_masq_early_line" ] && [ -n "$_masq_later_line" ] && [ "$_masq_early_line" -lt "$_masq_later_line" ]
_snat_line=$(grep -nF 'meta nfproto ipv4 oifname @ss_if_wan_devices ip saddr 192.0.2.0/24 counter snat ip to 198.51.100.10' "$TMP/render.nft" | cut -d: -f1)
[ -n "$_snat_line" ] && [ "$_masq_later_line" -lt "$_snat_line" ]
_snat_pool_line=$(grep -nF 'meta nfproto ipv4 oifname @ss_if_wan_devices ip saddr 192.0.2.0/24 meta l4proto { tcp, udp } counter snat ip to 198.51.100.20-198.51.100.30:10000-20000' "$TMP/render.nft" | cut -d: -f1)
[ -n "$_snat_pool_line" ]

# Descending SNAT address and port pools are rejected by typed validation.
SS_TEST_SNAT_POOL_START=198.51.100.30
SS_TEST_SNAT_POOL_END=198.51.100.20
export SS_TEST_SNAT_POOL_START SS_TEST_SNAT_POOL_END
if run_cli firewall render > "$TMP/snat-pool-bad-address.nft" 2> "$TMP/snat-pool-bad-address.err"; then
  echo 'SNAT accepted descending IPv4 address pool' >&2; exit 1
fi
grep -F "SNAT IPv4 pool start must be lower than its end" "$TMP/snat-pool-bad-address.err" >/dev/null
unset SS_TEST_SNAT_POOL_START SS_TEST_SNAT_POOL_END
SS_TEST_SNAT_POOL_PORT_START=20000
SS_TEST_SNAT_POOL_PORT_END=10000
export SS_TEST_SNAT_POOL_PORT_START SS_TEST_SNAT_POOL_PORT_END
if run_cli firewall render > "$TMP/snat-pool-bad-port.nft" 2> "$TMP/snat-pool-bad-port.err"; then
  echo 'SNAT accepted descending source-port pool' >&2; exit 1
fi
grep -F "SNAT target port range start must be lower than its end" "$TMP/snat-pool-bad-port.err" >/dev/null
unset SS_TEST_SNAT_POOL_PORT_START SS_TEST_SNAT_POOL_PORT_END

# SNAT and masquerade share the same postrouting NAT chain. Their order is
# merged across UCI section types rather than rendering one type wholesale.
SS_TEST_SNAT_ORDER=5 run_cli firewall render > "$TMP/snat-first-order.nft"
_snat_first_line=$(grep -nF 'meta nfproto ipv4 oifname @ss_if_wan_devices ip saddr 192.0.2.0/24 counter snat ip to 198.51.100.10' "$TMP/snat-first-order.nft" | cut -d: -f1)
_masq_after_snat_line=$(grep -nF 'meta nfproto ipv4 oifname "wwan0" counter masquerade' "$TMP/snat-first-order.nft" | cut -d: -f1)
[ -n "$_snat_first_line" ] && [ -n "$_masq_after_snat_line" ] && [ "$_snat_first_line" -lt "$_masq_after_snat_line" ]

# A tie across different section types still follows their original UCI order;
# masq_guest appears before snat_static in the fixture's config order.
SS_TEST_SNAT_ORDER=10 run_cli firewall render > "$TMP/snat-tie-order.nft"
_snat_tie_line=$(grep -nF 'meta nfproto ipv4 oifname @ss_if_wan_devices ip saddr 192.0.2.0/24 counter snat ip to 198.51.100.10' "$TMP/snat-tie-order.nft" | cut -d: -f1)
_masq_tie_line=$(grep -nF 'meta nfproto ipv4 oifname "wwan0" counter masquerade' "$TMP/snat-tie-order.nft" | cut -d: -f1)
[ -n "$_snat_tie_line" ] && [ -n "$_masq_tie_line" ] && [ "$_masq_tie_line" -lt "$_snat_tie_line" ]

: > "$TMP/nft.log"
SS_TEST_EARLY_ORDER=20 SS_TEST_ALLOW_ORDER=20 run_cli firewall render > "$TMP/tied-order.nft"
_tie_allow_line=$(grep -nF 'meta nfproto ipv4 iifname "br-lan" ip saddr 192.0.2.0/24 meta l4proto udp udp dport 53 counter accept' "$TMP/tied-order.nft" | cut -d: -f1)
_tie_early_line=$(grep -nF 'meta nfproto ipv4 iifname "br-guest" meta l4proto tcp tcp dport 2222 counter drop' "$TMP/tied-order.nft" | cut -d: -f1)
[ -n "$_tie_allow_line" ] && [ -n "$_tie_early_line" ] && [ "$_tie_allow_line" -lt "$_tie_early_line" ]

for _bad_order in 65536 01 bad -1; do
  SS_TEST_EARLY_ORDER=$_bad_order
  export SS_TEST_EARLY_ORDER
  : > "$SS_TEST_NFT_LOG"
  if run_cli firewall render > "$TMP/bad-order.log" 2>&1; then
    echo "invalid rule order ($_bad_order) was unexpectedly accepted" >&2
    exit 1
  fi
  grep -F 'Invalid rule order' "$TMP/bad-order.log" >/dev/null
  ! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null
 done
unset SS_TEST_EARLY_ORDER
for _order_case in 'SS_TEST_RAW_EARLY_ORDER=65536' 'SS_TEST_SNAT_ORDER=65536' 'SS_TEST_MASQ_GUEST_ORDER=65536'; do
  eval "$_order_case"
  _order_name=${_order_case%%=*}
  export "$_order_name"
  : > "$SS_TEST_NFT_LOG"
  if run_cli firewall render > "$TMP/bad-order-family.log" 2>&1; then
    echo "invalid rule order ($_order_case) was unexpectedly accepted" >&2
    exit 1
  fi
  grep -F 'Invalid rule order' "$TMP/bad-order-family.log" >/dev/null
  ! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null
  unset "$_order_name"
done

# DSCP/MSS mangle rules share the same fail-closed validation boundary.
for _bad_dscp in 64 01 -1 '46;drop'; do
  : > "$SS_TEST_NFT_LOG"
  if SS_TEST_DSCP_ENABLED=1 SS_TEST_DSCP_VALUE="$_bad_dscp" run_cli firewall render > "$TMP/bad-dscp.log" 2>&1; then
    echo "invalid DSCP value ($_bad_dscp) was unexpectedly accepted" >&2
    exit 1
  fi
  grep -F 'Invalid DSCP value' "$TMP/bad-dscp.log" >/dev/null
  ! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null
done
for _bad_mss in 535 65536 01 0 '1360;drop'; do
  : > "$SS_TEST_NFT_LOG"
  if SS_TEST_MSS_ENABLED=1 SS_TEST_MSS_VALUE="$_bad_mss" run_cli firewall render > "$TMP/bad-mss.log" 2>&1; then
    echo "invalid TCP MSS value ($_bad_mss) was unexpectedly accepted" >&2
    exit 1
  fi
  grep -F 'Invalid TCP MSS value' "$TMP/bad-mss.log" >/dev/null
  ! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null
done
: > "$SS_TEST_NFT_LOG"
if SS_TEST_MSS_ENABLED=1 SS_TEST_MSS_PROTOCOL=udp run_cli firewall render > "$TMP/mss-udp.log" 2>&1; then
  echo 'TCP MSS clamp accepted a non-TCP protocol' >&2
  exit 1
fi
grep -F 'must select protocol tcp' "$TMP/mss-udp.log" >/dev/null
: > "$SS_TEST_NFT_LOG"
if SS_TEST_MSS_ENABLED=1 SS_TEST_MSS_CHAIN=input run_cli firewall render > "$TMP/mss-input.log" 2>&1; then
  echo 'TCP MSS clamp accepted the input hook' >&2
  exit 1
fi
grep -F 'must use forward, output or postrouting' "$TMP/mss-input.log" >/dev/null
: > "$SS_TEST_NFT_LOG"
if SS_TEST_DSCP_ENABLED=1 SS_TEST_DSCP_NO_INTERFACES=1 run_cli firewall render > "$TMP/dscp-no-interface.log" 2>&1; then
  echo 'DSCP rule accepted without an interface selector' >&2
  exit 1
fi
grep -F 'must select at least one interface or interface group' "$TMP/dscp-no-interface.log" >/dev/null
! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null

# DSCP-class aggregate policers are disabled by default, dual-stack and
# ordered in the same Suite-owned mangle transaction as set-DSCP classifiers.
SS_TEST_POLICE_ENABLED=1
export SS_TEST_POLICE_ENABLED
run_cli firewall render > "$TMP/police-v4.nft"
grep -F 'meta nfproto ipv4 iifname @ss_if_lan_devices oifname @ss_if_wan_devices meta l4proto udp udp dport 5060 ip dscp 46 limit rate over 256 kbytes/second burst 128 kbytes counter drop' "$TMP/police-v4.nft" >/dev/null
SS_TEST_POLICE_FAMILY=ipv6
export SS_TEST_POLICE_FAMILY
run_cli firewall render > "$TMP/police-v6.nft"
grep -F 'meta nfproto ipv6 iifname @ss_if_lan_devices oifname @ss_if_wan_devices meta l4proto udp udp dport 5060 ip6 dscp 46 limit rate over 256 kbytes/second burst 128 kbytes counter drop' "$TMP/police-v6.nft" >/dev/null

# A lower-numbered set-DSCP rule is evaluated before the later policer.
SS_TEST_POLICE_FAMILY=ipv4
SS_TEST_DSCP_ENABLED=1
SS_TEST_DSCP_CHAIN=forward
export SS_TEST_DSCP_ENABLED SS_TEST_DSCP_CHAIN
run_cli firewall render > "$TMP/police-order.nft"
_classifier_line=$(grep -nF 'counter ip dscp set 46' "$TMP/police-order.nft" | cut -d: -f1)
_policer_line=$(grep -nF 'limit rate over 256 kbytes/second burst 128 kbytes counter drop' "$TMP/police-order.nft" | cut -d: -f1)
[ -n "$_classifier_line" ] && [ -n "$_policer_line" ] && [ "$_classifier_line" -lt "$_policer_line" ]
unset SS_TEST_DSCP_ENABLED SS_TEST_DSCP_CHAIN

# Invalid DSCP, rate and burst values are rejected before nft -c or apply.
for _bad_value in 64 01 -1 '46;drop'; do
        if SS_TEST_POLICE_ENABLED=1 SS_TEST_POLICE_VALUE="$_bad_value" run_cli firewall render > "$TMP/police-class.log" 2>&1; then
                echo "DSCP policer accepted invalid class ($_bad_value)" >&2
                exit 1
        fi
        grep -F 'Invalid DSCP class in policer' "$TMP/police-class.log" >/dev/null
done
for _bad_rate in 0 01 -1 1000001 '256;drop'; do
        if SS_TEST_POLICE_ENABLED=1 SS_TEST_POLICE_RATE="$_bad_rate" run_cli firewall render > "$TMP/police-rate.log" 2>&1; then
                echo "DSCP policer accepted invalid rate ($_bad_rate)" >&2
                exit 1
        fi
        grep -F 'Invalid aggregate policer rate' "$TMP/police-rate.log" >/dev/null
done
for _bad_burst in 0 01 -1 65537 '128;drop'; do
        if SS_TEST_POLICE_ENABLED=1 SS_TEST_POLICE_BURST="$_bad_burst" run_cli firewall render > "$TMP/police-burst.log" 2>&1; then
                echo "DSCP policer accepted invalid burst ($_bad_burst)" >&2
                exit 1
        fi
        grep -F 'Invalid policer burst' "$TMP/police-burst.log" >/dev/null
done
: > "$SS_TEST_NFT_LOG"
if SS_TEST_POLICE_ENABLED=1 SS_TEST_POLICE_NO_INTERFACES=1 run_cli firewall render > "$TMP/police-no-interface.log" 2>&1; then
        echo 'DSCP policer accepted without an interface selector' >&2
        exit 1
fi
grep -F 'must select at least one interface or interface group' "$TMP/police-no-interface.log" >/dev/null
! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null
unset SS_TEST_POLICE_ENABLED SS_TEST_POLICE_FAMILY

# DSCP rules use the same explicit per-hook order validation.
: > "$SS_TEST_NFT_LOG"
if SS_TEST_DSCP_ENABLED=1 SS_TEST_DSCP_ORDER=65536 run_cli firewall render > "$TMP/bad-dscp-order.log" 2>&1; then
  echo 'DSCP rule accepted an out-of-range order' >&2
  exit 1
fi
grep -F 'Invalid rule order' "$TMP/bad-dscp-order.log" >/dev/null
! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null

# Enabled TTL/Hop Limit rules must validate their per-hook order too.
: > "$SS_TEST_NFT_LOG"
if SS_TEST_TTL_V4_ENABLED=1 SS_TEST_TTL_V4_ORDER=65536 run_cli firewall render > "$TMP/bad-ttl-order.log" 2>&1; then
  echo 'TTL rule accepted an out-of-range order' >&2
  exit 1
fi
grep -F 'Invalid rule order' "$TMP/bad-ttl-order.log" >/dev/null
! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null

# Enabled TTL/Hop Limit rules must be interface-scoped; global rewrites are rejected.
: > "$SS_TEST_NFT_LOG"
if SS_TEST_TTL_V4_ENABLED=1 SS_TEST_TTL_V4_NO_INTERFACES=1 run_cli firewall render > "$TMP/ttl-no-interface.log" 2>&1; then
  echo 'TTL rule accepted without an interface selector' >&2
  exit 1
fi
grep -F 'must select at least one interface or interface group' "$TMP/ttl-no-interface.log" >/dev/null
! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null

# TTL/Hop Limit values must be canonical positive integers in the protocol range.
for _bad_ttl in 0 256 01 bad -1 '64;drop'; do
  : > "$SS_TEST_NFT_LOG"
  if SS_TEST_TTL_V4_ENABLED=1 SS_TEST_TTL_V4_VALUE="$_bad_ttl" run_cli firewall render > "$TMP/bad-ttl.log" 2>&1; then
    echo "invalid TTL value ($_bad_ttl) was unexpectedly accepted" >&2
    exit 1
  fi
  grep -F 'Invalid TTL/Hop Limit value' "$TMP/bad-ttl.log" >/dev/null
  ! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null
done
# Optional incoming TTL/Hop Limit equality uses the same canonical positive 1-255 range.
for _bad_match in 0 256 01 bad -1 '64;drop'; do
  : > "$SS_TEST_NFT_LOG"
  if SS_TEST_TTL_V4_ENABLED=1 SS_TEST_TTL_V4_MATCH_VALUE="$_bad_match" run_cli firewall render > "$TMP/bad-ttl-match.log" 2>&1; then
    echo "invalid incoming TTL match ($_bad_match) was unexpectedly accepted" >&2
    exit 1
  fi
  grep -F 'Invalid incoming TTL/Hop Limit match' "$TMP/bad-ttl-match.log" >/dev/null
  ! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null
done
# Prerouting runs before route selection; an output-interface selector is invalid.
if SS_TEST_TTL_V4_ENABLED=1 SS_TEST_TTL_V4_CHAIN=prerouting run_cli firewall render > "$TMP/ttl-bad-hook.log" 2>&1; then
  echo 'TTL rule accepted an output interface in prerouting' >&2
  exit 1
fi
grep -F 'Output device/group is unavailable in mangle prerouting' "$TMP/ttl-bad-hook.log" >/dev/null

# Dual-stack address and ICMP selectors are typed. Invalid family/protocol
# combinations, cross-family set references, out-of-range ICMP fields and bad
# IPv6 prefixes must fail before nftables is asked to check or apply anything.
for _bad_ipv6 in '2001:db8::/129' '2001:db8::gg/64' '1:2:3' '1:::2' '1::2::3' '::ffff:192.0.2.1'; do
  SS_TEST_BAD_IPV6_PREFIX=$_bad_ipv6
  export SS_TEST_BAD_IPV6_PREFIX
  : > "$SS_TEST_NFT_LOG"
  if run_cli firewall render > "$TMP/bad-ipv6-prefix.log" 2>&1; then
    echo "invalid IPv6 list entry ($_bad_ipv6) was unexpectedly accepted" >&2
    exit 1
  fi
  ! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null
 done
unset SS_TEST_BAD_IPV6_PREFIX
for _bad_type in 256 08 1x -1; do
  SS_TEST_ICMPV6_TYPE=$_bad_type
  export SS_TEST_ICMPV6_TYPE
  : > "$SS_TEST_NFT_LOG"
  if run_cli firewall render > "$TMP/bad-icmpv6-type.log" 2>&1; then
    echo "invalid ICMPv6 type ($_bad_type) was unexpectedly accepted" >&2
    exit 1
  fi
  grep -F 'Invalid ICMP type' "$TMP/bad-icmpv6-type.log" >/dev/null
  ! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null
 done
unset SS_TEST_ICMPV6_TYPE
SS_TEST_ICMPV4_CODE=256
export SS_TEST_ICMPV4_CODE
: > "$SS_TEST_NFT_LOG"
if run_cli firewall render > "$TMP/bad-icmpv4-code.log" 2>&1; then
  echo 'out-of-range ICMPv4 code was unexpectedly accepted' >&2
  exit 1
fi
grep -F 'Invalid ICMP code' "$TMP/bad-icmpv4-code.log" >/dev/null
! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null
unset SS_TEST_ICMPV4_CODE
SS_TEST_ICMPV6_FAMILY=ipv4
SS_TEST_ICMPV6_SRC_ADDR='192.0.2.1'
SS_TEST_ICMPV6_SRC_LIST=blocked_v4
export SS_TEST_ICMPV6_FAMILY SS_TEST_ICMPV6_SRC_ADDR SS_TEST_ICMPV6_SRC_LIST
: > "$SS_TEST_NFT_LOG"
if run_cli firewall render > "$TMP/icmpv6-wrong-family.log" 2>&1; then
  echo 'ICMPv6 under IPv4 family was unexpectedly accepted' >&2
  exit 1
fi
grep -F 'ICMPv6 requires an IPv6 rule family' "$TMP/icmpv6-wrong-family.log" >/dev/null
! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null
unset SS_TEST_ICMPV6_FAMILY SS_TEST_ICMPV6_SRC_ADDR SS_TEST_ICMPV6_SRC_LIST
SS_TEST_ICMPV6_PROTOCOL=icmp
export SS_TEST_ICMPV6_PROTOCOL
: > "$SS_TEST_NFT_LOG"
if run_cli firewall render > "$TMP/icmpv4-v6-family.log" 2>&1; then
  echo 'ICMPv4 under IPv6 family was unexpectedly accepted' >&2
  exit 1
fi
grep -F 'ICMP is IPv4-only' "$TMP/icmpv4-v6-family.log" >/dev/null
! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null
unset SS_TEST_ICMPV6_PROTOCOL
SS_TEST_ICMPV6_SRC_LIST=blocked_v4
export SS_TEST_ICMPV6_SRC_LIST
: > "$SS_TEST_NFT_LOG"
if run_cli firewall render > "$TMP/icmpv6-wrong-list-family.log" 2>&1; then
  echo 'cross-family address-list reference was unexpectedly accepted' >&2
  exit 1
fi
grep -F 'wrong-family source list' "$TMP/icmpv6-wrong-list-family.log" >/dev/null
! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null
unset SS_TEST_ICMPV6_SRC_LIST
SS_TEST_MASQ_SRC_LIST=blocked_v6
export SS_TEST_MASQ_SRC_LIST
: > "$SS_TEST_NFT_LOG"
if run_cli firewall render > "$TMP/masq-wrong-list-family.log" 2>&1; then
  echo 'IPv6 address list in IPv4 masquerade was unexpectedly accepted' >&2
  exit 1
fi
grep -F 'wrong-family source list in masquerade rule' "$TMP/masq-wrong-list-family.log" >/dev/null
! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null
unset SS_TEST_MASQ_SRC_LIST
# Dual-stack NAT target addresses and source selectors are family-matched.
SS_TEST_DNAT_FAMILY=ipv6
SS_TEST_DNAT_TARGET=2001:db8::10
SS_TEST_SNAT_FAMILY=ipv6
SS_TEST_SNAT_SRC=2001:db8:1::/64
SS_TEST_SNAT_TARGET=2001:db8:2::20
SS_TEST_MASQ_FAMILY=ipv6
SS_TEST_MASQ_SRC_ADDR=2001:db8:1::/64
SS_TEST_MASQ_SRC_LIST=blocked_v6
SS_TEST_REDIRECT_FAMILY=ipv6
export SS_TEST_DNAT_FAMILY SS_TEST_DNAT_TARGET SS_TEST_SNAT_FAMILY SS_TEST_SNAT_SRC SS_TEST_SNAT_TARGET SS_TEST_MASQ_FAMILY SS_TEST_MASQ_SRC_ADDR SS_TEST_MASQ_SRC_LIST SS_TEST_REDIRECT_FAMILY
run_cli firewall render > "$TMP/nat-ipv6.nft"
grep -F 'meta nfproto ipv6 iifname @ss_if_wan_devices meta l4proto tcp tcp dport 443 counter dnat ip6 to [2001:db8::10]:8443' "$TMP/nat-ipv6.nft" >/dev/null
grep -F 'meta nfproto ipv6 oifname @ss_if_wan_devices ip6 saddr 2001:db8:1::/64 counter snat ip6 to 2001:db8:2::20' "$TMP/nat-ipv6.nft" >/dev/null
grep -F 'ip6 saddr @ss_blocked_v6 ip6 saddr 2001:db8:1::/64 iifname @ss_if_lan_devices meta nfproto ipv6 oifname @ss_if_wan_devices counter masquerade' "$TMP/nat-ipv6.nft" >/dev/null
grep -F 'meta nfproto ipv6 iifname @ss_if_lan_devices meta l4proto { tcp, udp } th dport 53 counter redirect to :1053' "$TMP/nat-ipv6.nft" >/dev/null
unset SS_TEST_DNAT_FAMILY SS_TEST_DNAT_TARGET SS_TEST_SNAT_FAMILY SS_TEST_SNAT_SRC SS_TEST_SNAT_TARGET SS_TEST_MASQ_FAMILY SS_TEST_MASQ_SRC_ADDR SS_TEST_MASQ_SRC_LIST SS_TEST_REDIRECT_FAMILY

SS_TEST_DNAT_FAMILY=ipv6
SS_TEST_DNAT_TARGET=2001:::invalid
export SS_TEST_DNAT_FAMILY SS_TEST_DNAT_TARGET
: > "$SS_TEST_NFT_LOG"
if run_cli firewall render > "$TMP/nat-ipv6-invalid-target.log" 2>&1; then
  echo 'Malformed IPv6 NAT target was unexpectedly accepted' >&2
  exit 1
fi
grep -F 'Invalid DNAT target IPv6 address' "$TMP/nat-ipv6-invalid-target.log" >/dev/null
! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null
unset SS_TEST_DNAT_FAMILY SS_TEST_DNAT_TARGET
SS_TEST_PREROUTING_OIF=eth0.2
export SS_TEST_PREROUTING_OIF
: > "$SS_TEST_NFT_LOG"
if run_cli firewall render > "$TMP/prerouting-oif-invalid.log" 2>&1; then
  echo 'output-interface selector in filter prerouting was unexpectedly accepted' >&2
  exit 1
fi
grep -F 'Output device/group is unavailable before routing' "$TMP/prerouting-oif-invalid.log" >/dev/null
! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null
unset SS_TEST_PREROUTING_OIF
SS_TEST_POSTROUTING_ACTION=reject
export SS_TEST_POSTROUTING_ACTION
: > "$SS_TEST_NFT_LOG"
if run_cli firewall render > "$TMP/postrouting-reject.log" 2>&1; then
  echo 'reject action in filter postrouting was unexpectedly accepted' >&2
  exit 1
fi
grep -F 'Reject is unavailable in filter postrouting' "$TMP/postrouting-reject.log" >/dev/null
! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null
unset SS_TEST_POSTROUTING_ACTION

# Interface-group validation fails closed before invoking nftables: duplicate
# members, malformed values, disabled references and ambiguous selectors.
for _bad_group in duplicate invalid equals empty; do
  SS_TEST_BAD_LAN_GROUP=$_bad_group
  export SS_TEST_BAD_LAN_GROUP
  : > "$SS_TEST_NFT_LOG"
  if run_cli firewall render > "$TMP/group-$_bad_group.log" 2>&1; then
    echo "invalid interface group ($_bad_group) was unexpectedly accepted" >&2
    exit 1
  fi
  ! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null
  unset SS_TEST_BAD_LAN_GROUP
 done
SS_TEST_DISABLE_LAN_GROUP=0
export SS_TEST_DISABLE_LAN_GROUP
: > "$SS_TEST_NFT_LOG"
if run_cli firewall render > "$TMP/group-disabled.log" 2>&1; then
  echo 'disabled interface group was unexpectedly accepted' >&2
  exit 1
fi
! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null
unset SS_TEST_DISABLE_LAN_GROUP
SS_TEST_FILTER_DIRECT_IIF=br-guest
export SS_TEST_FILTER_DIRECT_IIF
: > "$SS_TEST_NFT_LOG"
if run_cli firewall render > "$TMP/group-ambiguous.log" 2>&1; then
  echo 'ambiguous direct and group selector was unexpectedly accepted' >&2
  exit 1
fi
grep -F 'selects both an input device and an input interface group' "$TMP/group-ambiguous.log" >/dev/null
! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null
unset SS_TEST_FILTER_DIRECT_IIF
SS_TEST_COLLIDE_GROUP=1
export SS_TEST_COLLIDE_GROUP
: > "$SS_TEST_NFT_LOG"
if run_cli firewall render > "$TMP/group-collision.log" 2>&1; then
  echo 'interface group/address-list set-name collision was unexpectedly accepted' >&2
  exit 1
fi
grep -F 'collides with address-list set name' "$TMP/group-collision.log" >/dev/null
! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null
unset SS_TEST_COLLIDE_GROUP

# MAC groups are static ether_addr sets and source-MAC selectors are forward-only.
for _bad_mac_group in duplicate invalid empty; do
  SS_TEST_BAD_MAC_GROUP=$_bad_mac_group
  export SS_TEST_BAD_MAC_GROUP
  : > "$SS_TEST_NFT_LOG"
  if run_cli firewall render > "$TMP/mac-group-$_bad_mac_group.log" 2>&1; then
    echo "invalid MAC group ($_bad_mac_group) was unexpectedly accepted" >&2
    exit 1
  fi
  ! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null
  unset SS_TEST_BAD_MAC_GROUP
done
SS_TEST_MAC_GROUP_ENABLED=0
export SS_TEST_MAC_GROUP_ENABLED
: > "$SS_TEST_NFT_LOG"
if run_cli firewall render > "$TMP/mac-group-disabled.log" 2>&1; then
  echo 'disabled MAC group was unexpectedly accepted' >&2
  exit 1
fi
grep -F 'Unknown, disabled or invalid MAC group' "$TMP/mac-group-disabled.log" >/dev/null
! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null
unset SS_TEST_MAC_GROUP_ENABLED

SS_TEST_MAC_SET_COLLISION=1
export SS_TEST_MAC_SET_COLLISION
: > "$SS_TEST_NFT_LOG"
if run_cli firewall render > "$TMP/mac-group-collision.log" 2>&1; then
  echo 'MAC group/address-list set-name collision was unexpectedly accepted' >&2
  exit 1
fi
grep -F 'collides with address-list set name' "$TMP/mac-group-collision.log" >/dev/null
! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null
unset SS_TEST_MAC_SET_COLLISION

SS_TEST_FILTER_SRC_MAC=02:00:00:00:00:99
SS_TEST_FILTER_SRC_MAC_GROUP=
export SS_TEST_FILTER_SRC_MAC SS_TEST_FILTER_SRC_MAC_GROUP
run_cli firewall render > "$TMP/filter-src-mac.nft"
grep -F 'ether saddr 02:00:00:00:00:99' "$TMP/filter-src-mac.nft" >/dev/null
unset SS_TEST_FILTER_SRC_MAC SS_TEST_FILTER_SRC_MAC_GROUP

SS_TEST_FILTER_SRC_MAC=02:00:00:00:00:99
SS_TEST_FILTER_SRC_MAC_GROUP=trusted_devices
export SS_TEST_FILTER_SRC_MAC SS_TEST_FILTER_SRC_MAC_GROUP
: > "$SS_TEST_NFT_LOG"
if run_cli firewall render > "$TMP/filter-src-mac-ambiguous.log" 2>&1; then
  echo 'simultaneous explicit MAC and MAC group selectors were unexpectedly accepted' >&2
  exit 1
fi
grep -F 'cannot select both an explicit source MAC and a MAC group' "$TMP/filter-src-mac-ambiguous.log" >/dev/null
! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null
unset SS_TEST_FILTER_SRC_MAC SS_TEST_FILTER_SRC_MAC_GROUP

SS_TEST_FILTER_SRC_MAC=02:00:00:00:00:zz
SS_TEST_FILTER_SRC_MAC_GROUP=
export SS_TEST_FILTER_SRC_MAC SS_TEST_FILTER_SRC_MAC_GROUP
: > "$SS_TEST_NFT_LOG"
if run_cli firewall render > "$TMP/filter-src-mac-invalid.log" 2>&1; then
  echo 'invalid explicit source MAC was unexpectedly accepted' >&2
  exit 1
fi
grep -F 'Invalid source MAC address' "$TMP/filter-src-mac-invalid.log" >/dev/null
! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null
unset SS_TEST_FILTER_SRC_MAC SS_TEST_FILTER_SRC_MAC_GROUP

SS_TEST_FILTER_CHAIN=input
export SS_TEST_FILTER_CHAIN
: > "$SS_TEST_NFT_LOG"
if run_cli firewall render > "$TMP/filter-src-mac-input.log" 2>&1; then
  echo 'source MAC selector on router input was unexpectedly accepted' >&2
  exit 1
fi
grep -F 'supported only in forward filter rules' "$TMP/filter-src-mac-input.log" >/dev/null
! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null
unset SS_TEST_FILTER_CHAIN
run_cli firewall status > "$TMP/firewall-status.log"
grep -F 'Configured interface groups (Linux device names):' "$TMP/firewall-status.log" >/dev/null
grep -F 'br-lan: not currently present (pending)' "$TMP/firewall-status.log" >/dev/null

# NAT translation targets are single literal IPv4 addresses, not networks or
# shell/nft fragments. Invalid targets fail before any nft command is issued.
SS_TEST_DNAT_TARGET='192.0.2.0/24'
export SS_TEST_DNAT_TARGET
: > "$SS_TEST_NFT_LOG"
if run_cli firewall render > "$TMP/invalid-dnat.log" 2>&1; then
  echo 'DNAT prefix target was unexpectedly accepted' >&2
  exit 1
fi
grep -F 'not a prefix' "$TMP/invalid-dnat.log" >/dev/null
! grep -E '^-f ' "$SS_TEST_NFT_LOG" >/dev/null
unset SS_TEST_DNAT_TARGET

# Raw-hook interface selectors must respect packet direction. Input cannot
# know the output device, and router output cannot have an input device.
SS_TEST_RAW_INPUT_OIF=eth0.2
export SS_TEST_RAW_INPUT_OIF
: > "$SS_TEST_NFT_LOG"
if run_cli firewall render > "$TMP/raw-input-oif.log" 2>&1; then
  echo 'raw input output-device selector was unexpectedly accepted' >&2
  exit 1
fi
! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null
unset SS_TEST_RAW_INPUT_OIF

SS_TEST_RAW_OUTPUT_IIF=br-lan
SS_TEST_RAW_OUTPUT_CHAIN=output
export SS_TEST_RAW_OUTPUT_IIF SS_TEST_RAW_OUTPUT_CHAIN
: > "$SS_TEST_NFT_LOG"
if run_cli firewall render > "$TMP/raw-output-iif.log" 2>&1; then
  echo 'raw output input-device selector was unexpectedly accepted' >&2
  exit 1
fi
! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null
unset SS_TEST_RAW_OUTPUT_IIF SS_TEST_RAW_OUTPUT_CHAIN

# Conntrack-state matching is intentionally not exposed by the Raw rule
# family, including later Raw-priority hooks where conntrack may exist.
SS_TEST_RAW_CT_STATE=established
SS_TEST_RAW_CT_CHAIN=input
export SS_TEST_RAW_CT_STATE SS_TEST_RAW_CT_CHAIN
: > "$SS_TEST_NFT_LOG"
if run_cli firewall render > "$TMP/invalid-raw.log" 2>&1; then
  echo 'conntrack state was unexpectedly accepted in a post-conntrack raw-priority hook' >&2
  exit 1
fi
grep -F 'Conntrack-state matching is not supported by Raw rules' "$TMP/invalid-raw.log" >/dev/null
! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null
unset SS_TEST_RAW_CT_STATE SS_TEST_RAW_CT_CHAIN

# CI may provide the real nft binary separately from this test's stateful stub.
# nft -c performs check-only validation; if the runner lacks netlink capability,
# report that limitation rather than misclassifying it as a syntax success.
if [ -n "${STEALTH_SUITE_REAL_NFT_BIN:-}" ] && [ -x "$STEALTH_SUITE_REAL_NFT_BIN" ]; then
  if [ "$(id -u)" -eq 0 ]; then
    "$STEALTH_SUITE_REAL_NFT_BIN" -c -f "$TMP/ttl-render.nft" >"$TMP/native-nft.log" 2>&1 || _native_rc=$?
  elif command -v sudo >/dev/null 2>&1; then
    sudo "$STEALTH_SUITE_REAL_NFT_BIN" -c -f "$TMP/ttl-render.nft" >"$TMP/native-nft.log" 2>&1 || _native_rc=$?
  else
    _native_rc=1
    echo 'native nft check skipped: root/sudo unavailable' >"$TMP/native-nft.log"
  fi
  if [ "${_native_rc:-0}" -eq 0 ]; then
    echo 'native nftables parser/check: PASS'
  elif grep -Eqi 'operation not permitted|permission denied|netlink.*not permitted' "$TMP/native-nft.log"; then
    echo 'native nftables parser/check: SKIP (runner lacks netlink capability)'
  else
    cat "$TMP/native-nft.log" >&2
    echo 'native nftables parser/check: FAIL' >&2
    exit 1
  fi

  # The IPv6 DSCP fixture is rendered separately so the real parser validates
  # ip6 dscp as well as the combined IPv4 DSCP/MSS/TTL fixture above.
  _native_rc=0
  if [ "$(id -u)" -eq 0 ]; then
    "$STEALTH_SUITE_REAL_NFT_BIN" -c -f "$TMP/dscp-v6-render.nft" >"$TMP/native-nft-v6.log" 2>&1 || _native_rc=$?
  elif command -v sudo >/dev/null 2>&1; then
    sudo "$STEALTH_SUITE_REAL_NFT_BIN" -c -f "$TMP/dscp-v6-render.nft" >"$TMP/native-nft-v6.log" 2>&1 || _native_rc=$?
  else
    _native_rc=1
    echo 'native nft check skipped: root/sudo unavailable' >"$TMP/native-nft-v6.log"
  fi
  if [ "${_native_rc:-0}" -eq 0 ]; then
    echo 'native IPv6 DSCP nftables parser/check: PASS'
  elif grep -Eqi 'operation not permitted|permission denied|netlink.*not permitted' "$TMP/native-nft-v6.log"; then
    echo 'native IPv6 DSCP nftables parser/check: SKIP (runner lacks netlink capability)'
  else
    cat "$TMP/native-nft-v6.log" >&2
    echo 'native IPv6 DSCP nftables parser/check: FAIL' >&2
    exit 1
  fi
  # Validate a generated forward DSCP rule which references the static MAC set.
  SS_TEST_DSCP_DEVICE_ENABLED=1 SS_TEST_DSCP_DEVICE_SRC_MAC_GROUP=trusted_devices run_cli firewall render > "$TMP/dscp-device-mac-native.nft"
  _native_rc=0
  if [ "$(id -u)" -eq 0 ]; then
    "$STEALTH_SUITE_REAL_NFT_BIN" -c -f "$TMP/dscp-device-mac-native.nft" >"$TMP/native-dscp-device-mac.log" 2>&1 || _native_rc=$?
  elif command -v sudo >/dev/null 2>&1; then
    sudo "$STEALTH_SUITE_REAL_NFT_BIN" -c -f "$TMP/dscp-device-mac-native.nft" >"$TMP/native-dscp-device-mac.log" 2>&1 || _native_rc=$?
  else
    _native_rc=1
    echo 'native nft check skipped: root/sudo unavailable' >"$TMP/native-dscp-device-mac.log"
  fi
  if [ "$_native_rc" -eq 0 ]; then
    echo 'native forward DSCP source-MAC nftables parser/check: PASS'
  elif grep -Eqi 'operation not permitted|permission denied|netlink.*not permitted' "$TMP/native-dscp-device-mac.log"; then
    echo 'native forward DSCP source-MAC nftables parser/check: SKIP (runner lacks netlink capability)'
  else
    cat "$TMP/native-dscp-device-mac.log" >&2
    echo 'native forward DSCP source-MAC nftables parser/check: FAIL' >&2
    exit 1
  fi

  # Validate the opt-in WAN router-input guard, including DHCPv4/v6,
  # ICMPv4/v6 control traffic, optional echo, drop/reject and rate-limited log.
  _native_rc=0
  SS_TEST_WAN_POLICY_ENABLED=1 SS_TEST_WAN_ALLOW_PING4=1 SS_TEST_WAN_ALLOW_PING6=1 SS_TEST_WAN_ACTION=reject SS_TEST_WAN_LOG=1 run_cli firewall render > "$TMP/wan-input-native.nft"
  if [ "$(id -u)" -eq 0 ]; then
    "$STEALTH_SUITE_REAL_NFT_BIN" -c -f "$TMP/wan-input-native.nft" >"$TMP/native-wan-input.log" 2>&1 || _native_rc=$?
  elif command -v sudo >/dev/null 2>&1; then
    sudo "$STEALTH_SUITE_REAL_NFT_BIN" -c -f "$TMP/wan-input-native.nft" >"$TMP/native-wan-input.log" 2>&1 || _native_rc=$?
  else
    _native_rc=1
    echo 'native nft check skipped: root/sudo unavailable' >"$TMP/native-wan-input.log"
  fi
  if [ "${_native_rc:-0}" -eq 0 ]; then
    echo 'native WAN input guard nftables parser/check: PASS'
  elif grep -Eqi 'operation not permitted|permission denied|netlink.*not permitted' "$TMP/native-wan-input.log"; then
    echo 'native WAN input guard nftables parser/check: SKIP (runner lacks netlink capability)'
  else
    cat "$TMP/native-wan-input.log" >&2
    echo 'native WAN input guard nftables parser/check: FAIL' >&2
    exit 1
  fi

  # Validate the IPv6 NAT statements in the inet-family NAT chains.
  _native_rc=0
  if [ "$(id -u)" -eq 0 ]; then
    "$STEALTH_SUITE_REAL_NFT_BIN" -c -f "$TMP/nat-ipv6.nft" >"$TMP/native-nat6.log" 2>&1 || _native_rc=$?
  elif command -v sudo >/dev/null 2>&1; then
    sudo "$STEALTH_SUITE_REAL_NFT_BIN" -c -f "$TMP/nat-ipv6.nft" >"$TMP/native-nat6.log" 2>&1 || _native_rc=$?
  else
    _native_rc=1
    echo 'native nft check skipped: root/sudo unavailable' >"$TMP/native-nat6.log"
  fi
  if [ "${_native_rc:-0}" -eq 0 ]; then
    echo 'native IPv6 NAT nftables parser/check: PASS'

  elif grep -Eqi 'operation not permitted|permission denied|netlink.*not permitted' "$TMP/native-nat6.log"; then
    echo 'native IPv6 NAT nftables parser/check: SKIP (runner lacks netlink capability)'
  else
    cat "$TMP/native-nat6.log" >&2
    echo 'native IPv6 NAT nftables parser/check: FAIL' >&2
    exit 1
  fi
  _hairpin_native_rc=0
  if [ "$(id -u)" = 0 ]; then
    "$STEALTH_SUITE_REAL_NFT_BIN" -c -f "$TMP/dnat-hairpin-v6.nft" >"$TMP/native-hairpin-v6.log" 2>&1 || _hairpin_native_rc=$?
  elif command -v sudo >/dev/null 2>&1; then
    sudo "$STEALTH_SUITE_REAL_NFT_BIN" -c -f "$TMP/dnat-hairpin-v6.nft" >"$TMP/native-hairpin-v6.log" 2>&1 || _hairpin_native_rc=$?
  else
    _hairpin_native_rc=1
    echo 'native nft check skipped: root/sudo unavailable' >"$TMP/native-hairpin-v6.log"
  fi
  if [ "$_hairpin_native_rc" -eq 0 ]; then
    echo 'native IPv6 DNAT hairpin nftables parser/check: PASS'
  elif grep -Eqi 'operation not permitted|permission denied|netlink.*not permitted' "$TMP/native-hairpin-v6.log"; then
    echo 'native IPv6 DNAT hairpin nftables parser/check: SKIP (runner lacks netlink capability)'
  else
    cat "$TMP/native-hairpin-v6.log" >&2
    echo 'native IPv6 DNAT hairpin nftables parser/check: FAIL' >&2
    exit 1
  fi
  _pool_hairpin_native_rc=0
  if [ "$(id -u)" = 0 ]; then
    "$STEALTH_SUITE_REAL_NFT_BIN" -c -f "$TMP/dnat-pool-v6-hairpin.nft" >"$TMP/native-pool-hairpin-v6.log" 2>&1 || _pool_hairpin_native_rc=$?
  elif command -v sudo >/dev/null 2>&1; then
    sudo "$STEALTH_SUITE_REAL_NFT_BIN" -c -f "$TMP/dnat-pool-v6-hairpin.nft" >"$TMP/native-pool-hairpin-v6.log" 2>&1 || _pool_hairpin_native_rc=$?
  else
    _pool_hairpin_native_rc=1
    echo 'native nft check skipped: root/sudo unavailable' >"$TMP/native-pool-hairpin-v6.log"
  fi
  if [ "$_pool_hairpin_native_rc" -eq 0 ]; then
    echo 'native IPv6 DNAT pool/hairpin nftables parser/check: PASS'
  elif grep -Eqi 'operation not permitted|permission denied|netlink.*not permitted' "$TMP/native-pool-hairpin-v6.log"; then
    echo 'native IPv6 DNAT pool/hairpin nftables parser/check: SKIP (runner lacks netlink capability)'
  else
    cat "$TMP/native-pool-hairpin-v6.log" >&2
    echo 'native IPv6 DNAT pool/hairpin nftables parser/check: FAIL' >&2
    exit 1
  fi
else
  echo 'native nftables parser/check: SKIP (real nft binary not supplied)'
fi

# Validation uses nft's check-only mode and must never call the mutating -f path.
: > "$SS_TEST_NFT_LOG"
run_cli firewall validate > "$TMP/validate.log"
grep -F 'validated by nftables' "$TMP/validate.log" >/dev/null
! grep -E '^-f ' "$SS_TEST_NFT_LOG" >/dev/null

# First application creates the owned table and a pending rollback snapshot.
run_cli firewall apply > "$TMP/apply.log"
grep -F 'only to inet stealth_suite' "$TMP/apply.log" >/dev/null
[ -s "$SS_TEST_NFT_STATE" ]
[ -r "$STEALTH_SUITE_FW_STATE_DIR/pending" ]
run_cli firewall status | grep -F 'Pending confirmation: yes' >/dev/null

# A pending policy can be rolled back to an absent-table state.
run_cli firewall rollback > "$TMP/rollback-absent.log"
[ ! -e "$SS_TEST_NFT_STATE" ]
[ ! -e "$STEALTH_SUITE_FW_STATE_DIR/pending" ]

# A late confirmation is rejected and causes rollback even if the watchdog
# process has not yet been scheduled.
run_cli firewall apply > "$TMP/apply-expired.log"
# Use a zero-second confirmation window in this synthetic pending record so the
# test is expired even on a freshly booted CI runner with low /proc/uptime.
awk -F '|' 'BEGIN { OFS="|" } { $5=0; $6=1; print }' "$STEALTH_SUITE_FW_STATE_DIR/pending" > "$TMP/pending-expired"
mv "$TMP/pending-expired" "$STEALTH_SUITE_FW_STATE_DIR/pending"
if run_cli firewall confirm > "$TMP/confirm-expired.log" 2>&1; then
  echo 'late firewall confirmation was unexpectedly accepted' >&2
  exit 1
fi
grep -F 'deadline has expired' "$TMP/confirm-expired.log" >/dev/null
[ ! -e "$SS_TEST_NFT_STATE" ]
[ ! -e "$STEALTH_SUITE_FW_STATE_DIR/pending" ]

# Apply and confirm stores a canonical policy for reboot restoration.
run_cli firewall apply > "$TMP/apply-confirm.log"
run_cli firewall confirm > "$TMP/confirm.log"
[ -r "$STEALTH_SUITE_FW_STATE_DIR/active.nft" ]
grep -E '^# STEALTH-SUITE-CONFIRMED-CONFIG-CHECKSUM=[0-9]+:[0-9]+$' "$STEALTH_SUITE_FW_STATE_DIR/active.nft" >/dev/null
[ ! -e "$STEALTH_SUITE_FW_STATE_DIR/pending.config" ]
grep -F -- "-c -f $TMP/run/confirm-manifest.nft" "$SS_TEST_NFT_LOG" >/dev/null
[ ! -e "$STEALTH_SUITE_FW_STATE_DIR/pending" ]
grep -F 'transaction confirmed' "$TMP/confirm.log" >/dev/null
run_cli firewall boot > "$TMP/boot.log"
grep -F 'policy loaded' "$TMP/boot.log" >/dev/null

# Logical network groups are refreshed only when explicitly enabled. The
# event is scoped by logical interface name, not the transient DEVICE value.
cp "$SS_TEST_NFT_STATE" "$TMP/hotplug-disabled-before.nft"
SS_TEST_LTE_DOWN=1
export SS_TEST_LTE_DOWN
run_cli firewall hotplug lte > "$TMP/hotplug-disabled.log"
cmp -s "$TMP/hotplug-disabled-before.nft" "$SS_TEST_NFT_STATE"
grep -F 'disabled' "$TMP/hotplug-disabled.log" >/dev/null
unset SS_TEST_LTE_DOWN

SS_TEST_AUTO_RECONCILE=1
SS_TEST_LTE_DOWN=1
export SS_TEST_AUTO_RECONCILE SS_TEST_LTE_DOWN
run_cli firewall hotplug lte > "$TMP/hotplug-down.log"
grep -F 'set ss_if_wan_logical { type ifname; elements = { "pppoe-wan" }; }' "$SS_TEST_NFT_STATE" >/dev/null
! grep -F 'wwan0' "$SS_TEST_NFT_STATE" >/dev/null
grep -F 'set ss_if_wan_logical { type ifname; elements = { "pppoe-wan" }; }' "$STEALTH_SUITE_FW_STATE_DIR/active.nft" >/dev/null
[ ! -e "$STEALTH_SUITE_FW_STATE_DIR/pending" ]
unset SS_TEST_LTE_DOWN

# An unrelated logical interface must not trigger table replacement.
cp "$SS_TEST_NFT_STATE" "$TMP/hotplug-unrelated-before.nft"
run_cli firewall hotplug lan > "$TMP/hotplug-unrelated.log"
cmp -s "$TMP/hotplug-unrelated-before.nft" "$SS_TEST_NFT_STATE"

# ifup restores the current layer-3 device. The immediately repeated event
# is idempotent and does not start an unnecessary transaction.
run_cli firewall hotplug lte > "$TMP/hotplug-up.log"
grep -F 'set ss_if_wan_logical { type ifname; elements = { "pppoe-wan", "wwan0" }; }' "$SS_TEST_NFT_STATE" >/dev/null
cp "$SS_TEST_NFT_STATE" "$TMP/hotplug-idempotent-before.nft"
run_cli firewall hotplug lte > "$TMP/hotplug-idempotent.log"
cmp -s "$TMP/hotplug-idempotent-before.nft" "$SS_TEST_NFT_STATE"
grep -F 'policy is unchanged' "$TMP/hotplug-idempotent.log" >/dev/null
[ ! -e "$STEALTH_SUITE_FW_STATE_DIR/pending" ]

# Committed but unapplied policy edits are blocked even after UCI commit.
SS_TEST_UCI_EXPORT_TAG=committed-but-unapplied
SS_TEST_LTE_DOWN=1
export SS_TEST_UCI_EXPORT_TAG SS_TEST_LTE_DOWN
cp "$SS_TEST_NFT_STATE" "$TMP/hotplug-committed-before.nft"
if run_cli firewall hotplug lte > "$TMP/hotplug-committed.log" 2>&1; then
  echo 'hotplug refresh applied a committed but unconfirmed UCI change' >&2
  exit 1
fi
cmp -s "$TMP/hotplug-committed-before.nft" "$SS_TEST_NFT_STATE"
grep -F 'differs from the last confirmed firewall policy' "$TMP/hotplug-committed.log" >/dev/null
unset SS_TEST_UCI_EXPORT_TAG SS_TEST_LTE_DOWN

# Staged or unreadable UCI deltas must never be incorporated by an event.
SS_TEST_LTE_DOWN=1
SS_TEST_UCI_CHANGES='stealth-suite.example.enabled=1'
export SS_TEST_LTE_DOWN SS_TEST_UCI_CHANGES
cp "$SS_TEST_NFT_STATE" "$TMP/hotplug-staged-before.nft"
run_cli firewall hotplug lte > "$TMP/hotplug-staged.log" 2>&1
cmp -s "$TMP/hotplug-staged-before.nft" "$SS_TEST_NFT_STATE"
grep -F 'uncommitted UCI changes' "$TMP/hotplug-staged.log" >/dev/null
unset SS_TEST_UCI_CHANGES
SS_TEST_UCI_CHANGES_FAIL=1
export SS_TEST_UCI_CHANGES_FAIL
if run_cli firewall hotplug lte > "$TMP/hotplug-uci-error.log" 2>&1; then
  echo 'automatic refresh ignored an inability to inspect staged UCI edits' >&2
  exit 1
fi
cmp -s "$TMP/hotplug-staged-before.nft" "$SS_TEST_NFT_STATE"
unset SS_TEST_UCI_CHANGES_FAIL SS_TEST_LTE_DOWN

# A pending transaction blocks an automatic refresh without retiring its
# watchdog/token; normal rollback remains the only operation that may clear it.
run_cli firewall apply > "$TMP/hotplug-pending-apply.log"
cp "$SS_TEST_NFT_STATE" "$TMP/hotplug-pending-before.nft"
SS_TEST_LTE_DOWN=1
export SS_TEST_LTE_DOWN
run_cli firewall hotplug lte > "$TMP/hotplug-pending.log"
cmp -s "$TMP/hotplug-pending-before.nft" "$SS_TEST_NFT_STATE"
grep -F 'transaction is pending' "$TMP/hotplug-pending.log" >/dev/null
[ -r "$STEALTH_SUITE_FW_STATE_DIR/pending" ]
run_cli firewall rollback > "$TMP/hotplug-pending-rollback.log"
unset SS_TEST_LTE_DOWN

# A UCI change between apply and confirm is refused; rollback remains available.
SS_TEST_UCI_EXPORT_TAG=stable-at-apply
export SS_TEST_UCI_EXPORT_TAG
run_cli firewall apply > "$TMP/apply-config-race.log"
SS_TEST_UCI_EXPORT_TAG=changed-before-confirm
export SS_TEST_UCI_EXPORT_TAG
if run_cli firewall confirm > "$TMP/confirm-config-race.log" 2>&1; then
  echo 'firewall confirmation accepted a configuration change made after apply' >&2
  exit 1
fi
grep -F 'configuration changed after apply' "$TMP/confirm-config-race.log" >/dev/null
[ -r "$STEALTH_SUITE_FW_STATE_DIR/pending" ]
[ -r "$STEALTH_SUITE_FW_STATE_DIR/pending.config" ]
run_cli firewall rollback > "$TMP/rollback-config-race.log"
[ ! -e "$STEALTH_SUITE_FW_STATE_DIR/pending.config" ]
unset SS_TEST_UCI_EXPORT_TAG

# Packet counters are volatile runtime state and must not be mistaken for an
# administrator changing the policy while a rollback window is open.
cp "$SS_TEST_NFT_STATE" "$TMP/counter-snapshot.nft"
run_cli firewall apply > "$TMP/apply-counter-change.log"
sed 's/ counter / counter packets 999 bytes 123456 /g' "$SS_TEST_NFT_STATE" > "$TMP/counter-state.nft"
mv "$TMP/counter-state.nft" "$SS_TEST_NFT_STATE"
run_cli firewall rollback > "$TMP/rollback-counter-change.log"
cmp -s "$TMP/counter-snapshot.nft" "$SS_TEST_NFT_STATE"

# Edits to an already-confirmed owned table are preserved and block a later
# suite apply rather than being silently overwritten.
cp "$SS_TEST_NFT_STATE" "$TMP/confirmed-table.nft"
printf '\n# later administrator edit\n' >> "$SS_TEST_NFT_STATE"
cp "$SS_TEST_NFT_STATE" "$TMP/confirmed-admin-edit.nft"
if run_cli firewall apply > "$TMP/apply-after-confirmed-edit.log" 2>&1; then
  echo 'apply overwrote a later edit to the confirmed table' >&2
  exit 1
fi
cmp -s "$TMP/confirmed-admin-edit.nft" "$SS_TEST_NFT_STATE"
cp "$TMP/confirmed-table.nft" "$SS_TEST_NFT_STATE"

# Disable removes only the suite-owned table and keeps the confirmed policy.
run_cli firewall disable > "$TMP/disable.log"
[ ! -e "$SS_TEST_NFT_STATE" ]
[ -r "$STEALTH_SUITE_FW_STATE_DIR/active.nft" ]
grep -F 'only inet stealth_suite was removed' "$TMP/disable.log" >/dev/null
[ "$(cat "$SS_TEST_UCI_ENABLED_FILE")" = 0 ]
run_cli firewall boot > "$TMP/boot-disabled.log"
[ ! -e "$SS_TEST_NFT_STATE" ]
grep -F 'module is disabled' "$TMP/boot-disabled.log" >/dev/null
# An enabled module restores its saved policy on explicit apply/confirmation.
uci -q set stealth-suite.firewall.enabled=1
uci -q commit stealth-suite
run_cli firewall apply > "$TMP/re-enable-apply.log"
run_cli firewall confirm > "$TMP/re-enable-confirm.log"
[ -s "$SS_TEST_NFT_STATE" ]

# Replacing an existing owned table is reversible to its exact previous state.
cp "$SS_TEST_NFT_STATE" "$TMP/previous-table.nft"
SS_TEST_DPORT=2222
export SS_TEST_DPORT
run_cli firewall apply > "$TMP/reapply.log"
run_cli firewall rollback > "$TMP/rollback-previous.log"
cmp -s "$TMP/previous-table.nft" "$SS_TEST_NFT_STATE"
grep -F 'exact previous owned-table state' "$TMP/rollback-previous.log" >/dev/null
unset SS_TEST_DPORT

# If the post-apply pending-record update fails, use the observed applied
# checksum for a safe rollback instead of treating the live table as unknown.
cp "$SS_TEST_NFT_STATE" "$TMP/pre-write-failure-table.nft"
SS_TEST_DPORT=2224
export SS_TEST_DPORT
SS_TEST_UCI_PENDING_TARGET="$STEALTH_SUITE_FW_STATE_DIR/pending"
SS_TEST_FAIL_PENDING_UPDATE=1
export SS_TEST_UCI_PENDING_TARGET SS_TEST_FAIL_PENDING_UPDATE
if run_cli firewall apply > "$TMP/pending-write-failure.log" 2>&1; then
  echo 'pending record write failure was unexpectedly ignored' >&2
  exit 1
fi
cmp -s "$TMP/pre-write-failure-table.nft" "$SS_TEST_NFT_STATE"
[ ! -e "$STEALTH_SUITE_FW_STATE_DIR/pending" ]
unset SS_TEST_FAIL_PENDING_UPDATE SS_TEST_UCI_PENDING_TARGET SS_TEST_DPORT

# If pending-token retirement fails during confirmation, the previous active
# manifest is restored and the still-armed transaction can be rolled back.
cp "$SS_TEST_NFT_STATE" "$TMP/pre-retire-failure-table.nft"
cp "$STEALTH_SUITE_FW_STATE_DIR/active.nft" "$TMP/pre-retire-failure-active.nft"
run_cli firewall apply > "$TMP/apply-retire-failure.log"
SS_TEST_FAIL_RETIRE=1
export SS_TEST_FAIL_RETIRE
if run_cli firewall confirm > "$TMP/confirm-retire-failure.log" 2>&1; then
  echo 'confirmation succeeded without retiring the watchdog token' >&2
  exit 1
fi
cmp -s "$TMP/pre-retire-failure-active.nft" "$STEALTH_SUITE_FW_STATE_DIR/active.nft"
[ -r "$STEALTH_SUITE_FW_STATE_DIR/pending" ]
unset SS_TEST_FAIL_RETIRE
run_cli firewall rollback > "$TMP/rollback-retire-failure.log"
cmp -s "$TMP/pre-retire-failure-table.nft" "$SS_TEST_NFT_STATE"
[ ! -e "$STEALTH_SUITE_FW_STATE_DIR/pending" ]

# A later administrator edit is not overwritten by a pending rollback.
SS_TEST_DPORT=2223
export SS_TEST_DPORT
run_cli firewall apply > "$TMP/apply-admin-edit.log"
printf '\n# later administrator edit\n' >> "$SS_TEST_NFT_STATE"
cp "$SS_TEST_NFT_STATE" "$TMP/admin-edited-table.nft"
if run_cli firewall rollback > "$TMP/rollback-admin-edit.log" 2>&1; then
  echo 'rollback overwrote a later administrator edit' >&2
  exit 1
fi
cmp -s "$TMP/admin-edited-table.nft" "$SS_TEST_NFT_STATE"
rm -f "$STEALTH_SUITE_FW_STATE_DIR/pending" "$STEALTH_SUITE_FW_STATE_DIR"/snapshot-*.nft "$STEALTH_SUITE_FW_STATE_DIR"/applied-*.nft
unset SS_TEST_DPORT
# Restore the last confirmed fixture after proving that a later unconfirmed
# administrator edit is preserved on rollback.
cp "$TMP/previous-table.nft" "$SS_TEST_NFT_STATE"

# The production apply path launches the detached watchdog with the exact
# transaction token. Use a sleeping stub here and terminate it after verify.
cat > "$TMP/bin/watchdog" <<'WATCHDOG'
#!/bin/sh
printf '%s|%s\n' "$1" "$2" > "$SS_TEST_WATCHDOG_ARGS"
[ -z "${3:-}" ] || printf '%s\n' "$1" > "$3"
echo "$$" > "$SS_TEST_WATCHDOG_PID"
exec sleep 30
WATCHDOG
chmod +x "$TMP/bin/watchdog"
export SS_TEST_WATCHDOG_ARGS="$TMP/watchdog.args"
export SS_TEST_WATCHDOG_PID="$TMP/watchdog.pid"
export STEALTH_SUITE_FW_WATCHDOG="$TMP/bin/watchdog"
STEALTH_SUITE_FW_DISABLE_WATCHDOG=0
export STEALTH_SUITE_FW_DISABLE_WATCHDOG
run_cli firewall apply > "$TMP/apply-watchdog.log"
[ -s "$SS_TEST_WATCHDOG_ARGS" ]
grep -E '^[a-f0-9]+\|90$' "$SS_TEST_WATCHDOG_ARGS" >/dev/null
run_cli firewall rollback > "$TMP/rollback-watchdog.log"
kill "$(cat "$SS_TEST_WATCHDOG_PID")" 2>/dev/null || :
unset STEALTH_SUITE_FW_DISABLE_WATCHDOG STEALTH_SUITE_FW_WATCHDOG

# A foreign table with the reserved name is never replaced.
printf 'table inet stealth_suite {\n comment "administrator-owned"\n}\n' > "$SS_TEST_NFT_STATE"
cp "$SS_TEST_NFT_STATE" "$TMP/foreign-table.nft"
if run_cli firewall apply > "$TMP/foreign.log" 2>&1; then
  echo 'foreign table was unexpectedly accepted' >&2
  exit 1
fi
cmp -s "$TMP/foreign-table.nft" "$SS_TEST_NFT_STATE"
! grep -E '^-f ' "$SS_TEST_NFT_LOG" >/dev/null

# Unsafe values are rejected before nft validation or mutation.
rm -f "$SS_TEST_NFT_STATE"
SS_TEST_DPORT='22; delete table inet fw4'
export SS_TEST_DPORT
: > "$SS_TEST_NFT_LOG"
if run_cli firewall apply > "$TMP/invalid.log" 2>&1; then
  echo 'invalid port was unexpectedly accepted' >&2
  exit 1
fi
! grep -E '^-f ' "$SS_TEST_NFT_LOG" >/dev/null
! grep -F 'delete table inet fw4' "$TMP/run/apply.nft" >/dev/null 2>&1
unset SS_TEST_DPORT

# A rejected atomic nft batch leaves the current ruleset unchanged and clears pending state.
SS_TEST_NFT_FAIL_APPLY=1
export SS_TEST_NFT_FAIL_APPLY
if run_cli firewall apply > "$TMP/fail-apply.log" 2>&1; then
  echo 'injected nft apply failure unexpectedly succeeded' >&2
  exit 1
fi
[ ! -e "$STEALTH_SUITE_FW_STATE_DIR/pending" ]
[ ! -e "$SS_TEST_NFT_STATE" ]
unset SS_TEST_NFT_FAIL_APPLY

# Exercise opt-in encrypted-DNS standard-port guard and fail-closed validation.
# The generated rules apply only to forwarded traffic entering this client group.
# The previous watchdog test deliberately unsets its test helper; keep this
# independent transaction on the deterministic no-watchdog path.
STEALTH_SUITE_FW_DISABLE_WATCHDOG=1
export STEALTH_SUITE_FW_DISABLE_WATCHDOG
SS_TEST_ENCRYPTED_DNS_ENABLED=1
SS_TEST_ENCRYPTED_DNS_GROUP=lan_devices
SS_TEST_ENCRYPTED_DNS_DOT=1
SS_TEST_ENCRYPTED_DNS_DOQ=1
SS_TEST_ENCRYPTED_DNS_DOQ_ALT=1
SS_TEST_ENCRYPTED_DNS_ACTION=reject
SS_TEST_ENCRYPTED_DNS_ROUTER_OUTPUT=1
SS_TEST_ENCRYPTED_DNS_ROUTER_OUTPUT_GROUP=wan_devices
SS_TEST_ENCRYPTED_DNS_FORWARD_EGRESS=1
SS_TEST_ENCRYPTED_DNS_FORWARD_EGRESS_GROUP=vpn_devices
SS_TEST_ENCRYPTED_DNS_EXTRA_TCP_PORTS='5443,8443'
SS_TEST_ENCRYPTED_DNS_EXTRA_UDP_PORTS='784,9443'
export SS_TEST_ENCRYPTED_DNS_EXTRA_TCP_PORTS SS_TEST_ENCRYPTED_DNS_EXTRA_UDP_PORTS
export SS_TEST_ENCRYPTED_DNS_ENABLED SS_TEST_ENCRYPTED_DNS_GROUP
export SS_TEST_ENCRYPTED_DNS_DOT SS_TEST_ENCRYPTED_DNS_DOQ SS_TEST_ENCRYPTED_DNS_DOQ_ALT SS_TEST_ENCRYPTED_DNS_ACTION
export SS_TEST_ENCRYPTED_DNS_ROUTER_OUTPUT SS_TEST_ENCRYPTED_DNS_ROUTER_OUTPUT_GROUP
export SS_TEST_ENCRYPTED_DNS_FORWARD_EGRESS SS_TEST_ENCRYPTED_DNS_FORWARD_EGRESS_GROUP
run_cli firewall apply > "$TMP/encrypted-dns-apply.log"
# Read the current owned table's inline counters without changing firewall state.
cat > "$TMP/counters.nft" <<'NFT'
table inet stealth_suite {
 comment "stealth-suite-owned"
 chain forward {
  iifname @ss_if_lan_devices tcp dport 22 counter packets 12 bytes 1200 drop
  iifname @ss_if_lan_devices udp dport 53 counter packets 8 bytes 640 reject
  oifname @ss_if_wan_devices tcp dport 443 counter packets 20 bytes 3000 accept
  iifname @ss_if_lan_devices tcp dport 853 comment "ss_edns_client_dot" counter packets 12 bytes 1200 reject
  iifname @ss_if_lan_devices udp dport 853 comment "ss_edns_client_doq" counter packets 8 bytes 640 reject
  iifname @ss_if_lan_devices udp dport { 784, 8853 } comment "ss_edns_client_doq_alt" counter packets 3 bytes 300 reject
  iifname @ss_if_lan_devices tcp dport { 5443, 8443 } comment "ss_edns_client_extra_tcp" counter packets 4 bytes 400 reject
  iifname @ss_if_lan_devices udp dport { 784, 9443 } comment "ss_edns_client_extra_udp" counter packets 5 bytes 500 reject
  oifname @ss_if_vpn_devices tcp dport 853 comment "ss_edns_forward_egress_dot" counter packets 9 bytes 900 reject
  oifname @ss_if_vpn_devices udp dport 853 comment "ss_edns_forward_egress_doq" counter packets 10 bytes 1000 reject
  oifname @ss_if_vpn_devices udp dport { 784, 8853 } comment "ss_edns_forward_egress_doq_alt" counter packets 11 bytes 1100 reject
  oifname @ss_if_vpn_devices tcp dport { 5443, 8443 } comment "ss_edns_forward_egress_extra_tcp" counter packets 12 bytes 1200 reject
  oifname @ss_if_vpn_devices udp dport { 784, 9443 } comment "ss_edns_forward_egress_extra_udp" counter packets 13 bytes 1300 reject
 }
 chain output {
  oifname @ss_if_wan_devices tcp dport 853 comment "ss_edns_router_dot" counter packets 20 bytes 3000 reject
  oifname @ss_if_wan_devices udp dport 853 comment "ss_edns_router_doq" counter packets 30 bytes 4000 drop
  oifname @ss_if_wan_devices udp dport { 784, 8853 } comment "ss_edns_router_doq_alt" counter packets 6 bytes 600 reject
  oifname @ss_if_wan_devices tcp dport { 5443, 8443 } comment "ss_edns_router_extra_tcp" counter packets 7 bytes 700 reject
  oifname @ss_if_wan_devices udp dport { 784, 9443 } comment "ss_edns_router_extra_udp" counter packets 8 bytes 800 reject
 }
}
NFT
SS_TEST_NFT_STATS=1
SS_TEST_NFT_STATS_FILE="$TMP/counters.nft"
export SS_TEST_NFT_STATS SS_TEST_NFT_STATS_FILE
run_cli firewall stats > "$TMP/firewall-stats"
grep -Fx 'firewall_stats=read_only' "$TMP/firewall-stats" >/dev/null
grep -Fx 'owned_table_state=managed' "$TMP/firewall-stats" >/dev/null
grep -Fx 'counter_rules=18' "$TMP/firewall-stats" >/dev/null
grep -Fx 'drop_packets=42' "$TMP/firewall-stats" >/dev/null
grep -Fx 'drop_bytes=5200' "$TMP/firewall-stats" >/dev/null
grep -Fx 'reject_packets=136' "$TMP/firewall-stats" >/dev/null
grep -Fx 'reject_bytes=14280' "$TMP/firewall-stats" >/dev/null
grep -Fx 'blocked_packets=178' "$TMP/firewall-stats" >/dev/null
grep -Fx 'blocked_bytes=19480' "$TMP/firewall-stats" >/dev/null
grep -Fx 'encrypted_dns_client_tcp_853_rules=1' "$TMP/firewall-stats" >/dev/null
grep -Fx 'encrypted_dns_client_tcp_853_packets=12' "$TMP/firewall-stats" >/dev/null
grep -Fx 'encrypted_dns_client_tcp_853_bytes=1200' "$TMP/firewall-stats" >/dev/null
grep -Fx 'encrypted_dns_client_tcp_853_runtime=loaded' "$TMP/firewall-stats" >/dev/null
grep -Fx 'encrypted_dns_client_udp_853_packets=8' "$TMP/firewall-stats" >/dev/null
grep -Fx 'encrypted_dns_client_udp_853_runtime=loaded' "$TMP/firewall-stats" >/dev/null
grep -Fx 'encrypted_dns_router_tcp_853_packets=20' "$TMP/firewall-stats" >/dev/null
grep -Fx 'encrypted_dns_router_tcp_853_runtime=loaded' "$TMP/firewall-stats" >/dev/null
grep -Fx 'encrypted_dns_router_udp_853_packets=30' "$TMP/firewall-stats" >/dev/null
grep -Fx 'encrypted_dns_router_udp_853_bytes=4000' "$TMP/firewall-stats" >/dev/null
grep -Fx 'encrypted_dns_router_udp_853_runtime=loaded' "$TMP/firewall-stats" >/dev/null
grep -Fx 'encrypted_dns_client_guard_rules=5' "$TMP/firewall-stats" >/dev/null
grep -Fx 'encrypted_dns_client_guard_packets=32' "$TMP/firewall-stats" >/dev/null
grep -Fx 'encrypted_dns_client_guard_bytes=3040' "$TMP/firewall-stats" >/dev/null
grep -Fx 'encrypted_dns_client_guard_runtime=loaded' "$TMP/firewall-stats" >/dev/null
grep -Fx 'encrypted_dns_router_guard_rules=5' "$TMP/firewall-stats" >/dev/null
grep -Fx 'encrypted_dns_router_guard_packets=71' "$TMP/firewall-stats" >/dev/null
grep -Fx 'encrypted_dns_router_guard_bytes=9100' "$TMP/firewall-stats" >/dev/null
grep -Fx 'encrypted_dns_router_guard_runtime=loaded' "$TMP/firewall-stats" >/dev/null
grep -Fx 'encrypted_dns_forward_egress_guard_rules=5' "$TMP/firewall-stats" >/dev/null
grep -Fx 'encrypted_dns_forward_egress_guard_packets=55' "$TMP/firewall-stats" >/dev/null
grep -Fx 'encrypted_dns_forward_egress_guard_bytes=5500' "$TMP/firewall-stats" >/dev/null
grep -Fx 'encrypted_dns_forward_egress_guard_runtime=loaded' "$TMP/firewall-stats" >/dev/null
grep -Fx 'accept_packets=20' "$TMP/firewall-stats" >/dev/null
grep -Fx 'accept_bytes=3000' "$TMP/firewall-stats" >/dev/null
grep -Fx 'per_device_attribution=not_available' "$TMP/firewall-stats" >/dev/null
grep -Fx 'dns_query_counts=not_available' "$TMP/firewall-stats" >/dev/null
grep -Fx 'counter_reset_performed=0' "$TMP/firewall-stats" >/dev/null
cat > "$TMP/counters-missing.nft" <<'NFT'
table inet stealth_suite {
 comment "stealth-suite-owned"
 chain forward {
  iifname @ss_if_old_devices tcp dport 853 counter packets 0 bytes 0 reject
 }
 chain output {
  oifname @ss_if_old_wan tcp dport 853 counter packets 0 bytes 0 reject
 }
}
NFT
SS_TEST_NFT_STATS_FILE="$TMP/counters-missing.nft"
export SS_TEST_NFT_STATS_FILE
run_cli firewall stats > "$TMP/firewall-stats-missing"
grep -Fx 'encrypted_dns_client_tcp_853_rules=0' "$TMP/firewall-stats-missing" >/dev/null
grep -Fx 'encrypted_dns_client_tcp_853_runtime=configured_but_not_loaded' "$TMP/firewall-stats-missing" >/dev/null
grep -Fx 'encrypted_dns_router_tcp_853_runtime=configured_but_not_loaded' "$TMP/firewall-stats-missing" >/dev/null
grep -Fx 'encrypted_dns_client_guard_runtime=configured_but_uninstrumented_or_not_loaded' "$TMP/firewall-stats-missing" >/dev/null
grep -Fx 'encrypted_dns_router_guard_runtime=configured_but_uninstrumented_or_not_loaded' "$TMP/firewall-stats-missing" >/dev/null
grep -Fx 'encrypted_dns_forward_egress_guard_runtime=configured_but_uninstrumented_or_not_loaded' "$TMP/firewall-stats-missing" >/dev/null
unset SS_TEST_NFT_STATS SS_TEST_NFT_STATS_FILE
unset SS_TEST_ENCRYPTED_DNS_FORWARD_EGRESS SS_TEST_ENCRYPTED_DNS_FORWARD_EGRESS_GROUP
grep -F 'iifname @ss_if_lan_devices tcp dport 853 comment "ss_edns_client_dot" counter reject' "$TMP/run/apply.nft" >/dev/null
grep -F 'iifname @ss_if_lan_devices udp dport 853 comment "ss_edns_client_doq" counter reject' "$TMP/run/apply.nft" >/dev/null
grep -F 'oifname @ss_if_wan_devices tcp dport 853 comment "ss_edns_router_dot" counter reject' "$TMP/run/apply.nft" >/dev/null
grep -F 'oifname @ss_if_wan_devices udp dport 853 comment "ss_edns_router_doq" counter reject' "$TMP/run/apply.nft" >/dev/null
grep -F 'iifname @ss_if_lan_devices udp dport { 784, 8853 } comment "ss_edns_client_doq_alt" counter reject' "$TMP/run/apply.nft" >/dev/null
grep -F 'oifname @ss_if_wan_devices udp dport { 784, 8853 } comment "ss_edns_router_doq_alt" counter reject' "$TMP/run/apply.nft" >/dev/null
grep -F 'iifname @ss_if_lan_devices tcp dport { 5443, 8443 } comment "ss_edns_client_extra_tcp" counter reject' "$TMP/run/apply.nft" >/dev/null
grep -F 'iifname @ss_if_lan_devices udp dport { 784, 9443 } comment "ss_edns_client_extra_udp" counter reject' "$TMP/run/apply.nft" >/dev/null
grep -F 'oifname @ss_if_wan_devices tcp dport { 5443, 8443 } comment "ss_edns_router_extra_tcp" counter reject' "$TMP/run/apply.nft" >/dev/null
grep -F 'oifname @ss_if_wan_devices udp dport { 784, 9443 } comment "ss_edns_router_extra_udp" counter reject' "$TMP/run/apply.nft" >/dev/null
grep -F 'oifname @ss_if_vpn_devices tcp dport 853 comment "ss_edns_forward_egress_dot" counter reject' "$TMP/run/apply.nft" >/dev/null
grep -F 'oifname @ss_if_vpn_devices udp dport { 784, 8853 } comment "ss_edns_forward_egress_doq_alt" counter reject' "$TMP/run/apply.nft" >/dev/null
grep -F 'oifname @ss_if_vpn_devices tcp dport { 5443, 8443 } comment "ss_edns_forward_egress_extra_tcp" counter reject' "$TMP/run/apply.nft" >/dev/null
awk '
  index($0, "chain output {") { in_output=1; next }
  in_output && /tcp dport 853 .*counter reject/ { guard=NR }
  in_output && /^ *}/ { in_output=0 }
  END { exit !guard }
' "$TMP/run/apply.nft"
awk '
  index($0, "chain forward {") { in_forward=1; next }
  in_forward && /tcp dport 853 .*counter reject/ { guard=NR }
  in_forward && /tcp dport 22/ { ordinary=NR }
  in_forward && /^ *}/ { in_forward=0 }
  END { exit !(guard && ordinary && guard < ordinary) }
' "$TMP/run/apply.nft"
run_cli firewall rollback > "$TMP/encrypted-dns-rollback.log"
[ ! -e "$SS_TEST_NFT_STATE" ]
[ ! -e "$STEALTH_SUITE_FW_STATE_DIR/pending" ]
run_cli firewall stats > "$TMP/firewall-stats-absent"
grep -Fx 'owned_table_state=absent' "$TMP/firewall-stats-absent" >/dev/null
grep -Fx 'blocked_packets=unknown' "$TMP/firewall-stats-absent" >/dev/null
grep -Fx 'encrypted_dns_client_guard_packets=unknown' "$TMP/firewall-stats-absent" >/dev/null
grep -Fx 'encrypted_dns_router_guard_runtime=unavailable' "$TMP/firewall-stats-absent" >/dev/null
grep -Fx 'encrypted_dns_forward_egress_guard_bytes=unknown' "$TMP/firewall-stats-absent" >/dev/null
# A same-named table without the Suite ownership marker must never be inspected.
cat > "$SS_TEST_NFT_STATE" <<'NFT'
table inet stealth_suite {
 chain input {
  counter packets 99 bytes 9900 drop
 }
}
NFT
if run_cli firewall stats > "$TMP/firewall-stats-foreign"; then
  echo 'firewall stats accepted a same-named table without the Suite owner marker' >&2
  exit 1
fi
grep -Fx 'owned_table_state=foreign' "$TMP/firewall-stats-foreign" >/dev/null
grep -Fx 'counter_source=refused' "$TMP/firewall-stats-foreign" >/dev/null
rm -f "$SS_TEST_NFT_STATE"

# Invalid transport selection and an unknown client group fail before nft checks/writes.
SS_TEST_ENCRYPTED_DNS_DOT=0
SS_TEST_ENCRYPTED_DNS_DOQ=0
SS_TEST_ENCRYPTED_DNS_DOQ_ALT=0
SS_TEST_ENCRYPTED_DNS_EXTRA_TCP_PORTS=
SS_TEST_ENCRYPTED_DNS_EXTRA_UDP_PORTS=
export SS_TEST_ENCRYPTED_DNS_DOT SS_TEST_ENCRYPTED_DNS_DOQ SS_TEST_ENCRYPTED_DNS_DOQ_ALT
export SS_TEST_ENCRYPTED_DNS_EXTRA_TCP_PORTS SS_TEST_ENCRYPTED_DNS_EXTRA_UDP_PORTS
: > "$SS_TEST_NFT_LOG"
if run_cli firewall apply > "$TMP/encrypted-dns-no-transport.log" 2>&1; then
  echo 'encrypted-DNS guard accepted with no transport selected' >&2
  exit 1
fi
grep -F 'must select TCP/853, UDP/853, alternate DoQ UDP/784 or 8853, or an explicit extra TCP/UDP destination port' "$TMP/encrypted-dns-no-transport.log" >/dev/null
! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null
[ ! -e "$STEALTH_SUITE_FW_STATE_DIR/pending" ]

# Invalid alternate-DoQ flags must fail closed before nft validation.
SS_TEST_ENCRYPTED_DNS_DOT=0
SS_TEST_ENCRYPTED_DNS_DOQ=0
SS_TEST_ENCRYPTED_DNS_DOQ_ALT=2
export SS_TEST_ENCRYPTED_DNS_DOT SS_TEST_ENCRYPTED_DNS_DOQ SS_TEST_ENCRYPTED_DNS_DOQ_ALT
: > "$SS_TEST_NFT_LOG"
if run_cli firewall apply > "$TMP/encrypted-dns-invalid-alternate-doq.log" 2>&1; then
  echo 'encrypted-DNS guard accepted an invalid alternate-DoQ flag' >&2
  exit 1
fi
grep -F 'alternate DoQ UDP/784,8853 flag must be 0 or 1' "$TMP/encrypted-dns-invalid-alternate-doq.log" >/dev/null
! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null
[ ! -e "$STEALTH_SUITE_FW_STATE_DIR/pending" ]
SS_TEST_ENCRYPTED_DNS_DOQ_ALT=0
export SS_TEST_ENCRYPTED_DNS_DOQ_ALT

SS_TEST_ENCRYPTED_DNS_DOT=1
SS_TEST_ENCRYPTED_DNS_GROUP=unknown_group
export SS_TEST_ENCRYPTED_DNS_DOT SS_TEST_ENCRYPTED_DNS_GROUP
: > "$SS_TEST_NFT_LOG"
if run_cli firewall apply > "$TMP/encrypted-dns-bad-group.log" 2>&1; then
  echo 'encrypted-DNS guard accepted an unknown interface group' >&2
  exit 1
fi
grep -F 'requires an enabled, non-empty client interface group' "$TMP/encrypted-dns-bad-group.log" >/dev/null
! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null
[ ! -e "$STEALTH_SUITE_FW_STATE_DIR/pending" ]
# Invalid enable values are not treated as disabled; reject before nft access.
SS_TEST_ENCRYPTED_DNS_ENABLED=2
SS_TEST_ENCRYPTED_DNS_GROUP=lan_devices
SS_TEST_ENCRYPTED_DNS_DOT=1
SS_TEST_ENCRYPTED_DNS_DOQ=0
export SS_TEST_ENCRYPTED_DNS_ENABLED SS_TEST_ENCRYPTED_DNS_GROUP
export SS_TEST_ENCRYPTED_DNS_DOT SS_TEST_ENCRYPTED_DNS_DOQ
: > "$SS_TEST_NFT_LOG"
if run_cli firewall apply > "$TMP/encrypted-dns-invalid-enabled.log" 2>&1; then
  echo 'encrypted-DNS guard accepted an invalid enable value' >&2
  exit 1
fi
grep -F 'enabled flag must be 0 or 1' "$TMP/encrypted-dns-invalid-enabled.log" >/dev/null
! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null
[ ! -e "$STEALTH_SUITE_FW_STATE_DIR/pending" ]
# Forwarded-egress guard can select a tunnel device group independently.
SS_TEST_ENCRYPTED_DNS_ENABLED=0
SS_TEST_ENCRYPTED_DNS_ROUTER_OUTPUT=0
SS_TEST_ENCRYPTED_DNS_FORWARD_EGRESS=1
SS_TEST_ENCRYPTED_DNS_FORWARD_EGRESS_GROUP=vpn_devices
SS_TEST_ENCRYPTED_DNS_DOT=1
SS_TEST_ENCRYPTED_DNS_DOQ=1
SS_TEST_ENCRYPTED_DNS_DOQ_ALT=1
SS_TEST_ENCRYPTED_DNS_EXTRA_TCP_PORTS='5443,8443'
SS_TEST_ENCRYPTED_DNS_EXTRA_UDP_PORTS='9443'
export SS_TEST_ENCRYPTED_DNS_ENABLED SS_TEST_ENCRYPTED_DNS_ROUTER_OUTPUT
export SS_TEST_ENCRYPTED_DNS_FORWARD_EGRESS SS_TEST_ENCRYPTED_DNS_FORWARD_EGRESS_GROUP
export SS_TEST_ENCRYPTED_DNS_DOT SS_TEST_ENCRYPTED_DNS_DOQ SS_TEST_ENCRYPTED_DNS_DOQ_ALT
export SS_TEST_ENCRYPTED_DNS_EXTRA_TCP_PORTS SS_TEST_ENCRYPTED_DNS_EXTRA_UDP_PORTS
run_cli firewall render > "$TMP/encrypted-dns-forward-egress.nft"
grep -F 'oifname @ss_if_vpn_devices tcp dport 853 comment "ss_edns_forward_egress_dot" counter reject' "$TMP/encrypted-dns-forward-egress.nft" >/dev/null
grep -F 'oifname @ss_if_vpn_devices udp dport 853 comment "ss_edns_forward_egress_doq" counter reject' "$TMP/encrypted-dns-forward-egress.nft" >/dev/null
grep -F 'oifname @ss_if_vpn_devices udp dport { 784, 8853 } comment "ss_edns_forward_egress_doq_alt" counter reject' "$TMP/encrypted-dns-forward-egress.nft" >/dev/null
grep -F 'oifname @ss_if_vpn_devices tcp dport { 5443, 8443 } comment "ss_edns_forward_egress_extra_tcp" counter reject' "$TMP/encrypted-dns-forward-egress.nft" >/dev/null
grep -F 'oifname @ss_if_vpn_devices udp dport { 9443 } comment "ss_edns_forward_egress_extra_udp" counter reject' "$TMP/encrypted-dns-forward-egress.nft" >/dev/null
awk '
  /chain forward \{/ { in_forward=1; next }
  /chain output \{/ { in_forward=0 }
  in_forward && /oifname @ss_if_vpn_devices tcp dport 853/ { found=1 }
  END { exit !found }
' "$TMP/encrypted-dns-forward-egress.nft"
! grep -F 'iifname @ss_if_vpn_devices tcp dport 853' "$TMP/encrypted-dns-forward-egress.nft" >/dev/null

# Unknown interface groups and invalid flags fail before nft checks or writes.
SS_TEST_ENCRYPTED_DNS_FORWARD_EGRESS_GROUP=missing_uplink
export SS_TEST_ENCRYPTED_DNS_FORWARD_EGRESS_GROUP
: > "$SS_TEST_NFT_LOG"
if run_cli firewall apply > "$TMP/encrypted-dns-forward-egress-bad-group.log" 2>&1; then
  echo 'forward-egress encrypted-DNS guard accepted an unknown group' >&2
  exit 1
fi
grep -F 'requires an enabled, non-empty egress interface group' "$TMP/encrypted-dns-forward-egress-bad-group.log" >/dev/null
! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null
[ ! -e "$STEALTH_SUITE_FW_STATE_DIR/pending" ]
SS_TEST_ENCRYPTED_DNS_FORWARD_EGRESS_GROUP=vpn_devices
SS_TEST_ENCRYPTED_DNS_FORWARD_EGRESS=2
export SS_TEST_ENCRYPTED_DNS_FORWARD_EGRESS_GROUP SS_TEST_ENCRYPTED_DNS_FORWARD_EGRESS
if run_cli firewall apply > "$TMP/encrypted-dns-forward-egress-bad-enabled.log" 2>&1; then
  echo 'forward-egress encrypted-DNS guard accepted an invalid enable value' >&2
  exit 1
fi
grep -F 'enabled flag must be 0 or 1' "$TMP/encrypted-dns-forward-egress-bad-enabled.log" >/dev/null
! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null
[ ! -e "$STEALTH_SUITE_FW_STATE_DIR/pending" ]
unset SS_TEST_ENCRYPTED_DNS_FORWARD_EGRESS SS_TEST_ENCRYPTED_DNS_FORWARD_EGRESS_GROUP
unset SS_TEST_ENCRYPTED_DNS_EXTRA_TCP_PORTS SS_TEST_ENCRYPTED_DNS_EXTRA_UDP_PORTS
unset SS_TEST_ENCRYPTED_DNS_ENABLED SS_TEST_ENCRYPTED_DNS_ROUTER_OUTPUT
unset SS_TEST_ENCRYPTED_DNS_DOT SS_TEST_ENCRYPTED_DNS_DOQ SS_TEST_ENCRYPTED_DNS_DOQ_ALT

# Router-output-only policy remains usable even when the forwarded-client guard is off.
SS_TEST_ENCRYPTED_DNS_ENABLED=0
SS_TEST_ENCRYPTED_DNS_ROUTER_OUTPUT=1
SS_TEST_ENCRYPTED_DNS_ROUTER_OUTPUT_GROUP=wan_devices
SS_TEST_ENCRYPTED_DNS_DOT=1
SS_TEST_ENCRYPTED_DNS_DOQ=0
export SS_TEST_ENCRYPTED_DNS_ENABLED SS_TEST_ENCRYPTED_DNS_ROUTER_OUTPUT
export SS_TEST_ENCRYPTED_DNS_ROUTER_OUTPUT_GROUP SS_TEST_ENCRYPTED_DNS_DOT SS_TEST_ENCRYPTED_DNS_DOQ
run_cli firewall render > "$TMP/encrypted-dns-router-only.nft"
! grep -F 'oifname @ss_if_vpn_devices tcp dport 853' "$TMP/encrypted-dns-router-only.nft" >/dev/null
grep -F 'oifname @ss_if_wan_devices tcp dport 853 comment "ss_edns_router_dot" counter reject' "$TMP/encrypted-dns-router-only.nft" >/dev/null
! grep -F 'iifname @ss_if_lan_devices tcp dport 853' "$TMP/encrypted-dns-router-only.nft" >/dev/null

# An enabled router-output guard must reject an unknown egress group before nft.
SS_TEST_ENCRYPTED_DNS_ROUTER_OUTPUT_GROUP=missing_uplink
export SS_TEST_ENCRYPTED_DNS_ROUTER_OUTPUT_GROUP
: > "$SS_TEST_NFT_LOG"
if run_cli firewall apply > "$TMP/encrypted-dns-router-bad-group.log" 2>&1; then
  echo 'router-output encrypted-DNS guard accepted an unknown egress group' >&2
  exit 1
fi
grep -F 'requires an enabled, non-empty egress interface group' "$TMP/encrypted-dns-router-bad-group.log" >/dev/null
! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null
[ ! -e "$STEALTH_SUITE_FW_STATE_DIR/pending" ]

unset SS_TEST_ENCRYPTED_DNS_ENABLED SS_TEST_ENCRYPTED_DNS_GROUP
unset SS_TEST_ENCRYPTED_DNS_DOT SS_TEST_ENCRYPTED_DNS_DOQ SS_TEST_ENCRYPTED_DNS_ACTION
unset SS_TEST_ENCRYPTED_DNS_ROUTER_OUTPUT SS_TEST_ENCRYPTED_DNS_ROUTER_OUTPUT_GROUP
unset STEALTH_SUITE_FW_DISABLE_WATCHDOG

# Additional port lists can be used alone, but remain explicit broad port rules.
STEALTH_SUITE_FW_DISABLE_WATCHDOG=1
export STEALTH_SUITE_FW_DISABLE_WATCHDOG
SS_TEST_ENCRYPTED_DNS_ENABLED=1
SS_TEST_ENCRYPTED_DNS_ROUTER_OUTPUT=0
SS_TEST_ENCRYPTED_DNS_DOT=0
SS_TEST_ENCRYPTED_DNS_DOQ=0
SS_TEST_ENCRYPTED_DNS_EXTRA_TCP_PORTS=4443
SS_TEST_ENCRYPTED_DNS_EXTRA_UDP_PORTS=
export SS_TEST_ENCRYPTED_DNS_ENABLED SS_TEST_ENCRYPTED_DNS_ROUTER_OUTPUT
export SS_TEST_ENCRYPTED_DNS_DOT SS_TEST_ENCRYPTED_DNS_DOQ
export SS_TEST_ENCRYPTED_DNS_EXTRA_TCP_PORTS SS_TEST_ENCRYPTED_DNS_EXTRA_UDP_PORTS
run_cli firewall render > "$TMP/encrypted-dns-extra-only.nft"
grep -F 'iifname @ss_if_lan_devices tcp dport { 4443 } comment "ss_edns_client_extra_tcp" counter reject' "$TMP/encrypted-dns-extra-only.nft" >/dev/null
! grep -F 'udp dport 853' "$TMP/encrypted-dns-extra-only.nft" >/dev/null

# Invalid lists are rejected before a pending transaction or nft invocation.
for _bad_ports in 53 853 0 65536 '443,443' '443;reboot' 01; do
        SS_TEST_ENCRYPTED_DNS_EXTRA_TCP_PORTS=$_bad_ports
        export SS_TEST_ENCRYPTED_DNS_EXTRA_TCP_PORTS
        if run_cli firewall apply > "$TMP/encrypted-dns-extra-invalid.log" 2>&1; then
                echo "encrypted-DNS guard accepted invalid TCP list: $_bad_ports" >&2
                exit 1
        fi
        grep -F 'Extra encrypted-DNS tcp port list is invalid' "$TMP/encrypted-dns-extra-invalid.log" >/dev/null
        [ ! -e "$STEALTH_SUITE_FW_STATE_DIR/pending" ]
done
SS_TEST_ENCRYPTED_DNS_EXTRA_TCP_PORTS='1000,1001,1002,1003,1004,1005,1006,1007,1008,1009,1010,1011,1012,1013,1014,1015,1016'
export SS_TEST_ENCRYPTED_DNS_EXTRA_TCP_PORTS
if run_cli firewall apply > "$TMP/encrypted-dns-extra-too-many.log" 2>&1; then
        echo 'encrypted-DNS guard accepted more than 16 extra TCP ports' >&2
        exit 1
fi
grep -F 'Extra encrypted-DNS tcp port list is invalid' "$TMP/encrypted-dns-extra-too-many.log" >/dev/null
[ ! -e "$STEALTH_SUITE_FW_STATE_DIR/pending" ]
unset SS_TEST_ENCRYPTED_DNS_ENABLED SS_TEST_ENCRYPTED_DNS_GROUP
unset SS_TEST_ENCRYPTED_DNS_DOT SS_TEST_ENCRYPTED_DNS_DOQ SS_TEST_ENCRYPTED_DNS_ACTION
unset SS_TEST_ENCRYPTED_DNS_ROUTER_OUTPUT SS_TEST_ENCRYPTED_DNS_ROUTER_OUTPUT_GROUP
unset SS_TEST_ENCRYPTED_DNS_EXTRA_TCP_PORTS SS_TEST_ENCRYPTED_DNS_EXTRA_UDP_PORTS
unset STEALTH_SUITE_FW_DISABLE_WATCHDOG

# Read-only firewall stats join the exact policer section marker to
# nft's live packet/byte counter. Missing or duplicate markers are unknown.
cat > "$SS_TEST_NFT_STATE" <<'NFT'
table inet stealth_suite {
 comment "stealth-suite-owned"
}
NFT
cat > "$TMP/policer-stats.nft" <<'NFT'
table inet stealth_suite {
 comment "stealth-suite-owned"
 chain forward {
  oifname @ss_if_vpn_devices tcp dport 853 counter packets 17 bytes 1700 reject
  oifname @ss_if_vpn_devices udp dport 853 counter packets 19 bytes 1900 drop
 }
 chain action_mangle_forward {
  meta nfproto ipv4 ip dscp 46 limit rate over 256 kbytes/second burst 128 kbytes counter packets 17 bytes 1700 drop comment "stealth-suite-policer:police_voice"
 }
}
NFT
SS_TEST_POLICE_ENABLED=1
SS_TEST_ENCRYPTED_DNS_FORWARD_EGRESS=1
SS_TEST_ENCRYPTED_DNS_FORWARD_EGRESS_GROUP=vpn_devices
SS_TEST_ENCRYPTED_DNS_DOT=1
SS_TEST_ENCRYPTED_DNS_DOQ=1
export SS_TEST_ENCRYPTED_DNS_FORWARD_EGRESS SS_TEST_ENCRYPTED_DNS_FORWARD_EGRESS_GROUP
export SS_TEST_ENCRYPTED_DNS_DOT SS_TEST_ENCRYPTED_DNS_DOQ
SS_TEST_NFT_STATS=1
SS_TEST_NFT_STATS_FILE="$TMP/policer-stats.nft"
export SS_TEST_POLICE_ENABLED SS_TEST_NFT_STATS SS_TEST_NFT_STATS_FILE
: > "$SS_TEST_NFT_LOG"
run_cli firewall stats > "$TMP/policer-stats-loaded.out"
! grep -E '^-c -f |^-f ' "$SS_TEST_NFT_LOG" >/dev/null
grep -Fx 'dscp_policer_police_voice_runtime=loaded' "$TMP/policer-stats-loaded.out" >/dev/null
grep -Fx 'dscp_policer_police_voice_packets=17' "$TMP/policer-stats-loaded.out" >/dev/null
grep -Fx 'dscp_policer_police_voice_bytes=1700' "$TMP/policer-stats-loaded.out" >/dev/null
grep -Fx 'encrypted_dns_forward_egress_tcp_853_packets=17' "$TMP/policer-stats-loaded.out" >/dev/null
grep -Fx 'encrypted_dns_forward_egress_tcp_853_runtime=loaded' "$TMP/policer-stats-loaded.out" >/dev/null
grep -Fx 'encrypted_dns_forward_egress_udp_853_packets=19' "$TMP/policer-stats-loaded.out" >/dev/null
grep -Fx 'encrypted_dns_forward_egress_udp_853_runtime=loaded' "$TMP/policer-stats-loaded.out" >/dev/null
unset SS_TEST_ENCRYPTED_DNS_FORWARD_EGRESS SS_TEST_ENCRYPTED_DNS_FORWARD_EGRESS_GROUP
unset SS_TEST_ENCRYPTED_DNS_DOT SS_TEST_ENCRYPTED_DNS_DOQ

cat > "$TMP/policer-stats.nft" <<'NFT'
table inet stealth_suite {
 comment "stealth-suite-owned"
}
NFT
run_cli firewall stats > "$TMP/policer-stats-missing.out"
grep -Fx 'dscp_policer_police_voice_runtime=configured_but_not_loaded' "$TMP/policer-stats-missing.out" >/dev/null
grep -Fx 'dscp_policer_police_voice_packets=unknown' "$TMP/policer-stats-missing.out" >/dev/null

cat > "$TMP/policer-stats.nft" <<'NFT'
table inet stealth_suite {
 comment "stealth-suite-owned"
 chain action_mangle_forward {
  meta nfproto ipv4 ip dscp 46 limit rate over 256 kbytes/second burst 128 kbytes drop comment "stealth-suite-policer:police_voice"
 }
}
NFT
run_cli firewall stats > "$TMP/policer-stats-uninstrumented.out"
grep -Fx 'dscp_policer_police_voice_runtime=not_instrumented' "$TMP/policer-stats-uninstrumented.out" >/dev/null
grep -Fx 'dscp_policer_police_voice_bytes=unknown' "$TMP/policer-stats-uninstrumented.out" >/dev/null

cat >> "$TMP/policer-stats.nft" <<'NFT'
 chain action_mangle_postrouting {
  meta nfproto ipv4 ip dscp 46 limit rate over 256 kbytes/second burst 128 kbytes counter packets 3 bytes 300 drop comment "stealth-suite-policer:police_voice"
 }
NFT
run_cli firewall stats > "$TMP/policer-stats-ambiguous.out"
grep -Fx 'dscp_policer_police_voice_runtime=ambiguous_marker' "$TMP/policer-stats-ambiguous.out" >/dev/null
grep -Fx 'dscp_policer_police_voice_packets=unknown' "$TMP/policer-stats-ambiguous.out" >/dev/null

unset SS_TEST_POLICE_ENABLED SS_TEST_NFT_STATS SS_TEST_NFT_STATS_FILE
rm -f "$SS_TEST_NFT_STATE"


# A retained owner marker whose current configured rate differs from UCI is unknown.
# Recreate the owned table and a single live rule at the old rate so stats has
# a real read-only ruleset to inspect after the ambiguous-marker test above.
cat > "$SS_TEST_NFT_STATE" <<'NFT'
table inet stealth_suite {
 comment "stealth-suite-owned"
}
NFT
cat > "$TMP/policer-stats-mismatch.nft" <<'NFT'
table inet stealth_suite {
 comment "stealth-suite-owned"
 chain action_mangle_forward {
  meta nfproto ipv4 ip dscp 46 limit rate over 256 kbytes/second burst 128 kbytes drop comment "stealth-suite-policer:police_voice"
 }
}
NFT
SS_TEST_NFT_STATS=1
SS_TEST_NFT_STATS_FILE="$TMP/policer-stats-mismatch.nft"
SS_TEST_POLICE_RATE=512
export SS_TEST_NFT_STATS SS_TEST_NFT_STATS_FILE SS_TEST_POLICE_RATE
run_cli firewall stats > "$TMP/policer-stats-mismatch.out"
grep -Fx 'dscp_policer_police_voice_runtime=marker_config_mismatch' "$TMP/policer-stats-mismatch.out" >/dev/null
grep -Fx 'dscp_policer_police_voice_packets=unknown' "$TMP/policer-stats-mismatch.out" >/dev/null
unset SS_TEST_POLICE_RATE

# The only table touched by the generated transaction is the dedicated table.
! grep -F 'delete table inet fw4' "$SS_TEST_NFT_LOG" >/dev/null

printf 'dual-stack Raw/Filter hooks, WAN input guard, TTL/Hop Limit mangle rules, address sets, ICMPv4/v6 validation, interface selectors, dual-stack NAT pools, hairpin SNAT, ownership and rollback tests: PASS\n'
