sa_apply_dnsmasq_fragment() {
        mkdir -p "$SA_DNS_CONFDIR" || return 1
        target="$SA_DNS_CONFDIR/$SA_MANAGED_NAME"
        if [ -L "$target" ]; then
                sa_err "Refusing to replace a symlink at the managed resolver path: $target"
                return 1
        fi
        if [ -e "$target" ] && ! sa_owned_file "$target"; then
                sa_err "Refusing to overwrite unowned file: $target"
                return 1
        fi
        current_exists=0
        if sa_owned_file "$target"; then
                cp "$target" "$SA_DATA_DIR/previous.conf" || return 1
                current_exists=1
        fi
        sa_atomic_replace "$SA_RUNTIME_DIR/fragment.candidate" "$target" 600 || return 1
        if ! sa_reload_dnsmasq; then
                sa_err 'dnsmasq reload failed; restoring previous managed fragment'
                if [ "$current_exists" -eq 1 ] && [ -f "$SA_DATA_DIR/previous.conf" ]; then
                        sa_atomic_replace "$SA_DATA_DIR/previous.conf" "$target" 600 || :
                        sa_reload_dnsmasq || :
                elif [ -f "$SA_DATA_DIR/last-good.conf" ]; then
                        sa_atomic_replace "$SA_DATA_DIR/last-good.conf" "$target" 600 || :
                        sa_reload_dnsmasq || :
                else
                        rm -f "$target"
                        sa_reload_dnsmasq || :
                fi
                return 1
        fi
        cp "$target" "$SA_DATA_DIR/last-good.conf" || :
        cp "$target" "$SA_DATA_DIR/active.conf" || :
        sa_prune_disabled_caches
        date +%s > "$SA_DATA_DIR/last_apply_epoch" 2>/dev/null || :
        printf 'active_entries=%s\n' "$(cat "$SA_RUNTIME_DIR/candidate.entries")"
        printf 'dnsmasq\n' > "$SA_DATA_DIR/active-resolver"
        printf '%s\n' "$target" > "$SA_DATA_DIR/active-target"
        return 0
}

