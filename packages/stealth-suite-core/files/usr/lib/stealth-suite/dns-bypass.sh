#!/bin/sh
# Read-only encrypted-DNS and tunnel bypass diagnostics.

ss_bypass_socket_inventory() {
        _ssbi_ss=${STEALTH_SUITE_SS_BIN:-ss}
        _ssbi_netstat=${STEALTH_SUITE_NETSTAT_BIN:-netstat}
        _ssbi_output=
        if ss_has "$_ssbi_ss"; then
                _ssbi_output=$("$_ssbi_ss" -H -lntu 2>/dev/null | awk '
                        $1 ~ /^(tcp|tcp6|udp|udp6)$/ {
                                proto = substr($1, 1, 3)
                                for (i = 2; i <= NF; i++) {
                                        endpoint = $i
                                        if (endpoint !~ /:[0-9]+$/) continue
                                        port = endpoint
                                        sub(/^.*:/, "", port)
                                        if (port == "53" || port == "853" || port == "443") {
                                                key = proto "/" port
                                                if (!seen[key]++) print "  " key " listener detected"
                                        }
                                }
                        }
                ')
        elif ss_has "$_ssbi_netstat"; then
                _ssbi_output=$("$_ssbi_netstat" -lntu 2>/dev/null | awk '
                        $1 ~ /^(tcp|tcp6|udp|udp6)$/ {
                                proto = substr($1, 1, 3)
                                for (i = 2; i <= NF; i++) {
                                        endpoint = $i
                                        if (endpoint !~ /:[0-9]+$/) continue
                                        port = endpoint
                                        sub(/^.*:/, "", port)
                                        if (port == "53" || port == "853" || port == "443") {
                                                key = proto "/" port
                                                if (!seen[key]++) print "  " key " listener detected"
                                        }
                                }
                        }
                ')
        else
                printf '  Listener inventory unavailable (ss/netstat not installed).\n'
                return 0
        fi
        if [ -n "$_ssbi_output" ]; then
                printf '%s\n' "$_ssbi_output"
        else
                printf '  No TCP/UDP listeners on ports 53, 853 or 443 were reported.\n'
        fi
}

ss_bypass_package_inventory() {
        printf 'Installed encrypted-DNS-capable packages (presence is not proof of active use):\n'
        _ssbi_found=0
        for _ssbi_pkg in https-dns-proxy dnscrypt-proxy2 stubby cloudflared adguardhome sing-box xray-core v2ray-core mosdns; do
                if ss_package_installed "$_ssbi_pkg"; then
                        printf '  dns-proxy/resolver package: %s\n' "$_ssbi_pkg"
                        _ssbi_found=$((_ssbi_found + 1))
                fi
        done
        [ "$_ssbi_found" -gt 0 ] || printf '  none of the recognized packages detected\n'
        printf 'Installed VPN/tunnel-capable packages (presence is not proof of active use):\n'
        _ssbi_found=0
        for _ssbi_pkg in wireguard-tools kmod-wireguard openvpn-openssl openvpn-mbedtls strongswan tailscale zerotier; do
                if ss_package_installed "$_ssbi_pkg"; then
                        printf '  vpn/tunnel package: %s\n' "$_ssbi_pkg"
                        _ssbi_found=$((_ssbi_found + 1))
                fi
        done
        [ "$_ssbi_found" -gt 0 ] || printf '  none of the recognized packages detected\n'
}

ss_bypass_process_inventory() {
        _ssbi_proc=${STEALTH_SUITE_PROC_ROOT:-/proc}
        _ssbi_seen=0
        printf 'Recognized running proxy/VPN process names (no command lines or arguments are read):\n'
        if [ ! -d "$_ssbi_proc" ]; then
                printf '  process inventory unavailable (%s)\n' "$_ssbi_proc"
                return 0
        fi
        for _ssbi_dir in "$_ssbi_proc"/[0-9]*; do
                [ -d "$_ssbi_dir" ] || continue
                [ -r "$_ssbi_dir/comm" ] || continue
                _ssbi_name=$(cat "$_ssbi_dir/comm" 2>/dev/null | tr -cd 'A-Za-z0-9_.+-' | cut -c1-48)
                case "$_ssbi_name" in
                        https-dns-proxy|dnscrypt-proxy|stubby|cloudflared|AdGuardHome|adguardhome|smartdns|unbound|sing-box|xray|xray-linux-amd64|v2ray|openvpn|openvpn-openssl|openvpn-mbedtls|charon|strongswan|tailscaled|zerotier-one|ss-local|ss-redir|tuic-client|hysteria|brook|naiveproxy)
                                printf '  process=%s\n' "$_ssbi_name"
                                _ssbi_seen=$((_ssbi_seen + 1))
                                ;;
                esac
                [ "$_ssbi_seen" -lt 64 ] || { printf '  process list capped at 64 matches\n'; break; }
        done
        [ "$_ssbi_seen" -gt 0 ] || printf '  no recognized process names detected\n'
}

ss_bypass_tunnel_inventory() {
        _ssbi_root=${STEALTH_SUITE_SYS_CLASS_NET:-/sys/class/net}
        _ssbi_ip=${STEALTH_SUITE_IP_BIN:-ip}
        _ssbi_count=0
        printf 'Tunnel/overlay-capable Linux interfaces (candidates, not proof of VPN routing):\n'
        if [ ! -d "$_ssbi_root" ]; then
                printf '  network interface inventory unavailable (%s)\n' "$_ssbi_root"
                return 0
        fi
        for _ssbi_path in "$_ssbi_root"/*; do
                [ -d "$_ssbi_path" ] || continue
                _ssbi_name=$(basename "$_ssbi_path")
                case "$_ssbi_name" in ''|*[!A-Za-z0-9_.:-]*) continue ;; esac
                _ssbi_detail=
                if ss_has "$_ssbi_ip"; then
                        _ssbi_detail=$("$_ssbi_ip" -d -o link show dev "$_ssbi_name" 2>/dev/null || :)
                fi
                _ssbi_driver=unknown
                if [ -L "$_ssbi_path/device/driver" ]; then
                        _ssbi_driver=$(readlink "$_ssbi_path/device/driver" 2>/dev/null || :)
                        _ssbi_driver=$(basename "$_ssbi_driver")
                fi
                _ssbi_kind=$(ss_net_link_kind "$_ssbi_name" "$_ssbi_path" "$_ssbi_detail" "$_ssbi_driver")
                # Keep conventional tunnel interface names recognizable when
                # iproute2 detail metadata is absent or truncated.
                case "$_ssbi_name" in
                        wg[0-9]*) _ssbi_kind=wireguard ;;
                        tun[0-9]*) _ssbi_kind=tun ;;
                        tap[0-9]*) _ssbi_kind=tap ;;
                        tailscale[0-9]*) _ssbi_kind=tailscale-overlay ;;
                        zt[0-9]*) _ssbi_kind=zerotier-overlay ;;
                esac
                case "$_ssbi_kind:$_ssbi_name" in
                        wireguard:*|tun:*|tap:*|gre-tunnel:*|ipip-tunnel:*|sit-tunnel:*|gretap:*|erspan-tunnel:*|vxlan:*|geneve:*|macsec:*|*:wg[0-9]*|*:tun[0-9]*|*:tap[0-9]*|*:tailscale[0-9]*|*:zt[0-9]*|*:ipsec[0-9]*)
                                printf '  interface=%s kind=%s state=%s\n' "$_ssbi_name" "$_ssbi_kind" "$(cat "$_ssbi_path/operstate" 2>/dev/null || printf unknown)"
                                _ssbi_count=$((_ssbi_count + 1))
                                ;;
                esac
                [ "$_ssbi_count" -lt 64 ] || { printf '  tunnel interface list capped at 64\n'; break; }
        done
        [ "$_ssbi_count" -gt 0 ] || printf '  no recognized tunnel/overlay interface candidates detected\n'
}

ss_bypass_firewall_port_inventory() {
        _ssbi_nft=${STEALTH_SUITE_NFT_BIN:-nft}
        printf 'Firewall ruleset port-expression inventory (text matches only; not enforcement proof):\n'
        if ! ss_has "$_ssbi_nft"; then
                printf '  nftables unavailable\n'
                return 0
        fi
        "$_ssbi_nft" -a list ruleset 2>/dev/null | awk '
                /dport/ {
                        if (/(^|[^0-9])53([^0-9]|$)/) p53++
                        if (/(^|[^0-9])853([^0-9]|$)/) p853++
                        if (/(^|[^0-9])443([^0-9]|$)/) p443++
                }
                END {
                        printf "  destination-port 53 expressions: %d\n", p53 + 0
                        printf "  destination-port 853 expressions: %d\n", p853 + 0
                        printf "  destination-port 443 expressions: %d\n", p443 + 0
                }
        '
}

ss_bypass_flowoffload_inventory() {
        _ssbi_nft=${STEALTH_SUITE_NFT_BIN:-nft}
        _ssbi_conntrack=${STEALTH_SUITE_CONNTRACK_BIN:-conntrack}
        printf 'Router flow-offload state (read-only; may affect forward-chain enforcement):\n'
        printf '  firewall UCI flow_offloading: %s\n' "$(ss_uci_get 'firewall.@defaults[0].flow_offloading' 0)"
        printf '  firewall UCI flow_offloading_hw: %s\n' "$(ss_uci_get 'firewall.@defaults[0].flow_offloading_hw' 0)"
        if ss_has "$_ssbi_nft" && "$_ssbi_nft" list flowtables inet >/dev/null 2>&1; then
                "$_ssbi_nft" list flowtables inet 2>/dev/null | awk '
                        NR > 128 { capped = 1; exit }
                        $1 == "table" { family = $2; table = $3; gsub(/[{};]/, "", table) }
                        $1 == "flowtable" {
                                name = $2
                                gsub(/[{};]/, "", name)
                                count++
                                if (count <= 16)
                                        printf "  nft flowtable detected: %s/%s/%s\n", family, table, name
                        }
                        END {
                                if (count == 0) print "  no inet flowtables were listed"
                                if (count > 16) print "  flowtable names capped at 16"
                                if (capped) print "  nft flowtable scan capped at 128 lines"
                        }
                '
        else
                printf '  nft flowtable inventory unavailable\n'
        fi
        if ss_has "$_ssbi_conntrack"; then
                "$_ssbi_conntrack" -L 2>/dev/null | awk '
                        NR > 512 { capped = 1; exit }
                        /\[OFFLOAD\]/ { offloaded++ }
                        END {
                                printf "  conntrack [OFFLOAD] entries observed in first 512 lines: %d", offloaded + 0
                                if (capped) printf " (scan capped; count is a lower bound)"
                                printf "\n"
                        }
                '
        else
                printf '  conntrack utility unavailable; active offloaded-session count not observable\n'
        fi
        printf '  Forwarding caveat: a flowtable hit bypasses the classic forward path. Existing [OFFLOAD] sessions may not be re-evaluated by newly applied Suite forward rules until they expire or are removed; validate with offload disabled or after offloaded sessions clear.\n'
}

ss_bypass_inspect() {
        printf 'Encrypted-DNS and VPN bypass diagnostics (on-demand, read-only)\n'
        printf 'This report combines local package, process, socket, interface and firewall-text evidence.\n'
        printf 'It does not identify every remote DoH endpoint, encrypted SNI, alternate port or tunnel payload.\n\n'
        ss_bypass_package_inventory
        printf '\n'
        ss_bypass_process_inventory
        printf '\n'
        ss_bypass_socket_inventory
        printf '\n'
        ss_bypass_tunnel_inventory
        printf '\n'
        ss_bypass_firewall_port_inventory
        printf '\n'
        ss_bypass_flowoffload_inventory
        printf '\n'
        printf 'Configured Suite standard TCP/53 guard: %s (UCI setting only; runtime enforcement is not inferred)\n' "$(ss_uci_get stealth-suite.firewall.encrypted_dns_block_tcp53 0)"
        printf 'Configured Suite standard UDP/53 guard: %s (UCI setting only; runtime enforcement is not inferred)\n' "$(ss_uci_get stealth-suite.firewall.encrypted_dns_block_udp53 0)"
        printf 'Configured Suite DoT TCP/853 guard: %s (UCI setting only; runtime enforcement is not inferred)\n' "$(ss_uci_get stealth-suite.firewall.encrypted_dns_block_dot 0)"
        printf 'Configured Suite DoQ UDP/853 guard: %s (UCI setting only; runtime enforcement is not inferred)\n' "$(ss_uci_get stealth-suite.firewall.encrypted_dns_block_doq 0)"
        printf 'Configured Suite QUIC UDP/443 guard: %s (UCI setting only; runtime enforcement is not inferred; blocks all forwarded QUIC, not just DNS)\n' "$(ss_uci_get stealth-suite.firewall.encrypted_dns_block_quic 0)"
        printf 'Configured Suite router tunnel egress guard: %s (UCI setting only; runtime enforcement is not inferred)\n' "$(ss_uci_get stealth-suite.firewall.vpn_tunnel_egress_enabled 0)"
        printf 'Configured Suite physical-WAN egress guard: %s (UCI setting only; runtime enforcement is not inferred)\n' "$(ss_uci_get stealth-suite.firewall.vpn_wan_egress_enabled 0)"
        printf 'Configured Suite physical-WAN client group: %s (UCI setting only)\n' "$(ss_uci_get stealth-suite.firewall.vpn_wan_egress_client_group '')"
        printf 'Configured Suite physical-WAN egress group: %s (UCI setting only)\n' "$(ss_uci_get stealth-suite.firewall.vpn_wan_egress_wan_group '')"
        printf 'Physical-WAN egress boundary: blocks only selected forwarded clients leaving via devices in the selected physical-WAN group. It does not block same-bridge traffic, router-originated traffic or unlisted alternate uplinks.\n'
        printf 'Configured Suite tunnel egress client group: %s (UCI setting only)\n' "$(ss_uci_get stealth-suite.firewall.vpn_tunnel_egress_client_group '')"
        printf 'Configured Suite tunnel egress device group: %s (UCI setting only)\n' "$(ss_uci_get stealth-suite.firewall.vpn_tunnel_egress_tunnel_group '')"
        printf 'Configured Suite tunnel egress action: %s (UCI setting only)\n' "$(ss_uci_get stealth-suite.firewall.vpn_tunnel_egress_action drop)"
        printf 'Tunnel egress boundary: matches only forwarded clients from the selected ingress group to the selected router-owned tunnel egress group. It does not block VPN applications on clients, VPN traffic routed over physical WAN, router-originated tunnel traffic or same-bridge traffic.\n'
        printf 'Boundary: selected TCP/UDP 53 and TCP/UDP 853 guards only match routed client egress to those ports. They do not block HTTPS-based DoH, arbitrary alternate ports, VPN-carried DNS, DNS addressed to this router, router-originated traffic or same-bridge traffic.\n'
        printf 'No configuration, firewall rule, route, package or service is modified by this command.\n'
}
