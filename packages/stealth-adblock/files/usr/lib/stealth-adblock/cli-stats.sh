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
                }
                END {
                        if (queries == "") exit 1
                        printf "queries=%s\ncachehits=%s\ncachemiss=%s\nnxdomain=%s\nuptime=%s\n", \
                                queries, (cachehits == "" ? "unavailable" : cachehits), \
                                (cachemiss == "" ? "unavailable" : cachemiss), \
                                (nxdomain == "" ? "unavailable" : nxdomain), \
                                (uptime == "" ? "unavailable" : uptime)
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
        return 0
}

sa_cmd_stats() {
	active=$(cat "$SA_DATA_DIR/active-resolver" 2>/dev/null)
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
	# Unbound's general NXDOMAIN counter also includes naturally nonexistent
	# domains. The local-zone adapter has no dedicated policy-hit counter.
	printf 'blocked_queries=unavailable\n'
	printf 'blocked_query_reason=Unbound local-zone rules do not expose a separate block-hit counter; NXDOMAIN is not equivalent to blocked queries.\n'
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

