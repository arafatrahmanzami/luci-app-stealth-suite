#!/bin/sh
# On-demand, read-only Linux/netifd topology discovery.

ss_net_uci_topology() {
        _ssnt_uci=${STEALTH_SUITE_UCI_BIN:-uci}
        if ! ss_has "$_ssnt_uci"; then
                printf 'UCI network topology: unavailable (uci not installed)\n'
                return 0
        fi
        "$_ssnt_uci" -q show network 2>/dev/null | awk -F= '
                function value(line, p, v, rest, token, end_quote, out, quote) {
                        p=index(line,"="); if (!p) return ""
                        v=substr(line,p+1)
                        quote=sprintf("%c",39)
                        if (substr(v,1,1) != quote) return v
                        rest=v; out=""
                        while (length(rest) > 0) {
                                sub(/^[[:space:]]+/, "", rest)
                                if (rest == "") break
                                if (substr(rest,1,1) != quote) return ""
                                rest=substr(rest,2)
                                end_quote=index(rest,quote)
                                if (!end_quote) return ""
                                token=substr(rest,1,end_quote-1)
                                if (token == "") return ""
                                out=out (out == "" ? "" : " ") token
                                rest=substr(rest,end_quote+1)
                        }
                        return out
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
                            option=="metric" || option=="defaultroute" || option=="stp" ||
                            option=="igmp_snooping" || option=="multicast_querier" ||
                            option=="vlan_filtering" || option=="snoop_igmp_version" ||
                            option=="snoop_mld_version" || option=="mcast_snooping" ||
                            option=="mcast_querier") values[section SUBSEP option]=value($0)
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
                                        printf "  section=%s type=%s name=%s device=%s ports=%s parent=%s vid=%s vlan=%s stp=%s igmp_snooping=%s multicast_querier=%s vlan_filtering=%s snoop_igmp_version=%s snoop_mld_version=%s mcast_snooping=%s mcast_querier=%s\n",
                                          safe(section), safe(kind), safe(values[section SUBSEP "name"]),
                                          safe(values[section SUBSEP "device"]), safe(values[section SUBSEP "ports"]),
                                          safe(values[section SUBSEP "ifname"]), safe(values[section SUBSEP "vid"]),
                                          safe(values[section SUBSEP "vlan"]), safe(values[section SUBSEP "stp"]),
                                          safe(values[section SUBSEP "igmp_snooping"]), safe(values[section SUBSEP "multicast_querier"]),
                                          safe(values[section SUBSEP "vlan_filtering"]), safe(values[section SUBSEP "snoop_igmp_version"]),
                                          safe(values[section SUBSEP "snoop_mld_version"]), safe(values[section SUBSEP "mcast_snooping"]),
                                          safe(values[section SUBSEP "mcast_querier"])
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
        _ssnpd_parent=$(printf '%s\n' "$1" | sed -n 's/^[0-9][0-9]*: [^:@]*@\([^:]*\):.*/\1/p' | sed -n '1p')
        # iproute2 prints "@ifN" when it only knows the peer/lower ifindex,
        # not an interface name. Never publish that placeholder as a parent.
        case "$_ssnpd_parent" in if[0-9]*) return 0 ;; esac
        printf '%s\n' "$_ssnpd_parent"
}

ss_net_parent_from_sysfs() {
        _ssnps_root=$1 _ssnps_name=$2 _ssnps_path=$3 _ssnps_kind=$4
        # Only these link types expose iflink as a lower-device relationship;
        # for veth/tunnels and physical devices it may identify a peer or other
        # kernel link target, so do not call that a parent.
        case "$_ssnps_kind" in macvlan|ipvlan|802.1q-vlan|802.1ad-vlan) : ;; *) return 0 ;; esac
        _ssnps_ifindex=$(cat "$_ssnps_path/ifindex" 2>/dev/null || :)
        _ssnps_iflink=$(cat "$_ssnps_path/iflink" 2>/dev/null || :)
        case "$_ssnps_ifindex" in ''|*[!0-9]*) return 0 ;; esac
        case "$_ssnps_iflink" in ''|*[!0-9]*) return 0 ;; esac
        [ "$_ssnps_ifindex" != "$_ssnps_iflink" ] || return 0
        _ssnps_matches=0 _ssnps_parent=
        for _ssnps_candidate in "$_ssnps_root"/*; do
                [ -d "$_ssnps_candidate" ] || continue
                _ssnps_candidate_name=$(basename "$_ssnps_candidate")
                [ "$_ssnps_candidate_name" != "$_ssnps_name" ] || continue
                case "$_ssnps_candidate_name" in ''|*[!A-Za-z0-9_.:-]*) continue ;; esac
                _ssnps_candidate_index=$(cat "$_ssnps_candidate/ifindex" 2>/dev/null || :)
                [ "$_ssnps_candidate_index" = "$_ssnps_iflink" ] || continue
                _ssnps_matches=$((_ssnps_matches + 1))
                _ssnps_parent=$_ssnps_candidate_name
        done
        case "$_ssnps_matches" in
                1) printf '%s\n' "$_ssnps_parent" ;;
                0) : ;;
                *) printf 'ambiguous\n' ;;
        esac
}

# BusyBox ip on some supported firmware builds lacks "ip -d -o link".
# Use explicit netifd device types only as a classification fallback; sysfs
# ifindex/iflink must still resolve a unique, live lower-device parent.
ss_net_uci_device_kind() {
        _ssnuk_name=$1 _ssnuk_config=$2
        [ -n "$_ssnuk_config" ] || return 0
        printf '%s\n' "$_ssnuk_config" | awk -F= -v target="$_ssnuk_name" '
                function scalar(line, p, v, q) {
                        p=index(line,"="); if (!p) return ""
                        v=substr(line,p+1)
                        sub(/^[[:space:]]+/, "", v)
                        q=sprintf("%c",39)
                        if (substr(v,1,1) == q) {
                                v=substr(v,2)
                                p=index(v,q)
                                if (p) v=substr(v,1,p-1)
                        }
                        return v
                }
                {
                        key=$1
                        if (key !~ /^network[.]/) next
                        sub(/^network[.]/,"",key)
                        dot=index(key,".")
                        if (!dot) { section=key; kinds[section]=scalar($0); next }
                        section=substr(key,1,dot-1)
                        option=substr(key,dot+1)
                        if (option=="name" || option=="type")
                                values[section SUBSEP option]=scalar($0)
                }
                END {
                        matches=0
                        kind=""
                        for (section in kinds) {
                                if (kinds[section] != "device" ||
                                    values[section SUBSEP "name"] != target) continue
                                matches++
                                candidate=values[section SUBSEP "type"]
                                if (candidate=="macvlan") kind="macvlan"
                                else if (candidate=="ipvlan") kind="ipvlan"
                                else if (candidate=="8021q") kind="802.1q-vlan"
                                else if (candidate=="8021ad") kind="802.1ad-vlan"
                        }
                        if (matches==1 && kind!="") print kind
                        else if (matches>1) print "ambiguous"
                }
        '
}

ss_net_vlan_id_from_detail() {
        printf '%s\n' "$1" | sed -n 's/.*vlan protocol [^ ]* id \([0-9][0-9]*\).*/\1/p' | sed -n '1p'
}


# bridge -d link show exposes lower-device names and bridge-port flags on
# supported firmware where BusyBox ip lacks "ip -d -o link". This is evidence
# of a live bridge port/lower link, not by itself a DSA switch identity.
ss_net_bridge_link_summary() {
        _ssnbls_input=$1 _ssnbls_target=$2
        [ -n "$_ssnbls_input" ] && [ -n "$_ssnbls_target" ] || return 0
        printf '%s\n' "$_ssnbls_input" | awk -v target="$_ssnbls_target" '
                function token(key, i, n, words) {
                        n=split(detail, words, /[[:space:]]+/)
                        for (i=1; i<n; i++) if (words[i] == key) return words[i+1]
                        return "unknown"
                }
                function bool(value) { return value == "on" || value == "off" ? value : "unknown" }
                function emit( state, hairpin, isolated, learning, mcast_flood,
                               mcast_to_unicast, neigh_suppress, neigh_vlan_suppress,
                               vlan_tunnel, locked, mab, mcast_router) {
                        if (iface != target) return
                        state=token("state")
                        if (state !~ /^(disabled|listening|learning|forwarding|blocking)$/) state="unknown"
                        hairpin=bool(token("hairpin"))
                        isolated=bool(token("isolated"))
                        learning=bool(token("learning"))
                        mcast_flood=bool(token("mcast_flood"))
                        mcast_to_unicast=bool(token("mcast_to_unicast"))
                        neigh_suppress=bool(token("neigh_suppress"))
                        neigh_vlan_suppress=bool(token("neigh_vlan_suppress"))
                        vlan_tunnel=bool(token("vlan_tunnel"))
                        locked=bool(token("locked"))
                        mab=bool(token("mab"))
                        mcast_router=token("mcast_router")
                        if (mcast_router !~ /^[0-3]$/) mcast_router="unknown"
                        if (parent !~ /^[A-Za-z0-9_.:-]+$/) parent="-"
                        printf "bridge_link_detail name=%s lower=%s state=%s hairpin=%s isolated=%s learning=%s mcast_flood=%s mcast_to_unicast=%s neigh_suppress=%s neigh_vlan_suppress=%s vlan_tunnel=%s locked=%s mab=%s mcast_router=%s\n", iface, parent, state, hairpin, isolated, learning, mcast_flood, mcast_to_unicast, neigh_suppress, neigh_vlan_suppress, vlan_tunnel, locked, mab, mcast_router
                }
                /^[0-9]+:[[:space:]]/ {
                        emit()
                        iface=$2; sub(/:$/, "", iface)
                        parent="-"
                        at=index(iface,"@")
                        if (at) { parent=substr(iface,at+1); iface=substr(iface,1,at-1) }
                        detail=$0
                        next
                }
                iface != "" { detail=detail " " $0 }
                END { emit() }
        '
}

ss_net_interfaces_sysfs() {
        _ssni_root=${STEALTH_SUITE_SYS_CLASS_NET:-/sys/class/net}
        _ssni_ip=${STEALTH_SUITE_IP_BIN:-ip}
        _ssni_bridge=${STEALTH_SUITE_BRIDGE_BIN:-bridge}
        _ssni_bridge_links=
        if ss_has "$_ssni_bridge"; then
                _ssni_bridge_links=$("$_ssni_bridge" -d link show 2>/dev/null || :)
                if [ -z "$_ssni_bridge_links" ]; then _ssni_bridge_links=$("$_ssni_bridge" link show 2>/dev/null || :); fi
                _ssni_bridge_links=$(printf '%s\n' "$_ssni_bridge_links" | sed -n '1,256p')
        fi
        _ssni_uci=${STEALTH_SUITE_UCI_BIN:-uci}
        _ssni_uci_config=
        if ss_has "$_ssni_uci"; then
                _ssni_uci_config=$("$_ssni_uci" -q show network 2>/dev/null || :)
        fi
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
                case "$_ssni_kind" in
                        ethernet-or-virtual|physical-netdev|other-netdev)
                                _ssni_uci_kind=$(ss_net_uci_device_kind "$_ssni_name" "$_ssni_uci_config")
                                case "$_ssni_uci_kind" in
                                        macvlan|ipvlan|802.1q-vlan|802.1ad-vlan) _ssni_kind=$_ssni_uci_kind ;;
                                esac
                                ;;
                esac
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
                _ssni_bridge_detail=$(ss_net_bridge_link_summary "$_ssni_bridge_links" "$_ssni_name")
                _ssni_parent=$(ss_net_parent_from_detail "$_ssni_detail")
                [ -n "$_ssni_parent" ] || _ssni_parent=$(ss_net_parent_from_sysfs "$_ssni_root" "$_ssni_name" "$_ssni_path" "$_ssni_kind")
                if [ -z "$_ssni_parent" ] && [ -n "$_ssni_bridge_detail" ]; then
                        _ssni_parent=$(printf '%s\n' "$_ssni_bridge_detail" | awk '{ for (i=1; i<=NF; i++) if ($i ~ /^lower=/) { sub(/^lower=/,"",$i); print $i; exit } }')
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
                [ -z "$_ssni_bridge_detail" ] || printf '    %s\\n' "$_ssni_bridge_detail"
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


# Join active default routes to the live Linux netdev inventory. This stays
# read-only and deliberately reports routes as candidates, not as proof of
# Internet reachability or permission to enable balancing/failover.
ss_net_route_candidates() {
        _ssrc_ip=${STEALTH_SUITE_IP_BIN:-ip}
        _ssrc_root=${STEALTH_SUITE_SYS_CLASS_NET:-/sys/class/net}
        _ssrc_uci=${STEALTH_SUITE_UCI_BIN:-uci}
        _ssrc_uci_config=
        if ss_has "$_ssrc_uci"; then
                _ssrc_uci_config=$("$_ssrc_uci" -q show network 2>/dev/null || :)
        fi
        printf 'Correlated WAN route candidates (active kernel defaults; read-only)\n'
        if ! ss_has "$_ssrc_ip"; then
                printf '  route-to-netdev correlation unavailable (iproute2 missing)\n'
                return 0
        fi
        for _ssrc_family in 4 6; do
                case "$_ssrc_family" in 4) _ssrc_label=ipv4 ;; 6) _ssrc_label=ipv6 ;; esac
                _ssrc_routes=$("$_ssrc_ip" -"$_ssrc_family" route show table all default 2>/dev/null) || _ssrc_routes=
                [ -n "$_ssrc_routes" ] || {
                        printf '  family=%s no default-route entries reported\n' "$_ssrc_label"
                        continue
                }
                printf '%s\n' "$_ssrc_routes" | awk -v family="$_ssrc_label" '
                        function safe(v, re) { return (v != "" && v ~ re) ? v : "-" }
                        function emit_hop() {
                                if (dev == "" || dev !~ "^[A-Za-z0-9_.:-]+$" || length(dev) > 15) return 0
                                printf "%s|%s|%s|%s|%s|%s|%s\n", dev, via, table, proto, metric, src, weight
                                found++
                                return 1
                        }
                        $1 == "default" {
                                table="main"; proto="-"; metric="-"; src="-"
                                for (i=2; i<=NF; i++) {
                                        if ($i == "table" && i < NF) table=safe($(i+1),"^[A-Za-z0-9_.-]+$")
                                        else if ($i == "proto" && i < NF) proto=safe($(i+1),"^[A-Za-z0-9_.-]+$")
                                        else if ($i == "metric" && i < NF) metric=safe($(i+1),"^[0-9]+$")
                                        else if ($i == "src" && i < NF) src=safe($(i+1),"^[A-Fa-f0-9:.%]+$")
                                }
                                via="-"; weight="-"; dev=""; found=0
                                for (i=2; i<=NF; i++) {
                                        if ($i == "nexthop") {
                                                emit_hop()
                                                via="-"; weight="-"; dev=""
                                        } else if ($i == "via" && i < NF) via=safe($(i+1),"^[A-Fa-f0-9:.%]+$")
                                        else if ($i == "weight" && i < NF) weight=safe($(i+1),"^[0-9]+$")
                                        else if ($i == "dev" && i < NF) dev=$(i+1)
                                }
                                emit_hop()
                                if (!found) printf "-|-|%s|%s|%s|%s|-\n", table, proto, metric, src
                        }
                ' | while IFS='|' read -r _ssrc_dev _ssrc_via _ssrc_table _ssrc_proto _ssrc_metric _ssrc_src _ssrc_weight; do
                        [ -n "$_ssrc_dev" ] || continue
                        if [ "$_ssrc_dev" = - ]; then
                                printf '  family=%s route_without_explicit_netdev=1 table=%s proto=%s metric=%s src=%s\n' \
                                        "$_ssrc_label" "$_ssrc_table" "$_ssrc_proto" "$_ssrc_metric" "$_ssrc_src"
                                continue
                        fi
                        case "$_ssrc_dev" in *[!A-Za-z0-9_.:-]*|'') continue ;; esac
                        _ssrc_path="$_ssrc_root/$_ssrc_dev"
                        _ssrc_kind=not-in-sysfs; _ssrc_state=unknown; _ssrc_carrier=unknown
                        _ssrc_parent=-; _ssrc_master=-; _ssrc_driver=unknown
                        if [ -d "$_ssrc_path" ]; then
                                _ssrc_detail=
                                if "$_ssrc_ip" -d -o link show dev "$_ssrc_dev" >/dev/null 2>&1; then
                                        _ssrc_detail=$("$_ssrc_ip" -d -o link show dev "$_ssrc_dev" 2>/dev/null || :)
                                fi
                                if [ -L "$_ssrc_path/device/driver" ]; then
                                        _ssrc_driver=$(readlink "$_ssrc_path/device/driver" 2>/dev/null || :)
                                        _ssrc_driver=$(basename "$_ssrc_driver")
                                        [ -n "$_ssrc_driver" ] || _ssrc_driver=unknown
                                fi
                                _ssrc_kind=$(ss_net_link_kind "$_ssrc_dev" "$_ssrc_path" "$_ssrc_detail" "$_ssrc_driver")
                                case "$_ssrc_kind" in
                                        ethernet-or-virtual|physical-netdev|other-netdev)
                                                _ssrc_uci_kind=$(ss_net_uci_device_kind "$_ssrc_dev" "$_ssrc_uci_config")
                                                case "$_ssrc_uci_kind" in
                                                        macvlan|ipvlan|802.1q-vlan|802.1ad-vlan) _ssrc_kind=$_ssrc_uci_kind ;;
                                                esac
                                                ;;
                                esac
                                _ssrc_state=$(cat "$_ssrc_path/operstate" 2>/dev/null || printf 'unknown')
                                _ssrc_carrier=$(cat "$_ssrc_path/carrier" 2>/dev/null || printf 'unknown')
                                _ssrc_parent=$(ss_net_parent_from_detail "$_ssrc_detail")
                                [ -n "$_ssrc_parent" ] || _ssrc_parent=$(ss_net_parent_from_sysfs "$_ssrc_root" "$_ssrc_dev" "$_ssrc_path" "$_ssrc_kind")
                                [ -n "$_ssrc_parent" ] || _ssrc_parent=-
                if [ -L "$_ssrc_path/master" ]; then
                                        _ssrc_master=$(readlink "$_ssrc_path/master" 2>/dev/null || :)
                                        _ssrc_master=$(basename "$_ssrc_master")
                                        [ -n "$_ssrc_master" ] || _ssrc_master=-
                                fi
                        fi
                        printf '  wan_route_candidate family=%s dev=%s gateway=%s table=%s proto=%s metric=%s src=%s weight=%s link_kind=%s operstate=%s carrier=%s parent=%s master=%s evidence=active-kernel-default-route\n' \
                                "$_ssrc_label" "$_ssrc_dev" "$_ssrc_via" "$_ssrc_table" "$_ssrc_proto" \
                                "$_ssrc_metric" "$_ssrc_src" "$_ssrc_weight" "$_ssrc_kind" \
                                "$_ssrc_state" "$_ssrc_carrier" "$_ssrc_parent" "$_ssrc_master"
                done
        done
        printf 'Route presence is not a reachability test; carrier/operstate are kernel link evidence only.\n'
}


# Inspect fw4 flow-offload intent and runtime flowtable evidence without
# changing firewall defaults, nftables tables, modules or device settings.
ss_net_flow_offload() {
        _ssfo_uci=$(printenv STEALTH_SUITE_UCI_BIN 2>/dev/null || printf 'uci')
        _ssfo_nft=$(printenv STEALTH_SUITE_NFT_BIN 2>/dev/null || printf 'nft')
        _ssfo_modules=$(printenv STEALTH_SUITE_SYS_MODULE 2>/dev/null || printf '/sys/module')
        [ -n "$_ssfo_uci" ] || _ssfo_uci=uci
        [ -n "$_ssfo_nft" ] || _ssfo_nft=nft
        [ -n "$_ssfo_modules" ] || _ssfo_modules=/sys/module
        printf 'Flow-offload inspection (read-only; no configuration or runtime changes)\n'
        for _ssfo_pair in software:flow_offloading hardware:flow_offloading_hw; do
                _ssfo_name=$(printf '%s\n' "$_ssfo_pair" | cut -d: -f1)
                _ssfo_option=$(printf '%s\n' "$_ssfo_pair" | cut -d: -f2-)
                _ssfo_value=
                if ss_has "$_ssfo_uci"; then
                        _ssfo_value=$("$_ssfo_uci" -q get "firewall.@defaults[0].$_ssfo_option" 2>/dev/null || :)
                fi
                case "$_ssfo_value" in
                        1|on|yes|true) _ssfo_state=enabled ;;
                        0|off|no|false) _ssfo_state=disabled ;;
                        '') _ssfo_state=unset_or_unavailable ;;
                        *) _ssfo_state=non_boolean_value ;;
                esac
                printf 'uci_flow_offloading_%s=%s\n' "$_ssfo_name" "$_ssfo_state"
        done
        if [ -d "$_ssfo_modules/nft_flow_offload" ]; then
                printf 'nft_flow_offload_module=present\n'
        else
                printf 'nft_flow_offload_module=not_visible\n'
        fi
        if ! ss_has "$_ssfo_nft"; then
                printf 'fw4_flowtable_state=unavailable_nft_missing\n'
                printf 'fw4_flowtable_runtime=unknown\n'
                return 0
        fi
        _ssfo_dump=$("$_ssfo_nft" list table inet fw4 2>/dev/null) || _ssfo_dump=
        if [ -z "$_ssfo_dump" ]; then
                printf 'fw4_flowtable_state=unavailable_or_absent\n'
                printf 'fw4_flowtable_runtime=unknown\n'
                printf 'No readable inet fw4 table; this does not prove offload is disabled.\n'
                return 0
        fi
        printf 'fw4_flowtable_state=present\n'
        printf '%s\n' "$_ssfo_dump" | awk '
                /^[[:space:]]*flowtable[[:space:]]/ {
                        declarations++
                        line=$0; sub(/^[[:space:]]*/, "", line)
                        print "  " line
                }
                /^[[:space:]]*hook ingress([[:space:]]|$)/ {
                        line=$0; sub(/^[[:space:]]*/, "", line)
                        print "  " line
                }
                /^[[:space:]]*devices[[:space:]]*=/ {
                        line=$0; sub(/^[[:space:]]*/, "", line)
                        print "  " line
                }
                /flags[[:space:]][^;]*offload/ {
                        offload_flags++
                        line=$0; sub(/^[[:space:]]*/, "", line)
                        print "  " line
                }
                /flow[[:space:]]+offload[[:space:]]+@[A-Za-z0-9_.-]+/ {
                        flow_offload_rules++
                        line=$0; sub(/^[[:space:]]*/, "", line)
                        print "  " line
                }
                END {
                        printf "fw4_flowtable_declarations=%d\n", declarations
                        printf "fw4_flow_offload_rules=%d\n", flow_offload_rules
                        printf "fw4_flow_offload_flags=%d\n", offload_flags
                }
        ' | sed -n '1,60p'
        printf 'Flowtable declarations and flags show configured nft intent only; hardware dataplane support/effectiveness is not inferred.\n'
}


# Read current Linux bridge controls from sysfs. This intentionally reports
# kernel-applied state rather than assuming the saved netifd UCI matches it.
ss_net_bridge_attr() {
        _ssnba_file=$1
        _ssnba_kind=$2
        [ -r "$_ssnba_file" ] || { printf 'unknown'; return 0; }
        _ssnba_value=$(cat "$_ssnba_file" 2>/dev/null) || _ssnba_value=
        case "$_ssnba_kind" in
                bool)
                        case "$_ssnba_value" in 0|1) printf '%s' "$_ssnba_value" ;; *) printf 'unknown' ;; esac
                        ;;
                port_state)
                        case "$_ssnba_value" in 0|1|2|3|4) printf '%s' "$_ssnba_value" ;; *) printf 'unknown' ;; esac
                        ;;
                multicast_router)
                        case "$_ssnba_value" in 0|1|2|3) printf '%s' "$_ssnba_value" ;; *) printf 'unknown' ;; esac
                        ;;
                uint)
                        case "$_ssnba_value" in ''|*[!0-9]*) printf 'unknown' ;; *) printf '%s' "$_ssnba_value" ;; esac
                        ;;
                *) printf 'unknown' ;;
        esac
}

ss_net_bridge_runtime() {
        _ssnbr_root=$STEALTH_SUITE_SYS_CLASS_NET
        [ -n "$_ssnbr_root" ] || _ssnbr_root=/sys/class/net
        _ssnbr_bridges=0
        printf 'Linux bridge runtime controls (read-only kernel/sysfs state)\n'
        if [ ! -d "$_ssnbr_root" ]; then
                printf '  bridge runtime state unavailable (%s)\n' "$_ssnbr_root"
                return 0
        fi
        for _ssnbr_bridge_path in "$_ssnbr_root"/*/bridge; do
                [ -d "$_ssnbr_bridge_path" ] || continue
                _ssnbr_name=$(basename "$(dirname "$_ssnbr_bridge_path")")
                case "$_ssnbr_name" in ''|*[!A-Za-z0-9_.:-]*) continue ;; esac
                _ssnbr_bridges=$((_ssnbr_bridges + 1))
                if [ "$_ssnbr_bridges" -gt 32 ]; then
                        printf '  bridge inventory capped at 32 bridges\n'
                        break
                fi
                _ssnbr_stp=$(ss_net_bridge_attr "$_ssnbr_bridge_path/stp_state" bool)
                _ssnbr_vlan=$(ss_net_bridge_attr "$_ssnbr_bridge_path/vlan_filtering" bool)
                _ssnbr_snoop=$(ss_net_bridge_attr "$_ssnbr_bridge_path/multicast_snooping" bool)
                _ssnbr_querier=$(ss_net_bridge_attr "$_ssnbr_bridge_path/multicast_querier" bool)
                _ssnbr_pvid=$(ss_net_bridge_attr "$_ssnbr_bridge_path/default_pvid" uint)
                printf '  bridge=%s stp_state=%s vlan_filtering=%s multicast_snooping_igmp_mld=%s multicast_querier=%s default_pvid=%s\n' \
                        "$_ssnbr_name" "$_ssnbr_stp" "$_ssnbr_vlan" "$_ssnbr_snoop" "$_ssnbr_querier" "$_ssnbr_pvid"
                _ssnbr_ports=0
                for _ssnbr_port_link in "$_ssnbr_root/$_ssnbr_name/brif"/*; do
                        [ -e "$_ssnbr_port_link" ] || continue
                        _ssnbr_port=$(basename "$_ssnbr_port_link")
                        case "$_ssnbr_port" in ''|*[!A-Za-z0-9_.:-]*) continue ;; esac
                        _ssnbr_ports=$((_ssnbr_ports + 1))
                        if [ "$_ssnbr_ports" -gt 64 ]; then
                                printf '    bridge=%s port_inventory_capped=64\n' "$_ssnbr_name"
                                break
                        fi
                        _ssnbr_port_path="$_ssnbr_root/$_ssnbr_port/brport"
                        _ssnbr_state=$(ss_net_bridge_attr "$_ssnbr_port_path/state" port_state)
                        case "$_ssnbr_state" in
                                0) _ssnbr_state_name=disabled ;;
                                1) _ssnbr_state_name=listening ;;
                                2) _ssnbr_state_name=learning ;;
                                3) _ssnbr_state_name=forwarding ;;
                                4) _ssnbr_state_name=blocking ;;
                                *) _ssnbr_state_name=unknown ;;
                        esac
                        _ssnbr_hairpin=$(ss_net_bridge_attr "$_ssnbr_port_path/hairpin_mode" bool)
                        _ssnbr_isolated=$(ss_net_bridge_attr "$_ssnbr_port_path/isolated" bool)
                        _ssnbr_learning=$(ss_net_bridge_attr "$_ssnbr_port_path/learning" bool)
                        _ssnbr_bpdu_guard=$(ss_net_bridge_attr "$_ssnbr_port_path/bpdu_guard" bool)
                        _ssnbr_root_block=$(ss_net_bridge_attr "$_ssnbr_port_path/root_block" bool)
                        _ssnbr_mcast_flood=$(ss_net_bridge_attr "$_ssnbr_port_path/multicast_flood" bool)
                        _ssnbr_fast_leave=$(ss_net_bridge_attr "$_ssnbr_port_path/multicast_fast_leave" bool)
                        _ssnbr_mcast_router=$(ss_net_bridge_attr "$_ssnbr_port_path/multicast_router" multicast_router)
                        printf '    bridge_port=%s bridge=%s state=%s(%s) hairpin_mode=%s isolated=%s learning=%s bpdu_guard=%s root_block=%s multicast_flood=%s multicast_fast_leave=%s multicast_router=%s\n' \
                                "$_ssnbr_port" "$_ssnbr_name" "$_ssnbr_state" "$_ssnbr_state_name" \
                                "$_ssnbr_hairpin" "$_ssnbr_isolated" "$_ssnbr_learning" "$_ssnbr_bpdu_guard" \
                                "$_ssnbr_root_block" "$_ssnbr_mcast_flood" "$_ssnbr_fast_leave" "$_ssnbr_mcast_router"
                done
        done
        [ "$_ssnbr_bridges" -gt 0 ] || printf '  no Linux bridge devices with readable bridge sysfs directories found\n'
        printf '  unknown means the kernel/sysfs attribute is unavailable or unreadable; this is applied runtime state, not saved UCI intent.\n'
}

ss_net_swconfig_summary() {
	_ssnws_bin=$1 _ssnws_switch=$2
	# Stream the potentially large ARL/MIB dump; never capture it in shell memory.
	"$_ssnws_bin" dev "$_ssnws_switch" show 2>&1 | awk '
		function emit_port() {
			if (port == "") return
			if (port_count < 32)
				printf "  switch_port=%s pvid=%s link=%s speed=%s\n", port, pvid, link, speed
			port_count++
			port=""
		}
		function emit_vlan() {
			if (vlan == "") return
			if (vlan_count < 32)
				printf "  switch_vlan=%s vid=%s ports=%s\n", vlan, vid, vlan_ports
			vlan_count++
			vlan=""
		}
		/^Port [0-9][0-9]*:[[:space:]]*$/ {
			emit_port()
			emit_vlan()
			port=$2
			sub(/:$/, "", port)
			pvid="-"
			link="-"
			speed="-"
			next
		}
		port != "" && /^[[:space:]]*pvid:[[:space:]]*/ {
			line=$0
			sub(/^[[:space:]]*pvid:[[:space:]]*/, "", line)
			sub(/[[:space:]].*$/, "", line)
			if (line ~ /^[0-9]+$/) pvid=line
			next
		}
		port != "" && /^[[:space:]]*link:[[:space:]]/ {
			line=$0
			if (line ~ /link:up([[:space:]]|$)/) link="up"
			else if (line ~ /link:down([[:space:]]|$)/) link="down"
			if (match(line, /speed:[^[:space:]]+/)) speed=substr(line, RSTART+6, RLENGTH-6)
			next
		}
		/^VLAN [0-9][0-9]*:/ {
			emit_port()
			emit_vlan()
			vlan=$2
			sub(/:$/, "", vlan)
			vid=vlan
			vlan_ports="-"
			if ($3 == "ports:") {
				line=$0
				sub(/^VLAN [0-9][0-9]*:[[:space:]]*ports:[[:space:]]*/, "", line)
				if (line != "") vlan_ports=line
			}
			next
		}
		vlan != "" && /^[[:space:]]*vid:[[:space:]]*/ {
			line=$0
			sub(/^[[:space:]]*vid:[[:space:]]*/, "", line)
			sub(/[[:space:]].*$/, "", line)
			if (line ~ /^[0-9]+$/) vid=line
			next
		}
		vlan != "" && /^[[:space:]]*ports:[[:space:]]*/ {
			line=$0
			sub(/^[[:space:]]*ports:[[:space:]]*/, "", line)
			if (line != "") vlan_ports=line
			next
		}
		END {
			emit_port()
			emit_vlan()
			if (port_count == 0 && vlan_count == 0)
				print "  no parseable swconfig port or VLAN state was returned"
			if (port_count > 32 || vlan_count > 32)
				print "  switch summary capped at 32 ports and 32 VLANs"
		}
	'
}

ss_net_topology_tools() {
        _ssnt_bridge=${STEALTH_SUITE_BRIDGE_BIN:-bridge}
        _ssnt_swconfig=${STEALTH_SUITE_SWCONFIG_BIN:-swconfig}
        _ssnt_batctl=${STEALTH_SUITE_BATCTL_BIN:-batctl}
        _ssnt_iw=${STEALTH_SUITE_IW_BIN:-iw}
        _ssnt_iwinfo=${STEALTH_SUITE_IWINFO_BIN:-iwinfo}
        printf 'Bridge VLAN membership (read-only)\n'
        if ss_has "$_ssnt_bridge"; then "$_ssnt_bridge" vlan show 2>&1 | sed -n '1,100p'; else printf '  bridge utility unavailable; bridge ports are shown from sysfs\n'; fi
        printf 'Bridge multicast database (read-only; current IGMP/MLD group-port entries)\n'
        if ss_has "$_ssnt_bridge"; then "$_ssnt_bridge" mdb show 2>&1 | sed -n '1,100p'; else printf '  bridge utility unavailable; multicast database cannot be queried\n'; fi
        printf 'Switch/DSA discovery\n'
        if ss_has "$_ssnt_swconfig"; then
                _ssnt_switch_list=$("$_ssnt_swconfig" list 2>&1 || :)
                printf '%s\n' "$_ssnt_switch_list" | sed -n '1,30p'
                printf '%s\n' "$_ssnt_switch_list" | awk '
                        /^Found:/ && $2 ~ /^[A-Za-z0-9_.:-]+$/ { print $2 }
                ' | while IFS= read -r _ssnt_switch; do
                        [ -n "$_ssnt_switch" ] || continue
                        printf '  swconfig state: %s (read-only; ARL MACs and MIB counters suppressed)\n' "$_ssnt_switch"
                        ss_net_swconfig_summary "$_ssnt_swconfig" "$_ssnt_switch"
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
        printf '\n'; ss_net_bridge_runtime
        printf '\n'; ss_net_usb_modems
        printf '\n'; ss_net_default_routes
        printf '\n'; ss_net_flow_offload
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
        printf '\n'; ss_net_route_candidates
        printf '\n'; ss_net_flow_offload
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
                                        display=section
                                        if (display ~ /^@interface\[[0-9]+\]$/) {
                                                sub(/^@interface\[/,"anonymous-interface-",display)
                                                sub(/\]$/,"",display)
                                        }
                                        gsub(/[^A-Za-z0-9_-]/,"",display)
                                        defaultroute=values[section SUBSEP "defaultroute"]
                                        if (proto ~ /^(pppoe|qmi|mbim|ncm|3g|wwan)$/ ||
                                            defaultroute ~ /^(1|yes|true)$/ ||
                                            name ~ /(^|_)(wan|uplink|lte|wwan|cell|modem)/ ||
                                            name ~ /^(wan|wan[0-9]+|wwan[0-9]+)$/ ||
                                            device ~ /(^|\/)(wwan|usb|rmnet|cdc|enx)/ ||
                                            ifname ~ /(^|\/)(wwan|usb|rmnet|cdc|enx)/) {
                                                printf "  logical=%s proto=%s device=%s ifname=%s metric=%s defaultroute=%s\n",
                                                  safe(display),safe(proto),safe(device),safe(ifname),
                                                  safe(values[section SUBSEP "metric"]),safe(defaultroute)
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
