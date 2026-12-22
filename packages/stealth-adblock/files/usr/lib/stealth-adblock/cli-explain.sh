sa_cmd_explain() {
        query=$(printf '%s' "$1" | tr 'A-Z' 'a-z' | sed 's/\.$//')
        [ -n "$query" ] || { sa_err 'explain requires a hostname'; return 2; }
        sa_domain_valid "$query" || { sa_err 'Enter a valid hostname, without a URL or path'; return 2; }
        sa_mkdirs || return 1
        sa_prepare_enabled_sources || return 1
        sa_expire_temp_allow
        sa_local_rules || return 1
        sa_collect_remote_rules || return 1
        cat "$SA_RUNTIME_DIR/remote.rules" >> "$SA_RUNTIME_DIR/all.rules" || return 1
        [ -s "$SA_RUNTIME_DIR/all.rules" ] || { sa_info "domain=$query"; sa_info 'decision=unmatched'; sa_info 'reason=no cached rules'; return 0; }
        awk -f "$SA_LIB_DIR/compile.awk" "$SA_RUNTIME_DIR/all.rules" > "$SA_RUNTIME_DIR/explain.compiled" || return 1
        candidate="$query"
        matched=''
        while :; do
                matched=$(awk -v domain="$candidate" '$3 == domain { print; exit }' "$SA_RUNTIME_DIR/explain.compiled")
                [ -n "$matched" ] && break
                case "$candidate" in *.*) candidate=${candidate#*.};; *) break;; esac
        done
        sa_info "domain=$query"
        if [ -z "$matched" ]; then
                sa_info 'decision=unmatched'
                sa_info 'reason=no matching local or feed rule; resolver uses its normal upstream behavior'
                return 0
        fi
        set -- $matched
        sa_info "matched_rule=$3"
        case "$2" in A) sa_info 'decision=allow';; B) sa_info 'decision=block';; esac
        sa_info "scope=$( [ "$3" = "$query" ] && printf exact || printf parent )"
        sa_info "source_ids=${4:-unknown}"
}

sa_print_cname_diagnostics() {
        printf 'cname_rule_scope=queried-hostname-and-suffix\n'
        case "$SA_RESOLVER_KIND" in
                dnsmasq)
                        printf 'cname_target_filtering=not-implemented\n'
                        printf 'cname_target_verification=not-supported-by-current-adapter\n'
                        printf 'cname_diagnostic=The dnsmasq adapter emits rules for queried hostnames and does not inspect upstream CNAME answers.\n'
                        ;;
                smartdns)
                        printf 'cname_target_filtering=not-implemented\n'
                        printf 'cname_target_verification=not-supported-by-current-adapter\n'
                        printf 'cname_diagnostic=The SmartDNS adapter emits hostname rules but does not verify inline upstream CNAME targets against feeds.\n'
                        ;;
                unbound)
                        if [ "$(sa_cfg enabled)" = 1 ] &&
                           sa_unbound_rpz_configured "$SA_UNBOUND_EXT" &&
                           sa_unbound_rpz_owned "$SA_UNBOUND_RPZ" &&
                           sa_unbound_rpz_owned "$SA_UNBOUND_ACTIVE_RPZ" &&
                           cmp -s "$SA_UNBOUND_RPZ" "$SA_UNBOUND_ACTIVE_RPZ" &&
                           sa_unbound_respip_enabled; then
                                printf 'cname_target_filtering=configured\n'
                                printf 'cname_target_verification=rpz-qname-and-respip-configured\n'
                                printf 'cname_target_policy=rpz-qname-exact-and-wildcard\n'
                                printf 'cname_diagnostic=Unbound RPZ QNAME policy and respip are configured; the separate live test verifies CNAME-target filtering.\n'
                        else
                                printf 'cname_target_filtering=not-active\n'
                                printf 'cname_target_verification=unbound-rpz-not-active\n'
                                printf 'cname_target_policy=not-installed\n'
                                printf 'cname_diagnostic=Unbound CNAME-target filtering requires an active managed RPZ zone and the respip module.\n'
                        fi
                        ;;
                *)
                        printf 'cname_target_filtering=unavailable\n'
                        printf 'cname_target_verification=unavailable\n'
                        printf 'cname_diagnostic=No supported client-facing resolver is currently identified.\n'
                        ;;
        esac
}

sa_cmd_status() {
        sa_mkdirs || return 1
        enabled=$(sa_cfg enabled); paused=$(sa_cfg paused)
        [ -n "$enabled" ] || enabled=0; [ -n "$paused" ] || paused=0
        requested=$(sa_cfg resolver); [ -n "$requested" ] || requested=auto
        active=$(cat "$SA_DATA_DIR/active-resolver" 2>/dev/null); [ -n "$active" ] || active=none
        printf 'enabled=%s\nupdates_paused=%s\nresolver_requested=%s\nresolver_active=%s\n' "$enabled" "$paused" "$requested" "$active"
        [ -d "$SA_RUNTIME_DIR/refresh.lock" ] && printf 'refresh_running=1\n' || printf 'refresh_running=0\n'
        if command -v pidof >/dev/null 2>&1 && pidof crond >/dev/null 2>&1; then
                printf 'scheduler=crond-running\n'
        elif [ -x /etc/init.d/cron ] && /etc/init.d/cron status >/dev/null 2>&1; then
                printf 'scheduler=cron-service-running\n'
        else
                printf 'scheduler=not-detected\n'
        fi
        if [ -f "$SA_CRONTAB" ] && grep -Fq '/usr/sbin/stealth-adblock refresh' "$SA_CRONTAB" 2>/dev/null; then
                printf 'scheduled_refresh=installed\n'
        else
                printf 'scheduled_refresh=not-installed\n'
        fi
        if [ -f "$SA_CRONTAB" ] && grep -Fq '/usr/sbin/stealth-adblock stats snapshot' "$SA_CRONTAB" 2>/dev/null; then
                printf 'scheduled_statistics=installed\n'
        else
                printf 'scheduled_statistics=not-installed\n'
        fi
        all_sections=$(sa_all_dnsmasq_sections 2>/dev/null)
        configured_n=$(printf '%s\n' "$all_sections" | sed '/^$/d' | wc -l | tr -d ' ')
        printf 'dnsmasq_instances_configured=%s\n' "${configured_n:-0}"
        if sa_dns_state >/dev/null 2>&1; then
                printf 'resolver_detected=%s\nresolver_port=%s\n' "$SA_RESOLVER_KIND" "$SA_RESOLVER_PORT"
                case "$SA_RESOLVER_KIND" in
                        dnsmasq)
                                printf 'dnsmasq_section=%s\ndnsmasq_confdir=%s\n' "$SA_DNS_SECTION" "$SA_DNS_CONFDIR"
                                [ -f "$SA_RESOLVER_TARGET" ] && printf 'managed_fragment_present=1\n' || printf 'managed_fragment_present=0\n'
                                ;;
                        unbound)
                                printf 'unbound_extension=%s\n' "$SA_UNBOUND_EXT"
                                if [ -f "$SA_UNBOUND_EXT" ] && grep -Fqx "$SA_UNBOUND_BEGIN" "$SA_UNBOUND_EXT"; then printf 'managed_fragment_present=1\n'; else printf 'managed_fragment_present=0\n'; fi
                                sa_unbound_dnssec_status
                                ;;
                        smartdns)
                                printf 'smartdns_custom_config=%s\n' "$SA_SMARTDNS_CUSTOM"
                                printf 'smartdns_ipv6_handoff=%s\n' "${SA_SMARTDNS_IPV6_HANDOFF:-unverified}"
                                if [ -f "$SA_SMARTDNS_CUSTOM" ] && grep -Fqx "$SA_SMARTDNS_BEGIN" "$SA_SMARTDNS_CUSTOM"; then printf 'managed_fragment_present=1\n'; else printf 'managed_fragment_present=0\n'; fi
                                ;;
                esac
                sa_print_cname_diagnostics
        else
                printf 'resolver_detected=unsupported-or-ambiguous\nmanaged_fragment_present=unknown\n'
        fi
        cache_entries=0; cache_bytes=0
        sa_prepare_enabled_sources >/dev/null 2>&1 || :
        for f in "$SA_CACHE_DIR"/*.rules; do
                [ -f "$f" ] || continue
                cache_id=${f##*/}; cache_id=${cache_id%.rules}
                sa_cache_source_enabled "$cache_id" || continue
                lines=$(sa_file_lines "$f"); bytes=$(sa_file_bytes "$f")
                cache_entries=$((cache_entries + lines)); cache_bytes=$((cache_bytes + bytes))
        done
        printf 'cached_rules=%s\ncache_bytes=%s\n' "$cache_entries" "$cache_bytes"
        for status_file in "$SA_DATA_DIR"/source.*.status; do
                [ -f "$status_file" ] || continue
                status_id=${status_file##*/}; status_id=${status_id#source.}; status_id=${status_id%.status}
                status_value=$(sed -n 's/^status=//p' "$status_file" | head -n1)
                entry_value=$(sed -n 's/^entries=//p' "$status_file" | head -n1)
                updated_value=$(sed -n 's/^updated=//p' "$status_file" | head -n1)
                printf 'feed_%s_status=%s\nfeed_%s_entries=%s\nfeed_%s_updated_epoch=%s\n' \
                        "$status_id" "${status_value:-unknown}" "$status_id" "${entry_value:-0}" \
                        "$status_id" "${updated_value:-unknown}"
        done
        [ -f "$SA_DATA_DIR/last_attempt_epoch" ] && printf 'last_attempt_epoch=%s\n' "$(cat "$SA_DATA_DIR/last_attempt_epoch")" || printf 'last_attempt_epoch=never\n'
        [ -f "$SA_DATA_DIR/last_refresh_epoch" ] && printf 'last_successful_refresh_epoch=%s\n' "$(cat "$SA_DATA_DIR/last_refresh_epoch")" || printf 'last_successful_refresh_epoch=never\n'
        [ -f "$SA_DATA_DIR/last_apply_epoch" ] && printf 'last_apply_epoch=%s\n' "$(cat "$SA_DATA_DIR/last_apply_epoch")" || printf 'last_apply_epoch=never\n'
        history_rows=0
        [ ! -f "$SA_DATA_DIR/history.tsv" ] || history_rows=$(wc -l < "$SA_DATA_DIR/history.tsv" | tr -d ' ')
        printf 'feed_history_rows=%s\n' "${history_rows:-0}"
        printf 'statistics_snapshots_enabled=%s\n' "$(sa_cfg statistics_enabled || printf 0)"
        printf 'query_statistics=use-stats-command\n'
}

sa_cmd_history() {
	if [ "${1:-}" = stats ]; then
		sa_cmd_stats_history
		return $?
	fi
        history="$SA_DATA_DIR/history.tsv"
        [ -s "$history" ] || { printf 'No feed update history yet.\n'; return 0; }
        printf 'epoch\tsource_id\tresult\tentries\n'
        awk -F '\t' 'NF == 4 { printf "%s\t%s\t%s\t%s\n", $1, $2, $3, $4 }' "$history"
}

# Native Unbound counters are read only when its administrator has already
# enabled unbound-control. We never turn on remote control or query logging.
