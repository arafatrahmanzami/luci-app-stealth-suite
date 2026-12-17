sa_apply_smartdns_fragment() {
        target="$SA_SMARTDNS_CUSTOM"
        [ ! -L "$target" ] || { sa_err 'Refusing to edit symlinked SmartDNS custom.conf'; return 1; }
        [ ! -e "$target" ] || [ -f "$target" ] || { sa_err 'SmartDNS custom.conf is not a regular file'; return 1; }
        sa_smartdns_markers_valid "$target" || { sa_err 'SmartDNS custom.conf has malformed/duplicate Stealth AdBlock markers; refusing to edit it'; return 1; }
        existed=0
        if [ -f "$target" ]; then
                existed=1
                cp "$target" "$SA_RUNTIME_DIR/smartdns-before.conf" || return 1
        else
                : > "$SA_RUNTIME_DIR/smartdns-before.conf" || return 1
        fi
        sa_smartdns_strip_managed "$target" "$SA_RUNTIME_DIR/smartdns-base.conf" || return 1
        {
                cat "$SA_RUNTIME_DIR/smartdns-base.conf"
                [ ! -s "$SA_RUNTIME_DIR/smartdns-base.conf" ] || printf '\n'
                printf '%s\n' "$SA_SMARTDNS_BEGIN"
                cat "$SA_RUNTIME_DIR/fragment.candidate"
                printf '%s\n' "$SA_SMARTDNS_END"
        } > "$SA_RUNTIME_DIR/smartdns-custom.candidate" || return 1
        if [ "$existed" -eq 1 ] && grep -Fqx "$SA_SMARTDNS_BEGIN" "$target"; then
                cp "$target" "$SA_DATA_DIR/previous.conf" || return 1
                printf 'smartdns\n' > "$SA_DATA_DIR/previous-kind"
        else
                rm -f "$SA_DATA_DIR/previous.conf" "$SA_DATA_DIR/previous-kind"
        fi
        sa_atomic_replace "$SA_RUNTIME_DIR/smartdns-custom.candidate" "$target" 600 || return 1
        if ! sa_reload_smartdns; then
                sa_err 'SmartDNS restart/runtime check failed; restoring the previous custom.conf'
                if [ "$existed" -eq 1 ]; then
                        sa_atomic_replace "$SA_RUNTIME_DIR/smartdns-before.conf" "$target" 600 || :
                else
                        rm -f "$target"
                fi
                sa_reload_smartdns || :
                return 1
        fi
        cp "$target" "$SA_DATA_DIR/last-good.conf" || :
        cp "$target" "$SA_DATA_DIR/active.conf" || :
        printf 'smartdns\n' > "$SA_DATA_DIR/active-resolver"
        printf '%s\n' "$target" > "$SA_DATA_DIR/active-target"
        sa_prune_disabled_caches
        date +%s > "$SA_DATA_DIR/last_apply_epoch" 2>/dev/null || :
        printf 'active_entries=%s\n' "$(cat "$SA_RUNTIME_DIR/candidate.entries")"
        return 0
}

sa_disable_smartdns() {
        target="$SA_SMARTDNS_CUSTOM"
        [ ! -L "$target" ] || { sa_err 'Refusing to edit symlinked SmartDNS custom.conf'; return 1; }
        [ ! -e "$target" ] || [ -f "$target" ] || { sa_err 'SmartDNS custom.conf is not a regular file'; return 1; }
        sa_smartdns_markers_valid "$target" || { sa_err 'SmartDNS custom.conf has malformed Stealth AdBlock markers; refusing to disable'; return 1; }
        if [ -f "$target" ]; then
                cp "$target" "$SA_RUNTIME_DIR/smartdns-disable-before.conf" || return 1
        elif [ -f "$SA_DATA_DIR/active.conf" ]; then
                # If the administrator removed the source file, preserve the
                # last applied snapshot so a failed disable can restore runtime.
                cp "$SA_DATA_DIR/active.conf" "$SA_RUNTIME_DIR/smartdns-disable-before.conf" || return 1
        else
                : > "$SA_RUNTIME_DIR/smartdns-disable-before.conf" || return 1
        fi
        if [ -f "$target" ] && grep -Fqx "$SA_SMARTDNS_BEGIN" "$target"; then
                sa_smartdns_strip_managed "$target" "$SA_RUNTIME_DIR/smartdns-disable.candidate" || return 1
                sa_atomic_replace "$SA_RUNTIME_DIR/smartdns-disable.candidate" "$target" 600 || return 1
        else
                # Recreate the include target empty so a restart cannot retain
                # a stale, in-memory policy after an administrator removed it.
                : > "$SA_RUNTIME_DIR/smartdns-disable.candidate" || return 1
                sa_atomic_replace "$SA_RUNTIME_DIR/smartdns-disable.candidate" "$target" 600 || return 1
        fi
        if ! sa_reload_smartdns; then
                sa_atomic_replace "$SA_RUNTIME_DIR/smartdns-disable-before.conf" "$target" 600 || :
                sa_reload_smartdns || :
                rm -f "$SA_RUNTIME_DIR/smartdns-disable-before.conf"
                sa_err 'SmartDNS failed after removing the managed block; previous configuration was restored where possible'
                return 1
        fi
        if ! uci -q set stealth-adblock.main.enabled='0' || ! uci -q commit stealth-adblock; then
                sa_atomic_replace "$SA_RUNTIME_DIR/smartdns-disable-before.conf" "$target" 600 || :
                sa_reload_smartdns || :
                rm -f "$SA_RUNTIME_DIR/smartdns-disable-before.conf"
                sa_err 'Could not save disabled state; previous SmartDNS custom.conf was restored where possible'
                return 1
        fi
        rm -f "$SA_RUNTIME_DIR/smartdns-disable-before.conf"
        rm -f "$SA_DATA_DIR/active-resolver" "$SA_DATA_DIR/active-target"
        sa_schedule_remove
}

sa_apply_fragment() {
        sa_dns_state || return 1
        sa_build_fragment || return 1
        case "$SA_RESOLVER_KIND" in
                dnsmasq) sa_apply_dnsmasq_fragment;;
                unbound) sa_apply_unbound_fragment;;
                smartdns) sa_apply_smartdns_fragment;;
                *) sa_err 'No supported resolver adapter is selected'; return 1;;
        esac
}

