#!/bin/sh

# Read-only routing/multi-WAN inventory. This module never allocates marks,
# edits UCI, writes routes, or starts/stops an external routing manager.

ss_system_path() {
        printf '%s%s' "${STEALTH_SUITE_SYSTEM_ROOT:-}" "$1"
}

ss_path_file() { [ -f "$(ss_system_path "$1")" ]; }
ss_path_dir() { [ -d "$(ss_system_path "$1")" ]; }

ss_mwan3_variant() {
        # ISP-Split requires the nftables mwan3 shell renderer. The official
        # iptables package also ships mwan3.sh, so inspect its actual marker.
        _mwan3_shell=$(ss_system_path /lib/mwan3/mwan3.sh)
        if [ -r "$_mwan3_shell" ] && grep -q 'render_config_ipsets' "$_mwan3_shell" 2>/dev/null; then
                printf 'mwan3-nft shell backend (render_config_ipsets marker; version checked separately)\n'
        elif ss_path_file /usr/share/ucode/mwan3/common.uc &&
             ss_path_file /lib/mwan3/mwan3-skeleton.nft; then
                printf 'community-nft (ucode + nftables markers found; ISP-Split shell-marker check required)\n'
        elif ss_path_file /lib/mwan3/mwan3.sh &&
             ss_path_file /etc/init.d/mwan3; then
                printf 'legacy-or-custom (iptables/ipset compatibility must be checked)\n'
        else
                printf 'unknown/custom (package name exists; implementation markers inconclusive)\n'
        fi
}

ss_mwan3_version_triplet() {
        # apk info may return "mwan3-nft-3.6.12-r1"; opkg status returns
        # "3.6.12-1". Extract only the numeric major.minor.patch tuple.
        SS_MWAN3_VERSION_TRIPLET=$(printf '%s\n' "$1" |
                sed -n 's/.*\([0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\).*/\1/p')
        case "$SS_MWAN3_VERSION_TRIPLET" in
                ''|*[!0-9.]*) return 1 ;;
        esac
        printf '%s\n' "$SS_MWAN3_VERSION_TRIPLET"
}

ss_mwan3_version_at_least() {
        SS_MWAN3_VERSION_HAVE=$(ss_mwan3_version_triplet "$1") || return 2
        SS_MWAN3_VERSION_NEED=$(ss_mwan3_version_triplet "$2") || return 2
        awk -v have="$SS_MWAN3_VERSION_HAVE" -v need="$SS_MWAN3_VERSION_NEED" '
                BEGIN {
                        nh = split(have, h, /\./)
                        nn = split(need, n, /\./)
                        if (nh != 3 || nn != 3) exit 2
                        for (i = 1; i <= 3; i++) {
                                if ((h[i] + 0) > (n[i] + 0)) exit 0
                                if ((h[i] + 0) < (n[i] + 0)) exit 1
                        }
                        exit 0
                }
        '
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

ss_mark_hex_mask_valid() {
        _ss_mask_bits=$(ss_mark_hex_bits "$1") || return 1
        case "$_ss_mask_bits" in *1*) return 0;; *) return 1;; esac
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
                _ss_mark_pbr_bits=$(ss_mark_hex_mask_valid "$_ss_mark_pbr_mask" 2>/dev/null && ss_mark_hex_bits "$_ss_mark_pbr_mask" 2>/dev/null) || _ss_mark_pbr_bits=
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
                _ss_mark_mwan3_bits=$(ss_mark_hex_mask_valid "$_ss_mark_mwan3_mask" 2>/dev/null && ss_mark_hex_bits "$_ss_mark_mwan3_mask" 2>/dev/null) || _ss_mark_mwan3_bits=
                if [ -n "$_ss_mark_mwan3_bits" ]; then
                        printf 'mwan3 mmx_mask: %s (effective UCI/package default)\n' "$_ss_mark_mwan3_mask"
                else
                        printf 'mwan3 mmx_mask: invalid/unavailable\n'
                fi
        fi

        if [ "$_ss_mark_mwan4" = 1 ]; then
                _ss_mark_mwan4_mask=$(ss_mark_read_setting mwan4.globals.mmx_mask 0x3F00) || _ss_mark_mwan4_mask=
                _ss_mark_mwan4_bits=$(ss_mark_hex_mask_valid "$_ss_mark_mwan4_mask" 2>/dev/null && ss_mark_hex_bits "$_ss_mark_mwan4_mask" 2>/dev/null) || _ss_mark_mwan4_bits=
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
        ss_backend_ownership_report \
                "$_ss_mark_pbr" "$_ss_mark_pbr_mask" \
                "$_ss_mark_mwan3" "$_ss_mark_mwan3_mask" \
                "$_ss_mark_mwan4" "$_ss_mark_mwan4_mask"
}

ss_backend_ownership_mask_overlap() {
        _ss_bo_manager=$1
        _ss_bo_record_backend=$2
        _ss_bo_record_mask=$3
        _ss_bo_manager_present=$4
        _ss_bo_manager_mask=$5
        if [ "$_ss_bo_manager_present" != 1 ]; then
                printf 'not-detected'
        elif ! ss_mark_hex_mask_valid "$_ss_bo_manager_mask" >/dev/null 2>&1; then
                printf 'unknown-invalid-manager-mask'
        else
                _ss_bo_overlap=$(ss_mark_masks_overlap "$_ss_bo_record_mask" "$_ss_bo_manager_mask" 2>/dev/null) || _ss_bo_overlap=unknown
                if [ "$_ss_bo_record_backend" = "$_ss_bo_manager" ]; then
                        printf 'same-backend-class; mask-overlap=%s (owner identity not verified)' "$_ss_bo_overlap"
                else
                        printf '%s' "$_ss_bo_overlap"
                fi
        fi
}

# Compare one administrator declaration with point-in-time runtime evidence.
# All operations below are queries; "not observed" never means "free".
ss_backend_ownership_runtime_evidence() {
        _ss_bo_runtime_resource=$1
        _ss_bo_runtime_value=$2
        case "$_ss_bo_runtime_resource" in
                routing_table)
                        case "$_ss_bo_runtime_value" in ''|*[!0-9]*) printf 'invalid-table-id'; return 0 ;; esac
                        if ! ss_has ip; then printf 'iproute2-unavailable'; return 0; fi
                        _ss_bo_runtime_summary=
                        for _ss_bo_family in 4 6; do
                                _ss_bo_route_output=$(ip "-$_ss_bo_family" route show table "$_ss_bo_runtime_value" 2>/dev/null) || _ss_bo_route_output=__query_unavailable__
                                _ss_bo_rules_output=$(ip "-$_ss_bo_family" rule show 2>/dev/null) || _ss_bo_rules_output=__query_unavailable__
                                if [ "$_ss_bo_route_output" = __query_unavailable__ ]; then
                                        _ss_bo_route_state=unknown
                                elif [ -n "$_ss_bo_route_output" ]; then
                                        _ss_bo_route_state=present
                                else
                                        _ss_bo_route_state=not-observed
                                fi
                                if [ "$_ss_bo_rules_output" = __query_unavailable__ ]; then
                                        _ss_bo_rule_state=unknown
                                else
                                        _ss_bo_rule_state=$(printf '%s\n' "$_ss_bo_rules_output" | awk -v wanted="$_ss_bo_runtime_value" '
                                                {
                                                        for (i = 1; i < NF; i++)
                                                                if (($i == "lookup" || $i == "table") && $(i + 1) == wanted) {
                                                                        found = 1
                                                                        break
                                                                }
                                                }
                                                END { print found ? "referenced" : "not-observed" }
                                        ')
                                fi
                                if [ -n "$_ss_bo_runtime_summary" ]; then _ss_bo_runtime_summary="$_ss_bo_runtime_summary; "; fi
                                _ss_bo_runtime_summary="${_ss_bo_runtime_summary}IPv$_ss_bo_family routes=$_ss_bo_route_state rules=$_ss_bo_rule_state"
                        done
                        printf '%s (not a reservation or exclusivity proof)' "$_ss_bo_runtime_summary"
                        ;;
                rule_priority)
                        case "$_ss_bo_runtime_value" in ''|*[!0-9]*) printf 'invalid-priority'; return 0 ;; esac
                        if ! ss_has ip; then printf 'iproute2-unavailable'; return 0; fi
                        _ss_bo_runtime_summary=
                        for _ss_bo_family in 4 6; do
                                _ss_bo_rules_output=$(ip "-$_ss_bo_family" rule show 2>/dev/null) || _ss_bo_rules_output=__query_unavailable__
                                if [ "$_ss_bo_rules_output" = __query_unavailable__ ]; then
                                        _ss_bo_rule_state=unknown
                                else
                                        _ss_bo_rule_state=$(printf '%s\n' "$_ss_bo_rules_output" | awk -v wanted="$_ss_bo_runtime_value" '
                                                {
                                                        priority = $1
                                                        sub(/:$/, "", priority)
                                                        if (priority == wanted && priority ~ /^[0-9]+$/) found = 1
                                                }
                                                END { print found ? "present" : "not-observed" }
                                        ')
                                fi
                                if [ -n "$_ss_bo_runtime_summary" ]; then _ss_bo_runtime_summary="$_ss_bo_runtime_summary; "; fi
                                _ss_bo_runtime_summary="${_ss_bo_runtime_summary}IPv$_ss_bo_family=$_ss_bo_rule_state"
                        done
                        printf '%s (priority may be shared by multiple rules; not a reservation)' "$_ss_bo_runtime_summary"
                        ;;
                interface)
                        _ss_bo_sys_class=${STEALTH_SUITE_SYS_CLASS_NET:-/sys/class/net}
                        if [ ! -d "$_ss_bo_sys_class" ]; then
                                printf 'sysfs-interface-inventory-unavailable'
                        elif [ -d "$_ss_bo_sys_class/$_ss_bo_runtime_value" ]; then
                                printf 'interface-present (link state and owner not verified)'
                        else
                                printf 'interface-not-observed (not proof the name is available)'
                        fi
                        ;;
                qdisc)
                        if ! ss_has tc; then
                                printf 'tc-unavailable'
                                return 0
                        fi
                        _ss_bo_tc_output=$(tc -s qdisc show 2>/dev/null) || {
                                printf 'tc-query-unavailable'
                                return 0
                        }
                        _ss_bo_tc_state=$(printf '%s\n' "$_ss_bo_tc_output" | awk -v wanted="$_ss_bo_runtime_value" '
                                $1 == "qdisc" && $2 == wanted { count++ }
                                END {
                                        if (count > 0)
                                                printf "kind-observed-on-%d-qdisc-entry/entries (interface and owner not verified)", count
                                        else
                                                print "kind-not-observed (not proof the qdisc kind is available)"
                                }
                        ')
                        printf '%s' "$_ss_bo_tc_state"
                        ;;
                *)
                        printf 'resource-check-not-supported'
                        ;;
        esac
}

# Explicit administrator-declared ownership records. These records document
# external use; they do not reserve marks/tables/priorities or prove runtime use.
ss_backend_ownership_report() {
        _ss_bo_pbr=$1; _ss_bo_pbr_mask=$2
        _ss_bo_mwan3=$3; _ss_bo_mwan3_mask=$4
        _ss_bo_mwan4=$5; _ss_bo_mwan4_mask=$6
        _ss_bo_show=$(uci -q show stealth-suite 2>/dev/null) || _ss_bo_show=
        _ss_bo_sections=$(printf '%s\n' "$_ss_bo_show" | awk -F= '
                $1 ~ /^stealth-suite\.[A-Za-z0-9_-]+$/ && $2 == "backend_ownership" {
                        section = $1
                        sub(/^stealth-suite\./, "", section)
                        print section
                }
        ')
        printf '\nDeclared backend ownership ledger (administrator declarations; runtime use is not verified):\n'
        if [ -z "$_ss_bo_sections" ]; then
                printf '  No backend ownership records declared.\n'
                return 0
        fi
        _ss_bo_count=0
        for _ss_bo_section in $_ss_bo_sections; do
                case "$_ss_bo_section" in ''|*[!A-Za-z0-9_-]*) continue;; esac
                _ss_bo_enabled=$(uci -q get "stealth-suite.$_ss_bo_section.enabled" 2>/dev/null) || _ss_bo_enabled=0
                [ "$_ss_bo_enabled" = 1 ] || continue
                _ss_bo_backend=$(uci -q get "stealth-suite.$_ss_bo_section.backend" 2>/dev/null) || _ss_bo_backend=
                _ss_bo_owner=$(uci -q get "stealth-suite.$_ss_bo_section.owner" 2>/dev/null) || _ss_bo_owner=
                _ss_bo_resource=$(uci -q get "stealth-suite.$_ss_bo_section.resource" 2>/dev/null) || _ss_bo_resource=
                _ss_bo_object=$(uci -q get "stealth-suite.$_ss_bo_section.object_id" 2>/dev/null) || _ss_bo_object=
                _ss_bo_value=$(uci -q get "stealth-suite.$_ss_bo_section.value" 2>/dev/null) || _ss_bo_value=
                _ss_bo_notes=$(uci -q get "stealth-suite.$_ss_bo_section.notes" 2>/dev/null) || _ss_bo_notes=
                _ss_bo_backend=$(printf '%s' "$_ss_bo_backend" | tr -cd 'A-Za-z0-9_.:-' | cut -c1-32)
                _ss_bo_owner=$(printf '%s' "$_ss_bo_owner" | tr -cd 'A-Za-z0-9_.:-' | cut -c1-48)
                _ss_bo_resource=$(printf '%s' "$_ss_bo_resource" | tr -cd 'A-Za-z0-9_.:-' | cut -c1-32)
                _ss_bo_object=$(printf '%s' "$_ss_bo_object" | tr -cd 'A-Za-z0-9_.:-' | cut -c1-48)
                _ss_bo_value=$(printf '%s' "$_ss_bo_value" | tr -cd 'A-Za-z0-9_.:/@+-' | cut -c1-64)
                _ss_bo_notes=$(printf '%s' "$_ss_bo_notes" | tr -cd 'A-Za-z0-9_.:,/@+ -' | cut -c1-160)
                case "$_ss_bo_backend" in pbr|mwan3|mwan4|sqm|firewall|netifd|custom) ;; *) _ss_bo_backend=unknown;; esac
                case "$_ss_bo_resource" in fwmark_mask|routing_table|rule_priority|interface|qdisc) ;; *) _ss_bo_resource=unknown;; esac
                [ -n "$_ss_bo_owner" ] || _ss_bo_owner=unknown
                [ -n "$_ss_bo_object" ] || _ss_bo_object=unknown
                [ -n "$_ss_bo_value" ] || _ss_bo_value=unknown
                _ss_bo_count=$((_ss_bo_count + 1))
                printf '  %s: backend=%s owner=%s resource=%s object=%s value=%s state=declared-only\n' \
                        "$_ss_bo_section" "$_ss_bo_backend" "$_ss_bo_owner" "$_ss_bo_resource" "$_ss_bo_object" "$_ss_bo_value"
                if [ "$_ss_bo_resource" = fwmark_mask ]; then
                        if ! ss_mark_hex_mask_valid "$_ss_bo_value" >/dev/null 2>&1; then
                                printf '    mark-mask validation: invalid/unavailable\n'
                        else
                                printf '    overlap with PBR mask: %s\n' "$(ss_backend_ownership_mask_overlap pbr "$_ss_bo_backend" "$_ss_bo_value" "$_ss_bo_pbr" "$_ss_bo_pbr_mask")"
                                printf '    overlap with mwan3 mask: %s\n' "$(ss_backend_ownership_mask_overlap mwan3 "$_ss_bo_backend" "$_ss_bo_value" "$_ss_bo_mwan3" "$_ss_bo_mwan3_mask")"
                                printf '    overlap with mwan4 mask: %s\n' "$(ss_backend_ownership_mask_overlap mwan4 "$_ss_bo_backend" "$_ss_bo_value" "$_ss_bo_mwan4" "$_ss_bo_mwan4_mask")"
                        fi
                else
                        printf '    runtime evidence: %s\n' "$(ss_backend_ownership_runtime_evidence "$_ss_bo_resource" "$_ss_bo_value")"
                        [ -n "$_ss_bo_notes" ] && printf '    notes: %s\n' "$_ss_bo_notes"
                fi
        done
        printf '  Active declared records: %s\n' "$_ss_bo_count"
        printf '  Declarations never prove a resource is reserved, exclusive or safe to reuse.\n'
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

# Best-effort, read-only runtime resource inventory. This parses kernel
# observations; it never reserves a mark/table/priority or changes runtime.
ss_runtime_resource_inventory() {
        printf '\nObserved runtime resource inventory (read-only; observations are not reservations)\n'

        if ss_has ip; then
                for _ss_ri_family in 4 6; do
                        printf 'IPv%s policy-rule resources:\n' "$_ss_ri_family"
                        ip -"$_ss_ri_family" rule show 2>/dev/null | awk -v family="$_ss_ri_family" '
                                function valid_mask(value, raw) {
                                        raw = value
                                        sub(/^0[xX]/, "", raw)
                                        return raw != "" && length(raw) <= 8 &&
                                               raw ~ /^[[:xdigit:]]+$/ && toupper(raw) ~ /[1-9A-F]/
                                }
                                {
                                        priority = $1
                                        sub(/:$/, "", priority)
                                        table = "unspecified"
                                        mark_value = ""
                                        mark_mask = ""
                                        mark_state = ""
                                        for (i = 1; i <= NF; i++) {
                                                if (($i == "lookup" || $i == "table") && (i + 1) <= NF)
                                                        table = $(i + 1)
                                                if ($i == "fwmark" && (i + 1) <= NF) {
                                                        count = split($(i + 1), mark_parts, "/")
                                                        mark_value = mark_parts[1]
                                                        if (count > 1) {
                                                                mark_mask = mark_parts[2]
                                                                mark_state = "explicit"
                                                        } else {
                                                                mark_mask = "0xffffffff"
                                                                mark_state = "kernel-default"
                                                        }
                                                }
                                        }
                                        if (priority ~ /^[0-9]+$/) {
                                                if (shown < 64) {
                                                        line = "  priority=" priority " table=" table
                                                        if (mark_value != "") {
                                                                line = line " fwmark=" mark_value
                                                                if (valid_mask(mark_mask))
                                                                        line = line " effective-mask=" mark_mask " (" mark_state ")"
                                                                else
                                                                        line = line " effective-mask=invalid"
                                                        }
                                                        print line
                                                }
                                                shown++
                                        }
                                }
                                END {
                                        printf "  IPv%s policy rules observed: %d", family, shown + 0
                                        if (shown > 64) printf " (first 64 shown)"
                                        printf "\n"
                                }
                        '
                        printf 'IPv%s non-main route-table references:\n' "$_ss_ri_family"
                        ip -"$_ss_ri_family" route show table all 2>/dev/null | awk '
                                {
                                        table = ""
                                        for (i = 1; i < NF; i++)
                                                if ($i == "table") { table = $(i + 1); break }
                                        if (table != "" && table != "main" && table != "local" && table != "default")
                                                if (!seen[table]++) {
                                                        if (count < 64) print "  table=" table
                                                        count++
                                                }
                                }
                                END {
                                        printf "  distinct non-main route tables observed: %d", count + 0
                                        if (count > 64) printf " (first 64 shown)"
                                        printf "\n"
                                }
                        '
                done
        else
                printf 'iproute2 policy-rule/table inventory: unavailable\n'
        fi

        printf 'Configured route-table name mappings (read-only):\n'
        _ss_ri_table_count=0
        for _ss_ri_file in "$(ss_system_path /etc/iproute2/rt_tables)" "$(ss_system_path /etc/iproute2/rt_tables.d)"/*.conf; do
                [ -f "$_ss_ri_file" ] || continue
                awk '
                        /^[[:space:]]*#/ || NF < 2 { next }
                        $1 ~ /^[0-9]+$/ && $2 ~ /^[A-Za-z0-9_.-]+$/ {
                                if (shown < 64) printf "  id=%s name=%s source=%s\n", $1, $2, FILENAME
                                shown++
                        }
                        END { if (shown > 64) printf "  table mapping list capped at 64 entries\n" }
                ' "$_ss_ri_file"
                _ss_ri_table_count=$((_ss_ri_table_count + 1))
        done
        [ "$_ss_ri_table_count" -gt 0 ] || printf '  no readable rt_tables mapping file found\n'

        if ss_has nft; then
                printf 'nftables runtime mark-mask observations:\n'
                nft -a list ruleset 2>/dev/null | awk '
                        /^[[:space:]]*table[[:space:]]/ {
                                table = $0
                                sub(/^[[:space:]]*/, "", table)
                                sub(/[[:space:]]*\\{.*/, "", table)
                        }
                        /^[[:space:]]*chain[[:space:]]/ {
                                chain = $0
                                sub(/^[[:space:]]*/, "", chain)
                                sub(/[[:space:]]*\\{.*/, "", chain)
                        }
                        /(meta|ct)[[:space:]]+mark([[:space:]]|$)/ {
                                line = $0
                                mask = ""
                                for (i = 1; i < NF; i++)
                                        if ($i == "&" && $(i + 1) ~ /^0[xX][[:xdigit:]]+$/) {
                                                mask = $(i + 1)
                                                break
                                        }
                                if (shown < 64) {
                                        if (mask != "")
                                                printf "  table=%s chain=%s explicit-mask=%s expression=%s\n", table, chain, mask, substr(line, 1, 220)
                                        else
                                                printf "  table=%s chain=%s mask=not-isolated-from-expression expression=%s\n", table, chain, substr(line, 1, 220)
                                }
                                shown++
                        }
                        END {
                                printf "  nftables mark expressions observed: %d", shown + 0
                                if (shown > 64) printf " (first 64 shown)"
                                printf "\n"
                        }
                '
        else
                printf 'nftables runtime mark-mask observations: unavailable\n'
        fi

        for _ss_ri_save in iptables-save ip6tables-save; do
                if ss_has "$_ss_ri_save"; then
                        printf '%s explicit mark-mask observations:\n' "$_ss_ri_save"
                        "$_ss_ri_save" 2>/dev/null | awk -v label="$_ss_ri_save" '
                                {
                                        for (i = 1; i <= NF; i++) {
                                                if ($i == "--mark" || $i == "--connmark" ||
                                                    $i == "--set-mark" || $i == "--set-xmark") {
                                                        token = $(i + 1)
                                                        slash = index(token, "/")
                                                        if (slash > 0) {
                                                                mask = substr(token, slash + 1)
                                                                if (shown < 64)
                                                                        printf "  %s explicit-mask=%s option=%s value=%s\n", label, mask, $i, substr(token, 1, 80)
                                                        } else if (shown < 64) {
                                                                printf "  %s mask-not-explicit option=%s value=%s\n", label, $i, substr(token, 1, 80)
                                                        }
                                                        shown++
                                                }
                                        }
                                }
                                END {
                                        printf "  %s mark options observed: %d", label, shown + 0
                                        if (shown > 64) printf " (first 64 shown)"
                                        printf "\n"
                                }
                        '
                else
                        printf '%s explicit mark-mask observations: unavailable\n' "$_ss_ri_save"
                fi
        done

        if ss_has tc; then
                printf 'Runtime qdisc inventory (tc; read-only):\n'
                tc -s qdisc show 2>/dev/null | awk '
                        $1 == "qdisc" && NF >= 5 && $4 == "dev" {
                                if (shown < 64)
                                        printf "  interface=%s qdisc=%s handle=%s evidence=%s\n", $5, $2, $3, substr($0, 1, 180)
                                shown++
                        }
                        END {
                                printf "  qdisc entries observed: %d", shown + 0
                                if (shown > 64) printf " (first 64 shown)"
                                printf "\n"
                        }
                '
        else
                printf 'Runtime qdisc inventory: tc unavailable\n'
        fi

        printf 'Coverage boundary: parsed live ip rules/routes, nft mark expressions, legacy mark options, rt_tables names and tc qdiscs only. Unknown expressions and manually managed resources may remain undiscovered; no free resource is inferred.\n'
}

ss_isp_split_inspect() {
        _isp_present=0
        ss_package_installed isp-split && _isp_present=1
        for _isp_path in /etc/isp-split.conf /etc/init.d/isp-split /usr/sbin/isp-split; do
                ss_path_file "$_isp_path" && _isp_present=1
        done
        if [ "$_isp_present" != 1 ]; then
                printf 'ISP-Split: not detected (no package files/config found)\n'
                return 0
        fi

        printf 'ISP-Split: detected'
        if ss_package_installed isp-split; then
                printf ' (package version %s)\n' "$(ss_package_version isp-split)"
        else
                printf ' (files detected; package manager record unavailable)\n'
        fi

        _mwan3_shell=$(ss_system_path /lib/mwan3/mwan3.sh)
        if [ -r "$_mwan3_shell" ] && grep -q 'render_config_ipsets' "$_mwan3_shell" 2>/dev/null; then
                printf '  Renderer marker: PASS (mwan3 render_config_ipsets)\n'
        else
                printf '  Renderer marker: FAIL/UNKNOWN (render_config_ipsets absent); ISP-Split requires the nftables shell backend\n'
        fi

        _mwan3_pkg=
        if ss_package_installed mwan3-nft; then
                _mwan3_pkg=mwan3-nft
        elif ss_package_installed mwan3; then
                _mwan3_pkg=mwan3
        fi
        _mwan3_version=unknown
        if [ -n "$_mwan3_pkg" ]; then
                _mwan3_version=$(ss_package_version "$_mwan3_pkg" 2>/dev/null) || _mwan3_version=unknown
        fi
        if ss_mwan3_version_at_least "$_mwan3_version" 3.6.0; then
                _mwan3_triplet=$(ss_mwan3_version_triplet "$_mwan3_version")
                printf '  ISP-Split minimum mwan3 version: PASS (%s >= 3.6.0)\n' "$_mwan3_triplet"
        else
                _mwan3_version_rc=$?
                _mwan3_triplet=$(ss_mwan3_version_triplet "$_mwan3_version" 2>/dev/null) || _mwan3_triplet=unrecognized
                case "$_mwan3_version_rc" in
                        1) printf '  ISP-Split minimum mwan3 version: FAIL (%s < 3.6.0)\n' "$_mwan3_triplet" ;;
                        *) printf '  ISP-Split minimum mwan3 version: UNKNOWN (reported version %s; require 3.6.0+)\n' "$_mwan3_version" ;;
                esac
        fi

        # The linked kiddin9/openwrt-isp-split v0.2.1 CLI and router-preflight
        # both require "nft list table inet mwan3". Same-named ip/ip6 tables
        # are useful inventory evidence, but they do not satisfy that contract.
        _mwan3_inet_present=0
        _mwan3_other_family=
        if ss_has nft; then
                if nft list table inet mwan3 >/dev/null 2>&1; then
                        _mwan3_inet_present=1
                else
                        for _family in ip ip6; do
                                if nft list table "$_family" mwan3 >/dev/null 2>&1; then
                                        _mwan3_other_family=$_family
                                        break
                                fi
                        done
                fi
        fi
        if [ "$_mwan3_inet_present" = 1 ]; then
                printf '  Runtime table: PASS (inet mwan3 present; required by kiddin9/openwrt-isp-split)\n'
                if nft list chain inet mwan3 mwan3_rules >/dev/null 2>&1; then
                        printf '  Runtime rules chain: PASS (inet mwan3 mwan3_rules present; required by ISP-Split preflight)\n'
                else
                        printf '  Runtime rules chain: FAIL (inet mwan3 exists but mwan3_rules is missing/unavailable; required by ISP-Split preflight)\n'
                fi
        elif [ -n "$_mwan3_other_family" ]; then
                printf '  Runtime table: FAIL (found %s mwan3, but kiddin9/openwrt-isp-split requires inet mwan3)\n' "$_mwan3_other_family"
                printf '  Runtime rules chain: NOT ASSESSED (inet mwan3 is not present)\n'
        else
                printf '  Runtime table: FAIL/UNKNOWN (inet mwan3 absent/unavailable; current kiddin9/openwrt-isp-split preflight/CLI require it)\n'
                printf '  Runtime rules chain: NOT ASSESSED (inet mwan3 is not present)\n'
        fi

        if ss_has uci; then
                _isp_rule_sections=$(uci -q show mwan3 2>/dev/null |
                        sed -n 's/^mwan3\.\([^.=]*\)=rule$/\1/p') || _isp_rule_sections=
                _managed_count=0
                for _isp_section in $_isp_rule_sections; do
                        [ "$(uci -q get "mwan3.$_isp_section.isp_split" 2>/dev/null)" = 1 ] &&
                                _managed_count=$((_managed_count + 1))
                done
                printf '  ISP-Split-owned mwan3 rule sections (isp_split=1): %s\n' "$_managed_count"
                _isp_mask=$(ss_mark_read_setting mwan3.globals.mmx_mask 0x3F00 2>/dev/null) || _isp_mask=
                if ss_mark_hex_mask_valid "$_isp_mask" >/dev/null 2>&1; then
                        printf '  Effective mwan3 mark mask: %s\n' "$_isp_mask"
                else
                        printf '  Effective mwan3 mark mask: invalid/unavailable\n'
                fi
                if ss_package_installed pbr; then
                        _isp_pbr_mask=$(ss_mark_read_setting pbr.config.fw_mask 00ff0000 2>/dev/null) || _isp_pbr_mask=
                        if ss_mark_hex_mask_valid "$_isp_mask" >/dev/null 2>&1 &&
                           ss_mark_hex_mask_valid "$_isp_pbr_mask" >/dev/null 2>&1; then
                                _isp_overlap_raw=$(ss_mark_masks_overlap "$_isp_mask" "$_isp_pbr_mask" 2>/dev/null) || _isp_overlap_raw=unknown
                                case "$_isp_overlap_raw" in
                                        yes) _isp_overlap=OVERLAP ;;
                                        no) _isp_overlap=disjoint ;;
                                        *) _isp_overlap=unknown ;;
                                esac
                                printf '  PBR fw_mask overlap with mwan3/ISP-Split: %s\n' "$_isp_overlap"
                        else
                                printf '  PBR fw_mask overlap with mwan3/ISP-Split: unknown (invalid/unavailable mask)\n'
                        fi
                fi
        else
                printf '  ISP-Split-owned UCI sections: unavailable (uci missing)\n'
        fi

        printf '  Ownership boundary: ISP-Split owns its tagged UCI sections and mwan3 nftables table sets/rules; Stealth Suite only inventories them and does not edit mwan3, its table, marks or ISP-Split files.\n'
}

ss_multiwan_inspect() {
        pbr=0; pbr_luci=0; mwan3=0; mwan3_pkg=; mwan4=0; sqm=0; sqm_config=0
        ss_package_installed pbr && pbr=1
        ss_package_installed luci-app-pbr && pbr_luci=1
        if ss_package_installed mwan3-nft; then
                mwan3=1
                mwan3_pkg=mwan3-nft
        elif ss_package_installed mwan3; then
                mwan3=1
                mwan3_pkg=mwan3
        fi
        ss_package_installed mwan4 && mwan4=1
        ss_package_installed sqm-scripts && sqm=1
        ss_path_file /etc/config/sqm && sqm_config=1

        printf 'Routing integration inventory (read-only)\n'
        printf 'PBR core: %s' "$([ "$pbr" = 1 ] && printf 'installed' || printf 'not installed')"
        [ "$pbr" = 1 ] && printf ' (version %s)' "$(ss_package_version pbr)"
        printf '\n'
        printf 'LuCI App for PBR: %s' "$([ "$pbr_luci" = 1 ] && printf 'installed' || printf 'not installed')"
        [ "$pbr_luci" = 1 ] && printf ' (version %s)' "$(ss_package_version luci-app-pbr)"
        printf '\n'

        printf 'mwan3 package: %s' "$([ "$mwan3" = 1 ] && printf '%s' "$mwan3_pkg" || printf 'not installed')"
        [ "$mwan3" = 1 ] && printf ' (version %s)' "$(ss_package_version "$mwan3_pkg")"
        printf '\n'
        if [ "$mwan3" = 1 ]; then
                printf 'mwan3 implementation: %s' "$(ss_mwan3_variant)"
                printf 'mwan3 service: %s\n' "$(ss_service_state mwan3 /var/run/mwan3)"
                printf 'mwan3 UCI section types: %s\n' "$(ss_uci_section_types mwan3)"
                if ss_has iptables; then printf 'iptables command: present\n'; else printf 'iptables command: absent\n'; fi
                if ss_has ipset; then printf 'ipset command: present\n'; else printf 'ipset command: absent\n'; fi
        fi

        printf '\n'
        ss_isp_split_inspect
        printf '\n'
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

        printf 'SQM package: %s' "$( [ "$sqm" = 1 ] && printf 'installed' || printf 'not installed' )"
        [ "$sqm" = 1 ] && printf ' (version %s)' "$(ss_package_version sqm-scripts)"
        printf '\n'
        if [ "$sqm_config" = 1 ]; then
                printf 'SQM configuration: present (section types: %s)\n' "$(ss_uci_section_types sqm)"
                printf 'SQM qdisc/service ownership: sqm-scripts; runtime queue state is not inferred by this inventory.\n'
        else
                printf 'SQM configuration: not present\n'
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
        ss_runtime_resource_inventory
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
