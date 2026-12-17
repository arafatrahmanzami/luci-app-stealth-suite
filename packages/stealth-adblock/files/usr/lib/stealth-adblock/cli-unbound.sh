sa_apply_unbound_fragment() {
        target="$SA_UNBOUND_EXT"
        [ ! -L "$target" ] || { sa_err 'Refusing to replace symlinked unbound_ext.conf'; return 1; }
        [ ! -e "$target" ] || [ -f "$target" ] || { sa_err 'unbound_ext.conf is not a regular file'; return 1; }
        sa_unbound_markers_valid "$target" || { sa_err 'unbound_ext.conf has malformed/duplicate Stealth Suite markers; refusing to edit it'; return 1; }
        existed=0
        if [ -f "$target" ]; then
                existed=1
                cp "$target" "$SA_RUNTIME_DIR/unbound-before.conf" || return 1
        else
                : > "$SA_RUNTIME_DIR/unbound-before.conf" || return 1
        fi
        sa_unbound_strip_managed "$target" "$SA_RUNTIME_DIR/unbound-base.conf" || return 1
        {
                cat "$SA_RUNTIME_DIR/unbound-base.conf"
                [ ! -s "$SA_RUNTIME_DIR/unbound-base.conf" ] || printf '\n'
                printf '%s\n' "$SA_UNBOUND_BEGIN" 'server:'
                awk '
                  $2 == "A" { printf "  local-zone: \"%s.\" transparent\n", $3; next }
                  $2 == "B" { printf "  local-zone: \"%s.\" always_nxdomain\n", $3 }
                ' "$SA_RUNTIME_DIR/compiled.rules"
                printf '%s\n' "$SA_UNBOUND_END"
        } > "$SA_RUNTIME_DIR/unbound-ext.candidate" || return 1
        "$SA_UNBOUND_CHECKCONF" "$SA_RUNTIME_DIR/unbound-ext.candidate" >/dev/null 2>&1 || { sa_err 'Unbound rejected the candidate extension; active rules unchanged'; return 1; }
        if [ "$existed" -eq 1 ] && grep -Fqx "$SA_UNBOUND_BEGIN" "$target"; then
                cp "$target" "$SA_DATA_DIR/previous.conf" || return 1
                printf 'unbound\n' > "$SA_DATA_DIR/previous-kind"
        else
                rm -f "$SA_DATA_DIR/previous.conf" "$SA_DATA_DIR/previous-kind"
        fi
        if [ "$existed" -eq 0 ]; then printf '1\n' > "$SA_DATA_DIR/unbound-ext-was-absent"; fi
        sa_atomic_replace "$SA_RUNTIME_DIR/unbound-ext.candidate" "$target" 600 || return 1
        if ! sa_reload_unbound; then
                sa_err 'Unbound rejected the policy during restart; restoring the previous extension'
                if [ "$existed" -eq 1 ]; then
                        sa_atomic_replace "$SA_RUNTIME_DIR/unbound-before.conf" "$target" 600 || :
                else
                        rm -f "$target"
                fi
                sa_reload_unbound || :
                return 1
        fi
        cp "$target" "$SA_DATA_DIR/last-good.conf" || :
        cp "$target" "$SA_DATA_DIR/active.conf" || :
        printf 'unbound\n' > "$SA_DATA_DIR/active-resolver"
        printf '%s\n' "$target" > "$SA_DATA_DIR/active-target"
        sa_prune_disabled_caches
        date +%s > "$SA_DATA_DIR/last_apply_epoch" 2>/dev/null || :
        printf 'active_entries=%s\n' "$(cat "$SA_RUNTIME_DIR/candidate.entries")"
        return 0
}

sa_disable_unbound() {
        target="$SA_UNBOUND_EXT"
        [ ! -L "$target" ] || { sa_err 'Refusing to edit symlinked unbound_ext.conf'; return 1; }
        [ ! -e "$target" ] || [ -f "$target" ] || { sa_err 'unbound_ext.conf is not a regular file'; return 1; }
        sa_unbound_markers_valid "$target" || { sa_err 'unbound_ext.conf has malformed Stealth Suite markers; refusing to disable'; return 1; }
        existed=0
        if [ -f "$target" ]; then
                existed=1
                cp "$target" "$SA_RUNTIME_DIR/unbound-disable-before.conf" || return 1
                if grep -Fqx "$SA_UNBOUND_BEGIN" "$target"; then
                        sa_unbound_strip_managed "$target" "$SA_RUNTIME_DIR/unbound-disable.candidate" || return 1
                        sa_atomic_replace "$SA_RUNTIME_DIR/unbound-disable.candidate" "$target" 600 || return 1
                fi
        else
                # The persistent file may have been removed manually while
                # Unbound still has a stale tmpfs copy. Recreate an empty source
                # so the OpenWrt generator overwrites that stale runtime copy.
                : > "$SA_RUNTIME_DIR/unbound-disable.candidate" || return 1
                sa_atomic_replace "$SA_RUNTIME_DIR/unbound-disable.candidate" "$target" 600 || return 1
        fi
        # Always restart and verify the runtime copy while this resolver is
        # the active adapter, even if an administrator already removed our
        # markers. This prevents old tmpfs extension content remaining active.
        if ! sa_reload_unbound; then
                if [ "$existed" -eq 1 ]; then
                        sa_atomic_replace "$SA_RUNTIME_DIR/unbound-disable-before.conf" "$target" 600 || :
                        sa_reload_unbound || :
                fi
                sa_err 'Unbound failed after removing the managed rules; the previous extension was restored where possible'
                return 1
        fi
        if ! uci -q set stealth-adblock.main.enabled='0' || ! uci -q commit stealth-adblock; then
                if [ -f "$SA_RUNTIME_DIR/unbound-disable-before.conf" ]; then
                        sa_atomic_replace "$SA_RUNTIME_DIR/unbound-disable-before.conf" "$target" 600 || :
                        sa_reload_unbound || :
                elif [ -f "$SA_DATA_DIR/active.conf" ]; then
                        # The source file was missing before disable. Restore
                        # the last applied snapshot if persisting the disabled
                        # UCI state fails, then verify that it is active again.
                        sa_atomic_replace "$SA_DATA_DIR/active.conf" "$target" 600 || :
                        sa_reload_unbound || :
                fi
                sa_err 'Could not save disabled state; previous Unbound extension restored where possible'
                return 1
        fi
        rm -f "$SA_DATA_DIR/active-resolver" "$SA_DATA_DIR/active-target" "$SA_DATA_DIR/unbound-ext-was-absent"
        sa_schedule_remove
}

