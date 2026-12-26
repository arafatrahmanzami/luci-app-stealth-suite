sa_unbound_stats_read() {
        [ "$(cat "$SA_DATA_DIR/active-resolver" 2>/dev/null)" = unbound ] || return 1
        command -v "$SA_UNBOUND_CONTROL" >/dev/null 2>&1 || return 1
        stats_file="$SA_RUNTIME_DIR/unbound-stats.$$"
        stats_error="$SA_RUNTIME_DIR/unbound-stats-error.$$"
        if ! "$SA_UNBOUND_CONTROL" -c "$SA_UNBOUND_ACTIVE_CONF" stats_noreset \
                > "$stats_file" 2> "$stats_error"; then
                rm -f "$stats_file" "$stats_error"
                return 1
        fi
        stats_values=$(awk -F '[=:]' '
                {
                        key=$1; value=$2
                        gsub(/^[[:space:]]+|[[:space:]]+$/, "", key)
                        gsub(/^[[:space:]]+|[[:space:]]+$/, "", value)
                        if (key == "time.up") {
                                if (value ~ /^[0-9]+([.][0-9]+)?$/) uptime=value
                                next
                        }
                        if (value !~ /^[0-9]+$/) next
                        if (key == "total.num.queries") queries=value
                        else if (key == "total.num.cachehits") cachehits=value
                        else if (key == "total.num.cachemiss") cachemiss=value
                        else if (key == "num.answer.rcode.NXDOMAIN") nxdomain=value
                        else if (key == "num.rpz.action.nxdomain") rpz_nxdomain=value
                        else if (key == "num.rpz.action.nodata") rpz_nodata=value
                        else if (key == "num.rpz.action.drop") rpz_drop=value
                        else if (key == "num.rpz.action.passthru") rpz_passthru=value
                        else if (key == "num.rpz.action.tcp-only") rpz_tcp_only=value
                        else if (key == "num.rpz.action.local-data") rpz_local_data=value
                        else if (key == "num.rpz.action.disabled") rpz_disabled=value
                        else if (key == "num.rpz.action.cname-override") rpz_cname_override=value
                }
                END {
                        if (queries == "") exit 1
                        rpz_complete = (rpz_nxdomain != "" && rpz_nodata != "" && rpz_drop != "")
                        printf "queries=%s\ncachehits=%s\ncachemiss=%s\nnxdomain=%s\nuptime=%s\n", \
                                queries, (cachehits == "" ? "unavailable" : cachehits), \
                                (cachemiss == "" ? "unavailable" : cachemiss), \
                                (nxdomain == "" ? "unavailable" : nxdomain), \
                                (uptime == "" ? "unavailable" : uptime)
                        printf "rpz_available=%s\nrpz_complete=%s\n", \
                                (rpz_nxdomain == "" && rpz_nodata == "" && rpz_drop == "" ? "0" : "1"), \
                                (rpz_complete ? "1" : "0")
                        printf "rpz_nxdomain=%s\nrpz_nodata=%s\nrpz_drop=%s\nrpz_passthru=%s\nrpz_tcp_only=%s\nrpz_local_data=%s\nrpz_disabled=%s\nrpz_cname_override=%s\n", \
                                (rpz_nxdomain == "" ? "unavailable" : rpz_nxdomain), \
                                (rpz_nodata == "" ? "unavailable" : rpz_nodata), \
                                (rpz_drop == "" ? "unavailable" : rpz_drop), \
                                (rpz_passthru == "" ? "unavailable" : rpz_passthru), \
                                (rpz_tcp_only == "" ? "unavailable" : rpz_tcp_only), \
                                (rpz_local_data == "" ? "unavailable" : rpz_local_data), \
                                (rpz_disabled == "" ? "unavailable" : rpz_disabled), \
                                (rpz_cname_override == "" ? "unavailable" : rpz_cname_override)
                        if (rpz_complete)
                                printf "rpz_blocked=%d\n", rpz_nxdomain + rpz_nodata + rpz_drop
                        else
                                printf "rpz_blocked=unavailable\n"
                }
        ' "$stats_file") || {
                rm -f "$stats_file" "$stats_error"
                return 1
        }
        rm -f "$stats_file" "$stats_error"
        SA_STATS_QUERIES=$(printf '%s\n' "$stats_values" | sed -n 's/^queries=//p')
        SA_STATS_CACHEHITS=$(printf '%s\n' "$stats_values" | sed -n 's/^cachehits=//p')
        SA_STATS_CACHEMISS=$(printf '%s\n' "$stats_values" | sed -n 's/^cachemiss=//p')
        SA_STATS_NXDOMAIN=$(printf '%s\n' "$stats_values" | sed -n 's/^nxdomain=//p')
        SA_STATS_UPTIME=$(printf '%s\n' "$stats_values" | sed -n 's/^uptime=//p')
        SA_STATS_RPZ_AVAILABLE=$(printf '%s\n' "$stats_values" | sed -n 's/^rpz_available=//p')
        SA_STATS_RPZ_NXDOMAIN=$(printf '%s\n' "$stats_values" | sed -n 's/^rpz_nxdomain=//p')
        SA_STATS_RPZ_NODATA=$(printf '%s\n' "$stats_values" | sed -n 's/^rpz_nodata=//p')
        SA_STATS_RPZ_DROP=$(printf '%s\n' "$stats_values" | sed -n 's/^rpz_drop=//p')
        SA_STATS_RPZ_PASSTHRU=$(printf '%s\n' "$stats_values" | sed -n 's/^rpz_passthru=//p')
        SA_STATS_RPZ_TCP_ONLY=$(printf '%s\n' "$stats_values" | sed -n 's/^rpz_tcp_only=//p')
        SA_STATS_RPZ_LOCAL_DATA=$(printf '%s\n' "$stats_values" | sed -n 's/^rpz_local_data=//p')
        SA_STATS_RPZ_DISABLED=$(printf '%s\n' "$stats_values" | sed -n 's/^rpz_disabled=//p')
        SA_STATS_RPZ_CNAME_OVERRIDE=$(printf '%s\n' "$stats_values" | sed -n 's/^rpz_cname_override=//p')
        SA_STATS_RPZ_BLOCKED=$(printf '%s\n' "$stats_values" | sed -n 's/^rpz_blocked=//p')
        return 0
}

sa_dnsmasq_client_stats_read() {
        command -v logread >/dev/null 2>&1 || {
                SA_DNSMASQ_STATS_REASON='logread is unavailable'
                return 1
        }
        _dhcp_show=$(uci -q show dhcp 2>/dev/null) || {
                SA_DNSMASQ_STATS_REASON='cannot inspect dnsmasq UCI logging setting'
                return 1
        }
        if ! printf '%s\n' "$_dhcp_show" | awk -F= '
                $1 ~ /^dhcp\.[A-Za-z0-9_]+\.logqueries$/ {
                        value=$2
                        gsub(/\047/, "", value)
                        if (value == "1") enabled=1
                }
                END { exit !enabled }
        '; then
                SA_DNSMASQ_STATS_REASON='dnsmasq logqueries=1 is not enabled; no logging setting was changed'
                return 1
        fi
        _values=$(logread -e dnsmasq 2>/dev/null | awk '
                function valid_ipv4(s, a, n, i) {
                        n=split(s,a,"[.]")
                        if (n != 4) return 0
                        for (i=1; i<=4; i++) {
                                if (a[i] !~ /^[0-9]+$/ || a[i] > 255) return 0
                        }
                        return 1
                }
                function valid_ipv6(s) {
                        return length(s) <= 45 && s ~ /^[[:xdigit:]:.]+$/ && index(s, ":") > 0
                }
                {
                        for (i=1; i<=NF-2; i++) {
                                if ($i !~ /^[0-9]+$/) continue
                                peer=$(i+1)
                                if (peer !~ /\/[0-9]+$/ || $(i+2) !~ /^query\[[A-Za-z0-9-]+\]$/) continue
                                sub(/\/[0-9]+$/, "", peer)
                                if (!valid_ipv4(peer) && !valid_ipv6(peer)) continue
                                counts[peer]++
                                total++
                                break
                        }
                }
                END {
                        printf "total=%d\n", total
                        for (ip in counts) printf "%s=%d\n", ip, counts[ip]
                }
        ') || {
                SA_DNSMASQ_STATS_REASON='could not read dnsmasq query records'
                return 1
        }
        SA_DNSMASQ_QUERIES=$(printf '%s\n' "$_values" | sed -n 's/^total=//p')
        SA_DNSMASQ_CLIENT_COUNTS=$(printf '%s\n' "$_values" | sed '1d' | LC_ALL=C sort)
        case "$SA_DNSMASQ_QUERIES" in ''|*[!0-9]*) SA_DNSMASQ_STATS_REASON='no query records with extra client-IP metadata are present in the current log buffer'; return 1 ;; esac
        return 0
}

sa_cmd_stats() {
	active=$(cat "$SA_DATA_DIR/active-resolver" 2>/dev/null)
	if [ "$active" = dnsmasq ]; then
                if ! sa_dnsmasq_client_stats_read; then
                        printf 'statistics_status=unavailable\n'
                        printf 'statistics_adapter=dnsmasq-logread-extra\n'
                        printf 'statistics_reason=%s\n' "$SA_DNSMASQ_STATS_REASON"
                        printf 'dnsmasq_query_logging=not_verified_or_disabled\n'
                        printf 'per_device_queries=unavailable\n'
                        return 0
                fi
                printf 'statistics_status=available\nstatistics_adapter=dnsmasq-logread-extra\n'
                printf 'dnsmasq_query_logging=enabled_by_administrator\n'
                printf 'query_window=current_syslog_ring_buffer_only\n'
                printf 'queries_observed=%s\n' "$SA_DNSMASQ_QUERIES"
                printf 'device_identity=client_ip_only_not_authentication\n'
                if [ -n "$SA_DNSMASQ_CLIENT_COUNTS" ]; then
                        printf 'per_device_queries=client_ip_scoped_observations\n'
                        printf 'client_query_counts_begin=1\n'
                        printf '%s\n' "$SA_DNSMASQ_CLIENT_COUNTS" | while IFS='=' read -r _ip _count; do
                                case "$_ip" in ''|*[!0-9A-Fa-f:.]*) continue ;; esac
                                case "$_count" in ''|*[!0-9]*) continue ;; esac
                                printf 'client[%s].queries=%s\n' "$_ip" "$_count"
                        done
                else
                        printf 'per_device_queries=unavailable\n'
                        printf 'client_query_counts_begin=0\n'
                fi
                printf 'domain_names_emitted=0\ndomain_names_persisted=0\n'
                return 0
        fi
	if [ "$active" != unbound ]; then
		printf 'statistics_status=unavailable\n'
		printf 'statistics_reason=The active resolver does not currently expose privacy-preserving query counters through this adapter.\n'
		printf 'blocked_queries=unavailable\nper_device_queries=unavailable\n'
		return 0
	fi
	if ! sa_unbound_stats_read; then
		printf 'statistics_status=unavailable\n'
		printf 'statistics_reason=Unbound control is unavailable or not enabled by the administrator.\n'
		printf 'blocked_queries=unavailable\nper_device_queries=unavailable\n'
		return 0
	fi
	printf 'statistics_status=available\nstatistics_adapter=unbound-control\n'
	printf 'total_queries=%s\ncache_hits=%s\ncache_misses=%s\n' \
		"$SA_STATS_QUERIES" "$SA_STATS_CACHEHITS" "$SA_STATS_CACHEMISS"
	printf 'nxdomain_responses=%s\n' "$SA_STATS_NXDOMAIN"
	printf 'unbound_uptime_seconds=%s\n' "$SA_STATS_UPTIME"
	printf 'counter_scope=since_unbound_start_or_last_reset\n'
	printf 'rpz_counters_status=%s\n' "$( [ "$SA_STATS_RPZ_AVAILABLE" = 1 ] && printf available || printf unavailable )"
	printf 'rpz_nxdomain_actions=%s\n' "$SA_STATS_RPZ_NXDOMAIN"
	printf 'rpz_nodata_actions=%s\n' "$SA_STATS_RPZ_NODATA"
	printf 'rpz_drop_actions=%s\n' "$SA_STATS_RPZ_DROP"
	printf 'rpz_passthru_actions=%s\n' "$SA_STATS_RPZ_PASSTHRU"
	printf 'rpz_tcp_only_actions=%s\n' "$SA_STATS_RPZ_TCP_ONLY"
	printf 'rpz_local_data_actions=%s\n' "$SA_STATS_RPZ_LOCAL_DATA"
	printf 'rpz_disabled_actions=%s\n' "$SA_STATS_RPZ_DISABLED"
	printf 'rpz_cname_override_actions=%s\n' "$SA_STATS_RPZ_CNAME_OVERRIDE"
	printf 'blocked_queries=%s\n' "$SA_STATS_RPZ_BLOCKED"
	if [ "$SA_STATS_RPZ_BLOCKED" = unavailable ]; then
		printf 'blocked_query_reason=Unbound did not expose all RPZ NXDOMAIN, NODATA and DROP action counters.\n'
	else
		printf 'blocked_query_reason=Sum of authoritative Unbound RPZ NXDOMAIN, NODATA and DROP action counters.\n'
	fi
	printf 'per_device_queries=unavailable\n'
}

sa_cmd_stats_snapshot() {
	[ "$(sa_cfg statistics_enabled)" = 1 ] || { sa_err 'Statistics snapshots are disabled in configuration'; return 1; }
	sa_stats_lock_acquire || return 1
	trap 'sa_stats_lock_release' 0
	trap 'exit 1' HUP INT TERM
	sa_unbound_stats_read || { sa_err 'Cannot read Unbound counters; enable unbound-control in the existing Unbound configuration to collect statistics'; return 1; }
	now=$(date +%s 2>/dev/null); sa_uint "$now" || return 1
	days=$(sa_bounded_uint "$(sa_cfg statistics_retention_days)" 1 30 7)
	cutoff=$((now - days * 86400))
	history="$SA_DATA_DIR/statistics.tsv"
	tmp="$SA_RUNTIME_DIR/statistics.new.$$"
	: > "$tmp" || return 1
	if [ -f "$history" ]; then
		awk -F '\t' -v cutoff="$cutoff" 'NF == 6 && $1 ~ /^[0-9]+$/ && $1 >= cutoff && $2 ~ /^[0-9]+$/ { print }' "$history" > "$tmp" || return 1
	fi
	printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$now" "$SA_STATS_QUERIES" "$SA_STATS_CACHEHITS" "$SA_STATS_CACHEMISS" "$SA_STATS_NXDOMAIN" "$SA_STATS_UPTIME" >> "$tmp" || return 1
	tail -n 720 "$tmp" > "$tmp.capped" || { rm -f "$tmp" "$tmp.capped"; return 1; }
	chmod 600 "$tmp.capped" 2>/dev/null || :
	mv -f "$tmp.capped" "$history" || { rm -f "$tmp" "$tmp.capped"; return 1; }
	rm -f "$tmp"
	sa_log "Stored privacy-preserving Unbound statistics snapshot ($SA_STATS_QUERIES total queries)"
	sa_info "Statistics snapshot stored at $now"
}

sa_cmd_stats_history() {
	history="$SA_DATA_DIR/statistics.tsv"
	[ -s "$history" ] || { printf 'No DNS statistics snapshots have been collected.\n'; return 0; }
	printf 'epoch\ttotal_queries\tcache_hits\tcache_misses\tnxdomain_responses\tresolver_uptime_seconds\n'
	awk -F '\t' 'NF == 6 && $1 ~ /^[0-9]+$/ && $2 ~ /^[0-9]+$/ { print }' "$history"
}

