#!/bin/sh
# Read-only inventory for network/DHCP DNS handoff. This module does not apply
# per-network rules, alter DHCP/RA, or install firewall enforcement.

sa_network_policy_get() {
        uci -q get "$1" 2>/dev/null || :
}

sa_network_policy_clean() {
        # UCI strings are emitted into a line-oriented diagnostic consumed by
        # LuCI. Strip control characters and delimiters that could forge rows.
        printf '%s' "$1" | tr -cd 'A-Za-z0-9_.:,/@+-' | cut -c1-128
}

sa_cmd_network_policy_inspect() {
        sa_mkdirs || return 1
        network_file="$SA_RUNTIME_DIR/network-policy-network.$$"
        dhcp_file="$SA_RUNTIME_DIR/network-policy-dhcp.$$"
        if ! uci -q show network > "$network_file" 2>/dev/null; then
                rm -f "$network_file" "$dhcp_file"
                sa_err 'Cannot read the OpenWrt network UCI configuration'
                return 1
        fi
        if ! uci -q show dhcp > "$dhcp_file" 2>/dev/null; then
                rm -f "$network_file" "$dhcp_file"
                sa_err 'Cannot read the OpenWrt DHCP UCI configuration'
                return 1
        fi
        network_sections=$(sed -n 's/^network\.\([A-Za-z0-9_-][A-Za-z0-9_-]*\)=interface$/\1/p' "$network_file")
        dhcp_sections=$(sed -n 's/^dhcp\.\([A-Za-z0-9_-][A-Za-z0-9_-]*\)=dhcp$/\1/p' "$dhcp_file")
        dnsmasq_sections=$(sed -n 's/^dhcp\.\([A-Za-z0-9_-][A-Za-z0-9_-]*\)=dnsmasq$/\1/p' "$dhcp_file")
        network_count=$(printf '%s\n' "$network_sections" | sed '/^$/d' | wc -l | tr -d ' ')
        dhcp_count=$(printf '%s\n' "$dhcp_sections" | sed '/^$/d' | wc -l | tr -d ' ')
        dnsmasq_count=$(printf '%s\n' "$dnsmasq_sections" | sed '/^$/d' | wc -l | tr -d ' ')
        printf 'inspection=read-only\n'
        printf 'network_interfaces=%s\n' "${network_count:-0}"
        printf 'dhcp_sections=%s\n' "${dhcp_count:-0}"
        printf 'dnsmasq_instances=%s\n' "${dnsmasq_count:-0}"
        printf 'per_network_enforcement=not_implemented\n'
        printf 'encrypted_dns_enforcement=not_implemented\n'
        printf 'firewall_modified=0\ndhcp_modified=0\nra_modified=0\n'
        if [ -z "$network_sections" ]; then
                printf 'network_inventory=empty-or-unavailable\n'
                rm -f "$network_file" "$dhcp_file"
                return 0
        fi
        for iface in $network_sections; do
                sa_valid_id "$iface" || continue
                proto=$(sa_network_policy_get "network.$iface.proto")
                device=$(sa_network_policy_get "network.$iface.device")
                [ -n "$device" ] || device=$(sa_network_policy_get "network.$iface.ifname")
                ip4=$(sa_network_policy_get "network.$iface.ipaddr")
                ip6=$(sa_network_policy_get "network.$iface.ip6addr")
                proto=$(sa_network_policy_clean "${proto:-unknown}")
                device=$(sa_network_policy_clean "$device")
                ip4=$(sa_network_policy_clean "$ip4")
                ip6=$(sa_network_policy_clean "$ip6")
                printf 'interface_%s_proto=%s\n' "$iface" "${proto:-unknown}"
                [ -z "$device" ] || printf 'interface_%s_device=%s\n' "$iface" "$device"
                [ -z "$ip4" ] || printf 'interface_%s_ipv4=%s\n' "$iface" "$ip4"
                [ -z "$ip6" ] || printf 'interface_%s_ipv6=%s\n' "$iface" "$ip6"
                linked=''
                for section in $dhcp_sections; do
                        [ "$(sa_network_policy_get "dhcp.$section.interface")" = "$iface" ] || continue
                        if [ -n "$linked" ]; then linked="$linked,$section"; else linked=$section; fi
                        v4mode=$(sa_network_policy_get "dhcp.$section.dhcpv4"); [ -n "$v4mode" ] || v4mode=default
                        v6mode=$(sa_network_policy_get "dhcp.$section.dhcpv6"); [ -n "$v6mode" ] || v6mode=default
                        ramode=$(sa_network_policy_get "dhcp.$section.ra"); [ -n "$ramode" ] || ramode=default
                        radns=$(sa_network_policy_get "dhcp.$section.ra_dns"); [ -n "$radns" ] || radns=default
                        custom_dns=$(sa_network_policy_get "dhcp.$section.dns")
                        option6=not_explicit
                        grep -E "^dhcp\\.$section\\.dhcp_option=.*6," "$dhcp_file" >/dev/null 2>&1 && option6=explicit
                        v4mode=$(sa_network_policy_clean "$v4mode")
                        v6mode=$(sa_network_policy_clean "$v6mode")
                        ramode=$(sa_network_policy_clean "$ramode")
                        radns=$(sa_network_policy_clean "$radns")
                        printf 'dhcp_%s_ipv4_mode=%s\n' "$section" "${v4mode:-unknown}"
                        printf 'dhcp_%s_ipv4_dns_option6=%s\n' "$section" "$option6"
                        printf 'dhcp_%s_ra_mode=%s\n' "$section" "$ramode"
                        printf 'dhcp_%s_ra_dns_mode=%s\n' "$section" "$radns"
                        printf 'dhcp_%s_dhcpv6_mode=%s\n' "$section" "$v6mode"
                        if [ -n "$custom_dns" ]; then
                                printf 'dhcp_%s_custom_ipv6_dns=present\n' "$section"
                        else
                                printf 'dhcp_%s_custom_ipv6_dns=not_configured\n' "$section"
                        fi
                done
                printf 'interface_%s_dhcp_sections=%s\n' "$iface" "${linked:-none}"
        done
        for section in $dnsmasq_sections; do
                sa_valid_id "$section" || continue
                port=$(sa_network_policy_get "dhcp.$section.port"); [ -n "$port" ] || port=53
                bind=$(sa_network_policy_get "dhcp.$section.bind_interfaces")
                port=$(sa_network_policy_clean "$port")
                bind=$(sa_network_policy_clean "$bind")
                printf 'dnsmasq_%s_port=%s\n' "$section" "${port:-unknown}"
                printf 'dnsmasq_%s_bind_interfaces=%s\n' "$section" "${bind:-default}"
        done
        printf 'profile_status=read_only_topology_audit_only\n'
        printf 'policy_note=Separate profiles require verified per-network resolver instances and client DNS handoff; no traffic policy was changed.\n'
        rm -f "$network_file" "$dhcp_file"
}
