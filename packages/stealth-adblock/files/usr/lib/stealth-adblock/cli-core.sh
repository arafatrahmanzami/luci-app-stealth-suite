sa_usage() {
        cat <<'EOF'
Stealth AdBlock - lightweight DNS filtering
Usage:
  stealth-adblock detect
  stealth-adblock status
  stealth-adblock history [stats]
  stealth-adblock stats [snapshot]
  stealth-adblock refresh
  stealth-adblock apply
  stealth-adblock enable | disable | pause | resume
  stealth-adblock rollback
  stealth-adblock rule add allow DOMAIN [TTL_SECONDS]
  stealth-adblock rule add block DOMAIN
  stealth-adblock rule remove allow|block DOMAIN
  stealth-adblock rule list
  stealth-adblock explain DOMAIN
  stealth-adblock network-policy inspect
  stealth-adblock backup create [NAME.tar.gz]
  stealth-adblock backup restore ARCHIVE.tar.gz
EOF
}

sa_domain_valid() {
        printf '%s\n' "$1" | awk -v default_action=block -f "$SA_LIB_DIR/normalize.awk" | awk -v d="$(printf '%s' "$1" | tr 'A-Z' 'a-z' | sed 's/\.$//')" '$2 == d { found=1 } END { exit !found }'
}

SA_CACHE_TXN_DIR=''
SA_CACHE_TXN_ACTIVE=0
sa_cache_txn_recover() {
        dir="$SA_DATA_DIR/cache-transaction"
        [ -d "$dir" ] || return 0
        sa_err 'Recovering an interrupted feed-cache transaction'
        for marker in "$dir"/new/*; do
                [ -f "$marker" ] || continue
                id=${marker##*/}
                rm -f "$SA_CACHE_DIR/$id.rules"
        done
        for backup in "$dir"/old/*.rules; do
                [ -f "$backup" ] || continue
                id=${backup##*/}; id=${id%.rules}
                rm -f "$SA_CACHE_DIR/$id.rules"
                mv "$backup" "$SA_CACHE_DIR/$id.rules" || return 1
        done
        rm -rf "$dir"
}

sa_cache_txn_begin() {
        sa_cache_txn_recover || return 1
        SA_CACHE_TXN_DIR="$SA_DATA_DIR/cache-transaction"
        mkdir -p "$SA_CACHE_TXN_DIR/old" "$SA_CACHE_TXN_DIR/new" || return 1
        chmod 700 "$SA_CACHE_TXN_DIR" "$SA_CACHE_TXN_DIR/old" "$SA_CACHE_TXN_DIR/new" 2>/dev/null || :
        SA_CACHE_TXN_ACTIVE=1
}

sa_cache_txn_prepare() {
        section="$1"
        target="$SA_CACHE_DIR/$section.rules"
        if [ -f "$target" ]; then
                [ ! -e "$SA_CACHE_TXN_DIR/old/$section.rules" ] || return 1
                mv "$target" "$SA_CACHE_TXN_DIR/old/$section.rules" || return 1
        else
                : > "$SA_CACHE_TXN_DIR/new/$section"
        fi
}

sa_cache_txn_commit() {
        [ "${SA_CACHE_TXN_ACTIVE:-0}" = 1 ] || return 0
        rm -rf "$SA_CACHE_TXN_DIR" || return 1
        SA_CACHE_TXN_ACTIVE=0
}

sa_cache_txn_restore() {
        [ "${SA_CACHE_TXN_ACTIVE:-0}" = 1 ] || return 0
        sa_cache_txn_recover || return 1
        SA_CACHE_TXN_ACTIVE=0
}

sa_refresh_process_cleanup() {
        sa_cache_txn_restore || sa_err 'Feed-cache transaction recovery needs attention'
        sa_refresh_lock_release
}

sa_history_record() {
        id="$1"; result="$2"; entries="${3:-0}"
        sa_valid_id "$id" || return 1
        sa_uint "$entries" || entries=0
        now=$(date +%s 2>/dev/null); sa_uint "$now" || return 1
        days=$(sa_bounded_uint "$(sa_cfg history_retention_days)" 1 3650 30)
        cutoff=$((now - days * 86400))
        history="$SA_DATA_DIR/history.tsv"
        tmp="$SA_RUNTIME_DIR/history.new"
        : > "$tmp" || return 1
        if [ -f "$history" ]; then
                awk -F '\t' -v cutoff="$cutoff" 'NF == 4 && $1 ~ /^[0-9]+$/ && $1 >= cutoff { print }' "$history" > "$tmp" || return 1
        fi
        printf '%s\t%s\t%s\t%s\n' "$now" "$id" "$result" "$entries" >> "$tmp" || return 1
        # A hard row cap bounds persistent flash writes and view rendering.
        awk 'NR > 500 { a[NR % 500] = $0; next } { a[NR] = $0 } END { start=(NR > 500 ? NR - 499 : 1); for (i=start; i<=NR; i++) { k=(i > 500 ? i % 500 : i); if (a[k] != "") print a[k] } }' "$tmp" > "$tmp.capped" || { rm -f "$tmp"; return 1; }
        chmod 600 "$tmp.capped" 2>/dev/null || :
        mv -f "$tmp.capped" "$history" || { rm -f "$tmp" "$tmp.capped"; return 1; }
        rm -f "$tmp"
}

sa_dnsmasq_state() {
        sections=$(sa_dnsmasq_section 2>/dev/null)
        n=$(printf '%s\n' "$sections" | sed '/^$/d' | wc -l | tr -d ' ')
        [ "${n:-0}" -eq 1 ] || { sa_err "Expected one unambiguous UCI dnsmasq instance; found ${n:-0}"; return 1; }
        SA_DNS_SECTION=$(printf '%s\n' "$sections" | head -n1)
        dns_port=$(uci -q get "dhcp.$SA_DNS_SECTION.port" 2>/dev/null)
        [ -n "$dns_port" ] || dns_port=53
        [ "$dns_port" = 53 ] || { sa_err "Selected dnsmasq section '$SA_DNS_SECTION' listens on port $dns_port, not client-facing port 53"; return 1; }
        SA_DNS_CONFDIR=$(sa_dnsmasq_confdir_for "$SA_DNS_SECTION") || { sa_err 'Cannot determine dnsmasq confdir safely'; return 1; }
        command -v "$SA_DNSMASQ_BIN" >/dev/null 2>&1 || { sa_err 'dnsmasq executable not found'; return 1; }
        [ -x "$SA_DNSMASQ_INIT" ] || { sa_err 'OpenWrt dnsmasq init service not found'; return 1; }
        "$SA_DNSMASQ_BIN" --test --conf-file=/dev/null >/dev/null 2>&1 || { sa_err 'dnsmasq configuration testing is not available'; return 1; }
        SA_RESOLVER_KIND=dnsmasq
        SA_RESOLVER_TARGET="$SA_DNS_CONFDIR/$SA_MANAGED_NAME"
        SA_RESOLVER_PORT=53
        return 0
}

sa_dns_state() {
        mode=$(sa_cfg resolver); [ -n "$mode" ] || mode=auto
        case "$mode" in
                auto)
                        all_sections=$(sa_all_dnsmasq_sections 2>/dev/null)
                        all_n=$(printf '%s\n' "$all_sections" | sed '/^$/d' | wc -l | tr -d ' ')
                        configured=$(sa_cfg dnsmasq_section)
                        if [ -n "$configured" ]; then
                                sa_dnsmasq_state || return 1
                        elif [ "${all_n:-0}" -eq 1 ]; then
                                only=$(printf '%s\n' "$all_sections" | head -n1)
                                port=$(uci -q get "dhcp.$only.port" 2>/dev/null); [ -n "$port" ] || port=53
                                if [ "$port" = 53 ]; then
                                        sa_dnsmasq_state || return 1
                                else
                                        sa_unbound_state || sa_smartdns_state || { sa_err 'Only non-client-facing dnsmasq was found; no supported active Unbound or SmartDNS resolver was detected'; return 1; }
                                fi
                        elif [ "${all_n:-0}" -eq 0 ]; then
                                sa_unbound_state || sa_smartdns_state || { sa_err 'No supported client-facing dnsmasq, Unbound or SmartDNS resolver was detected'; return 1; }
                        else
                                sa_err "Multiple dnsmasq instances are configured ($all_n); select dnsmasq and its exact section, or select Unbound/SmartDNS explicitly"
                                return 1
                        fi
                        ;;
                dnsmasq) sa_dnsmasq_state || return 1;;
                unbound) sa_unbound_state || return 1;;
                smartdns) sa_smartdns_state || return 1;;
                *) sa_err "Unsupported resolver selection '$mode' (use auto, dnsmasq, unbound or smartdns)"; return 1;;
        esac
        active=$(cat "$SA_DATA_DIR/active-resolver" 2>/dev/null)
        if [ "$(sa_cfg enabled)" = 1 ] && [ -n "$active" ] && [ "$active" != "$SA_RESOLVER_KIND" ]; then
                sa_err "Protection is active on $active; disable it before switching to $SA_RESOLVER_KIND"
                return 1
        fi
        return 0
}

sa_unbound_markers_valid() {
        [ -f "$1" ] || return 0
        awk -v begin="$SA_UNBOUND_BEGIN" -v end="$SA_UNBOUND_END" '
          $0 == begin { if (inside || seen) bad=1; inside=1; seen=1; next }
          $0 == end { if (!inside || ended) bad=1; inside=0; ended=1; next }
          END { if (inside || bad) exit 1 }
        ' "$1"
}

sa_unbound_strip_managed() {
        input="$1"; output="$2"
        if [ -f "$input" ]; then
                awk -v begin="$SA_UNBOUND_BEGIN" -v end="$SA_UNBOUND_END" '
                  $0 == begin { skip=1; next }
                  $0 == end { skip=0; next }
                  !skip { print }
                ' "$input" > "$output"
        else
                : > "$output"
        fi
}

