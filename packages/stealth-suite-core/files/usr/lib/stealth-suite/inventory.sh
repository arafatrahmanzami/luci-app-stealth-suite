#!/bin/sh

ss_interfaces() {
        if ss_has ubus; then
                data=$(ubus call network.interface dump 2>/dev/null) || data=
                if [ -n "$data" ]; then
                        printf '%s\n' "$data"
                        return 0
                fi
        fi
        if ss_has ip; then
                printf '%s\n' '[interface fallback: iproute2 output]'
                ip -o link show 2>&1 || :
                printf '\nIPv4 addresses\n'
                ip -o -4 addr show 2>&1 || :
                printf '\nIPv6 addresses\n'
                ip -o -6 addr show 2>&1 || :
                return 0
        fi
        printf 'Interface inventory unavailable: neither ubus network dump nor iproute2 is present.\n'
        return 1
}

ss_firewall_inspect() {
        printf 'Firewall backend\n'
        if ss_has fw4; then
                printf 'fw4: present\n'
                fw4 -V 2>&1 | sed -n '1,2p' || :
        else
                printf 'fw4: absent\n'
        fi
        if ss_has nft; then
                printf 'nftables: present\n'
                nft --version 2>&1 | sed -n '1p' || :
                printf '\nExisting nftables tables (read-only)\n'
                nft list tables 2>&1 || :
        else
                printf 'nftables: absent\n'
        fi
        if ss_has uci; then
                printf '\nFlow offload configuration\n'
                printf 'software: %s\n' "$(uci -q get firewall.@defaults[0].flow_offloading 2>/dev/null || printf 'unset')"
                printf 'hardware: %s\n' "$(uci -q get firewall.@defaults[0].flow_offloading_hw 2>/dev/null || printf 'unset')"
        fi
        printf '\nManaged policy state\n'
        ss_fw_status 2>&1 || printf 'Stealth Suite firewall transaction status unavailable.\n'
}

ss_presence_inspect() {
        printf 'Presence inputs (read-only)\n'
        if ss_has iw; then
                printf '\nWireless devices\n'
                iw dev 2>&1 || :
                printf '\nAssociated stations (driver support varies)\n'
                iw dev 2>&1 | awk '/Interface / {print $2}' | while IFS= read -r dev; do
                        [ -n "$dev" ] && iw dev "$dev" station dump 2>&1 || :
                done
        elif ss_has iwinfo; then
                printf 'iwinfo is present; use the Wireless status page for per-radio associations.\n'
        else
                printf 'Wireless association telemetry unavailable (iw/iwinfo absent).\n'
        fi
        if ss_has ip; then
                printf '\nNeighbor cache (ARP/NDP observations; not authentication)\n'
                ip neigh show 2>&1 || :
        else
                printf 'Neighbor inventory unavailable (iproute2 absent).\n'
        fi
        printf '\nPresence policy enforcement: not active in this core release.\n'
        printf 'MAC/IP/ping observations are not identity proof.\n'
}
