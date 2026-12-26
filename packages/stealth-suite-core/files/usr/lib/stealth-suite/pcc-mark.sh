#!/bin/sh
# Conservative Suite-owned PCC resource allocator.
# This reserves a mark slice, route-table range and RPDB priority range only.
# It does not yet install routes, nftables PCC rules or monitor WAN health.
SS_PCC_MARK_MASK_DEFAULT=0x0f000000
SS_PCC_MARK_VALUES="0x01000000 0x02000000 0x03000000 0x04000000"
SS_PCC_TABLE_MIN=200
SS_PCC_TABLE_MAX=239
SS_PCC_PRIORITY_MAX=32765
SS_PCC_RESERVATION=stealth-suite.pcc_mark_allocation

ss_pcc_valid_lanes() {
        case "$1" in 2|3|4) return 0 ;; *) return 1 ;; esac
}

ss_pcc_manager_guard() {
        if ss_package_installed mwan3-nft || ss_package_installed mwan3 ||
           ss_package_installed mwan4 || ss_package_installed isp-split; then
                printf 'PCC reservation refused: an external multi-WAN manager is installed. Use one routing owner; this allocator does not modify mwan3, mwan4 or ISP-Split.\n' >&2
                return 1
        fi
        for _ss_pcc_config in /etc/config/mwan3 /etc/config/mwan4 /etc/config/isp_split; do
                _ss_pcc_config_path=$(ss_system_path "$_ss_pcc_config")
                if [ -f "$_ss_pcc_config_path" ]; then
                        printf 'PCC reservation refused: external manager config %s exists.\n' "$_ss_pcc_config" >&2
                        return 1
                fi
        done
        if ss_has nft && nft list table inet mwan3 >/dev/null 2>&1; then
                printf 'PCC reservation refused: the external inet mwan3 table exists (mwan3/ISP-Split runtime ownership).\n' >&2
                return 1
        fi
}

ss_pcc_runtime_ip_rule_audit() {
        _ss_pcc_mask=$1
        for _ss_pcc_family in 4 6; do
                _ss_pcc_rules=$(ip "-$_ss_pcc_family" rule show 2>/dev/null) || {
                        printf 'Cannot inspect IPv%s policy rules; refusing mark allocation.\n' "$_ss_pcc_family" >&2
                        return 1
                }
                while IFS= read -r _ss_pcc_line; do
                        case "$_ss_pcc_line" in *"fwmark "*) ;; *) continue ;; esac
                        set -- $_ss_pcc_line
                        while [ "$#" -gt 1 ]; do
                                if [ "$1" = fwmark ]; then
                                        _ss_pcc_selector=$2
                                        break
                                fi
                                shift
                        done
                        [ -n "${_ss_pcc_selector:-}" ] || continue
                        case "$_ss_pcc_selector" in
                                */*) _ss_pcc_selector_mask=${_ss_pcc_selector#*/} ;;
                                *) _ss_pcc_selector_mask=0xffffffff ;;
                        esac
                        _ss_pcc_overlap=$(ss_mark_masks_overlap "$_ss_pcc_mask" "$_ss_pcc_selector_mask" 2>/dev/null) || _ss_pcc_overlap=unknown
                        [ "$_ss_pcc_overlap" = no ] || {
                                printf 'PCC reservation refused: IPv%s fwmark selector %s overlaps or has an unreadable mask.\n' "$_ss_pcc_family" "$_ss_pcc_selector" >&2
                                return 1
                        }
                        _ss_pcc_selector=
                done <<EOF_IP_RULES
$_ss_pcc_rules
EOF_IP_RULES
        done
}

ss_pcc_extract_runtime_masks() {
        # Emit mask tokens from nftables or legacy mark expressions. An
        # unmasked expression is reported as UNKNOWN and blocks reservation.
        _ss_pcc_source=$1
        _ss_pcc_text=$2
        case "$_ss_pcc_source" in
                nft)
                        printf '%s\n' "$_ss_pcc_text" | awk '
                                /(meta|ct)[[:space:]]+mark/ {
                                        original = $0
                                        found = 0
                                        while (match(original, /&[[:space:]]*0[xX][0-9a-fA-F]+/)) {
                                                token = substr(original, RSTART, RLENGTH)
                                                sub(/^&[[:space:]]*/, "", token)
                                                print token
                                                original = substr(original, RSTART + RLENGTH)
                                                found = 1
                                        }
                                        while (match(original, /\/[[:space:]]*0[xX][0-9a-fA-F]+/)) {
                                                token = substr(original, RSTART, RLENGTH)
                                                sub(/^\/[[:space:]]*/, "", token)
                                                print token
                                                original = substr(original, RSTART + RLENGTH)
                                                found = 1
                                        }
                                        if (!found) print "UNKNOWN"
                                }
                        '
                        ;;
                legacy)
                        printf '%s\n' "$_ss_pcc_text" | awk '
                                {
                                        for (i = 1; i <= NF; i++) {
                                                if ($i == "--mark" || $i == "--connmark" ||
                                                    $i == "--set-mark" || $i == "--set-xmark") {
                                                        token = $(i + 1)
                                                        slash = index(token, "/")
                                                        if (slash > 0)
                                                                print substr(token, slash + 1)
                                                        else
                                                                print "UNKNOWN"
                                                }
                                        }
                                }
                        '
                        ;;
        esac
}

ss_pcc_runtime_nft_audit() {
        _ss_pcc_mask=$1
        ss_has nft || { printf 'nft command unavailable; refusing PCC mark allocation.\n' >&2; return 1; }
        _ss_pcc_nft=$(nft -a list ruleset 2>/dev/null) || {
                printf 'Cannot inspect nftables mark expressions; refusing PCC mark allocation.\n' >&2
                return 1
        }
        _ss_pcc_masks=$(ss_pcc_extract_runtime_masks nft "$_ss_pcc_nft")
        [ -z "$_ss_pcc_masks" ] && return 0
        while IFS= read -r _ss_pcc_runtime_mask; do
                case "$_ss_pcc_runtime_mask" in
                        UNKNOWN)
                                printf 'PCC reservation refused: an nftables mark expression has no safely parseable mask.\n' >&2
                                return 1
                                ;;
                esac
                _ss_pcc_overlap=$(ss_mark_masks_overlap "$_ss_pcc_mask" "$_ss_pcc_runtime_mask" 2>/dev/null) || _ss_pcc_overlap=unknown
                [ "$_ss_pcc_overlap" = no ] || {
                        printf 'PCC reservation refused: nftables mark mask %s overlaps or cannot be compared with %s.\n' "$_ss_pcc_runtime_mask" "$_ss_pcc_mask" >&2
                        return 1
                }
        done <<EOF_NFT_MASKS
$_ss_pcc_masks
EOF_NFT_MASKS
}

ss_pcc_runtime_legacy_audit() {
        _ss_pcc_mask=$1
        for _ss_pcc_save in iptables-save ip6tables-save; do
                if ss_has "$_ss_pcc_save"; then
                        _ss_pcc_legacy=$("$_ss_pcc_save" 2>/dev/null) || {
                                printf 'Cannot inspect %s mark expressions; refusing PCC mark allocation.\n' "$_ss_pcc_save" >&2
                                return 1
                        }
                        _ss_pcc_masks=$(ss_pcc_extract_runtime_masks legacy "$_ss_pcc_legacy")
                        [ -z "$_ss_pcc_masks" ] && continue
                        while IFS= read -r _ss_pcc_runtime_mask; do
                                case "$_ss_pcc_runtime_mask" in UNKNOWN)
                                        printf 'PCC reservation refused: %s contains an unmasked mark expression.\n' "$_ss_pcc_save" >&2
                                        return 1
                                        ;;
                                esac
                                _ss_pcc_overlap=$(ss_mark_masks_overlap "$_ss_pcc_mask" "$_ss_pcc_runtime_mask" 2>/dev/null) || _ss_pcc_overlap=unknown
                                [ "$_ss_pcc_overlap" = no ] || {
                                        printf 'PCC reservation refused: %s mask %s overlaps or cannot be compared with %s.\n' "$_ss_pcc_save" "$_ss_pcc_runtime_mask" "$_ss_pcc_mask" >&2
                                        return 1
                                }
                        done <<EOF_LEGACY_MASKS
$_ss_pcc_masks
EOF_LEGACY_MASKS
                fi
        done
}

ss_pcc_external_mask_audit() {
        _ss_pcc_candidate=$1
        if ss_package_installed pbr; then
                _ss_pcc_pbr_mask=$(ss_mark_read_setting pbr.config.fw_mask 00ff0000) || _ss_pcc_pbr_mask=
                ss_mark_hex_mask_valid "$_ss_pcc_pbr_mask" || {
                        printf 'PCC reservation refused: PBR fw_mask is invalid or unavailable.\n' >&2
                        return 1
                }
                _ss_pcc_overlap=$(ss_mark_masks_overlap "$_ss_pcc_candidate" "$_ss_pcc_pbr_mask") || _ss_pcc_overlap=unknown
                [ "$_ss_pcc_overlap" = no ] || {
                        printf 'PCC reservation refused: candidate mask %s overlaps PBR fw_mask %s.\n' "$_ss_pcc_candidate" "$_ss_pcc_pbr_mask" >&2
                        return 1
                }
        fi
        if ss_has uci; then
                _ss_pcc_show=$(uci -q show stealth-suite 2>/dev/null) || _ss_pcc_show=
                _ss_pcc_sections=$(printf '%s\n' "$_ss_pcc_show" | sed -n 's/^stealth-suite\.\([^.=]*\)=backend_ownership$/\1/p')
                for _ss_pcc_section in $_ss_pcc_sections; do
                        [ "$(uci -q get "stealth-suite.$_ss_pcc_section.enabled" 2>/dev/null)" = 1 ] || continue
                        [ "$(uci -q get "stealth-suite.$_ss_pcc_section.resource" 2>/dev/null)" = fwmark_mask ] || continue
                        _ss_pcc_declared=$(uci -q get "stealth-suite.$_ss_pcc_section.value" 2>/dev/null) || _ss_pcc_declared=
                        ss_mark_hex_mask_valid "$_ss_pcc_declared" || {
                                printf 'PCC reservation refused: backend ownership record %s has an invalid mark mask.\n' "$_ss_pcc_section" >&2
                                return 1
                        }
                        _ss_pcc_overlap=$(ss_mark_masks_overlap "$_ss_pcc_candidate" "$_ss_pcc_declared") || _ss_pcc_overlap=unknown
                        [ "$_ss_pcc_overlap" = no ] || {
                                printf 'PCC reservation refused: candidate mask overlaps declared backend ownership record %s.\n' "$_ss_pcc_section" >&2
                                return 1
                        }
                done
        fi
}

ss_pcc_declared_resource_conflict() {
        _ss_pcc_resource=$1
        _ss_pcc_candidate=$2
        ss_has uci || return 1
        _ss_pcc_show=$(uci -q show stealth-suite 2>/dev/null) || _ss_pcc_show=
        _ss_pcc_sections=$(printf '%s\n' "$_ss_pcc_show" | sed -n 's/^stealth-suite\.\([^.=]*\)=backend_ownership$/\1/p')
        for _ss_pcc_section in $_ss_pcc_sections; do
                [ "$(uci -q get "stealth-suite.$_ss_pcc_section.enabled" 2>/dev/null)" = 1 ] || continue
                [ "$(uci -q get "stealth-suite.$_ss_pcc_section.resource" 2>/dev/null)" = "$_ss_pcc_resource" ] || continue
                _ss_pcc_value=$(uci -q get "stealth-suite.$_ss_pcc_section.value" 2>/dev/null) || _ss_pcc_value=
                case "$_ss_pcc_resource" in
                        fwmark_mask)
                                ss_mark_hex_mask_valid "$_ss_pcc_value" || return 0
                                _ss_pcc_overlap=$(ss_mark_masks_overlap "$_ss_pcc_candidate" "$_ss_pcc_value" 2>/dev/null) || _ss_pcc_overlap=unknown
                                [ "$_ss_pcc_overlap" = no ] || return 0
                                ;;
                        routing_table)
                                [ "$_ss_pcc_value" = "$_ss_pcc_candidate" ] && return 0
                                if ss_package_installed pbr; then
                                        _ss_pcc_pbr_v4=$(ss_mark_read_setting pbr.config.ipv4_table_id 201) || _ss_pcc_pbr_v4=
                                        _ss_pcc_pbr_v6=$(ss_mark_read_setting pbr.config.ipv6_table_id 202) || _ss_pcc_pbr_v6=
                                        case "$_ss_pcc_pbr_v4:$_ss_pcc_pbr_v6" in *[!0-9:]*|:*) return 0 ;; esac
                                        [ "$_ss_pcc_candidate" = "$_ss_pcc_pbr_v4" ] && return 0
                                        [ "$_ss_pcc_candidate" = "$_ss_pcc_pbr_v6" ] && return 0
                                fi
                                ;;
                        rule_priority)
                                [ "$_ss_pcc_value" = "$_ss_pcc_candidate" ] && return 0
                                if ss_package_installed pbr; then
                                        _ss_pcc_pbr_priority=$(ss_mark_read_setting pbr.config.rule_priority 30000) || _ss_pcc_pbr_priority=
                                        case "$_ss_pcc_pbr_priority" in ''|*[!0-9]*) return 0 ;; esac
                                        [ "$_ss_pcc_candidate" = "$_ss_pcc_pbr_priority" ] && return 0
                                fi
                                ;;
                esac
        done
        return 1
}

ss_pcc_find_table_range() {
        _ss_pcc_lanes=$1
        _ss_pcc_rt_file=$(ss_system_path /etc/iproute2/rt_tables)
        _ss_pcc_rt_dir=$(ss_system_path /etc/iproute2/rt_tables.d)
        for _ss_pcc_base in $(awk -v first="$SS_PCC_TABLE_MIN" -v last="$SS_PCC_TABLE_MAX" -v lanes="$_ss_pcc_lanes" 'BEGIN { for (i=first; i+lanes-1<=last; i++) print i }'); do
                _ss_pcc_free=1
                _ss_pcc_offset=0
                while [ "$_ss_pcc_offset" -lt "$_ss_pcc_lanes" ]; do
                        _ss_pcc_id=$((_ss_pcc_base + _ss_pcc_offset))
                        for _ss_pcc_map_file in "$_ss_pcc_rt_file" "$_ss_pcc_rt_dir"/*.conf; do
                                [ -f "$_ss_pcc_map_file" ] || continue
                                if awk -v id="$_ss_pcc_id" '$1 == id { found=1 } END { exit !found }' "$_ss_pcc_map_file"; then
                                        _ss_pcc_free=0
                                fi
                        done
                        ss_pcc_declared_resource_conflict routing_table "$_ss_pcc_id" && _ss_pcc_free=0
                        if ss_package_installed pbr; then
                                _pbr_v4_table=$(ss_mark_read_setting pbr.config.ipv4_table_id 201) || _pbr_v4_table=
                                _pbr_v6_table=$(ss_mark_read_setting pbr.config.ipv6_table_id 202) || _pbr_v6_table=
                                case "$_pbr_v4_table:$_pbr_v6_table" in *[!0-9:]*|:*) return 1 ;; esac
                                [ "$_ss_pcc_id" = "$_pbr_v4_table" ] && _ss_pcc_free=0
                                [ "$_ss_pcc_id" = "$_pbr_v6_table" ] && _ss_pcc_free=0
                        fi
                        for _ss_pcc_family in 4 6; do
                                _ss_pcc_routes=$(ip "-$_ss_pcc_family" route show table "$_ss_pcc_id" 2>/dev/null) || return 1
                                [ -z "$_ss_pcc_routes" ] || _ss_pcc_free=0
                                _ss_pcc_rules=$(ip "-$_ss_pcc_family" rule show 2>/dev/null) || return 1
                                printf '%s\n' "$_ss_pcc_rules" | grep -E "(lookup|table)[[:space:]]+$((_ss_pcc_id))( |$)" >/dev/null 2>&1 && _ss_pcc_free=0
                        done
                        _ss_pcc_offset=$((_ss_pcc_offset + 1))
                done
                [ "$_ss_pcc_free" = 1 ] && { printf '%s\n' "$_ss_pcc_base"; return 0; }
        done
        printf 'No contiguous free route-table range found in %s-%s.\n' "$SS_PCC_TABLE_MIN" "$SS_PCC_TABLE_MAX" >&2
        return 1
}

ss_pcc_find_priority_base() {
        _ss_pcc_rules4=$(ip -4 rule show 2>/dev/null) || return 1
        _ss_pcc_rules6=$(ip -6 rule show 2>/dev/null) || return 1
        _ss_pcc_max=$(printf '%s\n%s\n' "$_ss_pcc_rules4" "$_ss_pcc_rules6" | awk '
                {
                        p=$1
                        sub(/:$/, "", p)
                        if (p ~ /^[0-9]+$/ && p < 32766 && p > max) max=p
                }
                END { print (max + 1) }
        ')
        case "$_ss_pcc_max" in ''|*[!0-9]*) return 1 ;; esac
        # Preserve PBR precedence even when its service is stopped and its
        # runtime rules are temporarily absent.
        if ss_package_installed pbr; then
                _ss_pcc_pbr_priority=$(ss_mark_read_setting pbr.config.rule_priority 30000) || _ss_pcc_pbr_priority=
                case "$_ss_pcc_pbr_priority" in ''|*[!0-9]*)
                        printf 'PCC reservation refused: PBR rule_priority is invalid or unavailable.\n' >&2
                        return 1
                        ;;
                esac
                [ "$_ss_pcc_pbr_priority" -le "$SS_PCC_PRIORITY_MAX" ] || return 1
                [ "$_ss_pcc_max" -gt "$_ss_pcc_pbr_priority" ] || _ss_pcc_max=$((_ss_pcc_pbr_priority + 1))
        fi
        while [ "$((_ss_pcc_max + $1 - 1))" -le "$SS_PCC_PRIORITY_MAX" ]; do
                _ss_pcc_free=1
                _ss_pcc_offset=0
                while [ "$_ss_pcc_offset" -lt "$1" ]; do
                        _ss_pcc_candidate=$((_ss_pcc_max + _ss_pcc_offset))
                        ss_pcc_declared_resource_conflict rule_priority "$_ss_pcc_candidate" && _ss_pcc_free=0
                        _ss_pcc_offset=$((_ss_pcc_offset + 1))
                done
                [ "$_ss_pcc_free" = 1 ] && { printf '%s\n' "$_ss_pcc_max"; return 0; }
                _ss_pcc_max=$((_ss_pcc_max + 1))
        done
        printf 'No contiguous RPDB priority range remains after existing IPv4/IPv6 rules and declared owners.\n' >&2
        return 1
}

ss_pcc_mark_plan() {
        _ss_pcc_lanes=${1:-4}
        ss_pcc_valid_lanes "$_ss_pcc_lanes" || {
                printf 'PCC lane count must be 2, 3 or 4.\n' >&2
                return 2
        }
        ss_pcc_manager_guard || return 1
        _ss_pcc_mask=$SS_PCC_MARK_MASK_DEFAULT
        ss_mark_hex_mask_valid "$_ss_pcc_mask" || return 1
        ss_pcc_external_mask_audit "$_ss_pcc_mask" || return 1
        ss_pcc_runtime_ip_rule_audit "$_ss_pcc_mask" || return 1
        ss_pcc_runtime_nft_audit "$_ss_pcc_mask" || return 1
        ss_pcc_runtime_legacy_audit "$_ss_pcc_mask" || return 1
        ss_has ip || { printf 'iproute2 unavailable; refusing PCC resource allocation.\n' >&2; return 1; }
        SS_PCC_PLAN_TABLE_BASE=$(ss_pcc_find_table_range "$_ss_pcc_lanes") || return 1
        SS_PCC_PLAN_PRIORITY_BASE=$(ss_pcc_find_priority_base "$_ss_pcc_lanes") || return 1
        SS_PCC_PLAN_LANES=$_ss_pcc_lanes
        SS_PCC_PLAN_MASK=$_ss_pcc_mask
        set -- $SS_PCC_MARK_VALUES
        _ss_pcc_index=1
        printf 'Suite PCC mark reservation plan (no runtime state changed)\n'
        printf 'Mark mask: %s\n' "$SS_PCC_PLAN_MASK"
        printf 'Route-table base: %s\n' "$SS_PCC_PLAN_TABLE_BASE"
        printf 'RPDB priority base: %s\n' "$SS_PCC_PLAN_PRIORITY_BASE"
        printf 'Uplinks reserved: %s\n' "$SS_PCC_PLAN_LANES"
        while [ "$_ss_pcc_index" -le "$_ss_pcc_lanes" ]; do
                _ss_pcc_value=$1
                shift
                printf '  lane %s: mark=%s table=%s priority=%s\n' "$_ss_pcc_index" "$_ss_pcc_value" "$((SS_PCC_PLAN_TABLE_BASE + _ss_pcc_index - 1))" "$((SS_PCC_PLAN_PRIORITY_BASE + _ss_pcc_index - 1))"
                _ss_pcc_index=$((_ss_pcc_index + 1))
        done
        printf 'External PBR: disjoint/absent; mwan3/mwan4/ISP-Split: absent; live mark selectors: audited.\n'
        printf 'This reserves identifiers for the future Suite PCC dataplane; no routes or nftables rules are installed.\n'
}

ss_pcc_mark_reserve() {
        _ss_pcc_lanes=${1:-4}
        [ -z "$(uci -q get "$SS_PCC_RESERVATION" 2>/dev/null)" ] || {
                printf 'A Suite PCC mark reservation already exists; inspect status or release it first.\n' >&2
                return 1
        }
        ss_pcc_mark_plan "$_ss_pcc_lanes" || return $?
        uci -q set "$SS_PCC_RESERVATION=mark_allocation" &&
        uci -q set "$SS_PCC_RESERVATION.enabled=1" &&
        uci -q set "$SS_PCC_RESERVATION.owner=stealth-suite-pcc" &&
        uci -q set "$SS_PCC_RESERVATION.mark_mask=$SS_PCC_PLAN_MASK" &&
        uci -q set "$SS_PCC_RESERVATION.table_base=$SS_PCC_PLAN_TABLE_BASE" &&
        uci -q set "$SS_PCC_RESERVATION.priority_base=$SS_PCC_PLAN_PRIORITY_BASE" &&
        uci -q set "$SS_PCC_RESERVATION.lanes=$SS_PCC_PLAN_LANES" || {
                uci -q revert stealth-suite >/dev/null 2>&1 || :
                printf 'Could not stage the PCC resource reservation.\n' >&2
                return 1
        }
        uci -q commit stealth-suite || {
                uci -q revert stealth-suite >/dev/null 2>&1 || :
                printf 'Could not commit the PCC resource reservation.\n' >&2
                return 1
        }
        printf 'PCC resource reservation stored in %s. No routes, rules or nftables state changed.\n' "$SS_PCC_RESERVATION"
}

ss_pcc_mark_status() {
        _ss_pcc_type=$(uci -q get "$SS_PCC_RESERVATION" 2>/dev/null) || _ss_pcc_type=
        [ "$_ss_pcc_type" = mark_allocation ] || {
                printf 'Suite PCC mark reservation: not reserved\n'
                return 0
        }
        _ss_pcc_state=$(printenv STEALTH_SUITE_PCC_STATE_DIR 2>/dev/null) || _ss_pcc_state=
        [ -n "$_ss_pcc_state" ] || _ss_pcc_state=/etc/stealth-suite/pcc
        if [ -r "$_ss_pcc_state/pending" ]; then
                _ss_pcc_record_state=pending_confirmation
        elif [ -r "$_ss_pcc_state/active.waiting" ]; then
                _ss_pcc_record_state=confirmed_waiting_for_route
        elif [ -r "$_ss_pcc_state/active" ]; then
                _ss_pcc_record_state=confirmed_record
        else
                _ss_pcc_record_state=inactive
        fi
        printf 'Suite PCC mark reservation: present (advisory UCI reservation)\n'
        printf '  profile_record_state=%s (not a live dataplane check; use multiwan pcc status)\n' "$_ss_pcc_record_state"
        for _ss_pcc_key in enabled owner mark_mask table_base priority_base lanes; do
                _ss_pcc_value=$(uci -q get "$SS_PCC_RESERVATION.$_ss_pcc_key" 2>/dev/null) || _ss_pcc_value=unknown
                printf '  %s=%s\n' "$_ss_pcc_key" "$_ss_pcc_value"
        done
}

ss_pcc_release_route_resource_audit() {
        _ss_pcc_lanes=$(uci -q get "$SS_PCC_RESERVATION.lanes" 2>/dev/null) || _ss_pcc_lanes=
        _ss_pcc_table_base=$(uci -q get "$SS_PCC_RESERVATION.table_base" 2>/dev/null) || _ss_pcc_table_base=
        _ss_pcc_priority_base=$(uci -q get "$SS_PCC_RESERVATION.priority_base" 2>/dev/null) || _ss_pcc_priority_base=
        ss_pcc_valid_lanes "$_ss_pcc_lanes" || return 1
        case "$_ss_pcc_table_base" in ''|*[!0-9]*) return 1 ;; esac
        case "$_ss_pcc_priority_base" in ''|*[!0-9]*) return 1 ;; esac
        [ "$_ss_pcc_table_base" -ge "$SS_PCC_TABLE_MIN" ] &&
                [ "$((_ss_pcc_table_base + _ss_pcc_lanes - 1))" -le "$SS_PCC_TABLE_MAX" ] || return 1
        [ "$_ss_pcc_priority_base" -ge 1 ] &&
                [ "$((_ss_pcc_priority_base + _ss_pcc_lanes - 1))" -le "$SS_PCC_PRIORITY_MAX" ] || return 1
        _ss_pcc_rules4=$(ip -4 rule show 2>/dev/null) || return 1
        _ss_pcc_rules6=$(ip -6 rule show 2>/dev/null) || return 1
        _ss_pcc_offset=0
        while [ "$_ss_pcc_offset" -lt "$_ss_pcc_lanes" ]; do
                _ss_pcc_table=$((_ss_pcc_table_base + _ss_pcc_offset))
                _ss_pcc_priority=$((_ss_pcc_priority_base + _ss_pcc_offset))
                for _ss_pcc_family in 4 6; do
                        _ss_pcc_routes=$(ip "-$_ss_pcc_family" route show table "$_ss_pcc_table" 2>/dev/null) || {
                                printf 'Cannot inspect reserved route table %s; refusing release.\\n' "$_ss_pcc_table" >&2
                                return 1
                        }
                        [ -z "$_ss_pcc_routes" ] || {
                                printf 'Refusing to release: route table %s is now in use.\\n' "$_ss_pcc_table" >&2
                                return 1
                        }
                        _ss_pcc_rules=$(ip "-$_ss_pcc_family" rule show 2>/dev/null) || return 1
                        if printf '%s\\n' "$_ss_pcc_rules" | grep -E "^${_ss_pcc_priority}:| (lookup|table)[[:space:]]+${_ss_pcc_table}([[:space:]]|$)" >/dev/null 2>&1; then
                                printf 'Refusing to release: RPDB priority %s or route table %s is now referenced.\\n' "$_ss_pcc_priority" "$_ss_pcc_table" >&2
                                return 1
                        fi
                done
                ss_pcc_declared_resource_conflict routing_table "$_ss_pcc_table" && {
                        printf 'Refusing to release: route table %s is now declared by another backend.\\n' "$_ss_pcc_table" >&2
                        return 1
                }
                ss_pcc_declared_resource_conflict rule_priority "$_ss_pcc_priority" && {
                        printf 'Refusing to release: RPDB priority %s is now declared by another backend.\\n' "$_ss_pcc_priority" >&2
                        return 1
                }
                _ss_pcc_offset=$((_ss_pcc_offset + 1))
        done
}

ss_pcc_mark_release() {
        _ss_pcc_type=$(uci -q get "$SS_PCC_RESERVATION" 2>/dev/null) || _ss_pcc_type=
        _ss_pcc_state=$(printenv STEALTH_SUITE_PCC_STATE_DIR 2>/dev/null) || _ss_pcc_state=
        [ -n "$_ss_pcc_state" ] || _ss_pcc_state=/etc/stealth-suite/pcc
        if [ -r "$_ss_pcc_state/active" ] || [ -r "$_ss_pcc_state/pending" ]; then
                printf 'Refusing to release PCC resources while a confirmed or pending PCC profile record exists. Disable/rollback the profile first.\\n' >&2
                return 1
        fi
        [ "$_ss_pcc_type" = mark_allocation ] || {
                printf 'No Suite PCC mark reservation exists.\n'
                return 0
        }
        if nft list table inet stealth_suite_pcc >/dev/null 2>&1; then
                printf 'Refusing to release PCC resources while inet stealth_suite_pcc exists.\n' >&2
                return 1
        fi
        _ss_pcc_mask=$(uci -q get "$SS_PCC_RESERVATION.mark_mask" 2>/dev/null) || _ss_pcc_mask=
        ss_mark_hex_mask_valid "$_ss_pcc_mask" || {
                printf 'Reservation mask is invalid; inspect it manually rather than deleting it.\n' >&2
                return 1
        }
        ss_pcc_manager_guard || return 1
        ss_pcc_release_route_resource_audit || return 1
        ss_pcc_runtime_ip_rule_audit "$_ss_pcc_mask" || {
                printf 'Refusing to release a mark reservation still referenced by policy rules.\n' >&2
                return 1
        }
        ss_pcc_external_mask_audit "$_ss_pcc_mask" || return 1
        ss_pcc_runtime_nft_audit "$_ss_pcc_mask" || {
                printf 'Refusing to release a mark reservation used or ambiguously referenced by nftables.\n' >&2
                return 1
        }
        ss_pcc_runtime_legacy_audit "$_ss_pcc_mask" || {
                printf 'Refusing to release a mark reservation used or ambiguously referenced by legacy firewall rules.\n' >&2
                return 1
        }
        uci -q delete "$SS_PCC_RESERVATION" && uci -q commit stealth-suite || {
                uci -q revert stealth-suite >/dev/null 2>&1 || :
                printf 'Could not release the PCC resource reservation.\n' >&2
                return 1
        }
        printf 'Suite PCC resource reservation released.\n'
}

ss_pcc_mark_dispatch() {
        _ss_pcc_action=${1:-status}
        shift 2>/dev/null || :
        case "$_ss_pcc_action" in
                plan) ss_pcc_mark_plan "${1:-4}" ;;
                reserve) ss_pcc_mark_reserve "${1:-4}" ;;
                status) ss_pcc_mark_status ;;
                release) ss_pcc_mark_release ;;
                *) printf 'multiwan mark requires plan, reserve, status or release.\n' >&2; return 2 ;;
        esac
}
