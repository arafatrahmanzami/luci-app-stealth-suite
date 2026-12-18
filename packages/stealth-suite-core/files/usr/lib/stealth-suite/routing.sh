#!/bin/sh

ss_multiwan_inspect() {
        pbr=0; mwan3=0; mwan4=0
        ss_package_installed pbr && pbr=1
        ss_package_installed mwan3 && mwan3=1
        ss_package_installed mwan4 && mwan4=1
        printf 'Routing integration inventory (read-only)\n'
        printf 'PBR: %s' "$([ "$pbr" = 1 ] && printf 'installed' || printf 'not installed')"
        [ "$pbr" = 1 ] && printf ' (version %s)' "$(ss_package_version pbr)"
        printf '\n'
        printf 'Official/community mwan3 package name detected: %s' "$([ "$mwan3" = 1 ] && printf 'mwan3 installed' || printf 'not installed')"
        [ "$mwan3" = 1 ] && printf ' (version %s)' "$(ss_package_version mwan3)"
        printf '\n'
        printf 'mwan4: %s' "$([ "$mwan4" = 1 ] && printf 'installed' || printf 'not installed')"
        [ "$mwan4" = 1 ] && printf ' (version %s)' "$(ss_package_version mwan4)"
        printf '\n'
        if [ "$mwan3" = 1 ] && [ "$mwan4" = 1 ]; then
                printf 'CONFLICT: mwan3 and mwan4 both appear installed. Stealth Suite will not enable or modify either.\n'
        fi
        if [ "$pbr" = 1 ] && [ "$mwan4" = 1 ]; then
                printf 'Candidate integration: PBR + mwan4; exact versions and ownership must be verified before any write operation.\n'
        elif [ "$pbr" = 1 ]; then
                printf 'PBR supplies policy routing; it does not by itself establish weighted multi-WAN balancing.\n'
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
