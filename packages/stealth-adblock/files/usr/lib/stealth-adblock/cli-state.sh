sa_cmd_disable() {
        sa_refresh_lock_acquire || return 1
        trap 'sa_refresh_lock_release' 0
        trap 'exit 1' HUP INT TERM
        sa_cache_txn_recover || return 1
        active=$(cat "$SA_DATA_DIR/active-resolver" 2>/dev/null)
        mode=$(sa_cfg resolver); [ -n "$mode" ] || mode=auto
        if [ "$active" = unbound ] || { [ -z "$active" ] && [ "$mode" = unbound ] && [ "$(sa_cfg enabled)" = 1 ]; }; then
                sa_unbound_state || return 1
                sa_disable_unbound
                return $?
        fi
        if [ "$active" = smartdns ] || { [ -z "$active" ] && [ "$mode" = smartdns ] && [ "$(sa_cfg enabled)" = 1 ]; }; then
                sa_smartdns_state || return 1
                sa_disable_smartdns
                return $?
        fi
        if [ -z "$active" ] && [ "$(sa_cfg enabled)" != 1 ]; then
                sa_schedule_remove || return 1
                return 0
        fi
        [ -z "$active" ] || [ "$active" = dnsmasq ] || { sa_err "Cannot safely disable unknown active resolver '$active'"; return 1; }
        sections=$(sa_dnsmasq_section 2>/dev/null)
        n=$(printf '%s\n' "$sections" | sed '/^$/d' | wc -l | tr -d ' ')
        if [ "${n:-0}" -eq 0 ] && [ "$(sa_cfg enabled)" != 1 ]; then
                # No dnsmasq instance and no active policy: nothing can be
                # installed in the managed dnsmasq path, so remove only our
                # scheduler entry and permit clean uninstall on other resolvers.
                sa_schedule_remove || return 1
                return 0
        fi
        [ "${n:-0}" -eq 1 ] || { sa_err 'Cannot safely identify one dnsmasq instance; no changes made'; return 1; }
        section=$(printf '%s\n' "$sections" | head -n1)
        dir=$(sa_dnsmasq_confdir_for "$section") || return 1
        target="$dir/$SA_MANAGED_NAME"
        if [ -e "$target" ] || [ -L "$target" ]; then
                [ ! -L "$target" ] || { sa_err 'Refusing to remove a symlink at the managed resolver path'; return 1; }
                sa_owned_file "$target" || { sa_err 'Managed filename exists but ownership marker does not match; refusing removal'; return 1; }
                cp "$target" "$SA_RUNTIME_DIR/disable-restore.conf" || return 1
                rm -f "$target" || return 1
                if ! sa_reload_dnsmasq; then
                        sa_atomic_replace "$SA_RUNTIME_DIR/disable-restore.conf" "$target" 600 || :
                        sa_reload_dnsmasq || :
                        rm -f "$SA_RUNTIME_DIR/disable-restore.conf"
                        sa_err 'dnsmasq failed to reload without the managed fragment; prior protection was restored where possible'
                        return 1
                fi
        fi
        if ! uci -q set stealth-adblock.main.enabled='0' || ! uci -q commit stealth-adblock; then
                if [ -f "$SA_RUNTIME_DIR/disable-restore.conf" ]; then
                        sa_atomic_replace "$SA_RUNTIME_DIR/disable-restore.conf" "$target" 600 || :
                        sa_reload_dnsmasq || :
                        rm -f "$SA_RUNTIME_DIR/disable-restore.conf"
                fi
                sa_err 'Could not save disabled state; previous DNS policy was restored where possible'
                return 1
        fi
        rm -f "$SA_RUNTIME_DIR/disable-restore.conf"
        rm -f "$SA_DATA_DIR/active-resolver" "$SA_DATA_DIR/active-target"
        sa_schedule_remove
}

sa_cmd_enable() {
        sa_refresh_lock_acquire || return 1
        trap 'sa_refresh_lock_release' 0
        trap 'exit 1' HUP INT TERM
        sa_cache_txn_recover || return 1
        sa_prepare_enabled_sources || return 1
        uci -q set stealth-adblock.main.enabled='1' && uci -q set stealth-adblock.main.paused='0' && uci -q commit stealth-adblock || return 1
        sa_schedule_update || sa_log 'Automatic refresh schedule could not be installed'
        have_cache=''
        for cache in "$SA_CACHE_DIR"/*.rules; do
                [ -s "$cache" ] || continue
                cache_id=${cache##*/}; cache_id=${cache_id%.rules}
                if sa_cache_source_enabled "$cache_id"; then have_cache="$cache"; break; fi
        done
        if [ -n "$have_cache" ]; then
                if ! sa_apply_fragment; then
                        uci -q set stealth-adblock.main.enabled='0' && uci -q commit stealth-adblock
                        sa_schedule_remove
                        sa_err 'Protection was left disabled because cached rules could not be applied'
                        return 1
                fi
        else
                if ! sa_cmd_refresh; then
                        uci -q set stealth-adblock.main.enabled='0' && uci -q commit stealth-adblock
                        sa_schedule_remove
                        sa_err 'Protection was left disabled because no initial feed could be activated'
                        return 1
                fi
        fi
        # The first resolver apply writes active-resolver; add the optional
        # statistics job only after that capability has been established.
        sa_schedule_update || sa_log 'Automatic refresh/statistics schedule could not be updated after enable'
        return 0
}

sa_cmd_toggle() {
        sa_refresh_lock_acquire || return 1
        trap 'sa_refresh_lock_release' 0
        trap 'exit 1' HUP INT TERM
        sa_cache_txn_recover || return 1
        val="$1"
        uci -q set "stealth-adblock.main.paused=$val" && uci -q commit stealth-adblock || return 1
        if [ "$(sa_cfg enabled)" = 1 ]; then
                # Pause suppresses feed refresh only. An explicitly enabled
                # Unbound statistics snapshot schedule remains active.
                sa_schedule_update || sa_log 'Could not update managed cron schedule after pause/resume change'
                if [ "$val" = 0 ]; then sa_apply_fragment; fi
        else
                sa_schedule_remove
        fi
}

