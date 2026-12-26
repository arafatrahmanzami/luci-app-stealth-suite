#!/bin/sh
# Read-only SQM telemetry. sqm-scripts owns qdisc creation and lifecycle.
# This module only samples existing qdisc/class/filter state for configured queues.

ss_sqm_tc_snapshot() {
        _sqm_kind=$1
        _sqm_device=$2
        case "$_sqm_kind" in qdisc|class|filter) ;; *) return 2 ;; esac
        printf '  [%s statistics]\n' "$_sqm_kind"
        tc -s "$_sqm_kind" show dev "$_sqm_device" 2>/dev/null |
                awk '
                        NR <= 12 {
                                line=$0
                                gsub(/[[:cntrl:]]/, " ", line)
                                printf "    %s\n", substr(line, 1, 192)
                        }
                        NR == 13 {
                                print "    ... output capped at 12 lines ..."
                                exit
                        }
                        END {
                                if (NR == 0) print "    no entries observed (or tc query unavailable)"
                        }
                '
}
ss_sqm_status() {
        printf 'SQM runtime telemetry (read-only snapshot)\n'
        printf 'Queue owner: upstream sqm-scripts; Stealth Suite does not create, change or delete qdiscs, classes or filters.\n'
        if ! ss_has uci; then
                printf 'SQM configuration: unavailable (uci not installed)\n'
                return 0
        fi
        _sqm_config=$(uci -q show sqm 2>/dev/null) || _sqm_config=
        [ -n "$_sqm_config" ] || {
                printf 'SQM configuration: not present or unavailable\n'
                return 0
        }
        _sqm_sections=$(printf '%s\n' "$_sqm_config" | awk -F= '
                $2 == "queue" {
                        id=$1
                        sub(/^sqm\./, "", id)
                        if (id ~ /^@queue\[[0-9]+\]$/ || id ~ /^[A-Za-z0-9_-]+$/)
                                print id
                }
        ')
        [ -n "$_sqm_sections" ] || {
                printf 'SQM configuration: present; no queue sections found\n'
                return 0
        }

        _sqm_configured=0
        _sqm_enabled=0
        _sqm_reported=0
        while IFS= read -r _sqm_section; do
                [ -n "$_sqm_section" ] || continue
                _sqm_configured=$((_sqm_configured + 1))
                [ "$_sqm_configured" -le 64 ] || {
                        printf 'Queue section inventory capped at 64 entries.\n'
                        break
                }
                _sqm_active=$(uci -q get "sqm.$_sqm_section.enabled" 2>/dev/null) || _sqm_active=
                [ "$_sqm_active" = 1 ] || continue
                _sqm_enabled=$((_sqm_enabled + 1))
                _sqm_iface=$(uci -q get "sqm.$_sqm_section.interface" 2>/dev/null) || _sqm_iface=
                case "$_sqm_iface" in
                        ''|lo|*[!A-Za-z0-9_.:-]*)
                                printf 'Queue section=%s skipped: interface is absent or invalid.\n' "$_sqm_section"
                                continue
                                ;;
                esac
                [ "$(printf '%s' "$_sqm_iface" | wc -c)" -le 64 ] || {
                        printf 'Queue section=%s skipped: interface name is too long.\n' "$_sqm_section"
                        continue
                }
                [ "$_sqm_reported" -lt 8 ] || {
                        printf 'Live queue snapshots capped at 8 enabled interfaces.\n'
                        break
                }

                _sqm_reported=$((_sqm_reported + 1))
                printf '\nQueue section=%s interface=%s enabled=1\n' "$_sqm_section" "$_sqm_iface"
                if ss_has tc; then
                        ss_sqm_tc_snapshot qdisc "$_sqm_iface"
                        ss_sqm_tc_snapshot class "$_sqm_iface"
                        ss_sqm_tc_snapshot filter "$_sqm_iface"
                else
                        printf '  tc statistics unavailable (tc not installed)\n'
                fi
        done <<EOF_SQM_SECTIONS
$_sqm_sections
EOF_SQM_SECTIONS

        printf '\nQueue sections configured=%s enabled=%s live_interfaces_reported=%s\n' \
                "$_sqm_configured" "$_sqm_enabled" "$_sqm_reported"
        printf 'Snapshot boundary: configured enabled SQM interfaces only; at most 8 interfaces, 12 lines per tc block, 192 characters per line. No polling or configuration changes.\n'
}
