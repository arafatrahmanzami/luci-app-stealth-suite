#!/bin/sh

# Read-only routing/multi-WAN inventory. This module never allocates marks,
# edits UCI, writes routes, or starts/stops an external routing manager.

ss_system_path() {
        printf '%s%s' "${STEALTH_SUITE_SYSTEM_ROOT:-}" "$1"
}

ss_path_file() { [ -f "$(ss_system_path "$1")" ]; }
ss_path_dir() { [ -d "$(ss_system_path "$1")" ]; }

ss_mwan3_variant() {
        # The community nftables mwan3 line installs both markers below.
        # Package name/version alone is insufficient to distinguish it from
        # the official iptables-based mwan3 package.
        if ss_path_file /usr/share/ucode/mwan3/common.uc &&
           ss_path_file /lib/mwan3/mwan3-skeleton.nft; then
                printf 'community-nft (ucode + nftables markers found)\n'
        elif ss_path_file /lib/mwan3/mwan3.sh &&
             ss_path_file /etc/init.d/mwan3; then
                printf 'legacy-or-custom (iptables/ipset compatibility must be checked)\n'
        else
                printf 'unknown/custom (package name exists; implementation markers inconclusive)\n'
        fi
}

ss_uci_section_types() {
        package=$1
        if ! ss_has uci; then
                printf 'unavailable\n'
                return 0
        fi
        # Only read UCI's normalized export. Never source or eval this data.
        uci -q show "$package" 2>/dev/null |
                awk -F= -v prefix="$package." '
                        index($1, prefix) == 1 {
                                section = substr($1, length(prefix) + 1)
                                if (index(section, ".") == 0) {
                                        type = $2
                                        gsub(/[^A-Za-z0-9_-]/, "", type)
                                        if (type ~ /^[A-Za-z0-9_-]+$/) print type
                                }
                        }
                ' | sort -u | tr '\n' ',' | sed 's/,$//'
}

ss_service_state() {
        service=$1
        run_dir=$2
        if ss_path_dir "$run_dir"; then
                printf 'runtime-state-present'
        elif ss_path_file "/etc/rc.d/S19$service" || ss_path_file "/etc/rc.d/S20$service"; then
                printf 'enabled-link-present; runtime-state-not-confirmed'
        elif ss_path_file "/etc/init.d/$service"; then
                printf 'installed; service-state-unknown'
        else
                printf 'not-detected'
        fi
}

ss_multiwan_inspect() {
        pbr=0; pbr_luci=0; mwan3=0; mwan4=0
        ss_package_installed pbr && pbr=1
        ss_package_installed luci-app-pbr && pbr_luci=1
        ss_package_installed mwan3 && mwan3=1
        ss_package_installed mwan4 && mwan4=1

        printf 'Routing integration inventory (read-only)\n'
        printf 'PBR core: %s' "$([ "$pbr" = 1 ] && printf 'installed' || printf 'not installed')"
        [ "$pbr" = 1 ] && printf ' (version %s)' "$(ss_package_version pbr)"
        printf '\n'
        printf 'LuCI App for PBR: %s' "$([ "$pbr_luci" = 1 ] && printf 'installed' || printf 'not installed')"
        [ "$pbr_luci" = 1 ] && printf ' (version %s)' "$(ss_package_version luci-app-pbr)"
        printf '\n'

        printf 'mwan3 package: %s' "$([ "$mwan3" = 1 ] && printf 'installed' || printf 'not installed')"
        [ "$mwan3" = 1 ] && printf ' (version %s)' "$(ss_package_version mwan3)"
        printf '\n'
        if [ "$mwan3" = 1 ]; then
                printf 'mwan3 implementation: %s' "$(ss_mwan3_variant)"
                printf 'mwan3 service: %s\n' "$(ss_service_state mwan3 /var/run/mwan3)"
                printf 'mwan3 UCI section types: %s\n' "$(ss_uci_section_types mwan3)"
                if ss_has iptables; then printf 'iptables command: present\n'; else printf 'iptables command: absent\n'; fi
                if ss_has ipset; then printf 'ipset command: present\n'; else printf 'ipset command: absent\n'; fi
        fi

        printf 'mwan4 package: %s' "$([ "$mwan4" = 1 ] && printf 'installed' || printf 'not installed')"
        [ "$mwan4" = 1 ] && printf ' (version %s)' "$(ss_package_version mwan4)"
        printf '\n'
        if [ "$mwan4" = 1 ]; then
                if ss_path_file /lib/mwan4/mwan4.uc && ss_path_file /usr/sbin/mwan4; then
                        printf 'mwan4 implementation: native ucode/nftables markers found\n'
                else
                        printf 'mwan4 implementation: package present; runtime markers incomplete\n'
                fi
                printf 'mwan4 service: %s\n' "$(ss_service_state mwan4 /var/run/mwan4)"
                printf 'mwan4 UCI section types: %s\n' "$(ss_uci_section_types mwan4)"
        fi

        if [ "$mwan3" = 1 ] && [ "$mwan4" = 1 ]; then
                printf '\nCONFLICT: mwan3 and mwan4 are both installed. Do not enable or operate them as competing WAN managers. No changes were made.\n'
        elif [ "$mwan4" = 1 ] && [ "$pbr" = 1 ]; then
                printf '\nCandidate profile: PBR + mwan4. This is only a detected combination; exact version/API, route-table and mark ownership still require compatibility validation.\n'
        elif [ "$mwan3" = 1 ] && [ "$pbr" = 1 ]; then
                printf '\nCandidate profile: PBR + mwan3. Compatibility depends on the exact mwan3 implementation, firewall backend and feed versions.\n'
        elif [ "$pbr" = 1 ]; then
                printf '\nPBR supplies policy routing; PBR alone does not establish weighted multi-WAN balancing or health-tracked failover.\n'
        elif [ "$mwan3" = 1 ] || [ "$mwan4" = 1 ]; then
                printf '\nA multi-WAN package is present; its status and ownership must be checked before creating additional routing policy.\n'
        else
                printf '\nNo PBR/mwan manager package detected. Native netifd routing may still provide default-route metrics/ECMP; advanced health tracking is not inferred.\n'
        fi

        printf '\nRouting rules (IPv4)\n'
        if ss_has ip; then ip -4 rule show 2>&1 || :; else printf 'iproute2 unavailable\n'; fi
        printf '\nRouting rules (IPv6)\n'
        if ss_has ip; then ip -6 rule show 2>&1 || :; else printf 'iproute2 unavailable\n'; fi
        printf '\nRoutes and tables (IPv4)\n'
        if ss_has ip; then ip -4 route show table all 2>&1 | sed -n '1,200p' || :; fi
        printf '\nRoutes and tables (IPv6)\n'
        if ss_has ip; then ip -6 route show table all 2>&1 | sed -n '1,200p' || :; fi
        printf '\nMarks, tables and chain ownership: read-only summary only; no Stealth Suite marks or routing tables are allocated.\n'
}

ss_route_dump() {
        if ! ss_has ip; then
                printf 'Route diagnostics unavailable: iproute2 not present.\n'
                return 1
        fi
        printf '[IPv4 rules]\n'; ip -4 rule show 2>&1 || :
        printf '\n[IPv4 routes]\n'; ip -4 route show table all 2>&1 | sed -n '1,200p' || :
        printf '\n[IPv6 rules]\n'; ip -6 rule show 2>&1 || :
        printf '\n[IPv6 routes]\n'; ip -6 route show table all 2>&1 | sed -n '1,200p' || :
}
