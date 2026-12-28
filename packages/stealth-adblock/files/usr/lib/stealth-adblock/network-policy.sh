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

sa_network_policy_firewall_dns_audit() {
        _snpf_file=$1
        if ! uci -q show stealth-suite > "$_snpf_file" 2>/dev/null; then
                : > "$_snpf_file" 2>/dev/null || :
                printf 'suite_firewall_config=unavailable\n'
                printf 'dns_redirect_configured_count=0\n'
                printf 'dns_redirect_runtime_state=not_verified\n'
                return 0
        fi
        _snpf_module=$(sa_network_policy_get stealth-suite.firewall.enabled)
        case "$_snpf_module" in 0|1) ;; *) _snpf_module=unknown ;; esac
        printf 'suite_firewall_config=present\n'
        printf 'firewall_module_enabled=%s\n' "$_snpf_module"
        _snpf_sections=$(sed -n 's/^stealth-suite\.\([A-Za-z0-9_-][A-Za-z0-9_-]*\)=nat_rule$/\1/p' "$_snpf_file")
        _snpf_count=0
        for _snpf_section in $_snpf_sections; do
                sa_valid_id "$_snpf_section" || continue
                [ "$(sa_network_policy_get "stealth-suite.$_snpf_section.enabled")" = 1 ] || continue
                [ "$(sa_network_policy_get "stealth-suite.$_snpf_section.action")" = redirect ] || continue
                [ "$(sa_network_policy_get "stealth-suite.$_snpf_section.dport")" = 53 ] || continue
                _snpf_iif=$(sa_network_policy_clean "$(sa_network_policy_get "stealth-suite.$_snpf_section.iifname")")
                _snpf_group=$(sa_network_policy_clean "$(sa_network_policy_get "stealth-suite.$_snpf_section.iif_group")")
                [ -n "$_snpf_iif" ] || [ -n "$_snpf_group" ] || continue
                if [ -n "$_snpf_iif" ] && [ -n "$_snpf_group" ]; then
                        _snpf_scope=invalid_device_and_group
                elif [ -n "$_snpf_group" ]; then
                        _snpf_scope=group:$_snpf_group
                else
                        _snpf_scope=device:$_snpf_iif
                fi
                _snpf_family=$(sa_network_policy_clean "$(sa_network_policy_get "stealth-suite.$_snpf_section.family")")
                _snpf_proto=$(sa_network_policy_clean "$(sa_network_policy_get "stealth-suite.$_snpf_section.protocol")")
                _snpf_target=$(sa_network_policy_clean "$(sa_network_policy_get "stealth-suite.$_snpf_section.to_port")")
                [ -n "$_snpf_family" ] || _snpf_family=unknown
                [ -n "$_snpf_proto" ] || _snpf_proto=unknown
                [ -n "$_snpf_target" ] || _snpf_target=unspecified
                case "$_snpf_proto" in
                        tcp_udp) _snpf_coverage=both_tcp_udp ;;
                        tcp|udp) _snpf_coverage=single_transport_only ;;
                        *) _snpf_coverage=unsupported_or_unset ;;
                esac
                _snpf_count=$((_snpf_count + 1))
                printf 'dns_redirect_%s_family=%s\n' "$_snpf_section" "$_snpf_family"
                printf 'dns_redirect_%s_protocol=%s\n' "$_snpf_section" "$_snpf_proto"
                printf 'dns_redirect_%s_transport_coverage=%s\n' "$_snpf_section" "$_snpf_coverage"
                printf 'dns_redirect_%s_input_scope=%s\n' "$_snpf_section" "$_snpf_scope"
                printf 'dns_redirect_%s_target_port=%s\n' "$_snpf_section" "$_snpf_target"
        done
        printf 'dns_redirect_configured_count=%s\n' "$_snpf_count"
        # UCI configuration is not runtime proof. Never infer that nftables
        # loaded the redirect or that a resolver is listening on its target.
        printf 'dns_redirect_runtime_state=not_verified\n'
}

sa_network_policy_port_spec_valid() {
        awk -v spec="$1" 'BEGIN {
                if (spec ~ /^[0-9]+$/) exit !(spec + 0 >= 1 && spec + 0 <= 65535)
                if (spec ~ /^[0-9]+-[0-9]+$/) {
                        split(spec, bounds, "-")
                        exit !(bounds[1] + 0 >= 1 && bounds[1] + 0 <= 65535 &&
                               bounds[2] + 0 >= 1 && bounds[2] + 0 <= 65535 &&
                               bounds[1] + 0 <= bounds[2] + 0)
                }
                exit 1
        }'
}

sa_network_policy_port_contains() {
        awk -v spec="$1" -v port="$2" 'BEGIN {
                if (port !~ /^[0-9]+$/) exit 1
                if (spec ~ /^[0-9]+$/) exit !(spec + 0 == port + 0)
                if (spec ~ /^[0-9]+-[0-9]+$/) {
                        split(spec, bounds, "-")
                        exit !(bounds[1] + 0 <= port + 0 && port + 0 <= bounds[2] + 0)
                }
                exit 1
        }'
}

# Configuration evidence only: explicit bridge-forward drop rules for TCP/UDP
# destination ports. Does not inspect DNS/TLS/QUIC payloads or infer coverage
# for arbitrary bridged traffic.
# Configuration and live evidence for explicit bridge-forward DNS-port guards.
# Counters are rule counters, not unique DNS packet totals; overlapping rules can
# count the same packet more than once. No payload inspection is performed.
sa_network_policy_bridge_dns_audit() {
        _snpb_file=$1
        _snpb_stats=${2:-}
        if [ -s "$_snpb_file" ]; then
                _snpb_enabled=$(sa_network_policy_get stealth-suite.bridge_firewall.enabled)
                case "$_snpb_enabled" in 0|1) ;; *) _snpb_enabled=unknown ;; esac
        else
                _snpb_enabled=unknown
        fi
        _snpb_table_state=not_checked
        _snpb_stats_available=0
        SA_BRIDGE_RUNTIME_AUDIT_STATUS=not_checked
        if [ -n "$_snpb_stats" ] && [ -r "$_snpb_stats" ]; then
                _snpb_stats_mode=$(awk -F= '$1=="bridge_stats" {print substr($0,index($0,"=")+1); exit}' "$_snpb_stats")
                _snpb_table_state=$(awk -F= '$1=="bridge_table_state" {print substr($0,index($0,"=")+1); exit}' "$_snpb_stats")
                case "$_snpb_table_state" in managed|absent|foreign|error) ;; *) _snpb_table_state=unknown ;; esac
                case "$_snpb_table_state" in
                        managed)
                                [ "$_snpb_stats_mode" = read_only ] && {
                                        _snpb_stats_available=1
                                        SA_BRIDGE_RUNTIME_AUDIT_STATUS=complete
                                }
                                ;;
                        absent)
                                [ "$_snpb_stats_mode" = read_only ] && {
                                        _snpb_stats_available=1
                                        SA_BRIDGE_RUNTIME_AUDIT_STATUS=table_absent
                                }
                                ;;
                        foreign|error) SA_BRIDGE_RUNTIME_AUDIT_STATUS=unavailable_or_refused ;;
                        *) SA_BRIDGE_RUNTIME_AUDIT_STATUS=unknown ;;
                esac
        fi
        printf 'encrypted_dns_bridge_firewall_enabled=%s\n' "$_snpb_enabled"
        printf 'encrypted_dns_bridge_runtime_table_state=%s\n' "$_snpb_table_state"

        _snpb_rule_sections=$(sed -n 's/^stealth-suite\.\([A-Za-z0-9_-][A-Za-z0-9_-]*\)=bridge_rule$/\1/p' "$_snpb_file" 2>/dev/null)
        _snpb_configured=0
        _snpb_selected=0
        _snpb_runtime_loaded=0
        _snpb_runtime_not_loaded=0
        _snpb_runtime_not_instrumented=0
        _snpb_runtime_unknown=0
        _snpb_runtime_not_checked=0
        _snpb_tcp853=not_selected
        _snpb_udp853=not_selected
        _snpb_tcp443=not_selected
        _snpb_udp443=not_selected
        _snpb_udp784=not_selected
        _snpb_udp8853=not_selected
        _snpb_custom=0
        for _snpb_id in $_snpb_rule_sections; do
                sa_valid_id "$_snpb_id" || continue
                [ "$(sa_network_policy_get "stealth-suite.$_snpb_id.enabled")" = 1 ] || continue
                _snpb_action=$(sa_network_policy_clean "$(sa_network_policy_get "stealth-suite.$_snpb_id.action")")
                _snpb_protocol=$(sa_network_policy_clean "$(sa_network_policy_get "stealth-suite.$_snpb_id.protocol")")
                _snpb_dport=$(sa_network_policy_clean "$(sa_network_policy_get "stealth-suite.$_snpb_id.dport")")
                _snpb_chain=$(sa_network_policy_clean "$(sa_network_policy_get "stealth-suite.$_snpb_id.chain")")
                _snpb_iif=$(sa_network_policy_clean "$(sa_network_policy_get "stealth-suite.$_snpb_id.iifname")")
                _snpb_oif=$(sa_network_policy_clean "$(sa_network_policy_get "stealth-suite.$_snpb_id.oifname")")
                [ "$_snpb_action" = drop ] || continue
                [ "$_snpb_chain" = forward ] || continue
                case "$_snpb_protocol" in tcp|udp|tcp_udp) ;; *) continue ;; esac
                sa_network_policy_port_spec_valid "$_snpb_dport" || continue
                [ -n "$_snpb_iif" ] || continue
                _snpb_configured=$((_snpb_configured + 1))
                if [ "$_snpb_enabled" = 1 ]; then
                        _snpb_selected=$((_snpb_selected + 1))
                        if sa_network_policy_port_contains "$_snpb_dport" 853; then
                                case "$_snpb_protocol" in tcp|tcp_udp) _snpb_tcp853=configured ;; esac
                                case "$_snpb_protocol" in udp|tcp_udp) _snpb_udp853=configured ;; esac
                        fi
                        if sa_network_policy_port_contains "$_snpb_dport" 443; then
                                case "$_snpb_protocol" in tcp|tcp_udp) _snpb_tcp443=configured ;; esac
                                case "$_snpb_protocol" in udp|tcp_udp) _snpb_udp443=configured ;; esac
                        fi
                        case "$_snpb_protocol" in
                                udp|tcp_udp)
                                        if sa_network_policy_port_contains "$_snpb_dport" 784; then
                                                _snpb_udp784=configured
                                        fi
                                        if sa_network_policy_port_contains "$_snpb_dport" 8853; then
                                                _snpb_udp8853=configured
                                        fi
                                        ;;
                        esac
                        if ! sa_network_policy_port_contains "$_snpb_dport" 53 &&
                           ! sa_network_policy_port_contains "$_snpb_dport" 853 &&
                           ! sa_network_policy_port_contains "$_snpb_dport" 443; then
                                _snpb_custom=$((_snpb_custom + 1))
                        fi
                fi
                [ -n "$_snpb_oif" ] || _snpb_oif=any

                _snpb_runtime_state=not_checked
                _snpb_runtime_action=unknown
                _snpb_packets=unknown
                _snpb_bytes=unknown
                if [ "$_snpb_stats_available" = 1 ]; then
                        _snpb_runtime_state=$(awk -F= -v key="bridge_rule_${_snpb_id}_runtime_state" '$1==key {print substr($0,index($0,"=")+1); found=1; exit} END {if (!found) exit 1}' "$_snpb_stats") || :
                        _snpb_runtime_action=$(awk -F= -v key="bridge_rule_${_snpb_id}_action" '$1==key {print substr($0,index($0,"=")+1); found=1; exit} END {if (!found) exit 1}' "$_snpb_stats") || :
                        _snpb_packets=$(awk -F= -v key="bridge_rule_${_snpb_id}_packets" '$1==key {print substr($0,index($0,"=")+1); found=1; exit} END {if (!found) exit 1}' "$_snpb_stats") || :
                        _snpb_bytes=$(awk -F= -v key="bridge_rule_${_snpb_id}_bytes" '$1==key {print substr($0,index($0,"=")+1); found=1; exit} END {if (!found) exit 1}' "$_snpb_stats") || :
                        case "$_snpb_runtime_state" in loaded|not_loaded|not_instrumented|ambiguous|unknown) ;; *) _snpb_runtime_state=unknown ;; esac
                        case "$_snpb_runtime_action" in drop|accept|unknown) ;; *) _snpb_runtime_action=unknown ;; esac
                        case "$_snpb_packets" in ''|*[!0-9]*) _snpb_packets=unknown ;; esac
                        case "$_snpb_bytes" in ''|*[!0-9]*) _snpb_bytes=unknown ;; esac
                        case "$_snpb_runtime_state" in
                                loaded)
                                        if [ "$_snpb_runtime_action" = drop ]; then _snpb_runtime_loaded=$((_snpb_runtime_loaded + 1))
                                        else _snpb_runtime_unknown=$((_snpb_runtime_unknown + 1)); fi
                                        ;;
                                not_loaded) _snpb_runtime_not_loaded=$((_snpb_runtime_not_loaded + 1)) ;;
                                not_instrumented) _snpb_runtime_not_instrumented=$((_snpb_runtime_not_instrumented + 1)) ;;
                                *) _snpb_runtime_unknown=$((_snpb_runtime_unknown + 1)) ;;
                        esac
                else
                        _snpb_runtime_not_checked=$((_snpb_runtime_not_checked + 1))
                fi
                printf 'encrypted_dns_bridge_rule_%s_protocol=%s\n' "$_snpb_id" "$_snpb_protocol"
                printf 'encrypted_dns_bridge_rule_%s_dport=%s\n' "$_snpb_id" "$_snpb_dport"
                printf 'encrypted_dns_bridge_rule_%s_iifname=%s\n' "$_snpb_id" "$_snpb_iif"
                printf 'encrypted_dns_bridge_rule_%s_oifname=%s\n' "$_snpb_id" "$_snpb_oif"
                printf 'encrypted_dns_bridge_rule_%s_runtime_state=%s\n' "$_snpb_id" "$_snpb_runtime_state"
                printf 'encrypted_dns_bridge_rule_%s_action=%s\n' "$_snpb_id" "$_snpb_runtime_action"
                printf 'encrypted_dns_bridge_rule_%s_packets=%s\n' "$_snpb_id" "$_snpb_packets"
                printf 'encrypted_dns_bridge_rule_%s_bytes=%s\n' "$_snpb_id" "$_snpb_bytes"
        done
        case "$_snpb_enabled" in
                0)
                        _snpb_udp784=disabled
                        _snpb_udp8853=disabled
                        _snpb_alt_doq=disabled
                        ;;
                unknown)
                        _snpb_udp784=unknown
                        _snpb_udp8853=unknown
                        _snpb_alt_doq=unknown
                        ;;
                1)
                        if [ "$_snpb_udp784" = configured ] && [ "$_snpb_udp8853" = configured ]; then
                                _snpb_alt_doq=both_ports_configured
                        elif [ "$_snpb_udp784" = configured ] || [ "$_snpb_udp8853" = configured ]; then
                                _snpb_alt_doq=one_port_configured
                        else
                                _snpb_alt_doq=none_configured
                        fi
                        ;;
        esac
        printf 'encrypted_dns_bridge_port_rules_configured=%s\n' "$_snpb_configured"
        printf 'encrypted_dns_bridge_port_rules_selected=%s\n' "$_snpb_selected"
        printf 'encrypted_dns_bridge_tcp_853=%s\n' "$_snpb_tcp853"
        printf 'encrypted_dns_bridge_udp_853=%s\n' "$_snpb_udp853"
        printf 'encrypted_dns_bridge_tcp_443=%s\n' "$_snpb_tcp443"
        printf 'encrypted_dns_bridge_udp_443=%s\n' "$_snpb_udp443"
        printf 'encrypted_dns_bridge_udp_784=%s\n' "$_snpb_udp784"
        printf 'encrypted_dns_bridge_udp_8853=%s\n' "$_snpb_udp8853"
        printf 'encrypted_dns_bridge_alt_doq=%s\n' "$_snpb_alt_doq"
        printf 'encrypted_dns_bridge_doq_payload_detection=not_available\n'
        printf 'encrypted_dns_bridge_custom_port_rule_count=%s\n' "$_snpb_custom"
        printf 'encrypted_dns_bridge_runtime_loaded_drop_rules=%s\n' "$_snpb_runtime_loaded"
        printf 'encrypted_dns_bridge_runtime_not_loaded_rules=%s\n' "$_snpb_runtime_not_loaded"
        printf 'encrypted_dns_bridge_runtime_not_instrumented_rules=%s\n' "$_snpb_runtime_not_instrumented"
        printf 'encrypted_dns_bridge_runtime_unknown_rules=%s\n' "$_snpb_runtime_unknown"
        printf 'encrypted_dns_bridge_runtime_not_checked_rules=%s\n' "$_snpb_runtime_not_checked"
        printf 'encrypted_dns_bridge_counter_semantics=per_rule_cumulative_may_overlap\n'
        case "$_snpb_enabled" in
                0) _snpb_coverage=disabled ;;
                unknown) _snpb_coverage=unknown ;;
                1) [ "$_snpb_selected" -gt 0 ] && _snpb_coverage=selected_bridge_port_guards || _snpb_coverage=not_covered ;;
        esac
        printf 'encrypted_dns_bridged_traffic=%s\n' "$_snpb_coverage"
        if [ "$_snpb_enabled" = unknown ]; then
                printf 'encrypted_dns_bridge_coverage_basis=unknown\n'
        elif [ "$_snpb_stats_available" = 1 ] && [ "$_snpb_table_state" = managed ]; then
                printf 'encrypted_dns_bridge_coverage_basis=UCI_configuration_and_per_rule_counters\n'
        elif [ "$_snpb_stats_available" = 1 ] && [ "$_snpb_table_state" = absent ]; then
                printf 'encrypted_dns_bridge_coverage_basis=UCI_configuration_and_runtime_state\n'
        else
                printf 'encrypted_dns_bridge_coverage_basis=UCI_configuration_only\n'
        fi
        printf 'encrypted_dns_bridge_https_doh_payload_detection=not_available\n'
        printf 'encrypted_dns_bridge_unlisted_alternate_ports=not_covered\n'
        printf 'encrypted_dns_bridge_vpn_tunnels=not_covered\n'
}

sa_network_policy_tunnel_inventory() {
        _snpb_inventory=$1
        _snpb_unavailable_reason=${2:-unavailable}
        case "$_snpb_unavailable_reason" in
                unavailable|command_failed|core_cli_missing) ;;
                *) _snpb_unavailable_reason=unavailable ;;
        esac
        if [ ! -r "$_snpb_inventory" ]; then
                printf 'encrypted_dns_tunnel_inventory_status=%s\n' "$_snpb_unavailable_reason"
                printf 'encrypted_dns_tunnel_interfaces_detected=unknown\n'
                printf 'encrypted_dns_tunnel_interfaces_bridged=unknown\n'
                printf 'encrypted_dns_tunnel_policy_scope=not_assessed\n'
                printf 'encrypted_dns_overlay_inventory_status=%s\n' "$_snpb_unavailable_reason"
                printf 'encrypted_dns_overlay_interfaces_detected=unknown\n'
                return 0
        fi
        awk '
                function field_value(prefix, value) {
                        if (substr(value, 1, length(prefix)) == prefix)
                                return substr(value, length(prefix) + 1)
                        return ""
                }
                {
                        name=""; kind=""; master="-"
                        for (i=1; i<=NF; i++) {
                                value=field_value("name=", $i); if (value != "") name=value
                                value=field_value("kind=", $i); if (value != "") kind=value
                                value=field_value("master=", $i); if (value != "") master=value
                        }
                        if (name !~ /^[A-Za-z0-9_.:-]+$/ ||
                            kind !~ /^[A-Za-z0-9_-]+$/) next
                        if (kind == "wireguard" || kind == "tun" || kind == "tap" ||
                            kind == "gre-tunnel" || kind == "gretap" ||
                            kind == "ipip-tunnel" || kind == "sit-tunnel") {
                                tunnel++
                                if (master != "" && master != "-") bridged++
                                if (tunnel <= 64)
                                        printf "encrypted_dns_tunnel_interface_%d_name=%s\nencrypted_dns_tunnel_interface_%d_kind=%s\nencrypted_dns_tunnel_interface_%d_bridge_master=%s\n",
                                                tunnel, name, tunnel, kind, tunnel, master
                        } else if (kind == "vxlan" || kind == "geneve" ||
                                   kind == "erspan-tunnel" || kind == "macsec" ||
                                   kind == "batman-adv") {
                                overlay++
                                if (overlay <= 64)
                                        printf "encrypted_dns_overlay_interface_%d_name=%s\nencrypted_dns_overlay_interface_%d_kind=%s\nencrypted_dns_overlay_interface_%d_bridge_master=%s\n",
                                                overlay, name, overlay, kind, overlay, master
                        }
                }
                END {
                        printf "encrypted_dns_tunnel_inventory_status=available\n"
                        printf "encrypted_dns_tunnel_interfaces_detected=%d\n", tunnel+0
                        printf "encrypted_dns_tunnel_interfaces_bridged=%d\n", bridged+0
                        printf "encrypted_dns_tunnel_policy_scope=not_assessed\n"
                        printf "encrypted_dns_tunnel_payload_detection=not_available\n"
                        printf "encrypted_dns_overlay_inventory_status=available\n"
                        printf "encrypted_dns_overlay_interfaces_detected=%d\n", overlay+0
                        printf "encrypted_dns_overlay_policy_scope=not_assessed\n"
                }
        ' "$_snpb_inventory"
        printf 'encrypted_dns_tunnel_inventory_basis=read_only_sysfs_iproute2_interface_classification\n'
        printf 'encrypted_dns_tunnel_inventory_is_policy_proof=0\n'
}


# Correlate the selected forward-egress interface group with the read-only
# tunnel inventory. Static device members can be matched exactly. Logical
# network members are counted but deliberately remain unresolved here because
# their current L3 device must be obtained from live netifd state.
sa_network_policy_forward_egress_tunnel_audit() {
        _snpv_snapshot=$1
        _snpv_inventory=$2
        _snpv_module=$3
        _snpv_enabled=$4
        _snpv_group=$(sa_network_policy_clean "$5")
        _snpv_has_ports=$6
        _snpv_state=not_covered
        if [ "$_snpv_module" != 1 ]; then
                if [ "$_snpv_module" = 0 ]; then _snpv_state=module_disabled; else _snpv_state=unknown_module_state; fi
                printf 'encrypted_dns_forward_egress_group_membership=%s\n' "$_snpv_state"
                printf 'encrypted_dns_forward_egress_group_member_count=unknown\n'
                printf 'encrypted_dns_forward_egress_group_device_member_count=unknown\n'
                printf 'encrypted_dns_forward_egress_group_resolution_status=not_assessed\n'
                printf 'encrypted_dns_forward_egress_group_network_member_count=unknown\n'
                printf 'encrypted_dns_forward_egress_tunnel_member_count=unknown\n'
                printf 'encrypted_dns_forward_egress_tunnel_inventory_crosscheck=not_assessed\n'
                printf 'encrypted_dns_forward_egress_tunnel_policy_proof=0\n'
                printf 'encrypted_dns_vpn_tunnels=not_covered\n'
                return 0
        fi
        case "$_snpv_enabled" in
                1) ;;
                0) _snpv_state=guard_disabled ;;
                *) _snpv_state=unknown_guard_state ;;
        esac
        if [ "$_snpv_enabled" != 1 ]; then
                printf 'encrypted_dns_forward_egress_group_membership=%s\n' "$_snpv_state"
                printf 'encrypted_dns_forward_egress_group_member_count=unknown\n'
                printf 'encrypted_dns_forward_egress_group_device_member_count=unknown\n'
                printf 'encrypted_dns_forward_egress_group_resolution_status=not_assessed\n'
                printf 'encrypted_dns_forward_egress_group_network_member_count=unknown\n'
                printf 'encrypted_dns_forward_egress_tunnel_member_count=unknown\n'
                printf 'encrypted_dns_forward_egress_tunnel_inventory_crosscheck=not_assessed\n'
                printf 'encrypted_dns_forward_egress_tunnel_policy_proof=0\n'
                printf 'encrypted_dns_vpn_tunnels=not_covered\n'
                return 0
        fi
        case "$_snpv_has_ports" in
                1) ;;
                0)
                        printf 'encrypted_dns_forward_egress_group_membership=no_port_selectors_configured\n'
                        printf 'encrypted_dns_forward_egress_group_member_count=unknown\n'
                printf 'encrypted_dns_forward_egress_group_device_member_count=unknown\n'
                printf 'encrypted_dns_forward_egress_group_resolution_status=not_assessed\n'
                        printf 'encrypted_dns_forward_egress_group_network_member_count=unknown\n'
                        printf 'encrypted_dns_forward_egress_tunnel_member_count=unknown\n'
                        printf 'encrypted_dns_forward_egress_tunnel_inventory_crosscheck=not_assessed\n'
                        printf 'encrypted_dns_forward_egress_tunnel_policy_proof=0\n'
                        printf 'encrypted_dns_vpn_tunnels=not_covered\n'
                        return 0
                        ;;
                *)
                        printf 'encrypted_dns_forward_egress_group_membership=unknown_port_selectors\n'
                        printf 'encrypted_dns_forward_egress_group_member_count=unknown\n'
                printf 'encrypted_dns_forward_egress_group_device_member_count=unknown\n'
                printf 'encrypted_dns_forward_egress_group_resolution_status=not_assessed\n'
                        printf 'encrypted_dns_forward_egress_group_network_member_count=unknown\n'
                        printf 'encrypted_dns_forward_egress_tunnel_member_count=unknown\n'
                        printf 'encrypted_dns_forward_egress_tunnel_inventory_crosscheck=not_assessed\n'
                        printf 'encrypted_dns_forward_egress_tunnel_policy_proof=0\n'
                        printf 'encrypted_dns_vpn_tunnels=not_covered\n'
                        return 0
                        ;;
        esac
        if ! sa_valid_id "$_snpv_group"; then
                printf 'encrypted_dns_forward_egress_group_membership=group_unset_or_invalid\n'
                printf 'encrypted_dns_forward_egress_group_member_count=unknown\n'
                printf 'encrypted_dns_forward_egress_group_device_member_count=unknown\n'
                printf 'encrypted_dns_forward_egress_group_resolution_status=not_assessed\n'
                printf 'encrypted_dns_forward_egress_group_network_member_count=unknown\n'
                printf 'encrypted_dns_forward_egress_tunnel_member_count=unknown\n'
                printf 'encrypted_dns_forward_egress_tunnel_inventory_crosscheck=not_assessed\n'
                printf 'encrypted_dns_forward_egress_tunnel_policy_proof=0\n'
                printf 'encrypted_dns_vpn_tunnels=not_covered\n'
                return 0
        fi
        if [ ! -r "$_snpv_snapshot" ] ||
           ! grep -Fx "stealth-suite.$_snpv_group=interface_group" "$_snpv_snapshot" >/dev/null 2>&1; then
                printf 'encrypted_dns_forward_egress_group_membership=group_not_found_in_uci_snapshot\n'
                printf 'encrypted_dns_forward_egress_group_member_count=unknown\n'
                printf 'encrypted_dns_forward_egress_group_device_member_count=unknown\n'
                printf 'encrypted_dns_forward_egress_group_resolution_status=not_assessed\n'
                printf 'encrypted_dns_forward_egress_group_network_member_count=unknown\n'
                printf 'encrypted_dns_forward_egress_tunnel_member_count=unknown\n'
                printf 'encrypted_dns_forward_egress_tunnel_inventory_crosscheck=not_assessed\n'
                printf 'encrypted_dns_forward_egress_tunnel_policy_proof=0\n'
                printf 'encrypted_dns_vpn_tunnels=not_covered\n'
                return 0
        fi
        _snpv_group_enabled=$(sa_network_policy_get "stealth-suite.$_snpv_group.enabled")
        case "$_snpv_group_enabled" in
                1) ;;
                0)
                        printf 'encrypted_dns_forward_egress_group_membership=group_disabled\n'
                        printf 'encrypted_dns_forward_egress_group_member_count=unknown\n'
                printf 'encrypted_dns_forward_egress_group_device_member_count=unknown\n'
                printf 'encrypted_dns_forward_egress_group_resolution_status=not_assessed\n'
                        printf 'encrypted_dns_forward_egress_group_network_member_count=unknown\n'
                        printf 'encrypted_dns_forward_egress_tunnel_member_count=unknown\n'
                        printf 'encrypted_dns_forward_egress_tunnel_inventory_crosscheck=not_assessed\n'
                        printf 'encrypted_dns_forward_egress_tunnel_policy_proof=0\n'
                        printf 'encrypted_dns_vpn_tunnels=not_covered\n'
                        return 0
                        ;;
                *)
                        printf 'encrypted_dns_forward_egress_group_membership=group_enabled_state_unknown\n'
                        printf 'encrypted_dns_forward_egress_group_member_count=unknown\n'
                printf 'encrypted_dns_forward_egress_group_device_member_count=unknown\n'
                printf 'encrypted_dns_forward_egress_group_resolution_status=not_assessed\n'
                        printf 'encrypted_dns_forward_egress_group_network_member_count=unknown\n'
                        printf 'encrypted_dns_forward_egress_tunnel_member_count=unknown\n'
                        printf 'encrypted_dns_forward_egress_tunnel_inventory_crosscheck=not_assessed\n'
                        printf 'encrypted_dns_forward_egress_tunnel_policy_proof=0\n'
                        printf 'encrypted_dns_vpn_tunnels=not_covered\n'
                        return 0
                        ;;
        esac
        if [ ! -r "$_snpv_inventory" ]; then
                printf 'encrypted_dns_forward_egress_group_membership=inventory_unavailable\n'
                printf 'encrypted_dns_forward_egress_group_member_count=unknown\n'
                printf 'encrypted_dns_forward_egress_group_device_member_count=unknown\n'
                printf 'encrypted_dns_forward_egress_group_resolution_status=not_assessed\n'
                printf 'encrypted_dns_forward_egress_group_network_member_count=unknown\n'
                printf 'encrypted_dns_forward_egress_tunnel_member_count=unknown\n'
                printf 'encrypted_dns_forward_egress_tunnel_inventory_crosscheck=unavailable\n'
                printf 'encrypted_dns_forward_egress_tunnel_policy_proof=0\n'
                printf 'encrypted_dns_vpn_tunnels=not_covered\n'
                return 0
        fi
        _snpv_members=$(awk -F= -v key="stealth-suite.$_snpv_group.member" '
                $1 == key {
                        value=$2
                        gsub(/\047|"/, "", value)
                        if (value ~ /^[A-Za-z0-9_.:-]+$/) print value
                }
        ' "$_snpv_snapshot")
        _snpv_network_count=$(awk -F= -v key="stealth-suite.$_snpv_group.network" '
                $1 == key { count++ }
                END { print count+0 }
        ' "$_snpv_snapshot")
        _snpv_networks_invalid=0
        _snpv_networks=$(awk -F= -v key="stealth-suite.$_snpv_group.network" '
                $1 == key {
                        value=$2
                        gsub(/\047|"/, "", value)
                        if (length(value) < 1 || length(value) > 64 || value !~ /^[A-Za-z0-9_-]+$/)
                                invalid=1
                        else if (seen[value]++) duplicate=1
                        else print value
                }
                END { if (invalid || duplicate) exit 1 }
        ' "$_snpv_snapshot") || _snpv_networks_invalid=1
        _snpv_member_count=$(printf '%s\n' "$_snpv_members" | awk 'NF { count++ } END { print count+0 }')
        _snpv_resolved_members=
        _snpv_resolved_network_count=0
        _snpv_unresolved_network_count=0
        if [ "$_snpv_network_count" -gt 0 ]; then
                if [ "$_snpv_networks_invalid" = 1 ]; then
                        _snpv_unresolved_network_count=$_snpv_network_count
                else
                        _snpv_ubus_bin=${STEALTH_ADBLOCK_UBUS_BIN:-ubus}
                        _snpv_jsonfilter_bin=${STEALTH_ADBLOCK_JSONFILTER_BIN:-jsonfilter}
                        if command -v "$_snpv_ubus_bin" >/dev/null 2>&1 &&
                           command -v "$_snpv_jsonfilter_bin" >/dev/null 2>&1; then
                                for _snpv_network in $_snpv_networks; do
                                        _snpv_status=$("$_snpv_ubus_bin" call "network.interface.$_snpv_network" status 2>/dev/null) || _snpv_status=
                                        if [ -z "$_snpv_status" ]; then
                                                _snpv_unresolved_network_count=$((_snpv_unresolved_network_count + 1))
                                                continue
                                        fi
                                        _snpv_up=$("$_snpv_jsonfilter_bin" -s "$_snpv_status" -e '@.up' 2>/dev/null | sed -n '1p')
                                        case "$_snpv_up" in true|1) ;; *)
                                                _snpv_unresolved_network_count=$((_snpv_unresolved_network_count + 1))
                                                continue
                                                ;;
                                        esac
                                        _snpv_device=$("$_snpv_jsonfilter_bin" -s "$_snpv_status" -e '@.l3_device' 2>/dev/null | sed -n '1p')
                                        case "$_snpv_device" in ''|*[!A-Za-z0-9_.:-]*)
                                                _snpv_unresolved_network_count=$((_snpv_unresolved_network_count + 1))
                                                continue
                                                ;;
                                        esac
                                        if [ "${#_snpv_device}" -gt 15 ]; then
                                                _snpv_unresolved_network_count=$((_snpv_unresolved_network_count + 1))
                                                continue
                                        fi
                                        _snpv_resolved_network_count=$((_snpv_resolved_network_count + 1))
                                        _snpv_resolved_members="$_snpv_resolved_members $_snpv_device"
                                done
                        else
                                _snpv_unresolved_network_count=$_snpv_network_count
                        fi
                fi
        fi
        _snpv_audit_members="$_snpv_members $_snpv_resolved_members"
        awk -v members="$_snpv_audit_members" \
            -v network_count="$_snpv_network_count" \
            -v network_resolved_count="$_snpv_resolved_network_count" \
            -v network_unresolved_count="$_snpv_unresolved_network_count" \
            -v network_invalid="$_snpv_networks_invalid" \
            -v static_count="$_snpv_member_count" '
                BEGIN {
                        count=split(members, member_rows, /[[:space:]]+/)
                        for (i=1; i<=count; i++) {
                                if (member_rows[i] != "" && !member[member_rows[i]]) {
                                        member[member_rows[i]]=1
                                        device_member_count++
                                }
                        }
                }
                {
                        name=""; kind=""; master="-"
                        for (i=1; i<=NF; i++) {
                                if (substr($i,1,5) == "name=") name=substr($i,6)
                                else if (substr($i,1,5) == "kind=") kind=substr($i,6)
                                else if (substr($i,1,7) == "master=") master=substr($i,8)
                        }
                        if (name !~ /^[A-Za-z0-9_.:-]+$/ || !member[name]) next
                        if (kind == "wireguard" || kind == "tun" || kind == "tap" ||
                            kind == "gre-tunnel" || kind == "gretap" ||
                            kind == "ipip-tunnel" || kind == "sit-tunnel") {
                                matched++
                                if (matched <= 64)
                                        printf "encrypted_dns_forward_egress_tunnel_member_%d_name=%s\nencrypted_dns_forward_egress_tunnel_member_%d_kind=%s\nencrypted_dns_forward_egress_tunnel_member_%d_bridge_master=%s\n",
                                                matched, name, matched, kind, matched, master
                        }
                }
                END {
                        printf "encrypted_dns_forward_egress_group_member_count=%d\n", static_count+network_count
                        printf "encrypted_dns_forward_egress_group_device_member_count=%d\n", device_member_count+0
                        printf "encrypted_dns_forward_egress_group_static_member_count=%d\n", static_count+0
                        printf "encrypted_dns_forward_egress_group_network_member_count=%d\n", network_count+0
                        printf "encrypted_dns_forward_egress_group_network_resolved_count=%d\n", network_resolved_count+0
                        printf "encrypted_dns_forward_egress_group_network_unresolved_count=%d\n", network_unresolved_count+0
                        printf "encrypted_dns_forward_egress_tunnel_member_count=%d\n", matched+0
                        printf "encrypted_dns_forward_egress_tunnel_inventory_crosscheck=complete\n"
                        printf "encrypted_dns_forward_egress_tunnel_policy_proof=0\n"
                        if (matched > 0 && network_unresolved_count > 0) {
                                printf "encrypted_dns_forward_egress_group_membership=contains_detected_tunnel_members_with_unresolved_network_members\n"
                                if (network_invalid)
                                        printf "encrypted_dns_forward_egress_group_resolution_status=invalid_logical_network_members\n"
                                else
                                        printf "encrypted_dns_forward_egress_group_resolution_status=partial_network_members_unresolved\n"
                                printf "encrypted_dns_vpn_tunnels=detected_tunnel_members_listed_but_logical_network_members_unresolved\n"
                        } else if (matched > 0) {
                                printf "encrypted_dns_forward_egress_group_membership=contains_detected_tunnel_members\n"
                                if (network_count > 0)
                                        printf "encrypted_dns_forward_egress_group_resolution_status=complete_netifd_resolution\n"
                                else
                                        printf "encrypted_dns_forward_egress_group_resolution_status=complete_static_device_members\n"
                                printf "encrypted_dns_vpn_tunnels=detected_tunnel_devices_listed_in_forward_egress_group\n"
                        } else if (network_unresolved_count > 0 && static_count > 0) {
                                printf "encrypted_dns_forward_egress_group_membership=no_detected_tunnel_device_logical_network_members_unresolved\n"
                                if (network_invalid)
                                        printf "encrypted_dns_forward_egress_group_resolution_status=invalid_logical_network_members\n"
                                else
                                        printf "encrypted_dns_forward_egress_group_resolution_status=partial_network_members_unresolved\n"
                                printf "encrypted_dns_vpn_tunnels=no_detected_tunnel_member_and_logical_network_members_unresolved\n"
                        } else if (network_unresolved_count > 0) {
                                printf "encrypted_dns_forward_egress_group_membership=logical_network_members_not_resolved\n"
                                if (network_invalid)
                                        printf "encrypted_dns_forward_egress_group_resolution_status=invalid_logical_network_members\n"
                                else
                                        printf "encrypted_dns_forward_egress_group_resolution_status=unresolved_logical_network_members\n"
                                printf "encrypted_dns_vpn_tunnels=logical_group_members_not_resolved\n"
                        } else if (static_count > 0 || network_resolved_count > 0) {
                                printf "encrypted_dns_forward_egress_group_membership=no_detected_tunnel_member\n"
                                if (network_count > 0)
                                        printf "encrypted_dns_forward_egress_group_resolution_status=complete_netifd_resolution\n"
                                else
                                        printf "encrypted_dns_forward_egress_group_resolution_status=complete_static_device_members\n"
                                printf "encrypted_dns_vpn_tunnels=no_detected_tunnel_device_in_selected_group\n"
                        } else {
                                printf "encrypted_dns_forward_egress_group_membership=empty_group\n"
                                printf "encrypted_dns_forward_egress_group_resolution_status=complete_empty_group\n"
                                printf "encrypted_dns_vpn_tunnels=no_detected_tunnel_device_in_selected_group\n"
                        }
                }
        ' "$_snpv_inventory"
}

sa_cmd_network_policy_inspect() {
        sa_mkdirs || return 1
        network_file="$SA_RUNTIME_DIR/network-policy-network.$$"
        dhcp_file="$SA_RUNTIME_DIR/network-policy-dhcp.$$"
        firewall_file="$SA_RUNTIME_DIR/network-policy-firewall.$$"
        bridge_file="$SA_RUNTIME_DIR/network-policy-bridge.$$"
        interfaces_file="$SA_RUNTIME_DIR/network-policy-interfaces.$$"
        if ! uci -q show network > "$network_file" 2>/dev/null; then
                rm -f "$network_file" "$dhcp_file" "$firewall_file" "$bridge_file" "$interfaces_file"
                sa_err 'Cannot read the OpenWrt network UCI configuration'
                return 1
        fi
        if ! uci -q show dhcp > "$dhcp_file" 2>/dev/null; then
                rm -f "$network_file" "$dhcp_file" "$firewall_file" "$bridge_file" "$interfaces_file"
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
        # Report the actual configured encrypted-DNS guard, but do not treat
        # UCI as evidence that the suite table is loaded or packets are blocked.
        _snpf_enc_enabled=$(sa_network_policy_get stealth-suite.firewall.encrypted_dns_enabled)
        _snpf_enc_group=$(sa_network_policy_clean "$(sa_network_policy_get stealth-suite.firewall.encrypted_dns_group)")
        _snpf_enc_dot=$(sa_network_policy_get stealth-suite.firewall.encrypted_dns_block_dot)
        _snpf_enc_doq=$(sa_network_policy_get stealth-suite.firewall.encrypted_dns_block_doq)
        _snpf_enc_doq_alt=$(sa_network_policy_get stealth-suite.firewall.encrypted_dns_block_doq_alt)
        _snpf_enc_action=$(sa_network_policy_get stealth-suite.firewall.encrypted_dns_action)
        _snpf_enc_extra_tcp=$(sa_network_policy_clean "$(sa_network_policy_get stealth-suite.firewall.encrypted_dns_extra_tcp_ports)")
        _snpf_enc_extra_udp=$(sa_network_policy_clean "$(sa_network_policy_get stealth-suite.firewall.encrypted_dns_extra_udp_ports)")
        _snpf_module=$(sa_network_policy_get stealth-suite.firewall.enabled)
        case "$_snpf_module" in 0|1) ;; *) _snpf_module=unknown ;; esac
        _snpf_router_enabled=$(sa_network_policy_get stealth-suite.firewall.encrypted_dns_router_output_enabled)
        _snpf_router_group=$(sa_network_policy_clean "$(sa_network_policy_get stealth-suite.firewall.encrypted_dns_router_output_group)")
        _snpf_forward_egress_enabled=$(sa_network_policy_get stealth-suite.firewall.encrypted_dns_forward_egress_enabled)
        _snpf_forward_egress_group=$(sa_network_policy_clean "$(sa_network_policy_get stealth-suite.firewall.encrypted_dns_forward_egress_group)")
        case "$_snpf_enc_enabled" in 0|1) ;; *) _snpf_enc_enabled=unknown ;; esac
        case "$_snpf_router_enabled" in 0|1) ;; *) _snpf_router_enabled=unknown ;; esac
        case "$_snpf_forward_egress_enabled" in 0|1) ;; *) _snpf_forward_egress_enabled=unknown ;; esac
        case "$_snpf_enc_dot" in 0|1) ;; *) _snpf_enc_dot=unknown ;; esac
        case "$_snpf_enc_doq" in 0|1) ;; *) _snpf_enc_doq=unknown ;; esac
        case "$_snpf_enc_doq_alt" in 0|1) ;; *) _snpf_enc_doq_alt=unknown ;; esac
        case "$_snpf_enc_action" in reject|drop) ;; *) _snpf_enc_action=unknown ;; esac
        [ -n "$_snpf_enc_group" ] || _snpf_enc_group=unset
        [ -n "$_snpf_router_group" ] || _snpf_router_group=unset
        [ -n "$_snpf_forward_egress_group" ] || _snpf_forward_egress_group=unset
        [ -n "$_snpf_enc_extra_tcp" ] || _snpf_enc_extra_tcp=none
        [ -n "$_snpf_enc_extra_udp" ] || _snpf_enc_extra_udp=none
        printf 'encrypted_dns_guard_configured=%s\n' "$_snpf_enc_enabled"
        printf 'encrypted_dns_guard_client_group=%s\n' "$_snpf_enc_group"
        printf 'encrypted_dns_guard_tcp_853=%s\n' "$_snpf_enc_dot"
        printf 'encrypted_dns_guard_udp_853=%s\n' "$_snpf_enc_doq"
        printf 'encrypted_dns_guard_alternate_doq_udp_784_8853=%s\n' "$_snpf_enc_doq_alt"
        printf 'encrypted_dns_guard_extra_tcp_ports=%s\n' "$_snpf_enc_extra_tcp"
        printf 'encrypted_dns_guard_extra_udp_ports=%s\n' "$_snpf_enc_extra_udp"
        printf 'encrypted_dns_guard_action=%s\n' "$_snpf_enc_action"
        printf 'encrypted_dns_router_output_configured=%s\n' "$_snpf_router_enabled"
        printf 'encrypted_dns_router_output_group=%s\n' "$_snpf_router_group"
        printf 'encrypted_dns_forward_egress_configured=%s\n' "$_snpf_forward_egress_enabled"
        printf 'encrypted_dns_forward_egress_group=%s\n' "$_snpf_forward_egress_group"
        _snpf_has_ports=0
        if [ "$_snpf_enc_dot" = 1 ] || [ "$_snpf_enc_doq" = 1 ] || [ "$_snpf_enc_doq_alt" = 1 ] ||
           [ "$_snpf_enc_extra_tcp" != none ] || [ "$_snpf_enc_extra_udp" != none ]; then
                _snpf_has_ports=1
        fi
        case ",$_snpf_enc_extra_tcp," in *,443,*) _snpf_tcp443=configured ;; *) _snpf_tcp443=not_selected ;; esac
        case ",$_snpf_enc_extra_udp," in *,443,*) _snpf_udp443=configured ;; *) _snpf_udp443=not_selected ;; esac
        _snpf_extra_lists=0
        if [ "$_snpf_enc_extra_tcp" != none ] || [ "$_snpf_enc_extra_udp" != none ]; then
                _snpf_extra_lists=1
        fi
        printf 'encrypted_dns_extra_port_lists_configured=%s\n' "$_snpf_extra_lists"
        printf 'encrypted_dns_tcp_443_extra_port=%s\n' "$_snpf_tcp443"
        printf 'encrypted_dns_udp_443_extra_port=%s\n' "$_snpf_udp443"
        if [ "$_snpf_module" = 1 ] && [ "$_snpf_router_enabled" = 1 ] && [ "$_snpf_has_ports" = 1 ]; then
                printf 'encrypted_dns_router_originated_traffic=selected_ports_configured\n'
        elif [ "$_snpf_module" = 0 ] || [ "$_snpf_router_enabled" = 0 ]; then
                printf 'encrypted_dns_router_originated_traffic=disabled\n'
        else
                printf 'encrypted_dns_router_originated_traffic=not_configured_or_unknown\n'
        fi
        printf 'encrypted_dns_router_output_runtime_state=not_verified\n'
        if [ "$_snpf_module" = 1 ] && [ "$_snpf_forward_egress_enabled" = 1 ] && [ "$_snpf_has_ports" = 1 ] && [ "$_snpf_forward_egress_group" != unset ]; then
                printf 'encrypted_dns_forwarded_egress_traffic=selected_ports_configured\n'
                printf 'encrypted_dns_forward_egress_scope=forward_chain_selected_oifname_group\n'
                printf 'encrypted_dns_forward_egress_runtime_state=not_verified\n'
        elif [ "$_snpf_module" = 0 ] || [ "$_snpf_forward_egress_enabled" = 0 ]; then
                printf 'encrypted_dns_forwarded_egress_traffic=disabled\n'
                printf 'encrypted_dns_forward_egress_scope=disabled\n'
                printf 'encrypted_dns_forward_egress_runtime_state=not_verified\n'
        else
                printf 'encrypted_dns_forwarded_egress_traffic=not_configured_or_unknown\n'
                printf 'encrypted_dns_forward_egress_scope=not_configured_or_unknown\n'
                printf 'encrypted_dns_forward_egress_runtime_state=not_verified\n'
        fi
        if [ "$_snpf_module" = 1 ] && [ "$_snpf_enc_enabled" = 1 ] && [ "$_snpf_has_ports" = 1 ]; then
                printf 'encrypted_dns_enforcement=selected_ports_configured\n'
        elif [ "$_snpf_module" = 0 ] || [ "$_snpf_enc_enabled" = 0 ]; then
                printf 'encrypted_dns_enforcement=disabled\n'
        else
                printf 'encrypted_dns_enforcement=not_configured_or_unknown\n'
        fi
        printf 'encrypted_dns_runtime_state=not_verified\n'
        printf 'encrypted_dns_doh_https_443=%s\n' "$_snpf_tcp443"
        printf 'encrypted_dns_quic_udp_443=%s\n' "$_snpf_udp443"
        printf 'encrypted_dns_https_doh_payload_detection=not_available\n'
        printf 'encrypted_dns_unlisted_alternate_ports=not_covered\n'
        if [ "$_snpf_module" = 1 ] && [ "$_snpf_forward_egress_enabled" = 1 ] && [ "$_snpf_has_ports" = 1 ] && [ "$_snpf_forward_egress_group" != unset ]; then
                printf 'encrypted_dns_forwarded_egress_traffic=selected_ports_configured\n'
                printf 'encrypted_dns_forward_egress_scope=forward_chain_selected_oifname_group\n'
                printf 'encrypted_dns_forward_egress_runtime_state=not_verified\n'
        elif [ "$_snpf_module" = 0 ] || [ "$_snpf_forward_egress_enabled" = 0 ]; then
                printf 'encrypted_dns_forwarded_egress_traffic=disabled\n'
                printf 'encrypted_dns_forward_egress_scope=disabled\n'
                printf 'encrypted_dns_forward_egress_runtime_state=not_verified\n'
        else
                printf 'encrypted_dns_forwarded_egress_traffic=not_configured_or_unknown\n'
                printf 'encrypted_dns_forward_egress_scope=not_configured_or_unknown\n'
                printf 'encrypted_dns_forward_egress_runtime_state=not_verified\n'
        fi
        sa_network_policy_firewall_dns_audit "$firewall_file"
        if [ "$_snpf_router_enabled" = 1 ] && [ "$_snpf_tcp443" = configured ]; then
                _snpf_router_tcp443=configured
        else
                _snpf_router_tcp443=not_selected
        fi
        printf 'encrypted_dns_router_originated_doh_https_443=%s\n' "$_snpf_router_tcp443"
        printf 'firewall_modified=0\ndhcp_modified=0\nra_modified=0\n'
        # Supplement UCI intent with counters from the Suite-owned table when
        # the core CLI is installed. This remains read-only and never applies
        # or resets firewall policy.
        _snpr_cli=${STEALTH_SUITE_CLI_BIN:-/usr/sbin/stealth-suite}
        if [ -x "$_snpr_cli" ]; then
                if "$_snpr_cli" interfaces > "$interfaces_file" 2>/dev/null; then
                        printf 'interface_inventory_audit=available\n'
                        chmod 600 "$interfaces_file" 2>/dev/null || :
                        sa_network_policy_tunnel_inventory "$interfaces_file"
                        sa_network_policy_forward_egress_tunnel_audit "$firewall_file" "$interfaces_file" "$_snpf_module" "$_snpf_forward_egress_enabled" "$_snpf_forward_egress_group" "$_snpf_has_ports"
                else
                        printf 'interface_inventory_audit=command_failed\n'
                        sa_network_policy_tunnel_inventory "" command_failed
                        sa_network_policy_forward_egress_tunnel_audit "$firewall_file" "" "$_snpf_module" "$_snpf_forward_egress_enabled" "$_snpf_forward_egress_group" "$_snpf_has_ports"
                fi
                printf 'firewall_runtime_audit=available\n'
                if "$_snpr_cli" firewall stats; then
                        printf 'firewall_runtime_audit_status=complete\n'
                else
                        printf 'firewall_runtime_audit_status=unavailable_or_refused\n'
                fi
                if "$_snpr_cli" bridge stats > "$bridge_file" 2>/dev/null; then
                        sa_network_policy_bridge_dns_audit "$firewall_file" "$bridge_file"
                        printf 'encrypted_dns_bridge_runtime_audit_status=%s\n' "$SA_BRIDGE_RUNTIME_AUDIT_STATUS"
                else
                        sa_network_policy_bridge_dns_audit "$firewall_file"
                        printf 'encrypted_dns_bridge_runtime_audit_status=unavailable_or_refused\n'
                fi
        else
                printf 'interface_inventory_audit=unavailable\n'
                sa_network_policy_tunnel_inventory "" core_cli_missing
                sa_network_policy_forward_egress_tunnel_audit "$firewall_file" "" "$_snpf_module" "$_snpf_forward_egress_enabled" "$_snpf_forward_egress_group" "$_snpf_has_ports"
                printf 'firewall_runtime_audit=unavailable\n'
                printf 'firewall_runtime_audit_reason=stealth_suite_core_cli_missing\n'
                sa_network_policy_bridge_dns_audit "$firewall_file"
                printf 'encrypted_dns_bridge_runtime_audit_status=unavailable\n'
        fi
        if [ -z "$network_sections" ]; then
                printf 'network_inventory=empty-or-unavailable\n'
                rm -f "$network_file" "$dhcp_file" "$firewall_file" "$bridge_file" "$interfaces_file"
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
        rm -f "$network_file" "$dhcp_file" "$firewall_file" "$bridge_file" "$interfaces_file"
}
