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


# Report DNSSEC configuration, not a blanket security claim. An active module
# and trust-anchor file are necessary configuration evidence; a real signed
# and deliberately-bogus query test is still needed to verify runtime behavior.
sa_unbound_dnssec_status() {
        validator=$(uci -q get unbound.ub_main.validator 2>/dev/null)
        [ -n "$validator" ] || validator=$(uci -q get 'unbound.@unbound[0].validator' 2>/dev/null)
        module_config=''
        anchor_file=''
        if [ -r "$SA_UNBOUND_ACTIVE_CONF" ]; then
                module_config=$(sed -n 's/^[[:space:]]*module-config:[[:space:]]*"\{0,1\}\([^"#]*\).*/\1/p' "$SA_UNBOUND_ACTIVE_CONF" | sed -n '1p')
                anchor_file=$(sed -n 's/^[[:space:]]*auto-trust-anchor-file:[[:space:]]*"\{0,1\}\([^"#]*\).*/\1/p; s/^[[:space:]]*trust-anchor-file:[[:space:]]*"\{0,1\}\([^"#]*\).*/\1/p' "$SA_UNBOUND_ACTIVE_CONF" | sed -n '1p')
        fi
        case "$validator" in
                1) printf 'unbound_dnssec_uci=enabled\n' ;;
                0) printf 'unbound_dnssec_uci=disabled\n' ;;
                *) printf 'unbound_dnssec_uci=unspecified\n' ;;
        esac
        if [ -n "$module_config" ]; then
                printf 'unbound_module_config=%s\n' "$module_config"
                if printf '%s\n' "$module_config" | grep -Eq '(^|[[:space:]])validator([[:space:]]|$)'; then
                        module_state=enabled
                else
                        module_state=disabled
                fi
        else
                module_state=unknown
                printf 'unbound_module_config=not-reported\n'
        fi
        printf 'unbound_dnssec_validator_module=%s\n' "$module_state"
        if [ -n "$anchor_file" ]; then
                printf 'unbound_dnssec_trust_anchor_path=%s\n' "$anchor_file"
                if [ -s "$anchor_file" ]; then anchor_state=present; else anchor_state=missing-or-empty; fi
        else
                anchor_state=not-reported
        fi
        printf 'unbound_dnssec_trust_anchor=%s\n' "$anchor_state"
        if [ "$module_state" = enabled ] && [ "$anchor_state" = present ]; then
                printf 'unbound_dnssec_configuration=configured-runtime-query-test-required\n'
        elif [ "$module_state" = disabled ] || [ "$validator" = 0 ]; then
                printf 'unbound_dnssec_configuration=disabled\n'
        else
                printf 'unbound_dnssec_configuration=not-verified\n'
        fi
}
