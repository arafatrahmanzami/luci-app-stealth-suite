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


sa_dnsmasq_persistent_client_counts() {
        _sdpc_history=$1
        _sdpc_cutoff=$2
        [ -s "$_sdpc_history" ] || { printf 'total=0\n'; return 0; }
        awk -F '\t' -v cutoff="$_sdpc_cutoff" '
                function valid_ipv4(s, a, n, i) {
                        n=split(s,a,"[.]")
                        if (n != 4) return 0
                        for (i=1; i<=4; i++)
                                if (a[i] !~ /^[0-9]+$/ || a[i] > 255) return 0
                        return 1
                }
                function valid_ipv6(s) {
                        return length(s) <= 45 && s ~ /^[[:xdigit:]:.]+$/ &&
                                index(s, ":") > 0 && s != "::" &&
                                tolower(substr(s,1,2)) != "ff"
                }
                NF == 3 && $1 ~ /^[0-9]+$/ && $1 >= cutoff &&
                (valid_ipv4($2) || valid_ipv6($2)) && $3 ~ /^[-A-Za-z0-9|:.]+$/ {
                        counts[$2]++
                        total++
                }
                END {
                        printf "total=%d\n", total + 0
                        for (ip in counts) printf "%s=%d\n", ip, counts[ip]
                }
        ' "$_sdpc_history"
}


sa_dnsmasq_persistent_device_counts() {
        _sdpd_history=$1
        _sdpd_cutoff=$2
        [ -s "$_sdpd_history" ] || { printf 'total=0\n'; return 0; }
        awk -F '\t' -v cutoff="$_sdpd_cutoff" '
                function valid_client(s, a, n, i) {
                        if (index(s, ":"))
                                return length(s) <= 45 && s ~ /^[[:xdigit:]:.]+$/ &&
                                        s != "::" && tolower(substr(s,1,2)) != "ff"
                        n=split(s,a,"[.]")
                        if (n != 4) return 0
                        for (i=1; i<=4; i++)
                                if (a[i] !~ /^[0-9]+$/ || a[i] > 255) return 0
                        return 1
                }
                function valid_mac(s, a, n, i) {
                        n=split(s,a,":")
                        if (n != 6) return 0
                        for (i=1; i<=6; i++)
                                if (a[i] !~ /^[[:xdigit:]][[:xdigit:]]$/) return 0
                        return 1
                }
                NF == 5 && $1 ~ /^[0-9]+$/ && $1 >= cutoff &&
                valid_client($2) && valid_mac($3) &&
                length($4) <= 63 && $4 ~ /^[A-Za-z0-9_.-]+$/ &&
                $5 ~ /^[-A-Za-z0-9|:.]+$/ {
                        mac=tolower($3)
                        counts[mac]++
                        if ($1 >= latest[mac]) {
                                latest[mac]=$1
                                hostname[mac]=$4
                        }
                        total++
                }
                END {
                        printf "total=%d\n", total + 0
                        for (mac in counts) printf "%s|%s|%d\n", mac, hostname[mac], counts[mac]
                }
        ' "$_sdpd_history"
}


# Persist privacy-safe aggregate dnsmasq sinkhole-response evidence.
# The history contains epoch + salted SHA-256 fingerprints of response metadata,
# never queried domains or clear requester addresses.
sa_dnsmasq_block_response_snapshot() (
        _sdb_active="$SA_DATA_DIR/active.conf"
        _sdb_history="$SA_DATA_DIR/dnsmasq-block-statistics.tsv"
        _sdb_key="$SA_DATA_DIR/dnsmasq-block-statistics.key"
        [ ! -L "$_sdb_active" ] && sa_owned_file "$_sdb_active" || exit 1
        sa_dnsmasq_query_logging_enabled || exit 1
        command -v logread >/dev/null 2>&1 || exit 1
        command -v sha256sum >/dev/null 2>&1 || exit 1
        command -v od >/dev/null 2>&1 || exit 1
        [ ! -L "$_sdb_history" ] || exit 1
        [ ! -L "$_sdb_key" ] || exit 1
        _sdb_now=$(date +%s 2>/dev/null) || exit 1
        case "$_sdb_now" in ''|*[!0-9]*) exit 1 ;; esac
        _sdb_days=$(sa_bounded_uint "$(sa_cfg statistics_retention_days)" 1 30 7)
        _sdb_cutoff=$((_sdb_now - _sdb_days * 86400))
        _sdb_tmp=$(mktemp -d "$SA_RUNTIME_DIR/dnsmasq-block.XXXXXX") || exit 1
        chmod 700 "$_sdb_tmp" 2>/dev/null || :
        _sdb_key_tmp=
        _sdb_history_tmp=
        trap 'rm -rf "$_sdb_tmp"; [ -z "${_sdb_key_tmp:-}" ] || rm -f "$_sdb_key_tmp"; [ -z "${_sdb_history_tmp:-}" ] || rm -f "$_sdb_history_tmp"' 0 HUP INT TERM
        if [ ! -f "$_sdb_key" ]; then
                _sdb_salt=$(od -An -N32 -tx1 /dev/urandom 2>/dev/null | tr -d ' \n') || exit 1
                case "$_sdb_salt" in ''|*[!0-9a-f]*) exit 1 ;; esac
                [ "$(printf '%s' "$_sdb_salt" | wc -c | tr -d ' ')" = 64 ] || exit 1
                _sdb_key_tmp=$(mktemp "$SA_DATA_DIR/.dnsmasq-block-key.XXXXXX") || exit 1
                (umask 077; printf '%s\n' "$_sdb_salt" > "$_sdb_key_tmp") || exit 1
                chmod 600 "$_sdb_key_tmp" 2>/dev/null || exit 1
                mv -f "$_sdb_key_tmp" "$_sdb_key" || exit 1
                _sdb_key_tmp=
        fi
        [ -f "$_sdb_key" ] || exit 1
        chmod 600 "$_sdb_key" 2>/dev/null || exit 1
        _sdb_salt=$(cat "$_sdb_key" 2>/dev/null) || exit 1
        case "$_sdb_salt" in ''|*[!0-9a-f]*) exit 1 ;; esac
        [ "$(printf '%s' "$_sdb_salt" | wc -c | tr -d ' ')" = 64 ] || exit 1
        logread -e dnsmasq > "$_sdb_tmp/log" 2>/dev/null || exit 1
        awk -v active_file="$_sdb_active" '
                function valid_domain(d, n, a, i, label) {
                        d=tolower(d)
                        sub(/\.$/, "", d)
                        if (length(d)<3 || length(d)>253) return 0
                        if (d !~ /^[a-z0-9.-]+$/ || d !~ /\./ || d ~ /\.\.|^\.|\.$/) return 0
                        n=split(d,a,".")
                        if (n<2) return 0
                        for (i=1;i<=n;i++) {
                                label=a[i]
                                if (length(label)<1 || length(label)>63) return 0
                                if (label !~ /^[a-z0-9]/ || label !~ /[a-z0-9]$/ ||
                                    label !~ /^[a-z0-9-]+$/) return 0
                        }
                        return 1
                }
                BEGIN {
                        while ((getline line < active_file)>0) {
                                if (line !~ /^address=\//) continue
                                sub(/^address=\//,"",line)
                                n=split(line,part,"/")
                                d=tolower(part[1])
                                if (n>=2 && valid_domain(d) &&
                                    (part[2]=="0.0.0.0" || part[2]=="::")) {
                                        if (rule_count>=16384) {
                                                overflow=1
                                                exit
                                        }
                                        blocked[d]=1
                                        rule_count++
                                }
                        }
                        close(active_file)
                }
                {
                        if (overflow) next
                        for (i=1;i<=NF-3;i++) {
                                if ($i!="config" || $(i+2)!="is") continue
                                domain=tolower($(i+1))
                                sub(/\.$/,"",domain)
                                answer=$(i+3)
                                if (!valid_domain(domain) ||
                                    (answer!="0.0.0.0" && answer!="::")) continue
                                candidate=domain
                                matched=0
                                while (candidate ~ /\./) {
                                        if (candidate in blocked) {
                                                matched=1
                                                break
                                        }
                                        sub(/^[^.]+\./,"",candidate)
                                }
                                if (!matched) continue
                                if (event_count>=4096) {
                                        overflow=1
                                        next
                                }
                                id=$(i-2)
                                peer=$(i-1)
                                proc=$(i-3)
                                if (id !~ /^[0-9]+$/ ||
                                    peer !~ /^[[:xdigit:]:.]+\/[0-9]+$/) continue
                                sub(/^.*dnsmasq\[/,"",proc)
                                sub(/\].*$/,"",proc)
                                if (proc !~ /^[0-9]+$/) continue
                                event_count++
                                # Only event metadata is emitted; the domain is omitted.
                                printf "%s|%s|%s|%s|%s|%s|%s\n",
                                        $1,$2,$3,proc,id,peer,answer
                                break
                        }
                }
                END { if (overflow) exit 2 }
        ' "$_sdb_tmp/log" > "$_sdb_tmp/events" || exit 1
        : > "$_sdb_tmp/new" || exit 1
        while IFS= read -r _sdb_event; do
                [ -n "$_sdb_event" ] || continue
                _sdb_hash=$(printf '%s|%s' "$_sdb_salt" "$_sdb_event" |
                        sha256sum 2>/dev/null | awk '{print $1}') || exit 1
                case "$_sdb_hash" in ''|*[!0-9a-f]*) exit 1 ;; esac
                [ "$(printf '%s' "$_sdb_hash" | wc -c | tr -d ' ')" = 64 ] || exit 1
                printf '%s\t%s\n' "$_sdb_now" "$_sdb_hash" >> "$_sdb_tmp/new" || exit 1
        done < "$_sdb_tmp/events"
        : > "$_sdb_tmp/old" || exit 1
        if [ -e "$_sdb_history" ]; then
                [ -f "$_sdb_history" ] && [ ! -L "$_sdb_history" ] || exit 1
                awk -F '\t' -v cutoff="$_sdb_cutoff" '
                        NF==2 && $1 ~ /^[0-9]+$/ && $1>=cutoff &&
                        length($2)==64 && $2 ~ /^[0-9a-f]+$/ { print }
                ' "$_sdb_history" > "$_sdb_tmp/old" || exit 1
        fi
        [ -s "$_sdb_tmp/old" ] || [ -s "$_sdb_tmp/new" ] || exit 0
        cat "$_sdb_tmp/old" "$_sdb_tmp/new" |
                awk -F '\t' 'NF==2 && !seen[$2]++ { print $1 "\t" $2 }' \
                        > "$_sdb_tmp/unique" || exit 1
        _sdb_history_tmp=$(mktemp "$SA_DATA_DIR/.dnsmasq-block-history.XXXXXX") || exit 1
        tail -n 50000 "$_sdb_tmp/unique" > "$_sdb_history_tmp" || exit 1
        chmod 600 "$_sdb_history_tmp" 2>/dev/null || exit 1
        mv -f "$_sdb_history_tmp" "$_sdb_history" || exit 1
        _sdb_history_tmp=
)

sa_dnsmasq_persistent_block_count() {
        _sdb_count_file=$1
        _sdb_count_cutoff=$2
        [ ! -L "$_sdb_count_file" ] || return 1
        [ -f "$_sdb_count_file" ] || { printf '0\n'; return 0; }
        awk -F '\t' -v cutoff="$_sdb_count_cutoff" '
                NF==2 && $1 ~ /^[0-9]+$/ && $1>=cutoff &&
                length($2)==64 && $2 ~ /^[0-9a-f]+$/ { count++ }
                END { printf "%d\n", count+0 }
        ' "$_sdb_count_file"
}

sa_dnsmasq_stats_snapshot() (
        _sdss_history="$SA_DATA_DIR/dnsmasq-client-statistics.tsv"
        _sdss_identity_history="$SA_DATA_DIR/dnsmasq-client-devices.tsv"
        _sdss_identity_enabled=$(sa_cfg statistics_include_device_identity)
        case "$_sdss_identity_enabled" in 1) ;; *) _sdss_identity_enabled=0 ;; esac
        _sdss_lease_file=$(printenv STEALTH_ADBLOCK_DHCP_LEASE_FILE 2>/dev/null) || _sdss_lease_file=
        [ -n "$_sdss_lease_file" ] || _sdss_lease_file=/tmp/dhcp.leases
        [ -r "$_sdss_lease_file" ] || _sdss_lease_file=
        _sdss_now=$(date +%s 2>/dev/null) || exit 1
        case "$_sdss_now" in ''|*[!0-9]*) exit 1 ;; esac
        _sdss_days=$(sa_bounded_uint "$(sa_cfg statistics_retention_days)" 1 30 7)
        _sdss_cutoff=$((_sdss_now - _sdss_days * 86400))
        _sdss_tmp=$(mktemp -d "$SA_RUNTIME_DIR/dnsmasq-stats.XXXXXX") || exit 1
        chmod 700 "$_sdss_tmp" 2>/dev/null || :
        trap 'rm -rf "$_sdss_tmp"' 0 HUP INT TERM
        [ ! -L "$_sdss_history" ] || {
                sa_err 'Refusing to follow a symlinked dnsmasq statistics file'
                exit 1
        }
        sa_dnsmasq_query_logging_enabled || {
                sa_err 'dnsmasq logqueries=1 is not enabled; statistics logging was not changed'
                exit 1
        }
        command -v logread >/dev/null 2>&1 || {
                sa_err 'logread is unavailable'
                exit 1
        }
        _sdss_old="$_sdss_tmp/old.tsv"
        _sdss_new="$_sdss_tmp/new.tsv"
        _sdss_all="$_sdss_tmp/all.tsv"
        _sdss_capped="$_sdss_tmp/capped.tsv"
        _sdss_identity_old="$_sdss_tmp/identity-old.tsv"
        _sdss_identity_new="$_sdss_tmp/identity-new.tsv"
        _sdss_identity_all="$_sdss_tmp/identity-all.tsv"
        _sdss_identity_capped="$_sdss_tmp/identity-capped.tsv"
        _sdss_neigh_override=$(printenv STEALTH_ADBLOCK_IPV6_NEIGHBOR_FILE 2>/dev/null) || _sdss_neigh_override=
        _sdss_neigh_file="$_sdss_tmp/ipv6-neighbors.txt"
        if [ "$_sdss_identity_enabled" = 1 ]; then
                if [ -n "$_sdss_neigh_override" ]; then
                        if [ -r "$_sdss_neigh_override" ]; then
                                _sdss_neigh_file="$_sdss_neigh_override"
                        else
                                : > "$_sdss_neigh_file"
                        fi
                elif command -v ip >/dev/null 2>&1; then
                        ip -6 neigh show > "$_sdss_neigh_file" 2>/dev/null || :
                else
                        : > "$_sdss_neigh_file"
                fi
        else
                : > "$_sdss_neigh_file"
        fi
        : > "$_sdss_old"
        : > "$_sdss_identity_old"
        : > "$_sdss_identity_new"
        if [ "$_sdss_identity_enabled" = 1 ]; then
                [ ! -L "$_sdss_identity_history" ] || {
                        sa_err 'Refusing to follow a symlinked dnsmasq device-identity history file'
                        exit 1
                }
                if [ -f "$_sdss_identity_history" ]; then
                        awk -F '\t' -v cutoff="$_sdss_cutoff" '
                                function valid_client(s, a, n, i) {
                                        if (index(s, ":"))
                                                return length(s) <= 45 && s ~ /^[[:xdigit:]:.]+$/ &&
                                                        s != "::" && tolower(substr(s,1,2)) != "ff"
                                        n=split(s,a,"[.]")
                                        if (n != 4) return 0
                                        for (i=1; i<=4; i++)
                                                if (a[i] !~ /^[0-9]+$/ || a[i] > 255) return 0
                                        return 1
                                }
                                function valid_mac(s, a, n, i) {
                                        n=split(s,a,":")
                                        if (n != 6) return 0
                                        for (i=1; i<=6; i++)
                                                if (a[i] !~ /^[[:xdigit:]][[:xdigit:]]$/) return 0
                                        return 1
                                }
                                NF == 5 && $1 ~ /^[0-9]+$/ && $1 >= cutoff &&
                                valid_client($2) && valid_mac($3) &&
                                length($4) <= 63 && $4 ~ /^[A-Za-z0-9_.-]+$/ &&
                                $5 ~ /^[-A-Za-z0-9|:.]+$/ { print }
                        ' "$_sdss_identity_history" > "$_sdss_identity_old" || exit 1
                fi
        else
                [ ! -L "$_sdss_identity_history" ] || {
                        sa_err 'Refusing to remove a symlinked dnsmasq device-identity history file'
                        exit 1
                }
                rm -f "$_sdss_identity_history" || exit 1
        fi
        if [ -f "$_sdss_history" ]; then
                awk -F '\t' -v cutoff="$_sdss_cutoff" '
                        function valid_client(s, a, n, i) {
                                if (index(s, ":")) return length(s) <= 45 && s ~ /^[[:xdigit:]:.]+$/
                                n=split(s,a,"[.]")
                                if (n != 4) return 0
                                for (i=1; i<=4; i++)
                                        if (a[i] !~ /^[0-9]+$/ || a[i] > 255) return 0
                                return 1
                        }
                        NF == 3 && $1 ~ /^[0-9]+$/ && $1 >= cutoff &&
                        valid_client($2) && $3 ~ /^[-A-Za-z0-9|:.]+$/ { print }
                ' "$_sdss_history" > "$_sdss_old" || exit 1
        fi
        logread -e dnsmasq 2>/dev/null | awk -v now="$_sdss_now" -v previous="$_sdss_old" '
                function valid_ipv4(s, a, n, i) {
                        n=split(s,a,"[.]")
                        if (n != 4) return 0
                        for (i=1; i<=4; i++)
                                if (a[i] !~ /^[0-9]+$/ || a[i] > 255) return 0
                        return 1
                }
                function valid_ipv6(s) {
                        return length(s) <= 45 && s ~ /^[[:xdigit:]:.]+$/ && index(s, ":") > 0
                }
                BEGIN {
                        while ((getline oldline < previous) > 0) {
                                n=split(oldline, fields, "\t")
                                if (n == 3 && fields[3] != "") seen[fields[3]]=1
                        }
                        close(previous)
                }
                {
                        for (i=1; i<=NF; i++) {
                                if ($i !~ /^query\[[A-Za-z0-9-]+\]$/) continue
                                if (i < 4) break
                                peer=$(i-1)
                                id=$(i-2)
                                process=$(i-3)
                                if (id !~ /^[0-9]+$/ || peer !~ /\/[0-9]+$/) break
                                port=peer
                                sub(/^.*\//, "", port)
                                ip=peer
                                sub(/\/[0-9]+$/, "", ip)
                                if (!valid_ipv4(ip) && !valid_ipv6(ip)) break
                                pid=process
                                sub(/^.*dnsmasq\[/, "", pid)
                                sub(/\].*$/, "", pid)
                                sub(/:$/, "", pid)
                                if (pid !~ /^[0-9]+$/) pid="unknown"
                                qtype=$i
                                sub(/^query\[/, "", qtype)
                                sub(/\]$/, "", qtype)
                                # The key excludes the queried domain name.
                                key=$1 "|" $2 "|" $3 "|" pid "|" id "|" ip "|" port "|" qtype
                                if (!(key in seen)) {
                                        printf "%s\t%s\t%s\n", now, ip, key
                                        seen[key]=1
                                }
                                break
                        }
                }
        ' > "$_sdss_new" || exit 1
        cat "$_sdss_old" "$_sdss_new" > "$_sdss_all" || exit 1
        tail -n 50000 "$_sdss_all" > "$_sdss_capped" || exit 1
        chmod 600 "$_sdss_capped" 2>/dev/null || :
        if [ "$_sdss_identity_enabled" = 1 ]; then
                # Correlate only newly observed events with current, unexpired
                # IPv4 DHCP leases. No DNS domain is ever read from the event
                # key or written to this separate identity history.
                awk -F '\t' -v now="$_sdss_now" -v leasefile="$_sdss_lease_file" -v neighfile="$_sdss_neigh_file" '
                        function valid_ipv4(s, a, n, i) {
                                n=split(s,a,"[.]")
                                if (n != 4) return 0
                                for (i=1; i<=4; i++)
                                        if (a[i] !~ /^[0-9]+$/ || a[i] > 255) return 0
                                return 1
                        }
                        function valid_ipv6(s) {
                                return length(s) <= 45 && s ~ /^[[:xdigit:]:.]+$/ &&
                                        index(s, ":") > 0 && s != "::" &&
                                        tolower(substr(s,1,2)) != "ff"
                        }
                        function valid_client(s) {
                                return valid_ipv4(s) || valid_ipv6(s)
                        }
                        function valid_mac(s, a, n, i) {
                                n=split(s,a,":")
                                if (n != 6) return 0
                                for (i=1; i<=6; i++)
                                        if (a[i] !~ /^[[:xdigit:]][[:xdigit:]]$/) return 0
                                return 1
                        }
                        BEGIN {
                                if (leasefile != "") {
                                        while ((getline lease_line < leasefile) > 0) {
                                                n=split(lease_line, lease_fields, /[ \t]+/)
                                                if (n < 5 || lease_fields[1] !~ /^[0-9]+$/) continue
                                                expiry=lease_fields[1] + 0
                                                if (expiry != 0 && expiry <= now) continue
                                                mac=tolower(lease_fields[2])
                                                ip=lease_fields[3]
                                                hostname=lease_fields[4]
                                                if (!valid_ipv4(ip) || !valid_mac(mac)) continue
                                                if (hostname == "" || hostname == "*" ||
                                                    length(hostname) > 63 || hostname !~ /^[A-Za-z0-9_.-]+$/)
                                                        hostname="unknown"
                                                lease_mac[ip]=mac
                                                lease_hostname[ip]=hostname
                                                lease_hostname_by_mac[mac]=hostname
                                        }
                                        close(leasefile)
                                }
                                if (neighfile != "") {
                                        while ((getline neigh_line < neighfile) > 0) {
                                                n=split(neigh_line, neigh_fields, /[ \t]+/)
                                                if (n < 4 || !valid_ipv6(neigh_fields[1])) continue
                                                # FAILED/INCOMPLETE entries are not current link-layer mappings.
                                                if (neigh_fields[n] == "FAILED" || neigh_fields[n] == "INCOMPLETE") continue
                                                mac=""
                                                for (i=2; i<n; i++) {
                                                        if (neigh_fields[i] == "lladdr" && valid_mac(neigh_fields[i+1])) {
                                                                mac=tolower(neigh_fields[i+1])
                                                                break
                                                        }
                                                }
                                                if (mac != "") {
                                                        address=tolower(neigh_fields[1])
                                                        neigh_mac[address]=mac
                                                        neigh_hostname[address]=(lease_hostname_by_mac[mac] != "" ? lease_hostname_by_mac[mac] : "unknown")
                                                }
                                        }
                                        close(neighfile)
                                }
                        }
                        NF == 3 && $1 ~ /^[0-9]+$/ && valid_client($2) &&
                        $3 ~ /^[-A-Za-z0-9|:.]+$/ {
                                client=tolower($2)
                                mac=lease_mac[$2]
                                hostname=lease_hostname[$2]
                                if (mac == "" && valid_ipv6(client)) {
                                        mac=neigh_mac[client]
                                        hostname=neigh_hostname[client]
                                }
                                if (mac != "" && valid_mac(mac)) {
                                        if (hostname == "") hostname="unknown"
                                        printf "%s\t%s\t%s\t%s\t%s\n", $1, $2, mac, hostname, $3
                                }
                        }
                ' "$_sdss_new" > "$_sdss_identity_new" || exit 1
                cat "$_sdss_identity_old" "$_sdss_identity_new" > "$_sdss_identity_all" || exit 1
                tail -n 50000 "$_sdss_identity_all" > "$_sdss_identity_capped" || exit 1
                chmod 600 "$_sdss_identity_capped" 2>/dev/null || :
                mv -f "$_sdss_identity_capped" "$_sdss_identity_history" || exit 1
        fi
        mv -f "$_sdss_capped" "$_sdss_history" || exit 1
        sa_dnsmasq_block_response_snapshot || sa_log "Could not persist privacy-safe dnsmasq sinkhole response observations"
        _sdss_new_count=$(wc -l < "$_sdss_new" | tr -d ' ')
        _sdss_total=$(wc -l < "$_sdss_history" | tr -d ' ')
        sa_log "Stored $_sdss_new_count privacy-safe dnsmasq observations ($_sdss_total retained)"
        sa_info "dnsmasq client statistics snapshot stored at $_sdss_now"
)

sa_dnsmasq_client_stats_read() {
        command -v logread >/dev/null 2>&1 || {
                SA_DNSMASQ_STATS_REASON='logread is unavailable'
                return 1
        }
        if ! sa_dnsmasq_query_logging_enabled; then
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

# Count only dnsmasq local-config replies that match a current Suite-owned
# sinkhole rule. This is deliberately partial evidence: no domain or client
# identifiers are emitted or stored, and it does not count ordinary NXDOMAIN.
sa_dnsmasq_block_responses_read() {
        _sadb_active="$SA_DATA_DIR/active.conf"
        SA_DNSMASQ_BLOCKED_RESPONSES=
        SA_DNSMASQ_BLOCK_RESPONSE_REASON=
        if [ -L "$_sadb_active" ] || ! sa_owned_file "$_sadb_active"; then
                SA_DNSMASQ_BLOCK_RESPONSE_REASON='no verified Suite-owned active dnsmasq fragment is available'
                return 1
        fi
        command -v logread >/dev/null 2>&1 || {
                SA_DNSMASQ_BLOCK_RESPONSE_REASON='logread is unavailable'
                return 1
        }
        if ! sa_dnsmasq_query_logging_enabled; then
                SA_DNSMASQ_BLOCK_RESPONSE_REASON='dnsmasq query logging is not enabled by the administrator'
                return 1
        fi
        _sadb_log_tmp=$(mktemp "${TMPDIR:-/tmp}/stealth-adblock-dnsmasq-stats.XXXXXX" 2>/dev/null) || {
                SA_DNSMASQ_BLOCK_RESPONSE_REASON='could not allocate temporary dnsmasq log buffer'
                return 1
        }
        chmod 600 "$_sadb_log_tmp" 2>/dev/null || :
        if ! logread -e dnsmasq > "$_sadb_log_tmp" 2>/dev/null; then
                rm -f "$_sadb_log_tmp"
                SA_DNSMASQ_BLOCK_RESPONSE_REASON='logread failed while reading dnsmasq response records'
                return 1
        fi
        _sadb_count=$(awk -v active_file="$_sadb_active" '
                function valid_domain(d, n, a, i, label) {
                        d = tolower(d)
                        sub(/\.$/, "", d)
                        if (length(d) < 3 || length(d) > 253) return 0
                        if (d !~ /^[a-z0-9.-]+$/ || d !~ /\./ || d ~ /\.\.|^\.|\.$/) return 0
                        n = split(d, a, ".")
                        if (n < 2) return 0
                        for (i = 1; i <= n; i++) {
                                label = a[i]
                                if (length(label) < 1 || length(label) > 63) return 0
                                if (label !~ /^[a-z0-9]/ || label !~ /[a-z0-9]$/) return 0
                                if (label !~ /^[a-z0-9-]+$/) return 0
                        }
                        return 1
                }
                {
                        for (i = 1; i <= NF - 3; i++) {
                                if ($i != "config" || $(i + 2) != "is") continue
                                domain = tolower($(i + 1))
                                sub(/\.$/, "", domain)
                                answer = $(i + 3)
                                if (!valid_domain(domain) ||
                                    (answer != "0.0.0.0" && answer != "::")) continue
                                if (response_count >= 4096) {
                                        overflow = 1
                                        next
                                }
                                response_count++
                                response_domain[response_count] = domain
                                candidate = domain
                                while (candidate ~ /\./) {
                                        if (!(candidate in candidate_rule)) {
                                                candidate_count++
                                                if (candidate_count > 16384) {
                                                        overflow = 1
                                                        break
                                                }
                                                candidate_rule[candidate] = 1
                                        }
                                        sub(/^[^.]+\./, "", candidate)
                                }
                        }
                }
                END {
                        if (overflow) exit 2
                        while ((getline line < active_file) > 0) {
                                if (line !~ /^address=\//) continue
                                sub(/^address=\//, "", line)
                                n = split(line, part, "/")
                                rule_domain = tolower(part[1])
                                address = part[2]
                                if (n >= 2 && valid_domain(rule_domain) &&
                                    (address == "0.0.0.0" || address == "::") &&
                                    (rule_domain in candidate_rule))
                                        matched_rule[rule_domain] = 1
                        }
                        close(active_file)
                        for (i = 1; i <= response_count; i++) {
                                candidate = response_domain[i]
                                while (candidate ~ /\./) {
                                        if (candidate in matched_rule) {
                                                count++
                                                break
                                        }
                                        sub(/^[^.]+\./, "", candidate)
                                }
                        }
                        printf "%.0f\n", count + 0
                }
        ' "$_sadb_log_tmp") || {
                rm -f "$_sadb_log_tmp"
                SA_DNSMASQ_BLOCK_RESPONSE_REASON='dnsmasq response scan exceeded its 4096-event or 16384-suffix bound'
                return 1
        }
        rm -f "$_sadb_log_tmp"
        case "$_sadb_count" in
                ''|*[!0-9]*)
                        SA_DNSMASQ_BLOCK_RESPONSE_REASON='dnsmasq response counter returned an invalid value'
                        return 1
                        ;;
        esac
        SA_DNSMASQ_BLOCKED_RESPONSES=$_sadb_count
        return 0
}

sa_cmd_stats() {
	active=$(cat "$SA_DATA_DIR/active-resolver" 2>/dev/null)
	if [ "$active" = dnsmasq ]; then
		_sdsc_now=$(date +%s 2>/dev/null) || _sdsc_now=0
		case "$_sdsc_now" in ''|*[!0-9]*) _sdsc_now=0 ;; esac
		_sdsc_days=$(sa_bounded_uint "$(sa_cfg statistics_retention_days)" 1 30 7)
		_sdsc_cutoff=$((_sdsc_now - _sdsc_days * 86400))
		_sdsc_history="$SA_DATA_DIR/dnsmasq-client-statistics.tsv"
		_sdsc_persistent=$(sa_dnsmasq_persistent_client_counts "$_sdsc_history" "$_sdsc_cutoff")
		_sdsc_persistent_total=$(printf '%s\n' "$_sdsc_persistent" | sed -n 's/^total=//p')
		case "$_sdsc_persistent_total" in ''|*[!0-9]*) _sdsc_persistent_total=0 ;; esac
		_sdsc_live_ok=0
		sa_dnsmasq_client_stats_read && _sdsc_live_ok=1
		if [ "$_sdsc_persistent_total" -gt 0 ]; then
			printf 'statistics_status=available\nstatistics_adapter=dnsmasq-logread-extra-persistent\n'
			if sa_dnsmasq_query_logging_enabled; then _sdsc_logging=enabled_by_administrator; else _sdsc_logging=not_verified_or_disabled; fi
			printf 'dnsmasq_query_logging=%s\n' "$_sdsc_logging"
			printf 'query_window=persistent_snapshots_with_%s_day_retention\n' "$_sdsc_days"
			printf 'queries_observed=%s\n' "$_sdsc_persistent_total"
			printf 'persistent_observations=1\n'
			printf 'device_identity=client_ip_only_not_authentication\n'
			printf 'per_device_queries=client_ip_scoped_observations\nclient_query_counts_begin=1\n'
			printf '%s\n' "$_sdsc_persistent" | sed '1d' | while IFS='=' read -r _ip _count; do
				case "$_ip" in ''|*[!0-9A-Fa-f:.]*) continue ;; esac
				case "$_count" in ''|*[!0-9]*) continue ;; esac
				printf 'client[%s].queries=%s\n' "$_ip" "$_count"
			done

                        _sdsc_identity_enabled=$(sa_cfg statistics_include_device_identity)
                        if [ "$_sdsc_identity_enabled" = 1 ]; then
                                _sdsc_device_history="$SA_DATA_DIR/dnsmasq-client-devices.tsv"
                                _sdsc_devices=$(sa_dnsmasq_persistent_device_counts "$_sdsc_device_history" "$_sdsc_cutoff")
                                _sdsc_device_total=$(printf '%s\n' "$_sdsc_devices" | sed -n 's/^total=//p')
                                case "$_sdsc_device_total" in ''|*[!0-9]*) _sdsc_device_total=0 ;; esac
                                printf 'device_identity=dhcpv4_lease_or_ipv6_neighbor_mac_best_effort_not_authentication\n'
                                printf 'device_identity_observations=%s\n' "$_sdsc_device_total"
                                if [ "$_sdsc_device_total" -gt 0 ]; then
                                        printf 'per_device_identity_queries=dhcp_lease_mac_observations\n'
                                        printf '%s\n' "$_sdsc_devices" | sed '1d' | while IFS='|' read -r _mac _hostname _count; do
                                                case "$_mac" in *[!0-9a-f:]*) continue ;; esac
                                                case "$_mac" in ??\:??\:??\:??\:??\:??) ;; *) continue ;; esac
                                                case "$_hostname" in ''|*[!A-Za-z0-9_.-]*) _hostname=unknown ;; esac
                                                case "$_count" in ''|*[!0-9]*) continue ;; esac
                                                printf 'client_device[%s].hostname=%s\n' "$_mac" "$_hostname"
                                                printf 'client_device[%s].queries=%s\n' "$_mac" "$_count"
                                        done
                                else
                                        printf 'per_device_identity_queries=unavailable_no_matching_dhcp_leases\n'
                                fi
                        else
                                printf 'device_identity=client_ip_only_not_authentication\n'
                                printf 'device_identity_collection=disabled\n'
                        fi
		elif [ "$_sdsc_live_ok" = 1 ]; then
			printf 'statistics_status=available\nstatistics_adapter=dnsmasq-logread-extra\n'
			printf 'dnsmasq_query_logging=enabled_by_administrator\n'
			printf 'query_window=current_syslog_ring_buffer_only\n'
			printf 'queries_observed=%s\n' "$SA_DNSMASQ_QUERIES"
			printf 'persistent_observations=0\n'
			printf 'device_identity=client_ip_only_not_authentication\n'
			if [ -n "$SA_DNSMASQ_CLIENT_COUNTS" ]; then
				printf 'per_device_queries=client_ip_scoped_observations\nclient_query_counts_begin=1\n'
				printf '%s\n' "$SA_DNSMASQ_CLIENT_COUNTS" | while IFS='=' read -r _ip _count; do
					case "$_ip" in ''|*[!0-9A-Fa-f:.]*) continue ;; esac
					case "$_count" in ''|*[!0-9]*) continue ;; esac
					printf 'client[%s].queries=%s\n' "$_ip" "$_count"
				done
			else
				printf 'per_device_queries=unavailable\nclient_query_counts_begin=0\n'
			fi
		else
			printf 'statistics_status=unavailable\nstatistics_adapter=dnsmasq-logread-extra\n'
			printf 'statistics_reason=%s\n' "$SA_DNSMASQ_STATS_REASON"
			if sa_dnsmasq_query_logging_enabled; then _sdsc_logging=enabled_by_administrator; else _sdsc_logging=not_verified_or_disabled; fi
			printf 'dnsmasq_query_logging=%s\n' "$_sdsc_logging"
			printf 'per_device_queries=unavailable\npersistent_observations=0\n'
		fi
		printf 'domain_names_emitted=0\ndomain_names_persisted=0\n'
		if sa_dnsmasq_block_responses_read; then
			printf 'blocked_query_counts=partial\n'
			printf 'blocked_dnsmasq_config_responses_observed=%s\n' "$SA_DNSMASQ_BLOCKED_RESPONSES"
			printf 'blocked_dnsmasq_response_window=current_syslog_ring_buffer_only\n'
			printf 'blocked_dnsmasq_response_evidence=active_suite_sinkhole_rule_and_config_reply_match\n'
			printf 'blocked_dnsmasq_response_exclusive_attribution=not_proven\n'
			printf 'blocked_dnsmasq_response_scan_limit=4096_events_and_16384_suffixes\n'
		else
			printf 'blocked_query_counts=unavailable\nblocked_query_reason=%s\n' "$SA_DNSMASQ_BLOCK_RESPONSE_REASON"
                fi
                _sdb_days=$(sa_bounded_uint "$(sa_cfg statistics_retention_days)" 1 30 7)
                _sdb_now=$(date +%s 2>/dev/null) || _sdb_now=0
                case "$_sdb_now" in ''|*[!0-9]*) _sdb_now=0 ;; esac
                _sdb_cutoff=$((_sdb_now - _sdb_days * 86400))
                _sdb_history="$SA_DATA_DIR/dnsmasq-block-statistics.tsv"
                if [ -L "$_sdb_history" ]; then
                        printf 'blocked_dnsmasq_persisted_status=unavailable\n'
                        printf 'blocked_dnsmasq_persisted_observations=unavailable\n'
                elif [ -f "$_sdb_history" ]; then
                        _sdb_count=$(sa_dnsmasq_persistent_block_count "$_sdb_history" "$_sdb_cutoff") || _sdb_count=
                        case "$_sdb_count" in ''|*[!0-9]*)
                                printf 'blocked_dnsmasq_persisted_status=unavailable\n'
                                printf 'blocked_dnsmasq_persisted_observations=unavailable\n'
                                ;;
                                *)
                                printf 'blocked_dnsmasq_persisted_status=available\n'
                                printf 'blocked_dnsmasq_persisted_observations=%s\n' "$_sdb_count"
                                printf 'blocked_dnsmasq_persisted_window=rolling_%s_day_retention\n' "$_sdb_days"
                                printf 'blocked_dnsmasq_persisted_identity=keyed_event_fingerprints_no_domains_or_client_addresses\n'
                                ;;
                        esac
                else
                        printf 'blocked_dnsmasq_persisted_status=not_collected\n'
                        printf 'blocked_dnsmasq_persisted_observations=0\n'
                        printf 'blocked_dnsmasq_persisted_window=rolling_%s_day_retention\n' "$_sdb_days"
                fi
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
	_active_snapshot_resolver=$(cat "$SA_DATA_DIR/active-resolver" 2>/dev/null)
	if [ "$_active_snapshot_resolver" = dnsmasq ]; then
		sa_dnsmasq_stats_snapshot
		return $?
	fi
	[ "$_active_snapshot_resolver" = unbound ] || {
		sa_err 'Statistics snapshots are supported for active Unbound or dnsmasq adapters only'
		return 1
	}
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
	_sch_unbound="$SA_DATA_DIR/statistics.tsv"
	_sch_dnsmasq="$SA_DATA_DIR/dnsmasq-client-statistics.tsv"
	_sch_any=0
	if [ -s "$_sch_unbound" ]; then
		_sch_any=1
		printf 'epoch\ttotal_queries\tcache_hits\tcache_misses\tnxdomain_responses\tresolver_uptime_seconds\n'
		awk -F '\t' 'NF == 6 && $1 ~ /^[0-9]+$/ && $2 ~ /^[0-9]+$/ { print }' "$_sch_unbound"
	fi
	if [ -s "$_sch_dnsmasq" ]; then
		_sch_any=1
		_sch_now=$(date +%s 2>/dev/null) || _sch_now=0
		case "$_sch_now" in ''|*[!0-9]*) _sch_now=0 ;; esac
		_sch_days=$(sa_bounded_uint "$(sa_cfg statistics_retention_days)" 1 30 7)
		_sch_cutoff=$((_sch_now - _sch_days * 86400))
		printf '\n# dnsmasq client-IP observations (domain names are not stored)\n'
		printf 'client_ip\tquery_observations\n'
		sa_dnsmasq_persistent_client_counts "$_sch_dnsmasq" "$_sch_cutoff" | sed '1d' | tr '=' '\t'
		printf 'retention_days\t%s\n' "$_sch_days"
                printf 'identity_scope\tclient_ip_only_not_authentication\n'
        fi
        _sch_blocked="$SA_DATA_DIR/dnsmasq-block-statistics.tsv"
        if [ -s "$_sch_blocked" ]; then
                _sch_any=1
                _sch_block_now=$(date +%s 2>/dev/null) || _sch_block_now=0
                case "$_sch_block_now" in ''|*[!0-9]*) _sch_block_now=0 ;; esac
                _sch_block_days=$(sa_bounded_uint "$(sa_cfg statistics_retention_days)" 1 30 7)
                _sch_block_cutoff=$((_sch_block_now - _sch_block_days * 86400))
                _sch_block_count=$(sa_dnsmasq_persistent_block_count "$_sch_blocked" "$_sch_block_cutoff") || _sch_block_count=unavailable
                printf '\n# dnsmasq sinkhole-response aggregate (keyed event fingerprints; no domain/client fields)\n'
                printf 'blocked_response_observations\t%s\n' "$_sch_block_count"
                printf 'blocked_response_retention_days\t%s\n' "$_sch_block_days"
        fi
        [ "$_sch_any" = 1 ] || printf 'No DNS statistics snapshots have been collected.\n'
}

