#!/bin/sh
# On-demand, read-only Linux/netifd topology discovery.

ss_net_uci_topology() {
        _ssnt_uci=${STEALTH_SUITE_UCI_BIN:-uci}
        if ! ss_has "$_ssnt_uci"; then
                printf 'UCI network topology: unavailable (uci not installed)\n'
                return 0
        fi
        "$_ssnt_uci" -q show network 2>/dev/null | awk -F= '
                function value(line, p, v) {
                        p=index(line,"="); if (!p) return ""
                        v=substr(line,p+1); sub(/^\047/,"",v); sub(/\047$/,"",v); return v
                }
                function safe(v) {
                        if (v ~ /^@[A-Za-z_-]+\[[0-9]+\]$/) return v
                        if (v == "" || v !~ /^[A-Za-z0-9_.:@\/+ , -]+$/) return "-"
                        return v
                }
                {
                        key=$1; if (key !~ /^network\./) next
                        sub(/^network\./,"",key); dot=index(key,".")
                        if (!dot) { section=key; kinds[section]=value($0); next }
                        section=substr(key,1,dot-1); option=substr(key,dot+1)
                        if (option=="proto" || option=="device" || option=="ifname" || option=="name" ||
                            option=="type" || option=="ports" || option=="vid" || option=="vlan" ||
                            option=="metric" || option=="defaultroute") values[section SUBSEP option]=value($0)
                }
                END {
                        print "Logical netifd interfaces (selected non-secret UCI fields)"
                        for (section in kinds) if (kinds[section]=="interface")
                                printf "  logical=%s proto=%s device=%s ifname=%s\n", safe(section),
                                  safe(values[section SUBSEP "proto"]), safe(values[section SUBSEP "device"]),
                                  safe(values[section SUBSEP "ifname"])
                        print "Configured netifd devices, bridges, VLANs and switch VLANs"
                        for (section in kinds) {
                                kind=kinds[section]
                                if (kind=="device" || kind=="bridge-vlan" || kind=="switch" || kind=="switch_vlan")
                                        printf "  section=%s type=%s name=%s device=%s ports=%s parent=%s vid=%s vlan=%s\n",
                                          safe(section), safe(kind), safe(values[section SUBSEP "name"]),
                                          safe(values[section SUBSEP "device"]), safe(values[section SUBSEP "ports"]),
                                          safe(values[section SUBSEP "ifname"]), safe(values[section SUBSEP "vid"]),
                                          safe(values[section SUBSEP "vlan"])
                        }
                }
        '
        return 0
}

ss_net_link_kind() {
        _ssnl_name=$1; _ssnl_path=$2; _ssnl_detail=$3; _ssnl_driver=$4
        _ssnl_type=$(cat "$_ssnl_path/type" 2>/dev/null || printf 'unknown')
        case "$_ssnl_name:$_ssnl_type" in lo:*) printf 'loopback'; return ;; esac
        if [ -d "$_ssnl_path/bridge" ]; then printf 'bridge'; return; fi
        if [ -d "$_ssnl_path/bonding" ]; then printf 'bond'; return; fi
        case "$_ssnl_detail" in
                *' macvlan '*) printf 'macvlan'; return ;;
                *' ipvlan '*) printf 'ipvlan'; return ;;
                *' vlan protocol 802.1ad '*|*' vlan protocol 802.1AD '*) printf '802.1ad-vlan'; return ;;
                *' vlan '*|*' vlan protocol '*|*'vlan id '*) printf '802.1q-vlan'; return ;;
                *' wireguard '*) printf 'wireguard'; return ;;
                *' veth '*) printf 'veth'; return ;;
                *' tun '*) printf 'tun'; return ;;
                *' tap '*) printf 'tap'; return ;;
                *' batadv '*) printf 'batman-adv'; return ;;
                *' vxlan id '*) printf 'vxlan'; return ;;
                *' geneve id '*) printf 'geneve'; return ;;
                *' gretap '*) printf 'gretap'; return ;;
                *' gre '*) printf 'gre-tunnel'; return ;;
                *' ipip '*) printf 'ipip-tunnel'; return ;;
                *' sit '*) printf 'sit-tunnel'; return ;;
                *' erspan '*) printf 'erspan-tunnel'; return ;;
                *' macsec '*) printf 'macsec'; return ;;
                *' vrf table '*) printf 'vrf'; return ;;
        esac
        if [ -d "$_ssnl_path/batman_adv" ] || [ "$_ssnl_name" = bat0 ]; then printf 'batman-adv'; return; fi
        if [ -d "$_ssnl_path/wireless" ] || [ -e "$_ssnl_path/phy80211" ]; then
                if printf '%s' "$_ssnl_detail" | grep -qi 'type mesh point'; then printf 'wireless-mesh'; else printf 'wireless'; fi
                return
        fi
        case "$_ssnl_driver" in
                qmi_wwan|cdc_mbim|cdc_ncm|huawei_cdc_ncm|rndis_host|cdc_ether|option|mhi_net|rmnet)
                        printf 'cellular-modem-netdev'; return ;;
        esac
        _ssnl_devpath=$(readlink "$_ssnl_path/device" 2>/dev/null || :)
        case "$_ssnl_devpath" in
                *usb*|*USB*) if [ "$_ssnl_driver" = unknown ]; then printf 'usb-netdev'; return; fi ;;
        esac
        if [ -r "$_ssnl_path/phys_port_name" ] || [ -r "$_ssnl_path/phys_switch_id" ]; then printf 'dsa-switch-port'; return; fi
        case "$_ssnl_type" in 512) printf 'ppp'; return ;; 772) printf 'loopback'; return ;; esac
        # Detect bridge membership before generic driver classification. A
        # physical NIC enslaved to br-lan otherwise looks like a plain NIC.
        if [ -d "$_ssnl_path/brport" ]; then printf 'bridge-port'; return; fi
        case "$_ssnl_name" in ifb*) printf 'ifb'; return ;; esac
        case "$_ssnl_driver" in
                ''|unknown) ;;
                *)
                        case "$_ssnl_devpath" in *usb*|*USB*) printf 'usb-netdev'; return ;; esac
                        printf 'physical-netdev'; return ;;
        esac
        if [ "$_ssnl_type" = 1 ]; then printf 'ethernet-or-virtual'; return; fi
        printf 'other-netdev'
}
ss_net_parent_from_detail() {
        printf '%s\n' "$1" | sed -n 's/^[0-9][0-9]*: [^:@]*@\([^:]*\):.*/\1/p' | sed -n '1p'
}
ss_net_vlan_id_from_detail() {
        printf '%s\n' "$1" | sed -n 's/.*vlan protocol [^ ]* id \([0-9][0-9]*\).*/\1/p' | sed -n '1p'
}

ss_net_interfaces_sysfs() {
        _ssni_root=${STEALTH_SUITE_SYS_CLASS_NET:-/sys/class/net}
        _ssni_ip=${STEALTH_SUITE_IP_BIN:-ip}
        _ssni_count=0
        if [ ! -d "$_ssni_root" ]; then
                printf 'Linux netdev sysfs inventory: unavailable (%s)\n' "$_ssni_root"
                if ss_has "$_ssni_ip"; then "$_ssni_ip" -d -o link show 2>&1 | sed -n '1,80p'; fi
                return 0
        fi
        printf 'Linux netdev inventory (sysfs + iproute2 detail)\n'
        for _ssni_path in "$_ssni_root"/*; do
                [ -d "$_ssni_path" ] || continue
                _ssni_name=$(basename "$_ssni_path")
                case "$_ssni_name" in ''|*[!A-Za-z0-9_.:-]*) continue ;; esac
                _ssni_count=$((_ssni_count + 1))
                if [ "$_ssni_count" -gt 128 ]; then printf '  inventory capped at 128 Linux netdevs; narrow the scan scope\n'; break; fi
                _ssni_detail=
                if ss_has "$_ssni_ip"; then _ssni_detail=$("$_ssni_ip" -d -o link show dev "$_ssni_name" 2>/dev/null || :); fi
                _ssni_driver=unknown
                if [ -L "$_ssni_path/device/driver" ]; then
                        _ssni_driver=$(readlink "$_ssni_path/device/driver" 2>/dev/null || :)
                        _ssni_driver=$(basename "$_ssni_driver")
                fi
                [ -n "$_ssni_driver" ] || _ssni_driver=unknown
                _ssni_kind=$(ss_net_link_kind "$_ssni_name" "$_ssni_path" "$_ssni_detail" "$_ssni_driver")
                _ssni_ifindex=$(cat "$_ssni_path/ifindex" 2>/dev/null || printf '?')
                _ssni_iflink=$(cat "$_ssni_path/iflink" 2>/dev/null || printf '?')
                _ssni_state=$(cat "$_ssni_path/operstate" 2>/dev/null || printf 'unknown')
                _ssni_carrier=$(cat "$_ssni_path/carrier" 2>/dev/null || printf '?')
                _ssni_mtu=$(cat "$_ssni_path/mtu" 2>/dev/null || printf '?')
                _ssni_mac=$(cat "$_ssni_path/address" 2>/dev/null || printf '?')
                _ssni_master=-
                if [ -L "$_ssni_path/master" ]; then
                        _ssni_master=$(readlink "$_ssni_path/master" 2>/dev/null || :)
                        _ssni_master=$(basename "$_ssni_master")
                fi
                _ssni_parent=$(ss_net_parent_from_detail "$_ssni_detail")
                if [ -z "$_ssni_parent" ] && [ "$_ssni_iflink" != "$_ssni_ifindex" ]; then
                        for _ssni_candidate in "$_ssni_root"/*; do
                                [ -d "$_ssni_candidate" ] || continue
                                [ "$(cat "$_ssni_candidate/ifindex" 2>/dev/null || :)" = "$_ssni_iflink" ] || continue
                                _ssni_parent=$(basename "$_ssni_candidate"); break
                        done
                fi
                [ -n "$_ssni_parent" ] || _ssni_parent=-
                _ssni_vlan=$(ss_net_vlan_id_from_detail "$_ssni_detail")
                [ -n "$_ssni_vlan" ] || _ssni_vlan=-
                _ssni_phys_port=$(cat "$_ssni_path/phys_port_name" 2>/dev/null || printf '-')
                _ssni_switch=$(cat "$_ssni_path/phys_switch_id" 2>/dev/null || printf '-')
                _ssni_ports=-
                if [ -d "$_ssni_path/brif" ]; then
                        _ssni_ports=$(for _ssni_port in "$_ssni_path"/brif/*; do
                                [ -e "$_ssni_port" ] || continue
                                printf '%s ' "$(basename "$_ssni_port")"
                        done)
                        _ssni_ports=${_ssni_ports% }
                        [ -n "$_ssni_ports" ] || _ssni_ports=-
                fi
                _ssni_wifi_type=-
                if [ "$_ssni_kind" = wireless ] || [ "$_ssni_kind" = wireless-mesh ]; then
                        _ssni_iw=${STEALTH_SUITE_IW_BIN:-iw}
                        if ss_has "$_ssni_iw"; then
                                _ssni_wifi_type=$("$_ssni_iw" dev "$_ssni_name" info 2>/dev/null | sed -n 's/^[[:space:]]*type[[:space:]]\+//p' | sed -n '1p')
                                [ -n "$_ssni_wifi_type" ] || _ssni_wifi_type=unknown
                                case "$_ssni_wifi_type" in mesh*) _ssni_kind=wireless-mesh ;; esac
                        fi
                fi
                printf '  name=%s kind=%s state=%s carrier=%s ifindex=%s iflink=%s parent=%s master=%s vlan_id=%s driver=%s phys_port=%s switch_id=%s bridge_ports=%s wifi_type=%s mtu=%s mac=%s\n' \
                        "$_ssni_name" "$_ssni_kind" "$_ssni_state" "$_ssni_carrier" \
                        "$_ssni_ifindex" "$_ssni_iflink" "$_ssni_parent" "$_ssni_master" \
                        "$_ssni_vlan" "$_ssni_driver" "$_ssni_phys_port" "$_ssni_switch" \
                        "$_ssni_ports" "$_ssni_wifi_type" "$_ssni_mtu" "$_ssni_mac"
        done
        [ "$_ssni_count" -gt 0 ] || printf '  no Linux netdevs were enumerated\n'
}


# Enumerate USB hardware identities and modem-control tty/usbmisc nodes without
# reading serial, IMEI, SIM, or other device-unique subscriber identifiers.
# The scan is bounded and only reads sysfs metadata.
ss_net_usb_modems() {
        _ssnu_root=${STEALTH_SUITE_SYS_BUS_USB:-/sys/bus/usb/devices}
        _ssnu_usbmisc=${STEALTH_SUITE_SYS_CLASS_USBMISC:-/sys/class/usbmisc}
        _ssnu_tty=${STEALTH_SUITE_SYS_CLASS_TTY:-/sys/class/tty}
        _ssnu_count=0
        printf 'USB device/modem discovery (read-only; serial/IMEI/SIM data is not read)\n'
        if [ -d "$_ssnu_root" ]; then
                for _ssnu_path in "$_ssnu_root"/*; do
                        [ -r "$_ssnu_path/idVendor" ] && [ -r "$_ssnu_path/idProduct" ] || continue
                        _ssnu_count=$((_ssnu_count + 1))
                        if [ "$_ssnu_count" -gt 64 ]; then
                                printf '  USB inventory capped at 64 devices\n'
                                break
                        fi
                        _ssnu_name=$(basename "$_ssnu_path")
                        _ssnu_vendor=$(cat "$_ssnu_path/idVendor" 2>/dev/null || :)
                        _ssnu_product=$(cat "$_ssnu_path/idProduct" 2>/dev/null || :)
                        case "$_ssnu_vendor:$_ssnu_product" in
                                [0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f]:[0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f]) ;;
                                *) continue ;;
                        esac
                        _ssnu_manufacturer=$(cat "$_ssnu_path/manufacturer" 2>/dev/null | tr -cd '[:alnum:] ._+-' | cut -c1-48)
                        _ssnu_product_name=$(cat "$_ssnu_path/product" 2>/dev/null | tr -cd '[:alnum:] ._+-' | cut -c1-64)
                        _ssnu_drivers=
                        for _ssnu_iface in "$_ssnu_path":*; do
                                [ -L "$_ssnu_iface/driver" ] || continue
                                _ssnu_driver=$(readlink "$_ssnu_iface/driver" 2>/dev/null || :)
                                _ssnu_driver=$(basename "$_ssnu_driver")
                                case " $_ssnu_drivers " in *" $_ssnu_driver "*) continue ;; esac
                                if [ -n "$_ssnu_drivers" ]; then _ssnu_drivers="$_ssnu_drivers,$_ssnu_driver"; else _ssnu_drivers=$_ssnu_driver; fi
                        done
                        [ -n "$_ssnu_manufacturer" ] || _ssnu_manufacturer=-
                        [ -n "$_ssnu_product_name" ] || _ssnu_product_name=-
                        [ -n "$_ssnu_drivers" ] || _ssnu_drivers=unknown
                        printf '  usb-device=%s vendor=%s product=%s manufacturer=%s product_name=%s drivers=%s\n' \
                                "$_ssnu_name" "$_ssnu_vendor" "$_ssnu_product" \
                                "$_ssnu_manufacturer" "$_ssnu_product_name" "$_ssnu_drivers"
                done
        else
                printf '  USB sysfs device tree unavailable (%s)\n' "$_ssnu_root"
        fi
        _ssnu_nodes=0
        for _ssnu_node in "$_ssnu_usbmisc"/cdc-wdm* "$_ssnu_tty"/ttyUSB* "$_ssnu_tty"/ttyACM*; do
                [ -e "$_ssnu_node" ] || continue
                _ssnu_nodes=$((_ssnu_nodes + 1))
                [ "$_ssnu_nodes" -le 64 ] || { printf '  modem node list capped at 64\n'; break; }
                _ssnu_name=$(basename "$_ssnu_node")
                _ssnu_device=$(readlink "$_ssnu_node/device" 2>/dev/null || printf 'unknown')
                _ssnu_driver=unknown
                if [ -L "$_ssnu_node/device/driver" ]; then
                        _ssnu_driver=$(readlink "$_ssnu_node/device/driver" 2>/dev/null || :)
                        _ssnu_driver=$(basename "$_ssnu_driver")
                fi
                printf '  modem-node=%s device_path=%s driver=%s\n' "$_ssnu_name" "$_ssnu_device" "$_ssnu_driver"
        done
        [ "$_ssnu_nodes" -gt 0 ] || printf '  no cdc-wdm/ttyUSB/ttyACM modem nodes detected\n'
}

ss_net_default_routes() {
        _ssnr_ip=${STEALTH_SUITE_IP_BIN:-ip}
        printf 'Active IPv4/IPv6 default-route evidence (current kernel routing state)\n'
        if ss_has "$_ssnr_ip"; then
                printf '  IPv4 main table:\n'
                "$_ssnr_ip" -4 route show default 2>/dev/null | sed -n '1,20p' | sed 's/^/    /'
                printf '  IPv6 main table:\n'
                "$_ssnr_ip" -6 route show default 2>/dev/null | sed -n '1,20p' | sed 's/^/    /'
                printf '  All-table IPv4 defaults (policy routing/multi-WAN evidence):\n'
                "$_ssnr_ip" -4 route show table all default 2>/dev/null | sed -n '1,40p' | sed 's/^/    /'
                printf '  All-table IPv6 defaults (policy routing/multi-WAN evidence):\n'
                "$_ssnr_ip" -6 route show table all default 2>/dev/null | sed -n '1,40p' | sed 's/^/    /'
                printf '  IPv4 policy rules:\n'
                "$_ssnr_ip" -4 rule show 2>/dev/null | sed -n '1,40p' | sed 's/^/    /'
                printf '  IPv6 policy rules:\n'
                "$_ssnr_ip" -6 rule show 2>/dev/null | sed -n '1,40p' | sed 's/^/    /'
        else printf '  unavailable (iproute2 missing)\n'; fi
}

# Report the live bridge forwarding controls which determine whether
# same-bridge traffic can be isolated. This path is strictly read-only.
ss_net_bridge_l2_state() {
        _ssbp_root=${STEALTH_SUITE_SYS_CLASS_NET:-/sys/class/net}
        _ssbp_proc=${STEALTH_SUITE_PROC_SYS_ROOT:-/proc/sys}
        _ssbp_nft=${STEALTH_SUITE_NFT_BIN:-nft}
        _ssbp_bridges=0
        _ssbp_ports=0
        printf 'Layer-2 bridge forwarding controls (read-only; no switch or bridge settings are changed)\n'
        if [ -d "$_ssbp_root" ]; then
                for _ssbp_path in "$_ssbp_root"/*; do
                        [ -d "$_ssbp_path/bridge" ] || continue
                        _ssbp_bridges=$((_ssbp_bridges + 1))
                        if [ "$_ssbp_bridges" -gt 32 ]; then
                                printf '  bridge inventory capped at 32 devices\n'
                                break
                        fi
                        _ssbp_name=$(basename "$_ssbp_path")
                        case "$_ssbp_name" in ''|*[!A-Za-z0-9_.:-]*) continue ;; esac
                        _ssbp_value=
                        for _ssbp_key in vlan_filtering vlan_default_pvid stp_state multicast_snooping multicast_querier mcast_vlan_snooping; do
                                if [ -r "$_ssbp_path/bridge/$_ssbp_key" ]; then
                                        _ssbp_value=$(cat "$_ssbp_path/bridge/$_ssbp_key" 2>/dev/null || :)
                                        case "$_ssbp_value" in ''|*[!0-9]*) _ssbp_value=unknown ;; esac
                                else
                                        _ssbp_value=unknown
                                fi
                                case "$_ssbp_key" in
                                        vlan_filtering) _ssbp_vlan_filtering=$_ssbp_value ;;
                                        vlan_default_pvid) _ssbp_vlan_pvid=$_ssbp_value ;;
                                        stp_state) _ssbp_stp=$_ssbp_value ;;
                                        multicast_snooping) _ssbp_snooping=$_ssbp_value ;;
                                        multicast_querier) _ssbp_querier=$_ssbp_value ;;
                                        mcast_vlan_snooping) _ssbp_vlan_snooping=$_ssbp_value ;;
                                esac
                        done
                        printf '  bridge=%s vlan_filtering=%s default_pvid=%s stp_state=%s multicast_snooping=%s multicast_querier=%s mcast_vlan_snooping=%s\n' \
                                "$_ssbp_name" "$_ssbp_vlan_filtering" "$_ssbp_vlan_pvid" "$_ssbp_stp" \
                                "$_ssbp_snooping" "$_ssbp_querier" "$_ssbp_vlan_snooping"
                        if [ -d "$_ssbp_path/brif" ]; then
                                for _ssbp_port_path in "$_ssbp_path"/brif/*; do
                                        [ -e "$_ssbp_port_path" ] || continue
                                        _ssbp_ports=$((_ssbp_ports + 1))
                                        if [ "$_ssbp_ports" -gt 64 ]; then
                                                printf '  bridge-port inventory capped at 64 ports\n'
                                                break
                                        fi
                                        _ssbp_port=$(basename "$_ssbp_port_path")
                                        case "$_ssbp_port" in ''|*[!A-Za-z0-9_.:-]*) continue ;; esac
                                        _ssbp_port_state_path=$_ssbp_port_path
                                        [ -d "$_ssbp_port_path/brport" ] && _ssbp_port_state_path="$_ssbp_port_path/brport"
                                        _ssbp_fields=
                                        for _ssbp_flag in hairpin_mode isolated learning unicast_flood multicast_flood bcast_flood neigh_suppress vlan_tunnel guard root_block; do
                                                [ -r "$_ssbp_port_state_path/$_ssbp_flag" ] || continue
                                                _ssbp_flag_value=$(cat "$_ssbp_port_state_path/$_ssbp_flag" 2>/dev/null || :)
                                                case "$_ssbp_flag_value" in ''|*[!0-9]*) _ssbp_flag_value=unknown ;; esac
                                                case "$_ssbp_flag" in
                                                        hairpin_mode) _ssbp_flag_name=hairpin ;;
                                                        unicast_flood) _ssbp_flag_name=unicast_flood ;;
                                                        multicast_flood) _ssbp_flag_name=multicast_flood ;;
                                                        bcast_flood) _ssbp_flag_name=broadcast_flood ;;
                                                        neigh_suppress) _ssbp_flag_name=neigh_suppress ;;
                                                        vlan_tunnel) _ssbp_flag_name=vlan_tunnel ;;
                                                        root_block) _ssbp_flag_name=root_block ;;
                                                        *) _ssbp_flag_name=$_ssbp_flag ;;
                                                esac
                                                _ssbp_fields="$_ssbp_fields $_ssbp_flag_name=$_ssbp_flag_value"
                                        done
                                        printf '    bridge-port=%s%s\n' "$_ssbp_port" "$_ssbp_fields"
                                done
                        fi
                done
                [ "$_ssbp_bridges" -gt 0 ] || printf '  no bridge devices exposed through sysfs\n'
        else
                printf '  bridge sysfs inventory unavailable (%s)\n' "$_ssbp_root"
        fi

        printf 'Bridge-netfilter sysctls (read-only; values do not prove every bridged packet traverses inet rules)\n'
        for _ssbp_sysctl in bridge-nf-call-iptables bridge-nf-call-ip6tables bridge-nf-call-arptables; do
                _ssbp_file="$_ssbp_proc/net/bridge/$_ssbp_sysctl"
                if [ -r "$_ssbp_file" ]; then
                        _ssbp_val=$(cat "$_ssbp_file" 2>/dev/null || :)
                        case "$_ssbp_val" in 0|1) ;; *) _ssbp_val=unknown ;; esac
                        printf '  %s=%s\n' "$_ssbp_sysctl" "$_ssbp_val"
                else
                        printf '  %s=unavailable\n' "$_ssbp_sysctl"
                fi
        done

        printf 'Existing nftables bridge-family tables and base-chain hooks (read-only; bounded scan)\n'
        if ! ss_has "$_ssbp_nft"; then
                printf '  nft command unavailable\n'
        elif "$_ssbp_nft" list tables >/dev/null 2>&1; then
                # Retain at most 32 table names in shell memory; awk scans at most
                # 512 lines so a large third-party ruleset cannot exhaust RAM.
                _ssbp_bridge_inventory=$("$_ssbp_nft" list tables 2>/dev/null | awk '
                        NR > 512 { scan_capped = 1; exit }
                        $1 == "table" && $2 == "bridge" && $3 ~ /^[A-Za-z0-9_.-]+$/ {
                                count++
                                if (count <= 32) print $3
                        }
                        END { printf "__META__ %d %d\n", count + 0, scan_capped + 0 }
                ')
                _ssbp_bridge_meta=$(printf '%s\n' "$_ssbp_bridge_inventory" | awk '$1 == "__META__" { print $2, $3; exit }')
                _ssbp_bridge_count=$(printf '%s\n' "$_ssbp_bridge_meta" | awk '{ print $1 }')
                _ssbp_bridge_scan_capped=$(printf '%s\n' "$_ssbp_bridge_meta" | awk '{ print $2 }')
                _ssbp_bridge_tables=$(printf '%s\n' "$_ssbp_bridge_inventory" | awk '$1 != "__META__"')
                [ -n "$_ssbp_bridge_count" ] || _ssbp_bridge_count=0
                [ -n "$_ssbp_bridge_scan_capped" ] || _ssbp_bridge_scan_capped=0
                printf '  bridge-family table count=%s' "$_ssbp_bridge_count"
                [ "$_ssbp_bridge_count" -le 32 ] || printf ' (first 32 shown)'
                [ "$_ssbp_bridge_scan_capped" = 0 ] || printf ' (scan capped at 512 lines; count is a lower bound)'
                printf '\n'
                if [ -n "$_ssbp_bridge_tables" ]; then
                        while IFS= read -r _ssbp_table; do
                                case "$_ssbp_table" in ''|*[!A-Za-z0-9_.-]*) continue ;; esac
                                printf '  table=%s\n' "$_ssbp_table"
                                if "$_ssbp_nft" list table bridge "$_ssbp_table" >/dev/null 2>&1; then
                                        # Parse table details as a stream; do not capture a
                                        # potentially large foreign ruleset in a shell variable.
                                        "$_ssbp_nft" list table bridge "$_ssbp_table" 2>/dev/null | awk -v table="$_ssbp_table" '
                                                NR > 512 { scan_capped = 1; exit }
                                                /^[[:space:]]*chain[[:space:]]+[A-Za-z0-9_.-]+[[:space:]]*\{/ {
                                                        chain = $2
                                                        next
                                                }
                                                /^[[:space:]]*}/ { chain = ""; next }
                                                chain != "" {
                                                        typev = hook = priority = policy = device = ""
                                                        for (i = 1; i <= NF; i++) {
                                                                if ($i == "type") typev = $(i+1)
                                                                if ($i == "hook") hook = $(i+1)
                                                                if ($i == "priority") priority = $(i+1)
                                                                if ($i == "policy") policy = $(i+1)
                                                                if ($i == "device") device = $(i+1)
                                                        }
                                                        sub(/;$/, "", priority)
                                                        sub(/;$/, "", policy)
                                                        gsub(/"/, "", device)
                                                        if (hook != "") {
                                                                count++
                                                                if (count <= 32)
                                                                        printf "    table=%s chain=%s type=%s hook=%s priority=%s policy=%s device=%s\n",
                                                                                table, chain, typev, hook, priority, policy, (device == "" ? "none" : device)
                                                        }
                                                }
                                                END {
                                                        printf "    base-chain count=%d", count + 0
                                                        if (count > 32) printf " (first 32 shown)"
                                                        if (scan_capped) printf " (scan capped at 512 lines)"
                                                        printf "\n"
                                                }
                                        '
                                else
                                        printf '    base-chain inventory unavailable\n'
                                fi
                        done <<EOF_BRIDGE_TABLES
$_ssbp_bridge_tables
EOF_BRIDGE_TABLES
                fi
        else
                printf '  nftables table inventory unavailable\n'
        fi
}

# Parse stable swconfig VLAN/port fields. Full "show" output can contain
# hundreds of MIB/ARL lines before its VLAN table; a short head() sample hides it.
# This parser omits MAC/ARL/counter data and bounds retained inventory.
ss_net_swconfig_detail() {
        _ssnsd_switch=$1
        _ssnsd_bin=\${STEALTH_SUITE_SWCONFIG_BIN:-swconfig}
        printf '  swconfig detail: %s (read-only, normalized)\n' "$_ssnsd_switch"
        "$_ssnsd_bin" dev "$_ssnsd_switch" show 2>&1 | awk -v switch_name="$_ssnsd_switch" '
                function remember_port(p) {
                        if (!(p in port_seen)) {
                                if (port_count >= 32) { capped = 1; return }
                                port_seen[p] = 1
                                port_order[++port_count] = p
                        }
                }
                function remember_vlan(v) {
                        if (!(v in vlan_seen)) {
                                if (vlan_count >= 64) { capped = 1; return }
                                vlan_seen[v] = 1
                                vlan_order[++vlan_count] = v
                        }
                }
                NR > 4096 { capped = 1; exit }
                /^Global attributes:/ { section = "global"; current_port = current_vlan = ""; next }
                /^Port [0-9]+:/ {
                        current_port = $2
                        sub(/:$/, "", current_port)
                        current_vlan = ""
                        if (current_port ~ /^[0-9]+$/ && current_port + 0 <= 31) {
                                section = "port"
                                remember_port(current_port)
                        } else section = ""
                        next
                }
                /^VLAN [0-9]+:/ {
                        current_vlan = $2
                        sub(/:$/, "", current_vlan)
                        current_port = ""
                        if (current_vlan ~ /^[0-9]+$/ && current_vlan + 0 <= 4095) {
                                section = "vlan"
                                remember_vlan(current_vlan)
                        } else section = ""
                        next
                }
                section == "global" && $1 == "enable_vlan:" && $2 ~ /^[01]$/ {
                        vlan_enabled = $2
                        next
                }
                section == "port" && $1 == "pvid:" && $2 ~ /^[0-9]+$/ && $2 + 0 <= 4095 {
                        port_pvid[current_port] = $2
                        next
                }
                section == "port" && $1 == "link:" {
                        state = speed = duplex = ""
                        for (i = 1; i <= NF; i++) {
                                if ($i ~ /^link:(up|down)$/) {
                                        state = $i
                                        sub(/^link:/, "", state)
                                } else if ($i ~ /^speed:/) {
                                        speed = $i
                                        sub(/^speed:/, "", speed)
                                } else if ($i == "full-duplex" || $i == "half-duplex") {
                                        duplex = $i
                                }
                        }
                        if (state != "") port_link[current_port] = state
                        if (speed ~ /^[A-Za-z0-9_.-]+$/) port_speed[current_port] = speed
                        if (duplex != "") port_duplex[current_port] = duplex
                        next
                }
                section == "vlan" && $1 == "vid:" && $2 ~ /^[0-9]+$/ && $2 + 0 <= 4095 {
                        vlan_vid[current_vlan] = $2
                        next
                }
                section == "vlan" && $1 == "ports:" {
                        members = ""
                        valid = 1
                        for (i = 2; i <= NF; i++) {
                                token = $i
                                gsub(/[,;]/, "", token)
                                if (token !~ /^[0-9]+t?$/) { valid = 0; break }
                                members = members (members == "" ? "" : ",") token
                        }
                        if (valid && members != "") vlan_ports[current_vlan] = members
                        next
                }
                END {
                        if (vlan_enabled == "") {
                                print "    structured switch VLAN details unavailable (unrecognized or incomplete swconfig output)"
                        } else {
                                printf "    switch-global enable_vlan=%s\n", vlan_enabled
                                for (i = 1; i <= port_count; i++) {
                                        p = port_order[i]
                                        printf "    switch-port=%s pvid=%s link=%s speed=%s duplex=%s\n",
                                                p,
                                                (port_pvid[p] == "" ? "unknown" : port_pvid[p]),
                                                (port_link[p] == "" ? "unknown" : port_link[p]),
                                                (port_speed[p] == "" ? "unknown" : port_speed[p]),
                                                (port_duplex[p] == "" ? "unknown" : port_duplex[p])
                                }
                                for (i = 1; i <= vlan_count; i++) {
                                        v = vlan_order[i]
                                        printf "    switch-vlan=%s vid=%s ports=%s\n",
                                                v,
                                                (vlan_vid[v] == "" ? v : vlan_vid[v]),
                                                (vlan_ports[v] == "" ? "unknown" : vlan_ports[v])
                                }
                                printf "    swconfig counts: ports=%d vlans=%d\n", port_count, vlan_count
                        }
                        if (capped) print "    swconfig scan/display capped (32 ports, 64 VLANs, 4096 input lines)"
                }
        '
}

ss_net_topology_tools() {
        _ssnt_bridge=${STEALTH_SUITE_BRIDGE_BIN:-bridge}
        _ssnt_swconfig=${STEALTH_SUITE_SWCONFIG_BIN:-swconfig}
        _ssnt_batctl=${STEALTH_SUITE_BATCTL_BIN:-batctl}
        _ssnt_iw=${STEALTH_SUITE_IW_BIN:-iw}
        _ssnt_iwinfo=${STEALTH_SUITE_IWINFO_BIN:-iwinfo}
        printf 'Bridge port forwarding and STP state (read-only)\\n'
        if ! ss_has "$_ssnt_bridge"; then
                printf '  bridge utility unavailable\\n'
        elif "$_ssnt_bridge" -d link show >/dev/null 2>&1; then
                "$_ssnt_bridge" -d link show 2>&1 | sed -n '1,128p'
        elif "$_ssnt_bridge" link show >/dev/null 2>&1; then
                printf '  detailed bridge link output unsupported; showing standard port state\\n'
                "$_ssnt_bridge" link show 2>&1 | sed -n '1,128p'
        else
                printf '  bridge port state unavailable (bridge link show failed)\\n'
        fi
        printf 'Bridge VLAN membership (read-only)\n'
        if ss_has "$_ssnt_bridge"; then "$_ssnt_bridge" vlan show 2>&1 | sed -n '1,100p'; else printf '  bridge utility unavailable; bridge ports are shown from sysfs\n'; fi
        printf 'Bridge multicast database (IPv4 IGMP / IPv6 MLD; read-only)\n'
        if ! ss_has "$_ssnt_bridge"; then
                printf '  bridge utility unavailable; multicast database cannot be inspected\n'
        elif "$_ssnt_bridge" mdb show >/dev/null 2>&1; then
                "$_ssnt_bridge" mdb show 2>/dev/null | awk '
                        NR > 512 { truncated = 1; exit }
                        $1 == "dev" && $2 ~ /^[A-Za-z0-9_.:-]+$/ && $3 == "port" &&
                        $4 ~ /^[A-Za-z0-9_.:-]+$/ && $5 == "grp" &&
                        $6 ~ /^[A-Fa-f0-9:.]+$/ {
                                vid = state = ""
                                for (i = 7; i <= NF; i++) {
                                        if ($i == "vid" && i < NF && $(i+1) ~ /^[0-9]+$/) vid = $(i+1)
                                        if ($i == "temp" || $i == "permanent" || $i == "router") state = $i
                                }
                                printf "  bridge-mdb dev=%s port=%s group=%s state=%s vid=%s\n",
                                        $2, $4, $6, (state == "" ? "unspecified" : state),
                                        (vid == "" ? "default" : vid)
                                count++
                                if (count >= 128) { truncated = 1; exit }
                        }
                        END {
                                printf "  bridge-mdb entries=%d", count + 0
                                if (truncated) printf " (scan/display capped)"
                                printf "\n"
                        }
                '
        else
                printf '  bridge multicast database unavailable (bridge mdb show unsupported or failed)\n'
        fi
        printf 'Switch/DSA discovery\n'
        if ss_has "$_ssnt_swconfig"; then
                _ssnt_switch_list=$("$_ssnt_swconfig" list 2>&1 || :)
                printf '%s\n' "$_ssnt_switch_list" | sed -n '1,30p'
                printf '%s\n' "$_ssnt_switch_list" | awk '
                        /^Found:/ && $2 ~ /^[A-Za-z0-9_.:-]+$/ { print $2 }
                ' | while IFS= read -r _ssnt_switch; do
                        [ -n "$_ssnt_switch" ] || continue
                        ss_net_swconfig_detail "$_ssnt_switch"
                done
        else
                printf '  swconfig unavailable (DSA devices are inspected through sysfs/iproute2)\n'
        fi
        printf 'Wireless interfaces and modes\n'
        if ss_has "$_ssnt_iw"; then "$_ssnt_iw" dev 2>&1 | sed -n '1,100p'; elif ss_has "$_ssnt_iwinfo"; then printf '  iwinfo installed; per-interface status is available\n'; else printf '  wireless telemetry unavailable (iw/iwinfo absent)\n'; fi
        printf 'Batman-adv mesh interfaces\n'
        if ss_has "$_ssnt_batctl"; then "$_ssnt_batctl" if 2>&1 | sed -n '1,60p'; else printf '  batctl unavailable; sysfs batman_adv devices are still classified when present\n'; fi
}

ss_netifd_dump() {
        _ssnd_ubus=${STEALTH_SUITE_UBUS_BIN:-ubus}
        printf 'Live netifd logical interface status\n'
        if ss_has "$_ssnd_ubus"; then
                _ssnd_dump=$("$_ssnd_ubus" call network.interface dump 2>/dev/null || :)
                if [ -n "$_ssnd_dump" ]; then printf '%s\n' "$_ssnd_dump" | cut -c 1-6000; else printf '  netifd dump unavailable (daemon may be stopped)\n'; fi
        else printf '  ubus unavailable; UCI topology and sysfs remain available\n'; fi
}

ss_net_discover() {
        printf 'Stealth Suite network discovery (on-demand, read-only)\n'
        printf 'No network, switch, firewall, DNS or routing configuration is changed by discovery.\n\n'
        ss_netifd_dump
        printf '\n'; ss_net_uci_topology
        printf '\n'; ss_net_interfaces_sysfs
        printf '\n'; ss_net_bridge_l2_state
        printf '\n'; ss_net_usb_modems
        printf '\n'; ss_net_default_routes
        printf '\n'; ss_net_topology_tools
        printf '\nClassification coverage: physical/USB netdevs, DSA switch ports, bridges and bridge ports,\n'
        printf '802.1Q VLAN devices and bridge VLAN membership, macvlan/ipvlan, PPP, bonds, veth/tun/tap,\n'
        printf 'wireless AP/client/mesh, batman-adv, WireGuard, and modem-related QMI/MBIM/NCM/RNDIS links.\n'
        printf 'Classification depends on installed tools and kernel/driver telemetry; unknown items remain unknown.\n'
        printf 'Refresh by reopening this page or running: stealth-suite interfaces\n'
}

ss_wan_discover() {
        printf 'WAN discovery (on-demand candidates; no automatic configuration or policy apply)\n'
        printf 'Current active IPv4/IPv6 defaults are strongest evidence; protocol/name matches are suggestions.\n\n'
        ss_net_default_routes
        printf '\nConfigured logical uplink candidates (selected non-secret UCI fields)\n'
        _sswd_uci=${STEALTH_SUITE_UCI_BIN:-uci}
        if ss_has "$_sswd_uci"; then
                "$_sswd_uci" -q show network 2>/dev/null | awk -F= '
                        function value(line, p, v) {
                                p=index(line,"="); if (!p) return ""
                                v=substr(line,p+1); sub(/^\047/,"",v); sub(/\047$/,"",v); return v
                        }
                        function safe(v) { if (v=="" || v !~ /^[A-Za-z0-9_.:@\/,+ -]+$/) return "-"; return v }
                        {
                                key=$1; if (key !~ /^network\./) next
                                sub(/^network\./,"",key); dot=index(key,".")
                                if (!dot) { kinds[key]=value($0); next }
                                section=substr(key,1,dot-1); option=substr(key,dot+1)
                                if (option=="proto" || option=="device" || option=="ifname" || option=="metric" || option=="defaultroute")
                                        values[section SUBSEP option]=value($0)
                        }
                        END {
                                count=0
                                for (section in kinds) {
                                        if (kinds[section]!="interface") continue
                                        proto=values[section SUBSEP "proto"]; name=section
                                        device=values[section SUBSEP "device"]; ifname=values[section SUBSEP "ifname"]
                                        gsub(/[^A-Za-z0-9_-]/,"",name)
                                        if (proto ~ /^(pppoe|qmi|mbim|ncm|3g|wwan)$/ ||
                                            name ~ /(^|_)(wan|uplink|lte|wwan|cell|modem)/ ||
                                            name ~ /^(wan|wan[0-9]+|wwan[0-9]+)$/ ||
                                            device ~ /(^|\/)(wwan|usb|rmnet|cdc|enx)/ ||
                                            ifname ~ /(^|\/)(wwan|usb|rmnet|cdc|enx)/) {
                                                printf "  logical=%s proto=%s device=%s ifname=%s metric=%s defaultroute=%s\n",
                                                  safe(section),safe(proto),safe(device),safe(ifname),
                                                  safe(values[section SUBSEP "metric"]),safe(values[section SUBSEP "defaultroute"])
                                                count++
                                        }
                                }
                                if (!count) print "  no logical uplink candidates found by UCI protocol/name heuristics"
                        }
                '
        else printf '  UCI unavailable; use the active route and netdev inventory above\n'; fi
        printf '\nExisting external WAN-manager configuration (read-only)\n'
        if ss_has "$_sswd_uci"; then
                for _sswd_pkg in mwan3 mwan4 pbr; do
                        if "$_sswd_uci" -q show "$_sswd_pkg" 2>/dev/null | awk -F= '$2=="interface" {found=1} END {exit !found}'; then
                                printf '  %s: configured interface sections present\n' "$_sswd_pkg"
                        else printf '  %s: no configured interface sections detected\n' "$_sswd_pkg"; fi
                done
        fi
        printf '\nCandidate selection is advisory. Confirm link role, gateway, metering and return path before enabling balancing/failover.\n'
}
