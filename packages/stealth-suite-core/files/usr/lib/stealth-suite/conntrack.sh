#!/bin/sh
# Read-only conntrack diagnostics. Tuple sampling is an explicit, bounded CLI action; no state is changed.

SS_CONNTRACK_PROC_ROOT=${STEALTH_SUITE_PROC_ROOT:-/proc}
SS_CONNTRACK_SYS_ROOT=${STEALTH_SUITE_SYS_ROOT:-/sys}

ss_ct_read_uint() {
        rel=$1
        root=$2
        file=$root/$rel
        [ -r "$file" ] || return 1
        value=$(cat "$file" 2>/dev/null) || return 1
        case "$value" in
                ''|*[!0-9]*) return 1 ;;
        esac
        printf '%s\n' "$value"
}

ss_ct_field() {
        label=$1
        rel=$2
        value=$(ss_ct_read_uint "$rel" "$SS_CONNTRACK_PROC_ROOT") || value=unavailable
        printf '%-34s %s\n' "$label" "$value"
}

ss_conntrack_inspect() {
        count=$(ss_ct_read_uint sys/net/netfilter/nf_conntrack_count "$SS_CONNTRACK_PROC_ROOT") || count=
        max=$(ss_ct_read_uint sys/net/netfilter/nf_conntrack_max "$SS_CONNTRACK_PROC_ROOT") || max=

        printf 'Connection tracking diagnostics (read-only)\n'
        printf '%s\n' '-------------------------------------------'
        if [ -n "$count" ] && [ -n "$max" ] && [ "$max" -gt 0 ]; then
                percent=$(awk -v c="$count" -v m="$max" 'BEGIN { p = int((c / m) * 100); if (p > 100) p = 100; print p }')
                printf 'Availability:                       available\n'
                printf 'Current entries:                    %s\n' "$count"
                printf 'Configured maximum:                 %s\n' "$max"
                printf 'Table occupancy:                    %s%%\n' "$percent"
                if [ "$count" -gt "$max" ]; then
                        printf 'Capacity warning:                   count exceeds configured maximum\n'
                elif [ "$percent" -ge 80 ]; then
                        printf 'Capacity warning:                   high occupancy (80%% or more)\n'
                else
                        printf 'Capacity warning:                   none at inspection time\n'
                fi
        else
                printf 'Availability:                       count/max unavailable (conntrack may be disabled or unsupported)\n'
                printf 'Current entries:                    %s\n' "${count:-unavailable}"
                printf 'Configured maximum:                 %s\n' "${max:-unavailable}"
                printf 'Table occupancy:                    unavailable\n'
                printf 'Capacity warning:                   unavailable\n'
        fi

        buckets=$(ss_ct_read_uint module/nf_conntrack/parameters/hashsize "$SS_CONNTRACK_SYS_ROOT") || buckets=
        [ -n "$buckets" ] || buckets=$(ss_ct_read_uint sys/net/netfilter/nf_conntrack_buckets "$SS_CONNTRACK_PROC_ROOT") || buckets=
        printf 'Hash buckets:                       %s\n' "${buckets:-unavailable}"
        if [ -n "$buckets" ] && [ -n "$count" ] && [ "$buckets" -gt 0 ]; then
                printf 'Entries per bucket (approx.):       %s\n' "$((count / buckets))"
        else
                printf 'Entries per bucket (approx.):       unavailable\n'
        fi

        if [ -r "$SS_CONNTRACK_PROC_ROOT/net/nf_conntrack" ] || [ -r "$SS_CONNTRACK_PROC_ROOT/net/ip_conntrack" ]; then
                printf 'Connection table interface:         present (not enumerated)\n'
        else
                printf 'Connection table interface:         unavailable or not exposed\n'
        fi

        printf '\nSelected timeout parameters (seconds)\n'
        printf '%-34s %s\n' 'Parameter' 'Runtime value'
        printf '%-34s %s\n' '----------------------------------' '-------------'
        ss_ct_field 'Generic timeout' sys/net/netfilter/nf_conntrack_generic_timeout
        ss_ct_field 'TCP established timeout' sys/net/netfilter/nf_conntrack_tcp_timeout_established
        ss_ct_field 'TCP time-wait timeout' sys/net/netfilter/nf_conntrack_tcp_timeout_time_wait
        ss_ct_field 'TCP close-wait timeout' sys/net/netfilter/nf_conntrack_tcp_timeout_close_wait
        ss_ct_field 'UDP timeout' sys/net/netfilter/nf_conntrack_udp_timeout
        ss_ct_field 'UDP stream timeout' sys/net/netfilter/nf_conntrack_udp_timeout_stream
        ss_ct_field 'ICMP timeout' sys/net/netfilter/nf_conntrack_icmp_timeout
        ss_ct_field 'ICMPv6 timeout' sys/net/netfilter/nf_conntrack_icmpv6_timeout

        printf '\nPrivacy and safety: connection tuples, addresses and ports are not read or displayed.\n'
        printf 'No conntrack entries are flushed, and no kernel parameters are changed.\n'
}


# Explicit endpoint sample. Kept separate from the default summary so general
# diagnostics and the LuCI overview do not disclose client/server addresses.
# The input is bounded to N+1 lines (N capped at 100), not the full conntrack table.
ss_conntrack_sample() {
        limit=\${1:-20}
        case "$limit" in ''|*[!0-9]*) printf 'Sample limit must be an integer from 1 to 100.\\n' >&2; return 2 ;; esac
        [ "\${#limit}" -le 3 ] && [ "$limit" -ge 1 ] && [ "$limit" -le 100 ] || {
                printf 'Sample limit must be an integer from 1 to 100.\\n' >&2
                return 2
        }

        table="$SS_CONNTRACK_PROC_ROOT/net/nf_conntrack"
        [ -r "$table" ] || table="$SS_CONNTRACK_PROC_ROOT/net/ip_conntrack"
        [ -r "$table" ] || {
                printf 'Conntrack tuple table is unavailable or not readable.\\n' >&2
                return 1
        }

        printf 'Conntrack flow sample (read-only; original direction only)\\n'
        printf 'Sample limit: %s rows (maximum 100)\\n' "$limit"
        printf '%s\\n' 'Family Protocol Source -> Destination State Timeout Mark Zone'
        awk -v max="$limit" '
                function safe_token(value) {
                        return (value ~ /^[A-Za-z0-9_.:-]+$/) ? value : "-"
                }
                function safe_address(value) {
                        return (value ~ /^[0-9A-Fa-f:.]+$/) ? value : "-"
                }
                function safe_port(value) {
                        if (value !~ /^[0-9]+$/ || value + 0 > 65535) return "-"
                        return value
                }
                function safe_mark(value) {
                        if (value ~ /^0[xX][0-9A-Fa-f]+$/ || value ~ /^[0-9]+$/) return value
                        return "-"
                }
                BEGIN { scanned=0; shown=0; skipped=0; more=0 }
                {
                        if (scanned >= max) { more=1; exit }
                        scanned++
                        family=safe_token($1)
                        protocol=safe_token($3)
                        timeout=($5 ~ /^[0-9]+$/) ? $5 : "-"
                        state="-"
                        if ($6 !~ /^(src|dst|sport|dport)=/) state=safe_token($6)
                        src="-"; dst="-"; sport="-"; dport="-"; mark="-"; zone="-"
                        for (i=6; i<=NF; i++) {
                                if ($i ~ /^src=/ && src == "-") src=safe_address(substr($i,5))
                                else if ($i ~ /^dst=/ && dst == "-") dst=safe_address(substr($i,5))
                                else if ($i ~ /^sport=/ && sport == "-") sport=safe_port(substr($i,7))
                                else if ($i ~ /^dport=/ && dport == "-") dport=safe_port(substr($i,7))
                                else if ($i ~ /^mark=/ && mark == "-") mark=safe_mark(substr($i,6))
                                else if ($i ~ /^zone=/ && zone == "-") zone=safe_port(substr($i,6))
                        }
                        if ((family != "ipv4" && family != "ipv6") || protocol == "-") {
                                skipped++
                                next
                        }
                        printf "%-4s %-8s [%s]:%s -> [%s]:%s state=%s timeout=%s mark=%s zone=%s\\n", family, protocol, src, sport, dst, dport, state, timeout, mark, zone
                        shown++
                }
                END {
                        printf "Rows shown: %d\\n", shown
                        printf "Malformed/unsupported rows skipped: %d\\n", skipped
                        printf "More table rows: %s\\n", more ? "yes (sample cap reached)" : "no (end of table reached)"
                }
        ' "$table"
        printf '\\nEndpoint visibility: this explicit command displays original-direction addresses and ports; treat its output as sensitive.\\n'
        printf 'No conntrack entries are flushed, and no kernel parameters are changed.\\n'
}
