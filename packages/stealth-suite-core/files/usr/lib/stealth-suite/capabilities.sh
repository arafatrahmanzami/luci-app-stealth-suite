#!/bin/sh

ss_capabilities() {
        # Presence of a binary is not proof that a kernel feature is usable.
        has_fw4=0; has_nft=0; has_ip=0; has_ubus=0; has_uci=0
        has_dnsmasq=0; has_unbound=0; has_smartdns=0; has_pbr=0; has_luci_pbr=0
        has_mwan3=0; has_mwan4=0; has_crowdsec=0; has_iwinfo=0; has_iw=0
        has_tc=0; has_sysctl=0
        ss_has fw4 && has_fw4=1
        ss_has nft && has_nft=1
        ss_has ip && has_ip=1
        ss_has ubus && has_ubus=1
        ss_has uci && has_uci=1
        if ss_package_installed dnsmasq || ss_package_installed dnsmasq-full || ss_has dnsmasq; then has_dnsmasq=1; fi
        ss_package_installed unbound && has_unbound=1
        ss_package_installed smartdns && has_smartdns=1
        ss_package_installed pbr && has_pbr=1
        ss_package_installed luci-app-pbr && has_luci_pbr=1
        ss_package_installed mwan3 && has_mwan3=1
        ss_package_installed mwan4 && has_mwan4=1
        if ss_package_installed crowdsec-firewall-bouncer-nftables || ss_package_installed crowdsec-firewall-bouncer; then has_crowdsec=1; fi
        ss_has iwinfo && has_iwinfo=1
        ss_has iw && has_iw=1
        ss_has tc && has_tc=1
        ss_has "$SS_SYSCTL_BIN" && has_sysctl=1

        if [ "${1:-text}" = "json" ]; then
                printf '{'
                printf '"fw4":%s,' "$(ss_bool "$has_fw4")"
                printf '"nft":%s,' "$(ss_bool "$has_nft")"
                printf '"ip":%s,' "$(ss_bool "$has_ip")"
                printf '"ubus":%s,' "$(ss_bool "$has_ubus")"
                printf '"uci":%s,' "$(ss_bool "$has_uci")"
                printf '"dnsmasq":%s,' "$(ss_bool "$has_dnsmasq")"
                printf '"unbound":%s,' "$(ss_bool "$has_unbound")"
                printf '"smartdns":%s,' "$(ss_bool "$has_smartdns")"
                printf '"pbr":%s,' "$(ss_bool "$has_pbr")"
                printf '"luci_app_pbr":%s,' "$(ss_bool "$has_luci_pbr")"
                printf '"mwan3":%s,' "$(ss_bool "$has_mwan3")"
                printf '"mwan4":%s,' "$(ss_bool "$has_mwan4")"
                printf '"crowdsec":%s,' "$(ss_bool "$has_crowdsec")"
                printf '"iwinfo":%s,' "$(ss_bool "$has_iwinfo")"
                printf '"iw":%s,' "$(ss_bool "$has_iw")"
                printf '"tc":%s,' "$(ss_bool "$has_tc")"
                printf '"sysctl":%s' "$(ss_bool "$has_sysctl")"
                printf '}\n'
                return 0
        fi

        printf '%-18s %-12s\n' 'Capability' 'Detected'
        printf '%-18s %-12s\n' '------------------' '------------'
        for pair in \
                "firewall4:$has_fw4" "nftables:$has_nft" "iproute2:$has_ip" \
                "ubus:$has_ubus" "uci:$has_uci" "dnsmasq:$has_dnsmasq" \
                "unbound:$has_unbound" "smartdns:$has_smartdns" "pbr:$has_pbr" "luci_app_pbr:$has_luci_pbr" \
                "mwan3:$has_mwan3" "mwan4:$has_mwan4" "crowdsec:$has_crowdsec" \
                "iwinfo:$has_iwinfo" "iw:$has_iw" "tc_qos:$has_tc" "sysctl:$has_sysctl"; do
                name=${pair%%:*}; value=${pair#*:}
                [ "$value" = "1" ] && state=yes || state=no
                printf '%-18s %-12s\n' "$name" "$state"
        done
        if [ "$has_mwan3" = 1 ] && [ "$has_mwan4" = 1 ]; then
                printf '\nCONFLICT: both mwan3 and mwan4 packages are installed. Do not operate both as WAN managers.\n'
        fi
}


# Read-only CrowdSec coexistence inventory. CrowdSec retains ownership of
# decision sync, API credentials, firewall tables/chains and timeout sets.
SS_CROWDSEC_CONFIG=${STEALTH_SUITE_CROWDSEC_CONFIG:-/etc/crowdsec/bouncers/crowdsec-firewall-bouncer.yaml}
SS_CROWDSEC_NFT=${STEALTH_SUITE_CROWDSEC_NFT_BIN:-nft}
SS_CROWDSEC_CLI=${STEALTH_SUITE_CROWDSEC_CLI_BIN:-cscli}
SS_CROWDSEC_JSONFILTER=${STEALTH_SUITE_CROWDSEC_JSONFILTER_BIN:-jsonfilter}

ss_crowdsec_process_state() {
        _scp_name=$1
        if ss_has pidof; then
                pidof "$_scp_name" >/dev/null 2>&1 && { printf 'running\n'; return 0; }
                printf 'not_running\n'
                return 0
        fi
        if ss_has pgrep; then
                pgrep -x "$_scp_name" >/dev/null 2>&1 && { printf 'running\n'; return 0; }
                printf 'not_running\n'
                return 0
        fi
        printf 'unknown\n'
}

ss_crowdsec_yaml_value() {
        _file=$1 _want=$2
        [ -r "$_file" ] || return 0
        awk -v want="$_want" '
                function clean(v) {
                        sub(/[[:space:]]+#.*/, "", v)
                        gsub(/^[[:space:]]+|[[:space:]]+$/, "", v)
                        if (substr(v,1,1) == "\047" || substr(v,1,1) == "\"") v=substr(v,2)
                        if (substr(v,length(v),1) == "\047" || substr(v,length(v),1) == "\"") v=substr(v,1,length(v)-1)
                        return v
                }
                {
                        line=$0
                        if (line ~ /^[[:space:]]*#/ || line ~ /^[[:space:]]*$/) next
                        if (line ~ /^mode:[[:space:]]*/) {
                                if (want == "mode") {
                                        value=line
                                        sub(/^mode:[[:space:]]*/, "", value)
                                        print clean(value)
                                }
                                next
                        }
                        if (line ~ /^blacklists_ipv4:[[:space:]]*/) {
                                if (want == "blacklists_ipv4") {
                                        value=line
                                        sub(/^blacklists_ipv4:[[:space:]]*/, "", value)
                                        print clean(value)
                                }
                                next
                        }
                        if (line ~ /^blacklists_ipv6:[[:space:]]*/) {
                                if (want == "blacklists_ipv6") {
                                        value=line
                                        sub(/^blacklists_ipv6:[[:space:]]*/, "", value)
                                        print clean(value)
                                }
                                next
                        }
                        if (line ~ /^nftables:[[:space:]]*$/) {
                                in_nft=1
                                family=""
                                next
                        }
                        if (!in_nft) next
                        if (line ~ /^  ipv4:[[:space:]]*$/) {
                                family="ipv4"
                                next
                        }
                        if (line ~ /^  ipv6:[[:space:]]*$/) {
                                family="ipv6"
                                next
                        }
                        if (line ~ /^  [A-Za-z0-9_-]+:[[:space:]]*$/) {
                                family=""
                                next
                        }
                        if (family != "" && line ~ /^    (enabled|set-only|table|chain):[[:space:]]*/) {
                                key=line
                                sub(/^    /, "", key)
                                sub(/:.*/, "", key)
                                value=line
                                sub(/^    [^:]+:[[:space:]]*/, "", value)
                                if (want == "nftables." family "." key) print clean(value)
                        }
                }
        ' "$_file" 2>/dev/null | tail -n 1
}

ss_crowdsec_cfg_get() {
        _key=$1 _value=
        for _file in "$SS_CROWDSEC_CONFIG" "$SS_CROWDSEC_CONFIG.local"; do
                [ -r "$_file" ] || continue
                _candidate=$(ss_crowdsec_yaml_value "$_file" "$_key")
                [ -z "$_candidate" ] || _value=$_candidate
        done
        printf '%s\n' "$_value"
}

ss_crowdsec_safe_ident() {
        case "$1" in ''|*[!A-Za-z0-9_-]*) return 1 ;; esac
        [ "${#1}" -le 64 ]
}

ss_crowdsec_drop_counter_summary() {
        _sccs_set=$1
        awk -v wanted="@$_sccs_set" '
                {
                        configured_set=0
                        comment_at=NF+1
                        for (i=1; i<=NF; i++) {
                                if ($i == wanted) configured_set=1
                                if ($i == "comment") {
                                        comment_at=i
                                        break
                                }
                        }
                        if (!configured_set) next
                        drop_action=0
                        packets=""
                        bytes=""
                        for (i=1; i<comment_at; i++) {
                                if ($i == "drop") drop_action=1
                                if ($i == "packets" && i < NF && $(i+1) ~ /^[0-9]+$/)
                                        packets=$(i+1)
                                if ($i == "bytes" && i < NF && $(i+1) ~ /^[0-9]+$/)
                                        bytes=$(i+1)
                        }
                        if (!drop_action) next
                        rules++
                        if (packets == "" || bytes == "") {
                                incomplete++
                                next
                        }
                        total_packets += packets
                        total_bytes += bytes
                }
                END {
                        if (rules == 0) print "no_drop_rule|unknown|unknown"
                        else if (incomplete > 0) print "not_instrumented|unknown|unknown"
                        else printf "available|%.0f|%.0f\n", total_packets, total_bytes
                }
        '
}

ss_crowdsec_family_counter_output() {
        printf 'crowdsec_%s_drop_counter_status=%s\n' "$1" "$2"
        printf 'crowdsec_%s_drop_packets=%s\n' "$1" "$3"
        printf 'crowdsec_%s_drop_bytes=%s\n' "$1" "$4"
}

ss_crowdsec_chain_references_set() {
        _sccrs_set=$1
        awk -v wanted="@$_sccrs_set" '
                {
                        for (i=1; i<=NF; i++)
                                if ($i == wanted) found=1
                }
                END { if (found) exit 0; exit 1 }
        '
}

ss_crowdsec_family_inspect() {
        _family=$1
        _counter_status=unknown
        _counter_packets=unknown
        _counter_bytes=unknown
        case "$2" in
                ipv4)
                        _word=ipv4; _enabled=$SS_CROWDSEC_IPV4_ENABLED
                        _setonly=$SS_CROWDSEC_IPV4_SETONLY; _table=$SS_CROWDSEC_IPV4_TABLE
                        _chain=$SS_CROWDSEC_IPV4_CHAIN; _set=$SS_CROWDSEC_IPV4_SET ;;
                ipv6)
                        _word=ipv6; _enabled=$SS_CROWDSEC_IPV6_ENABLED
                        _setonly=$SS_CROWDSEC_IPV6_SETONLY; _table=$SS_CROWDSEC_IPV6_TABLE
                        _chain=$SS_CROWDSEC_IPV6_CHAIN; _set=$SS_CROWDSEC_IPV6_SET ;;
                *) return 2 ;;
        esac
        case "$_enabled" in true) _enabled=enabled ;; false) _enabled=disabled ;; '') _enabled=not_explicit ;; *) _enabled=invalid ;; esac
        case "$_setonly" in true) _setonly=set_only ;; false) _setonly=managed ;; '') _setonly=not_explicit ;; *) _setonly=invalid ;; esac
        printf 'crowdsec_%s_enabled=%s\n' "$_word" "$_enabled"
        printf 'crowdsec_%s_mode=%s\n' "$_word" "$_setonly"
        if [ "$_enabled" = disabled ]; then
                printf 'crowdsec_%s_table_state=disabled\n' "$_word"
                _counter_status=disabled
                ss_crowdsec_family_counter_output "$_word" "$_counter_status" "$_counter_packets" "$_counter_bytes"
                return 0
        fi
        if [ -z "$_table" ] || [ -z "$_chain" ] || [ -z "$_set" ]; then
                printf 'crowdsec_%s_table_state=not_explicit\n' "$_word"
                printf 'crowdsec_%s_chain_state=not_explicit\n' "$_word"
                printf 'crowdsec_%s_set_state=not_explicit\n' "$_word"
                printf 'crowdsec_%s_chain_set_reference=not_verified\n' "$_word"
                _counter_status=not_configured
                ss_crowdsec_family_counter_output "$_word" "$_counter_status" "$_counter_packets" "$_counter_bytes"
                return 0
        fi
        if ! ss_crowdsec_safe_ident "$_table" || ! ss_crowdsec_safe_ident "$_chain" || ! ss_crowdsec_safe_ident "$_set"; then
                printf 'crowdsec_%s_table_state=invalid_config\n' "$_word"
                _counter_status=invalid_config
                ss_crowdsec_family_counter_output "$_word" "$_counter_status" "$_counter_packets" "$_counter_bytes"
                return 1
        fi
        if ! command -v "$SS_CROWDSEC_NFT" >/dev/null 2>&1; then
                printf 'crowdsec_%s_table_state=unknown_no_nft\n' "$_word"
                _counter_status=unavailable_no_nft
                ss_crowdsec_family_counter_output "$_word" "$_counter_status" "$_counter_packets" "$_counter_bytes"
                return 0
        fi
        "$SS_CROWDSEC_NFT" list table "$_family" "$_table" >/dev/null 2>&1 && _table_state=present || _table_state=absent
        "$SS_CROWDSEC_NFT" list chain "$_family" "$_table" "$_chain" >/dev/null 2>&1 && _chain_state=present || _chain_state=absent
        "$SS_CROWDSEC_NFT" list set "$_family" "$_table" "$_set" >/dev/null 2>&1 && _set_state=present || _set_state=absent
        _reference_state=not_verified
        if [ "$_chain_state" = present ] && [ "$_set_state" = present ]; then
                _rules=$("$SS_CROWDSEC_NFT" list chain "$_family" "$_table" "$_chain" 2>/dev/null) || _rules=
                printf '%s\n' "$_rules" | ss_crowdsec_chain_references_set "$_set" && _reference_state=references_configured_set || _reference_state=no_configured_set_reference
                if [ "$_reference_state" = references_configured_set ]; then
                        _counter_summary=$(printf '%s\n' "$_rules" | ss_crowdsec_drop_counter_summary "$_set")
                        IFS='|' read -r _counter_status _counter_packets _counter_bytes <<EOF_CROWDSEC_COUNTERS
$_counter_summary
EOF_CROWDSEC_COUNTERS
                else
                        _counter_status=no_configured_set_reference
                fi
        else
                _counter_status=unavailable_chain_or_set
        fi
        printf 'crowdsec_%s_table=%s\n' "$_word" "$_table"
        printf 'crowdsec_%s_chain=%s\n' "$_word" "$_chain"
        printf 'crowdsec_%s_set=%s\n' "$_word" "$_set"
        printf 'crowdsec_%s_table_state=%s\n' "$_word" "$_table_state"
        printf 'crowdsec_%s_chain_state=%s\n' "$_word" "$_chain_state"
        printf 'crowdsec_%s_set_state=%s\n' "$_word" "$_set_state"
        printf 'crowdsec_%s_chain_set_reference=%s\n' "$_word" "$_reference_state"
        ss_crowdsec_family_counter_output "$_word" "$_counter_status" "$_counter_packets" "$_counter_bytes"
}


# Read only the local human-readable bouncer registry. Raw/JSON fields are not
# requested, and only aggregate firewall-bouncer status survives parsing.
ss_crowdsec_bouncer_registry_inspect() {
        SS_CROWDSEC_FIREWALL_BOUNCER_NAMES=
        if ! command -v "$SS_CROWDSEC_CLI" >/dev/null 2>&1; then
                printf 'crowdsec_bouncer_registry=unavailable_no_cscli\n'
                printf 'crowdsec_firewall_bouncer_registered=unknown\n'
                printf 'crowdsec_firewall_bouncer_valid_marked=unknown\n'
                printf 'crowdsec_firewall_bouncer_last_api_pull=unknown\n'
                return 0
        fi
        _sci_registry=$("$SS_CROWDSEC_CLI" bouncers list --output human 2>/dev/null) || {
                printf 'crowdsec_bouncer_registry=query_failed\n'
                printf 'crowdsec_firewall_bouncer_registered=unknown\n'
                printf 'crowdsec_firewall_bouncer_valid_marked=unknown\n'
                printf 'crowdsec_firewall_bouncer_last_api_pull=unknown\n'
                return 0
        }
        SS_CROWDSEC_FIREWALL_BOUNCER_NAMES=$(printf '%s\\n' "$_sci_registry" | awk '
                /crowdsec-firewall-bouncer/ {
                        name=$1
                        if (name ~ /^[A-Za-z0-9_.-]+$/) print name
                }
        ')
        _sci_summary=$(printf '%s\n' "$_sci_registry" | awk '
                {
                        if ($0 !~ /crowdsec-firewall-bouncer/) next
                        total++
                        timestamp = ""
                        for (i = 1; i <= NF; i++)
                                if ($i ~ /^20[0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]([.][0-9]+)?(Z|[+-][0-9][0-9]:[0-9][0-9])$/)
                                        timestamp = $i
                        if (timestamp != "") {
                                pulls++
                                if (timestamp > latest) latest = timestamp
                        }
                        if (index($0, "✔") > 0 || index($0, "✓") > 0 ||
                            tolower($0) ~ /[[:space:]]true[[:space:]]/) valid++
                }
                END { printf "%d|%d|%d|%s\n", total + 0, valid + 0, pulls + 0, latest }
        ') || {
                printf 'crowdsec_bouncer_registry=parse_failed\n'
                printf 'crowdsec_firewall_bouncer_registered=unknown\n'
                printf 'crowdsec_firewall_bouncer_valid_marked=unknown\n'
                printf 'crowdsec_firewall_bouncer_last_api_pull=unknown\n'
                return 0
        }
        IFS='|' read -r _sci_count _sci_valid _sci_pulls _sci_latest <<EOF_CROWDSEC_REGISTRY
$_sci_summary
EOF_CROWDSEC_REGISTRY
        [ -n "$_sci_count" ] || _sci_count=0
        [ -n "$_sci_valid" ] || _sci_valid=0
        [ -n "$_sci_pulls" ] || _sci_pulls=0
        printf 'crowdsec_bouncer_registry=queried\n'
        printf 'crowdsec_firewall_bouncer_registered=%s\n' "$_sci_count"
        printf 'crowdsec_firewall_bouncer_valid_marked=%s\n' "$_sci_valid"
        if [ "$_sci_pulls" -gt 0 ] 2>/dev/null; then
                printf 'crowdsec_firewall_bouncer_pull_evidence=timestamp_recorded\n'
                printf 'crowdsec_firewall_bouncer_last_api_pull=%s\n' "$_sci_latest"
        else
                printf 'crowdsec_firewall_bouncer_pull_evidence=not_recorded\n'
                printf 'crowdsec_firewall_bouncer_last_api_pull=not_recorded\n'
        fi
}



# Read-only CrowdSec telemetry. Bouncer names are local selectors only: never
# emitted in output, logs, counters or status records.
ss_crowdsec_numeric_sum_file() {
        [ -s "$1" ] || return 1
        awk '
                /^[[:space:]]*[0-9]+[[:space:]]*$/ {
                        total += $1
                        count++
                }
                END {
                        if (count == 0) exit 1
                        printf "%.0f\n", total
                }
        ' "$1"
}

ss_crowdsec_firewall_metrics_inspect() {
        if ! command -v "$SS_CROWDSEC_CLI" >/dev/null 2>&1; then
                printf 'crowdsec_firewall_bouncer_metrics_status=unavailable_no_cscli\n'
                printf 'crowdsec_firewall_bouncer_dropped_bytes=unknown\n'
                printf 'crowdsec_firewall_bouncer_dropped_packets=unknown\n'
                return 0
        fi
        if [ -z "$SS_CROWDSEC_FIREWALL_BOUNCER_NAMES" ]; then
                printf 'crowdsec_firewall_bouncer_metrics_status=unavailable_no_registered_firewall_bouncer\n'
                printf 'crowdsec_firewall_bouncer_dropped_bytes=unknown\n'
                printf 'crowdsec_firewall_bouncer_dropped_packets=unknown\n'
                return 0
        fi
        command -v "$SS_CROWDSEC_JSONFILTER" >/dev/null 2>&1 || {
                printf 'crowdsec_firewall_bouncer_metrics_status=unavailable_no_jsonfilter\n'
                printf 'crowdsec_firewall_bouncer_dropped_bytes=unknown\n'
                printf 'crowdsec_firewall_bouncer_dropped_packets=unknown\n'
                return 0
        }
        _scfm_tmp=$(mktemp -d /tmp/stealth-suite-crowdsec-metrics.XXXXXX 2>/dev/null) || {
                printf 'crowdsec_firewall_bouncer_metrics_status=unavailable_tempfile\n'
                return 0
        }
        chmod 700 "$_scfm_tmp" 2>/dev/null || :
        if ! "$SS_CROWDSEC_CLI" metrics show bouncers --no-unit --output json \
                > "$_scfm_tmp/bouncers.json" 2>/dev/null; then
                rm -rf "$_scfm_tmp"
                printf 'crowdsec_firewall_bouncer_metrics_status=unavailable_query_failed\n'
                printf 'crowdsec_firewall_bouncer_dropped_bytes=unknown\n'
                printf 'crowdsec_firewall_bouncer_dropped_packets=unknown\n'
                return 0
        fi
        : > "$_scfm_tmp/drop-bytes"
        : > "$_scfm_tmp/drop-packets"
        for _scfm_name in $SS_CROWDSEC_FIREWALL_BOUNCER_NAMES; do
                case "$_scfm_name" in ''|*[!A-Za-z0-9_.-]*) continue ;; esac
                "$SS_CROWDSEC_JSONFILTER" -i "$_scfm_tmp/bouncers.json" \
                        -e "@.bouncers[\"$_scfm_name\"].*.dropped.byte" \
                        >> "$_scfm_tmp/drop-bytes" 2>/dev/null || :
                "$SS_CROWDSEC_JSONFILTER" -i "$_scfm_tmp/bouncers.json" \
                        -e "@.bouncers[\"$_scfm_name\"].*.dropped.packet" \
                        >> "$_scfm_tmp/drop-packets" 2>/dev/null || :
        done
        _scfm_bytes=$(ss_crowdsec_numeric_sum_file "$_scfm_tmp/drop-bytes") || _scfm_bytes=unknown
        _scfm_packets=$(ss_crowdsec_numeric_sum_file "$_scfm_tmp/drop-packets") || _scfm_packets=unknown
        rm -rf "$_scfm_tmp"
        if [ "$_scfm_bytes" != unknown ] && [ "$_scfm_packets" != unknown ]; then
                _scfm_status=available
        elif [ "$_scfm_bytes" != unknown ] || [ "$_scfm_packets" != unknown ]; then
                _scfm_status=partial
        else
                _scfm_status=not_reported_or_unrecognized
        fi
        printf 'crowdsec_firewall_bouncer_metrics_status=%s\n' "$_scfm_status"
        printf 'crowdsec_firewall_bouncer_dropped_bytes=%s\n' "$_scfm_bytes"
        printf 'crowdsec_firewall_bouncer_dropped_packets=%s\n' "$_scfm_packets"
        printf 'crowdsec_firewall_bouncer_metrics_source=cscli_metrics_firewall_bouncer_report\n'
}

ss_crowdsec_decision_stream_inspect() {
        if ! command -v "$SS_CROWDSEC_CLI" >/dev/null 2>&1; then
                printf 'crowdsec_decision_stream_metrics_status=unavailable_no_cscli\n'
                printf 'crowdsec_decision_stream_get_requests=unknown\n'
                printf 'crowdsec_decision_stream_head_requests=unknown\n'
                return 0
        fi
        _scds_output=$("$SS_CROWDSEC_CLI" metrics show lapi-bouncer --no-unit --output human 2>/dev/null) || {
                printf 'crowdsec_decision_stream_metrics_status=unavailable_query_failed\n'
                printf 'crowdsec_decision_stream_get_requests=unknown\n'
                printf 'crowdsec_decision_stream_head_requests=unknown\n'
                return 0
        }
        _scds_summary=$(printf '%s\n' "$_scds_output" | sed 's/│/|/g' | awk -F '|' '
                function trim(value) {
                        gsub(/^[[:space:]]+|[[:space:]]+$/, "", value)
                        return value
                }
                NF >= 5 {
                        route=trim($3)
                        method=trim($4)
                        hits=trim($5)
                        if (route != "/v1/decisions/stream" || hits !~ /^[0-9]+$/) next
                        if (method == "GET") { get+=hits; found=1 }
                        else if (method == "HEAD") { head+=hits; found=1 }
                }
                END {
                        if (!found) exit 1
                        printf "%.0f|%.0f\n", get+0, head+0
                }
        ') || {
                printf 'crowdsec_decision_stream_metrics_status=not_reported_or_unrecognized\n'
                printf 'crowdsec_decision_stream_get_requests=unknown\n'
                printf 'crowdsec_decision_stream_head_requests=unknown\n'
                return 0
        }
        IFS='|' read -r _scds_get _scds_head <<EOF_CROWDSEC_DECISION_STREAM
$_scds_summary
EOF_CROWDSEC_DECISION_STREAM
        printf 'crowdsec_decision_stream_metrics_status=available\n'
        printf 'crowdsec_decision_stream_get_requests=%s\n' "$_scds_get"
        printf 'crowdsec_decision_stream_head_requests=%s\n' "$_scds_head"
        printf 'crowdsec_decision_stream_metrics_source=local_api_bouncer_request_counters_all_bouncers\n'
}

# On-demand active-decision counts from the local CrowdSec API via cscli.
# The JSON is transient input only: decision values, IPs, usernames, origins
# and scenarios are never copied to output, logs or persistent storage.
ss_crowdsec_decision_summary_inspect() {
        _scds2_limit=1000
        if ! command -v "$SS_CROWDSEC_CLI" >/dev/null 2>&1; then
                printf 'crowdsec_lapi_decisions_status=unavailable_no_cscli\n'
                printf 'crowdsec_lapi_decisions_count=unknown\n'
                return 0
        fi
        if ! command -v "$SS_CROWDSEC_JSONFILTER" >/dev/null 2>&1; then
                printf 'crowdsec_lapi_decisions_status=unavailable_no_jsonfilter\n'
                printf 'crowdsec_lapi_decisions_count=unknown\n'
                return 0
        fi
        _scds2_tmp=$(mktemp -d /tmp/stealth-suite-crowdsec-decisions.XXXXXX 2>/dev/null) || {
                printf 'crowdsec_lapi_decisions_status=unavailable_tempfile\n'
                printf 'crowdsec_lapi_decisions_count=unknown\n'
                return 0
        }
        chmod 700 "$_scds2_tmp" 2>/dev/null || :
        if ! "$SS_CROWDSEC_CLI" decisions list --no-simu --limit "$_scds2_limit" --output json \
                > "$_scds2_tmp/decisions.json" 2>/dev/null; then
                rm -rf "$_scds2_tmp"
                printf 'crowdsec_lapi_decisions_status=query_failed\n'
                printf 'crowdsec_lapi_decisions_count=unknown\n'
                return 0
        fi
        if ! "$SS_CROWDSEC_JSONFILTER" -i "$_scds2_tmp/decisions.json" \
                -e '@[*].decisions[*].scope' > "$_scds2_tmp/scopes" 2>/dev/null ||
           ! "$SS_CROWDSEC_JSONFILTER" -i "$_scds2_tmp/decisions.json" \
                -e '@[*].decisions[*].type' > "$_scds2_tmp/types" 2>/dev/null ||
           ! "$SS_CROWDSEC_JSONFILTER" -i "$_scds2_tmp/decisions.json" \
                -e '@[*].id' > "$_scds2_tmp/alert_ids" 2>/dev/null; then
                rm -rf "$_scds2_tmp"
                printf 'crowdsec_lapi_decisions_status=invalid_response_schema\n'
                printf 'crowdsec_lapi_decisions_count=unknown\n'
                return 0
        fi
        _scds2_scope_count=$(awk 'END { print NR + 0 }' "$_scds2_tmp/scopes")
        _scds2_type_count=$(awk 'END { print NR + 0 }' "$_scds2_tmp/types")
        _scds2_alert_count=$(awk '
                {
                        if ($0 !~ /^[0-9]+$/) invalid=1
                        count++
                }
                END {
                        if (invalid) exit 2
                        printf "%.0f\n", count + 0
                }
        ' "$_scds2_tmp/alert_ids" 2>/dev/null) || {
                rm -rf "$_scds2_tmp"
                printf 'crowdsec_lapi_decisions_status=invalid_response_schema\n'
                printf 'crowdsec_lapi_decisions_count=unknown\n'
                return 0
        }
        case "$_scds2_scope_count:$_scds2_type_count:$_scds2_alert_count" in
                *[!0-9:]*|:*|*::*|*:)
                        rm -rf "$_scds2_tmp"
                        printf 'crowdsec_lapi_decisions_status=invalid_response_schema\n'
                        printf 'crowdsec_lapi_decisions_count=unknown\n'
                        return 0
                        ;;
        esac
        if [ "$_scds2_scope_count" != "$_scds2_type_count" ] ||
           { [ "$_scds2_scope_count" -gt 0 ] && [ "$_scds2_alert_count" -eq 0 ]; }; then
                rm -rf "$_scds2_tmp"
                printf 'crowdsec_lapi_decisions_status=invalid_response_schema\n'
                printf 'crowdsec_lapi_decisions_count=unknown\n'
                return 0
        fi
        if [ "$_scds2_scope_count" -eq 0 ]; then
                _scds2_summary='0|0|0|0|0|0|0|0'
        else
                _scds2_summary=$(awk '
                  NR == FNR {
                        scope[FNR] = tolower($0)
                        if ($0 !~ /^[A-Za-z][A-Za-z0-9_.-]*$/) invalid=1
                        next
                  }
                  {
                        current_scope = scope[FNR]
                        current_type = tolower($0)
                        if (current_scope == "") invalid=1
                        if ($0 !~ /^[A-Za-z][A-Za-z0-9_.-]*$/) invalid=1
                        total++
                        if (current_scope == "ip") ip++
                        else if (current_scope == "range") range++
                        else other_scope++
                        if (current_type == "ban") ban++
                        else if (current_type == "captcha") captcha++
                        else if (current_type == "throttle") throttle++
                        else other_type++
                  }
                  END {
                        if (invalid || total != FNR) exit 2
                        printf "%.0f|%.0f|%.0f|%.0f|%.0f|%.0f|%.0f|%.0f\n", \
                                total, ip+0, range+0, other_scope+0, \
                                ban+0, captcha+0, throttle+0, other_type+0
                  }
                ' "$_scds2_tmp/scopes" "$_scds2_tmp/types" 2>/dev/null) || {
                        rm -rf "$_scds2_tmp"
                        printf 'crowdsec_lapi_decisions_status=invalid_response_schema\n'
                        printf 'crowdsec_lapi_decisions_count=unknown\n'
                        return 0
                }
        fi
        rm -rf "$_scds2_tmp"
        IFS='|' read -r _scds2_total _scds2_ip _scds2_range _scds2_other_scope \
                _scds2_ban _scds2_captcha _scds2_throttle _scds2_other_type <<EOF_CROWDSEC_DECISION_SUMMARY
$_scds2_summary
EOF_CROWDSEC_DECISION_SUMMARY
        case "$_scds2_total:$_scds2_ip:$_scds2_range:$_scds2_other_scope:$_scds2_ban:$_scds2_captcha:$_scds2_throttle:$_scds2_other_type" in
                *[!0-9:]*|:*)
                        printf 'crowdsec_lapi_decisions_status=invalid_response_schema\n'
                        printf 'crowdsec_lapi_decisions_count=unknown\n'
                        return 0
                        ;;
        esac
        if [ "$_scds2_alert_count" -ge "$_scds2_limit" ]; then
                _scds2_truncation=possible_at_alert_limit
        else
                _scds2_truncation=below_alert_limit
        fi
        printf 'crowdsec_lapi_decisions_status=available\n'
        printf 'crowdsec_lapi_alerts_examined=%s\n' "$_scds2_alert_count"
        printf 'crowdsec_lapi_alert_limit=%s\n' "$_scds2_limit"
        printf 'crowdsec_lapi_decisions_count=%s\n' "$_scds2_total"
        printf 'crowdsec_lapi_decisions_scope_ip=%s\n' "$_scds2_ip"
        printf 'crowdsec_lapi_decisions_scope_range=%s\n' "$_scds2_range"
        printf 'crowdsec_lapi_decisions_scope_other=%s\n' "$_scds2_other_scope"
        printf 'crowdsec_lapi_decisions_type_ban=%s\n' "$_scds2_ban"
        printf 'crowdsec_lapi_decisions_type_captcha=%s\n' "$_scds2_captcha"
        printf 'crowdsec_lapi_decisions_type_throttle=%s\n' "$_scds2_throttle"
        printf 'crowdsec_lapi_decisions_type_other=%s\n' "$_scds2_other_type"
        printf 'crowdsec_lapi_decisions_truncation=%s\n' "$_scds2_truncation"
        printf 'crowdsec_lapi_decisions_values_emitted=0\ncrowdsec_lapi_decisions_persisted=0\n'
}

ss_crowdsec_inspect() {
        _sci_agent=absent; _sci_bouncer=absent; _sci_config=absent
        ss_package_installed crowdsec && _sci_agent=installed
        if ss_package_installed crowdsec-firewall-bouncer-nftables ||
           ss_package_installed crowdsec-firewall-bouncer; then _sci_bouncer=installed; fi
        if [ -r "$SS_CROWDSEC_CONFIG" ] || [ -r "$SS_CROWDSEC_CONFIG.local" ]; then _sci_config=present; fi
        _sci_agent_process=$(ss_crowdsec_process_state crowdsec)
        _sci_bouncer_process=$(ss_crowdsec_process_state crowdsec-firewall-bouncer)
        _sci_mode=$(ss_crowdsec_cfg_get mode)
        SS_CROWDSEC_IPV4_ENABLED=$(ss_crowdsec_cfg_get nftables.ipv4.enabled)
        SS_CROWDSEC_IPV4_SETONLY=$(ss_crowdsec_cfg_get nftables.ipv4.set-only)
        SS_CROWDSEC_IPV4_TABLE=$(ss_crowdsec_cfg_get nftables.ipv4.table)
        SS_CROWDSEC_IPV4_CHAIN=$(ss_crowdsec_cfg_get nftables.ipv4.chain)
        SS_CROWDSEC_IPV4_SET=$(ss_crowdsec_cfg_get blacklists_ipv4)
        SS_CROWDSEC_IPV6_ENABLED=$(ss_crowdsec_cfg_get nftables.ipv6.enabled)
        SS_CROWDSEC_IPV6_SETONLY=$(ss_crowdsec_cfg_get nftables.ipv6.set-only)
        SS_CROWDSEC_IPV6_TABLE=$(ss_crowdsec_cfg_get nftables.ipv6.table)
        SS_CROWDSEC_IPV6_CHAIN=$(ss_crowdsec_cfg_get nftables.ipv6.chain)
        SS_CROWDSEC_IPV6_SET=$(ss_crowdsec_cfg_get blacklists_ipv6)
        printf 'inspection=read-only\n'
        printf 'crowdsec_agent_package=%s\n' "$_sci_agent"
        printf 'crowdsec_bouncer_package=%s\n' "$_sci_bouncer"
        printf 'crowdsec_agent_process=%s\n' "$_sci_agent_process"
        printf 'crowdsec_bouncer_process=%s\n' "$_sci_bouncer_process"
        printf 'crowdsec_bouncer_config=%s\n' "$_sci_config"
        printf 'crowdsec_bouncer_mode=%s\n' "${_sci_mode:-not_explicit}"
        ss_crowdsec_bouncer_registry_inspect
        ss_crowdsec_firewall_metrics_inspect
        ss_crowdsec_decision_stream_inspect
        ss_crowdsec_decision_summary_inspect
        if [ "$_sci_mode" = nftables ]; then
                ss_crowdsec_family_inspect ip ipv4
                ss_crowdsec_family_inspect ip6 ipv6
        else
                printf 'crowdsec_backend_topology=not_nftables_or_unknown\n'
        fi
        printf 'crowdsec_policy_activity=not_verified\n'
        printf 'decision_sync=owned_by_crowdsec_firewall_bouncer\n'
        printf 'api_credentials_read=0\n'
        printf 'crowdsec_config_modified=0\n'
        printf 'firewall_modified=0\n'
        printf 'ownership_note=CrowdSec retains ownership of its configuration, API credentials, decisions, sets and nftables tables.\n'
}
