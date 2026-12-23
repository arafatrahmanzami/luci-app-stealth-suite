sa_restore_rule_files() {
        for item in allow block temporary; do
                case "$item" in
                        allow) source="$SA_RUNTIME_DIR/rules-before.allow"; dest="$SA_LOCAL_ALLOW";;
                        block) source="$SA_RUNTIME_DIR/rules-before.block"; dest="$SA_LOCAL_BLOCK";;
                        temporary) source="$SA_RUNTIME_DIR/rules-before.temporary"; dest="$SA_TEMP_ALLOW";;
                esac
                [ -f "$source" ] || continue
                sa_atomic_replace "$source" "$dest" 600 || return 1
        done
}

sa_cmd_rule() {
        sa_refresh_lock_acquire || return 1
        trap 'sa_refresh_lock_release' 0
        trap 'exit 1' HUP INT TERM
        sa_cache_txn_recover || return 1
        op="$1"; list="$2"; domain="$3"; ttl="$4"
        case "$list" in allow) path="$SA_LOCAL_ALLOW";; block) path="$SA_LOCAL_BLOCK";; *) sa_err 'Rule type must be allow or block'; return 1;; esac
        [ -n "$domain" ] || { sa_err 'A domain is required'; return 1; }
        sa_domain_valid "$domain" || { sa_err "Invalid domain: $domain"; return 1; }
        domain=$(printf '%s' "$domain" | tr 'A-Z' 'a-z' | sed 's/\.$//')
        cp "$SA_LOCAL_ALLOW" "$SA_RUNTIME_DIR/rules-before.allow" || return 1
        cp "$SA_LOCAL_BLOCK" "$SA_RUNTIME_DIR/rules-before.block" || { rm -f "$SA_RUNTIME_DIR/rules-before.allow"; return 1; }
        cp "$SA_TEMP_ALLOW" "$SA_RUNTIME_DIR/rules-before.temporary" || {
                rm -f "$SA_RUNTIME_DIR/rules-before.allow" "$SA_RUNTIME_DIR/rules-before.block"
                return 1
        }
        case "$op" in
                add)
                        if [ "$list" = allow ] && [ -n "$ttl" ]; then
                                ttl=$(sa_bounded_uint "$ttl" 1 31536000 0)
                                [ "$ttl" -gt 0 ] || { rm -f "$SA_RUNTIME_DIR"/rules-before.*; sa_err 'TTL must be between 1 second and 365 days'; return 1; }
                                now=$(date +%s); expiry=$((now + ttl))
                                awk -v d="$domain" '$1 != d { print }' "$SA_TEMP_ALLOW" > "$SA_RUNTIME_DIR/temp.allow.new" || { sa_restore_rule_files; rm -f "$SA_RUNTIME_DIR"/rules-before.*; return 1; }
                                printf '%s %s\n' "$domain" "$expiry" >> "$SA_RUNTIME_DIR/temp.allow.new" || { sa_restore_rule_files; rm -f "$SA_RUNTIME_DIR"/rules-before.*; return 1; }
                                mv "$SA_RUNTIME_DIR/temp.allow.new" "$SA_TEMP_ALLOW" || { sa_restore_rule_files; rm -f "$SA_RUNTIME_DIR"/rules-before.*; return 1; }
                        else
                                grep -Fxv "$domain" "$path" > "$SA_RUNTIME_DIR/local.rules.new" 2>/dev/null || :
                                printf '%s\n' "$domain" >> "$SA_RUNTIME_DIR/local.rules.new" || { sa_restore_rule_files; rm -f "$SA_RUNTIME_DIR"/rules-before.*; return 1; }
                                mv "$SA_RUNTIME_DIR/local.rules.new" "$path" || { sa_restore_rule_files; rm -f "$SA_RUNTIME_DIR"/rules-before.*; return 1; }
                        fi
                        ;;
                remove)
                        grep -Fxv "$domain" "$path" > "$SA_RUNTIME_DIR/local.rules.new" 2>/dev/null || :
                        mv "$SA_RUNTIME_DIR/local.rules.new" "$path" || { sa_restore_rule_files; rm -f "$SA_RUNTIME_DIR"/rules-before.*; return 1; }
                        if [ "$list" = allow ]; then
                                awk -v d="$domain" '$1 != d { print }' "$SA_TEMP_ALLOW" > "$SA_RUNTIME_DIR/temp.allow.new" || { sa_restore_rule_files; rm -f "$SA_RUNTIME_DIR"/rules-before.*; return 1; }
                                mv "$SA_RUNTIME_DIR/temp.allow.new" "$SA_TEMP_ALLOW" || { sa_restore_rule_files; rm -f "$SA_RUNTIME_DIR"/rules-before.*; return 1; }
                        fi
                        ;;
                *) rm -f "$SA_RUNTIME_DIR"/rules-before.*; sa_err 'Rule operation must be add or remove'; return 1;;
        esac
        enabled=$(sa_cfg enabled)
        if [ "$enabled" = 1 ] && ! sa_apply_fragment; then
                sa_err 'Rule change was not activated; restoring previous local rule files'
                sa_restore_rule_files || sa_err 'Could not fully restore previous local rule files'
                rm -f "$SA_RUNTIME_DIR"/rules-before.*
                return 1
        fi
        rm -f "$SA_RUNTIME_DIR"/rules-before.*
        sa_info "Rule $op completed: $list $domain"
}

sa_cmd_rollback() {
        sa_refresh_lock_acquire || return 1
        trap 'sa_refresh_lock_release' 0
        trap 'exit 1' HUP INT TERM
        sa_cache_txn_recover || return 1
        [ "$(sa_cfg enabled)" = 1 ] || { sa_err 'Cannot roll back DNS rules while protection is disabled'; return 1; }
        sa_dns_state || return 1
        [ -f "$SA_DATA_DIR/previous.conf" ] || { sa_err 'No previous policy is available'; return 1; }
        case "$SA_RESOLVER_KIND" in
                dnsmasq)
                        target="$SA_DNS_CONFDIR/$SA_MANAGED_NAME"
                        [ ! -L "$target" ] || { sa_err 'Refusing to replace a symlink at the managed resolver path'; return 1; }
                        if [ -e "$target" ] && ! sa_owned_file "$target"; then sa_err 'Refusing to overwrite unowned resolver file'; return 1; fi
                        sa_owned_file "$SA_DATA_DIR/previous.conf" || { sa_err 'Previous policy ownership marker is invalid; refusing rollback'; return 1; }
                        "$SA_DNSMASQ_BIN" --test --conf-file="$SA_DATA_DIR/previous.conf" >/dev/null 2>&1 || { sa_err 'Previous policy failed dnsmasq syntax validation; active policy left unchanged'; return 1; }
                        if [ -f "$target" ]; then cp "$target" "$SA_RUNTIME_DIR/rollback-current.conf" || return 1; fi
                        sa_atomic_replace "$SA_DATA_DIR/previous.conf" "$target" 600 || return 1
                        if sa_reload_dnsmasq; then
                                [ ! -f "$SA_RUNTIME_DIR/rollback-current.conf" ] || cp "$SA_RUNTIME_DIR/rollback-current.conf" "$SA_DATA_DIR/previous.conf"
                                cp "$target" "$SA_DATA_DIR/last-good.conf" || :
                                rm -f "$SA_RUNTIME_DIR/rollback-current.conf"
                                return 0
                        fi
                        if [ -f "$SA_RUNTIME_DIR/rollback-current.conf" ]; then
                                sa_atomic_replace "$SA_RUNTIME_DIR/rollback-current.conf" "$target" 600 || :
                                sa_reload_dnsmasq || :
                        else
                                rm -f "$target"
                                sa_reload_dnsmasq || :
                        fi
                        rm -f "$SA_RUNTIME_DIR/rollback-current.conf"
                        sa_err 'Rollback failed; the prior active fragment was restored where possible'
                        return 1
                        ;;
                unbound)
                        [ "$(cat "$SA_DATA_DIR/previous-kind" 2>/dev/null)" = unbound ] || { sa_err 'Previous policy is not an Unbound policy'; return 1; }
                        target="$SA_UNBOUND_EXT"
                        [ ! -L "$target" ] || { sa_err 'Refusing to replace symlinked unbound_ext.conf'; return 1; }
                        sa_unbound_rpz_paths_safe || return 1
                        previous_rpz_present=$(cat "$SA_DATA_DIR/previous-rpz-present" 2>/dev/null)
                        [ "$previous_rpz_present" = 1 ] || previous_rpz_present=0
                        if [ "$previous_rpz_present" != 1 ]; then
                                "$SA_UNBOUND_CHECKCONF" "$SA_DATA_DIR/previous.conf" >/dev/null 2>&1 || { sa_err 'Previous Unbound extension failed validation; active policy left unchanged'; return 1; }
                        fi
                        if [ "$previous_rpz_present" = 1 ]; then
                                sa_unbound_rpz_configured "$SA_DATA_DIR/previous.conf" || { sa_err 'Previous RPZ flag does not match its extension'; return 1; }
                                sa_unbound_rpz_owned "$SA_DATA_DIR/previous.rpz" || { sa_err 'Previous RPZ ownership marker is invalid; refusing rollback'; return 1; }
                        elif sa_unbound_rpz_configured "$SA_DATA_DIR/previous.conf"; then
                                sa_err 'Previous extension references RPZ but its saved zonefile is missing; refusing rollback'
                                return 1
                        fi
                        [ -f "$target" ] && cp "$target" "$SA_RUNTIME_DIR/rollback-current.conf" || return 1

                        current_active_ext_present=0
                        if [ -f "$SA_UNBOUND_ACTIVE_EXT" ]; then
                                cp "$SA_UNBOUND_ACTIVE_EXT" "$SA_RUNTIME_DIR/rollback-current-active.conf" || return 1
                                current_active_ext_present=1
                        else
                                : > "$SA_RUNTIME_DIR/rollback-current-active.conf" || return 1
                        fi

                        current_rpz_policy_present=0
                        current_rpz_persistent_present=0
                        current_rpz_active_present=0
                        if [ -f "$SA_UNBOUND_RPZ" ]; then
                                sa_unbound_rpz_owned "$SA_UNBOUND_RPZ" || { sa_err 'Refusing rollback over an unowned persistent RPZ file'; return 1; }
                                cp "$SA_UNBOUND_RPZ" "$SA_RUNTIME_DIR/rollback-current.rpz" || return 1
                                current_rpz_persistent_present=1
                        else
                                : > "$SA_RUNTIME_DIR/rollback-current.rpz" || return 1
                        fi
                        if [ -f "$SA_UNBOUND_ACTIVE_RPZ" ]; then
                                sa_unbound_rpz_owned "$SA_UNBOUND_ACTIVE_RPZ" || { sa_err 'Refusing rollback over an unowned runtime RPZ file'; return 1; }
                                cp "$SA_UNBOUND_ACTIVE_RPZ" "$SA_RUNTIME_DIR/rollback-current-active.rpz" || return 1
                                current_rpz_active_present=1
                        else
                                : > "$SA_RUNTIME_DIR/rollback-current-active.rpz" || return 1
                        fi
                        if sa_unbound_rpz_configured "$target"; then
                                [ "$current_rpz_persistent_present" = 1 ] || [ "$current_rpz_active_present" = 1 ] || { sa_err 'Current Unbound extension references an RPZ zonefile that is missing; refusing rollback'; return 1; }
                                current_rpz_policy_present=1
                        fi

                        if [ "$previous_rpz_present" = 1 ]; then
                                sa_atomic_replace "$SA_DATA_DIR/previous.rpz" "$SA_UNBOUND_RPZ" 600 || return 1
                        elif sa_unbound_rpz_owned "$SA_UNBOUND_RPZ"; then
                                rm -f "$SA_UNBOUND_RPZ" || return 1
                        fi
                        if sa_unbound_rpz_owned "$SA_UNBOUND_ACTIVE_RPZ"; then rm -f "$SA_UNBOUND_ACTIVE_RPZ" || return 1; fi
                        sa_atomic_replace "$SA_DATA_DIR/previous.conf" "$target" 600 || return 1
                        if sa_reload_unbound; then
                                cp "$SA_RUNTIME_DIR/rollback-current.conf" "$SA_DATA_DIR/previous.conf" || :
                                printf 'unbound\n' > "$SA_DATA_DIR/previous-kind"
                                if [ "$current_rpz_policy_present" = 1 ]; then
                                        if [ "$current_rpz_persistent_present" = 1 ]; then
                                                cp "$SA_RUNTIME_DIR/rollback-current.rpz" "$SA_DATA_DIR/previous.rpz" || :
                                        else
                                                cp "$SA_RUNTIME_DIR/rollback-current-active.rpz" "$SA_DATA_DIR/previous.rpz" || :
                                        fi
                                        printf '1\n' > "$SA_DATA_DIR/previous-rpz-present"
                                else
                                        rm -f "$SA_DATA_DIR/previous.rpz"
                                        printf '0\n' > "$SA_DATA_DIR/previous-rpz-present"
                                fi
                                cp "$target" "$SA_DATA_DIR/last-good.conf" || :
                                cp "$target" "$SA_DATA_DIR/active.conf" || :
                                if sa_unbound_rpz_configured "$target"; then
                                        cp "$SA_UNBOUND_RPZ" "$SA_DATA_DIR/last-good.rpz" || :
                                        cp "$SA_UNBOUND_RPZ" "$SA_DATA_DIR/active.rpz" || :
                                else
                                        rm -f "$SA_DATA_DIR/last-good.rpz" "$SA_DATA_DIR/active.rpz"
                                fi
                                rm -f "$SA_RUNTIME_DIR/rollback-current.conf" "$SA_RUNTIME_DIR/rollback-current-active.conf" "$SA_RUNTIME_DIR/rollback-current.rpz" "$SA_RUNTIME_DIR/rollback-current-active.rpz"
                                return 0
                        fi
                        sa_atomic_replace "$SA_RUNTIME_DIR/rollback-current.conf" "$target" 600 || :
                        if [ "$current_active_ext_present" = 1 ]; then
                                sa_atomic_replace "$SA_RUNTIME_DIR/rollback-current-active.conf" "$SA_UNBOUND_ACTIVE_EXT" 600 || :
                        else
                                rm -f "$SA_UNBOUND_ACTIVE_EXT"
                        fi
                        if [ "$current_rpz_persistent_present" = 1 ]; then
                                sa_atomic_replace "$SA_RUNTIME_DIR/rollback-current.rpz" "$SA_UNBOUND_RPZ" 600 || :
                        else
                                rm -f "$SA_UNBOUND_RPZ"
                        fi
                        if [ "$current_rpz_active_present" = 1 ]; then
                                sa_atomic_replace "$SA_RUNTIME_DIR/rollback-current-active.rpz" "$SA_UNBOUND_ACTIVE_RPZ" 600 || :
                        elif sa_unbound_rpz_owned "$SA_UNBOUND_ACTIVE_RPZ"; then
                                rm -f "$SA_UNBOUND_ACTIVE_RPZ" || :
                        fi
                        sa_reload_unbound || :
                        rm -f "$SA_RUNTIME_DIR/rollback-current.conf" "$SA_RUNTIME_DIR/rollback-current-active.conf" "$SA_RUNTIME_DIR/rollback-current.rpz" "$SA_RUNTIME_DIR/rollback-current-active.rpz"
                        sa_err 'Unbound rollback failed; the prior persistent and runtime extension/RPZ files were restored where possible'
                        return 1
                        ;;
                smartdns)
                        [ "$(cat "$SA_DATA_DIR/previous-kind" 2>/dev/null)" = smartdns ] || { sa_err 'Previous policy is not a SmartDNS policy'; return 1; }
                        target="$SA_SMARTDNS_CUSTOM"
                        [ ! -L "$target" ] || { sa_err 'Refusing to replace symlinked SmartDNS custom.conf'; return 1; }
                        sa_smartdns_markers_valid "$SA_DATA_DIR/previous.conf" || { sa_err 'Previous SmartDNS custom.conf markers are invalid'; return 1; }
                        grep -Fqx "$SA_SMARTDNS_BEGIN" "$SA_DATA_DIR/previous.conf" && grep -Fqx "$SA_SMARTDNS_END" "$SA_DATA_DIR/previous.conf" || { sa_err 'Previous SmartDNS policy does not contain a complete managed block'; return 1; }
                        [ -f "$target" ] && cp "$target" "$SA_RUNTIME_DIR/smartdns-rollback-current.conf" || return 1
                        sa_atomic_replace "$SA_DATA_DIR/previous.conf" "$target" 600 || return 1
                        if sa_reload_smartdns; then
                                cp "$SA_RUNTIME_DIR/smartdns-rollback-current.conf" "$SA_DATA_DIR/previous.conf" || :
                                printf 'smartdns\n' > "$SA_DATA_DIR/previous-kind"
                                cp "$target" "$SA_DATA_DIR/last-good.conf" || :
                                cp "$target" "$SA_DATA_DIR/active.conf" || :
                                rm -f "$SA_RUNTIME_DIR/smartdns-rollback-current.conf"
                                return 0
                        fi
                        sa_atomic_replace "$SA_RUNTIME_DIR/smartdns-rollback-current.conf" "$target" 600 || :
                        sa_reload_smartdns || :
                        rm -f "$SA_RUNTIME_DIR/smartdns-rollback-current.conf"
                        sa_err 'SmartDNS rollback failed; the prior custom.conf was restored where possible'
                        return 1
                        ;;
                *) sa_err 'Unsupported resolver'; return 1;;
        esac
}

