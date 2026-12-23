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

# Convert a hexadecimal fwmark/mask into 32 bits without shell arithmetic.
# OpenWrt routers may use 32-bit shells, so signed arithmetic can overflow.
ss_mark_hex_bits() {
        awk -v raw="$1" 'BEGIN {
                sub(/^0[xX]/, "", raw)
                if (raw == "" || length(raw) > 8 || raw !~ /^[[:xdigit:]]+$/) exit 1
                raw = toupper(raw)
                raw = sprintf("%08s", raw)
                gsub(/ /, "0", raw)
                bit["0"] = "0000"; bit["1"] = "0001"
                bit["2"] = "0010"; bit["3"] = "0011"
                bit["4"] = "0100"; bit["5"] = "0101"
                bit["6"] = "0110"; bit["7"] = "0111"
                bit["8"] = "1000"; bit["9"] = "1001"
                bit["A"] = "1010"; bit["B"] = "1011"
                bit["C"] = "1100"; bit["D"] = "1101"
                bit["E"] = "1110"; bit["F"] = "1111"
                result = ""
                for (i = 1; i <= 8; i++) {
                        digit = substr(raw, i, 1)
                        if (!(digit in bit)) exit 1
                        result = result bit[digit]
                }
                print result
        }'
}

ss_mark_masks_overlap() {
        _ss_left_bits=$(ss_mark_hex_bits "$1") || return 1
        _ss_right_bits=$(ss_mark_hex_bits "$2") || return 1
        awk -v left="$_ss_left_bits" -v right="$_ss_right_bits" 'BEGIN {
                for (i = 1; i <= 32; i++)
                        if (substr(left, i, 1) == "1" && substr(right, i, 1) == "1") {
                                print "yes"
                                exit
                        }
                print "no"
        }'
}

ss_mark_mask_subset() {
        _ss_left_bits=$(ss_mark_hex_bits "$1") || return 1
        _ss_right_bits=$(ss_mark_hex_bits "$2") || return 1
        awk -v value="$_ss_left_bits" -v mask="$_ss_right_bits" 'BEGIN {
                for (i = 1; i <= 32; i++)
                        if (substr(value, i, 1) == "1" && substr(mask, i, 1) != "1") {
                                print "no"
                                exit
                        }
                print "yes"
        }'
}

ss_mark_read_setting() {
        _ss_mark_key=$1
        _ss_mark_default=$2
        ss_has uci || return 1
        _ss_mark_value=$(uci -q get "$_ss_mark_key" 2>/dev/null) || _ss_mark_value=
        [ -n "$_ss_mark_value" ] || _ss_mark_value=$_ss_mark_default
        printf '%s\n' "$_ss_mark_value"
}

# Show masks assigned by external managers. Defaults mirror their own config
# validators; malformed values are reported unknown and never treated as free.
ss_mark_inventory() {
        _ss_mark_pbr=$1
        _ss_mark_mwan3=$2
        _ss_mark_mwan4=$3
        _ss_mark_pbr_mask=
        _ss_mark_pbr_uplink=
        _ss_mark_mwan3_mask=
        _ss_mark_mwan4_mask=
        _ss_mark_pbr_bits=
        _ss_mark_mwan3_bits=
        _ss_mark_mwan4_bits=

        if [ "$_ss_mark_pbr" = 1 ]; then
                _ss_mark_pbr_mask=$(ss_mark_read_setting pbr.config.fw_mask 00ff0000) || _ss_mark_pbr_mask=
                _ss_mark_pbr_uplink=$(ss_mark_read_setting pbr.config.uplink_mark 00010000) || _ss_mark_pbr_uplink=
                _ss_mark_pbr_bits=$(ss_mark_hex_bits "$_ss_mark_pbr_mask" 2>/dev/null) || _ss_mark_pbr_bits=
                if [ -n "$_ss_mark_pbr_bits" ]; then
                        printf 'PBR fw_mask: %s (effective UCI/package default)\n' "$_ss_mark_pbr_mask"
                else
                        printf 'PBR fw_mask: invalid/unavailable\n'
                fi
                if [ -n "$_ss_mark_pbr_bits" ] && [ -n "$_ss_mark_pbr_uplink" ]; then
                        _ss_mark_uplink_bits=$(ss_mark_hex_bits "$_ss_mark_pbr_uplink" 2>/dev/null) || _ss_mark_uplink_bits=
                        if [ -n "$_ss_mark_uplink_bits" ]; then
                                _ss_mark_subset=$(ss_mark_mask_subset "$_ss_mark_pbr_uplink" "$_ss_mark_pbr_mask") || _ss_mark_subset=unknown
                                printf 'PBR uplink_mark: %s (subset of fw_mask: %s)\n' "$_ss_mark_pbr_uplink" "$_ss_mark_subset"
                        else
                                printf 'PBR uplink_mark: invalid/unavailable\n'
                        fi
                else
                        printf 'PBR uplink_mark: invalid/unavailable\n'
                fi
        fi

        if [ "$_ss_mark_mwan3" = 1 ]; then
                _ss_mark_mwan3_mask=$(ss_mark_read_setting mwan3.globals.mmx_mask 0x3F00) || _ss_mark_mwan3_mask=
                _ss_mark_mwan3_bits=$(ss_mark_hex_bits "$_ss_mark_mwan3_mask" 2>/dev/null) || _ss_mark_mwan3_bits=
                if [ -n "$_ss_mark_mwan3_bits" ]; then
                        printf 'mwan3 mmx_mask: %s (effective UCI/package default)\n' "$_ss_mark_mwan3_mask"
                else
                        printf 'mwan3 mmx_mask: invalid/unavailable\n'
                fi
        fi

        if [ "$_ss_mark_mwan4" = 1 ]; then
                _ss_mark_mwan4_mask=$(ss_mark_read_setting mwan4.globals.mmx_mask 0x3F00) || _ss_mark_mwan4_mask=
                _ss_mark_mwan4_bits=$(ss_mark_hex_bits "$_ss_mark_mwan4_mask" 2>/dev/null) || _ss_mark_mwan4_bits=
                if [ -n "$_ss_mark_mwan4_bits" ]; then
                        printf 'mwan4 mmx_mask: %s (effective UCI/package default)\n' "$_ss_mark_mwan4_mask"
                else
                        printf 'mwan4 mmx_mask: invalid/unavailable\n'
                fi
        fi

        printf 'Configured mask overlap (not a runtime free-bit proof):\n'
        if [ "$_ss_mark_pbr" = 1 ] && [ -n "$_ss_mark_pbr_bits" ] && [ "$_ss_mark_mwan3" = 1 ] && [ -n "$_ss_mark_mwan3_bits" ]; then
                _ss_mark_overlap=$(ss_mark_masks_overlap "$_ss_mark_pbr_mask" "$_ss_mark_mwan3_mask") || _ss_mark_overlap=unknown
                printf 'PBR vs mwan3 mask overlap: %s\n' "$_ss_mark_overlap"
        fi
        if [ "$_ss_mark_pbr" = 1 ] && [ -n "$_ss_mark_pbr_bits" ] && [ "$_ss_mark_mwan4" = 1 ] && [ -n "$_ss_mark_mwan4_bits" ]; then
                _ss_mark_overlap=$(ss_mark_masks_overlap "$_ss_mark_pbr_mask" "$_ss_mark_mwan4_mask") || _ss_mark_overlap=unknown
                printf 'PBR vs mwan4 mask overlap: %s\n' "$_ss_mark_overlap"
        fi
        if [ "$_ss_mark_mwan3" = 1 ] && [ -n "$_ss_mark_mwan3_bits" ] && [ "$_ss_mark_mwan4" = 1 ] && [ -n "$_ss_mark_mwan4_bits" ]; then
                _ss_mark_overlap=$(ss_mark_masks_overlap "$_ss_mark_mwan3_mask" "$_ss_mark_mwan4_mask") || _ss_mark_overlap=unknown
                printf 'mwan3 vs mwan4 mask overlap: %s\n' "$_ss_mark_overlap"
        fi
        printf 'Free mark bits: not inferred; manual firewall rules and other services may own additional bits.\n'
}

ss_mark_runtime_summary() {
        printf '\nRuntime mark consumers (read-only)\n'
        if ss_has ip; then
                for _ss_mark_family in 4 6; do
                        _ss_mark_rules=$(ip -"$_ss_mark_family" rule show 2>/dev/null | awk '/fwmark[[:space:]]/ { print; found = 1 } END { if (!found) exit 1 }') || _ss_mark_rules=
                        if [ -n "$_ss_mark_rules" ]; then
                                printf 'IPv%s fwmark rule selectors:\n' "$_ss_mark_family"
                                printf '%s\n' "$_ss_mark_rules" | sed 's/^/  /'
                        else
                                printf 'IPv%s fwmark rule selectors: none reported\n' "$_ss_mark_family"
                        fi
                done
        else
                printf 'iproute2 fwmark selectors: unavailable\n'
        fi

        if ss_has nft; then
                _ss_mark_nft_summary=$(nft -a list ruleset 2>/dev/null | awk '
                        /^[[:space:]]*table[[:space:]]/ {
                                table = $0
                                sub(/^[[:space:]]*/, "", table)
                                sub(/[[:space:]]*\{.*/, "", table)
                        }
                        /^[[:space:]]*chain[[:space:]]/ {
                                chain = $0
                                sub(/^[[:space:]]*/, "", chain)
                                sub(/[[:space:]]*\{.*/, "", chain)
                        }
                        /(meta|ct)[[:space:]]+mark([[:space:]]|$)/ {
                                count++
                                if (count <= 20) {
                                        line = $0
                                        sub(/^[[:space:]]*/, "", line)
                                        if (length(line) > 512) line = substr(line, 1, 512) " [line truncated]"
                                        lines[count] = "  " table " / " chain " :: " line
                                }
                        }
                        END {
                                printf "nftables meta/ct mark-expression lines: %d (owner not inferred; first 20 shown)\n", count + 0
                                for (i = 1; i <= count && i <= 20; i++) print lines[i]
                                if (count > 20) printf "  ... %d additional nftables mark lines omitted\n", count - 20
                        }
                ')
                printf '%s\n' "$_ss_mark_nft_summary"
        else
                printf 'nftables mark-expression inventory: unavailable\n'
        fi

        for _ss_mark_save in iptables-save ip6tables-save; do
                if ss_has "$_ss_mark_save"; then
                        _ss_mark_legacy_summary=$("$_ss_mark_save" 2>/dev/null | awk -v label="$_ss_mark_save" '
                                /MARK|CONNMARK|--set-xmark|--set-mark|--mark/ {
                                        count++
                                        if (count <= 20) {
                                                line = $0
                                                if (length(line) > 512) line = substr(line, 1, 512) " [line truncated]"
                                                lines[count] = "  " label " :: " line
                                        }
                                }
                                END {
                                        printf "%s mark-expression lines: %d (owner not inferred; first 20 shown)\n", label, count + 0
                                        for (i = 1; i <= count && i <= 20; i++) print lines[i]
                                        if (count > 20) printf "  ... %d additional %s mark lines omitted\n", count - 20, label
                                }
                        ')
                        printf '%s\n' "$_ss_mark_legacy_summary"
                else
                        printf '%s: unavailable\n' "$_ss_mark_save"
                fi
        done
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
        printf '\nMark-mask ownership (read-only)\n'
        ss_mark_inventory "$pbr" "$mwan3" "$mwan4"
        ss_mark_runtime_summary
        printf '\nNo Stealth Suite marks, routing tables or ip rules are allocated or modified.\n'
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
