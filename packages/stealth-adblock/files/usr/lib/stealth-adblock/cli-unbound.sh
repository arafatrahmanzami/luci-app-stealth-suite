sa_unbound_rpz_paths_safe() {
        [ ! -L "$SA_UNBOUND_ACTIVE_EXT" ] || { sa_err 'Refusing to replace a symlinked runtime unbound_ext.conf'; return 1; }
        [ ! -e "$SA_UNBOUND_ACTIVE_EXT" ] || [ -f "$SA_UNBOUND_ACTIVE_EXT" ] || { sa_err 'Runtime unbound_ext.conf is not a regular file'; return 1; }
        [ ! -L "$SA_UNBOUND_RPZ" ] || { sa_err 'Refusing to replace a symlinked Unbound RPZ file'; return 1; }
        [ ! -e "$SA_UNBOUND_RPZ" ] || [ -f "$SA_UNBOUND_RPZ" ] || { sa_err 'Unbound RPZ path is not a regular file'; return 1; }
        [ ! -L "$SA_UNBOUND_ACTIVE_RPZ" ] || { sa_err 'Refusing to replace a symlinked runtime RPZ file'; return 1; }
        [ ! -e "$SA_UNBOUND_ACTIVE_RPZ" ] || [ -f "$SA_UNBOUND_ACTIVE_RPZ" ] || { sa_err 'Runtime RPZ path is not a regular file'; return 1; }
        return 0
}

sa_unbound_rpz_generate() {
        output="$1"
        {
                printf '%s\n' "$SA_UNBOUND_RPZ_MARKER"
                printf '$ORIGIN %s\n' "$SA_UNBOUND_RPZ_NAME"
                printf '$TTL 60\n'
                printf '@ IN SOA localhost. hostmaster.localhost. 1 3600 600 86400 60\n'
                printf '@ IN NS localhost.\n'
                awk '
                  $2 == "A" {
                        printf "%s IN CNAME rpz-passthru.\n", $3
                        printf "*.%s IN CNAME rpz-passthru.\n", $3
                        next
                  }
                  $2 == "B" {
                        printf "%s IN CNAME .\n", $3
                        printf "*.%s IN CNAME .\n", $3
                  }
                ' "$SA_RUNTIME_DIR/compiled.rules"
        } > "$output"
}

sa_unbound_restore_rpz_before() {
        persistent_existed="$1"
        active_existed="$2"
        if [ "$persistent_existed" = 1 ]; then
                sa_atomic_replace "$SA_RUNTIME_DIR/unbound-before.rpz" "$SA_UNBOUND_RPZ" 600 || return 1
        else
                rm -f "$SA_UNBOUND_RPZ"
        fi
        if [ "$active_existed" = 1 ]; then
                sa_atomic_replace "$SA_RUNTIME_DIR/unbound-before-active.rpz" "$SA_UNBOUND_ACTIVE_RPZ" 600 || return 1
        elif sa_unbound_rpz_owned "$SA_UNBOUND_ACTIVE_RPZ"; then
                rm -f "$SA_UNBOUND_ACTIVE_RPZ" || return 1
        fi
        return 0
}

sa_apply_unbound_fragment() {
        target="$SA_UNBOUND_EXT"
        [ ! -L "$target" ] || { sa_err 'Refusing to replace symlinked unbound_ext.conf'; return 1; }
        [ ! -e "$target" ] || [ -f "$target" ] || { sa_err 'unbound_ext.conf is not a regular file'; return 1; }
        sa_unbound_rpz_paths_safe || return 1
        sa_unbound_respip_enabled || { sa_err 'Unbound RPZ filtering requires the respip module in the active module-config; no policy was changed'; return 1; }
        sa_unbound_markers_valid "$target" || { sa_err 'unbound_ext.conf has malformed/duplicate Stealth Suite markers; refusing to edit it'; return 1; }

        existed=0
        if [ -f "$target" ]; then
                existed=1
                cp "$target" "$SA_RUNTIME_DIR/unbound-before.conf" || return 1
        else
                : > "$SA_RUNTIME_DIR/unbound-before.conf" || return 1
        fi

        active_ext_existed=0
        if [ -f "$SA_UNBOUND_ACTIVE_EXT" ]; then
                cp "$SA_UNBOUND_ACTIVE_EXT" "$SA_RUNTIME_DIR/unbound-before-active.conf" || return 1
                active_ext_existed=1
        else
                : > "$SA_RUNTIME_DIR/unbound-before-active.conf" || return 1
        fi

        rpz_persistent_existed=0
        if [ -f "$SA_UNBOUND_RPZ" ]; then
                sa_unbound_rpz_owned "$SA_UNBOUND_RPZ" || { sa_err 'The dedicated RPZ filename exists but is not owned by Stealth AdBlock; refusing to overwrite it'; return 1; }
                cp "$SA_UNBOUND_RPZ" "$SA_RUNTIME_DIR/unbound-before.rpz" || return 1
                rpz_persistent_existed=1
        else
                : > "$SA_RUNTIME_DIR/unbound-before.rpz" || return 1
        fi

        rpz_active_existed=0
        if [ -f "$SA_UNBOUND_ACTIVE_RPZ" ]; then
                sa_unbound_rpz_owned "$SA_UNBOUND_ACTIVE_RPZ" || { sa_err 'The runtime RPZ filename exists but is not owned by Stealth AdBlock; refusing to overwrite it'; return 1; }
                cp "$SA_UNBOUND_ACTIVE_RPZ" "$SA_RUNTIME_DIR/unbound-before-active.rpz" || return 1
                rpz_active_existed=1
        else
                : > "$SA_RUNTIME_DIR/unbound-before-active.rpz" || return 1
        fi

        rpz_existed=0
        if [ "$rpz_persistent_existed" = 1 ]; then
                rpz_existed=1
        elif [ "$rpz_active_existed" = 1 ]; then
                # Preserve the live zone as the rollback source if the
                # persistent copy was removed before this operation.
                cp "$SA_RUNTIME_DIR/unbound-before-active.rpz" "$SA_RUNTIME_DIR/unbound-before.rpz" || return 1
                rpz_existed=1
        fi

        if sa_unbound_rpz_configured "$target" && [ "$rpz_existed" != 1 ]; then
                sa_err 'The existing managed RPZ include has no recoverable owned zonefile; refusing to replace it'
                return 1
        fi

        sa_unbound_strip_managed "$target" "$SA_RUNTIME_DIR/unbound-base.conf" || return 1
        if grep -Fq "name: \"$SA_UNBOUND_RPZ_NAME\"" "$SA_RUNTIME_DIR/unbound-base.conf" ||
           grep -Fq "zonefile: \"$SA_UNBOUND_RPZ_FILE\"" "$SA_RUNTIME_DIR/unbound-base.conf"; then
                sa_err 'Administrator extension already references the dedicated Stealth RPZ name or file; refusing a duplicate policy zone'
                return 1
        fi

        sa_unbound_rpz_generate "$SA_RUNTIME_DIR/unbound-rpz.candidate" || return 1
        {
                cat "$SA_RUNTIME_DIR/unbound-base.conf"
                [ ! -s "$SA_RUNTIME_DIR/unbound-base.conf" ] || printf '\n'
                printf '%s\n' "$SA_UNBOUND_BEGIN" 'rpz:'
                printf '  name: "%s"\n' "$SA_UNBOUND_RPZ_NAME"
                printf '  zonefile: "%s"\n' "$SA_UNBOUND_RPZ_FILE"
                printf '%s\n' "$SA_UNBOUND_END"
        } > "$SA_RUNTIME_DIR/unbound-ext.candidate" || return 1

        if [ "$existed" -eq 1 ] && grep -Fqx "$SA_UNBOUND_BEGIN" "$target"; then
                cp "$target" "$SA_DATA_DIR/previous.conf" || return 1
                printf 'unbound\n' > "$SA_DATA_DIR/previous-kind"
                if sa_unbound_rpz_configured "$target" && [ "$rpz_existed" = 1 ]; then
                        cp "$SA_RUNTIME_DIR/unbound-before.rpz" "$SA_DATA_DIR/previous.rpz" || return 1
                        printf '1\n' > "$SA_DATA_DIR/previous-rpz-present"
                else
                        rm -f "$SA_DATA_DIR/previous.rpz"
                        printf '0\n' > "$SA_DATA_DIR/previous-rpz-present"
                fi
        else
                rm -f "$SA_DATA_DIR/previous.conf" "$SA_DATA_DIR/previous-kind" "$SA_DATA_DIR/previous.rpz"
                printf '0\n' > "$SA_DATA_DIR/previous-rpz-present"
        fi

        if [ "$existed" -eq 0 ]; then printf '1\n' > "$SA_DATA_DIR/unbound-ext-was-absent"; fi
        sa_atomic_replace "$SA_RUNTIME_DIR/unbound-rpz.candidate" "$SA_UNBOUND_RPZ" 600 || return 1
        if ! sa_atomic_replace "$SA_RUNTIME_DIR/unbound-ext.candidate" "$target" 600; then
                sa_unbound_restore_rpz_before "$rpz_persistent_existed" "$rpz_active_existed" || :
                return 1
        fi
        if ! sa_reload_unbound; then
                sa_err 'Unbound rejected the RPZ policy during restart; restoring the previous extension and zonefile'
                if [ "$existed" -eq 1 ]; then
                        sa_atomic_replace "$SA_RUNTIME_DIR/unbound-before.conf" "$target" 600 || :
                else
                        rm -f "$target"
                fi
                if [ "$active_ext_existed" = 1 ]; then
                        sa_atomic_replace "$SA_RUNTIME_DIR/unbound-before-active.conf" "$SA_UNBOUND_ACTIVE_EXT" 600 || :
                else
                        rm -f "$SA_UNBOUND_ACTIVE_EXT"
                fi
                sa_unbound_restore_rpz_before "$rpz_persistent_existed" "$rpz_active_existed" || :
                sa_reload_unbound || :
                return 1
        fi

        cp "$target" "$SA_DATA_DIR/last-good.conf" || :
        cp "$SA_UNBOUND_RPZ" "$SA_DATA_DIR/last-good.rpz" || :
        cp "$target" "$SA_DATA_DIR/active.conf" || :
        cp "$SA_UNBOUND_RPZ" "$SA_DATA_DIR/active.rpz" || :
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
        sa_unbound_rpz_paths_safe || return 1
        sa_unbound_markers_valid "$target" || { sa_err 'unbound_ext.conf has malformed Stealth Suite markers; refusing to disable'; return 1; }

        if sa_unbound_rpz_configured "$target"; then
                if [ -e "$SA_UNBOUND_RPZ" ] && ! sa_unbound_rpz_owned "$SA_UNBOUND_RPZ"; then
                        sa_err 'The referenced persistent RPZ zonefile is not owned by Stealth AdBlock; refusing to remove it'
                        return 1
                fi
                if [ -e "$SA_UNBOUND_ACTIVE_RPZ" ] && ! sa_unbound_rpz_owned "$SA_UNBOUND_ACTIVE_RPZ"; then
                        sa_err 'The referenced runtime RPZ zonefile is not owned by Stealth AdBlock; refusing to remove it'
                        return 1
                fi
        fi

        existed=0
        if [ -f "$target" ]; then
                existed=1
                cp "$target" "$SA_RUNTIME_DIR/unbound-disable-before.conf" || return 1
                sa_unbound_strip_managed "$target" "$SA_RUNTIME_DIR/unbound-disable.candidate" || return 1
        else
                : > "$SA_RUNTIME_DIR/unbound-disable-before.conf" || return 1
                : > "$SA_RUNTIME_DIR/unbound-disable.candidate" || return 1
        fi

        active_ext_existed=0
        if [ -f "$SA_UNBOUND_ACTIVE_EXT" ]; then
                cp "$SA_UNBOUND_ACTIVE_EXT" "$SA_RUNTIME_DIR/unbound-disable-before-active.conf" || return 1
                active_ext_existed=1
        else
                : > "$SA_RUNTIME_DIR/unbound-disable-before-active.conf" || return 1
        fi

        rpz_before_present=0
        if [ -f "$SA_UNBOUND_RPZ" ]; then
                sa_unbound_rpz_owned "$SA_UNBOUND_RPZ" || { sa_err 'Refusing to remove an unowned RPZ file'; return 1; }
                cp "$SA_UNBOUND_RPZ" "$SA_RUNTIME_DIR/unbound-disable-before.rpz" || return 1
                rpz_before_present=1
        elif [ -f "$SA_UNBOUND_ACTIVE_RPZ" ]; then
                sa_unbound_rpz_owned "$SA_UNBOUND_ACTIVE_RPZ" || { sa_err 'Refusing to remove an unowned runtime RPZ file'; return 1; }
                cp "$SA_UNBOUND_ACTIVE_RPZ" "$SA_RUNTIME_DIR/unbound-disable-before.rpz" || return 1
                rpz_before_present=1
        else
                : > "$SA_RUNTIME_DIR/unbound-disable-before.rpz" || return 1
        fi

        active_rpz_before_present=0
        if [ -f "$SA_UNBOUND_ACTIVE_RPZ" ]; then
                sa_unbound_rpz_owned "$SA_UNBOUND_ACTIVE_RPZ" || { sa_err 'Refusing to snapshot an unowned runtime RPZ file'; return 1; }
                cp "$SA_UNBOUND_ACTIVE_RPZ" "$SA_RUNTIME_DIR/unbound-disable-before-active.rpz" || return 1
                active_rpz_before_present=1
        else
                : > "$SA_RUNTIME_DIR/unbound-disable-before-active.rpz" || return 1
        fi

        sa_atomic_replace "$SA_RUNTIME_DIR/unbound-disable.candidate" "$target" 600 || return 1
        if sa_unbound_rpz_owned "$SA_UNBOUND_RPZ"; then rm -f "$SA_UNBOUND_RPZ" || return 1; fi
        if sa_unbound_rpz_owned "$SA_UNBOUND_ACTIVE_RPZ"; then rm -f "$SA_UNBOUND_ACTIVE_RPZ" || return 1; fi

        if ! sa_reload_unbound; then
                if [ "$existed" -eq 1 ]; then
                        sa_atomic_replace "$SA_RUNTIME_DIR/unbound-disable-before.conf" "$target" 600 || :
                else
                        rm -f "$target"
                fi
                if [ "$active_ext_existed" = 1 ]; then
                        sa_atomic_replace "$SA_RUNTIME_DIR/unbound-disable-before-active.conf" "$SA_UNBOUND_ACTIVE_EXT" 600 || :
                else
                        rm -f "$SA_UNBOUND_ACTIVE_EXT"
                fi
                if [ "$rpz_before_present" = 1 ]; then
                        sa_atomic_replace "$SA_RUNTIME_DIR/unbound-disable-before.rpz" "$SA_UNBOUND_RPZ" 600 || :
                else
                        rm -f "$SA_UNBOUND_RPZ"
                fi
                if [ "$active_rpz_before_present" = 1 ]; then
                        sa_atomic_replace "$SA_RUNTIME_DIR/unbound-disable-before-active.rpz" "$SA_UNBOUND_ACTIVE_RPZ" 600 || :
                elif sa_unbound_rpz_owned "$SA_UNBOUND_ACTIVE_RPZ"; then
                        rm -f "$SA_UNBOUND_ACTIVE_RPZ" || :
                fi
                sa_reload_unbound || :
                sa_err 'Unbound failed after removing managed rules; the previous extension and RPZ zonefile were restored where possible'
                return 1
        fi
        if ! uci -q set stealth-adblock.main.enabled='0' || ! uci -q commit stealth-adblock; then
                if [ "$existed" -eq 1 ]; then
                        sa_atomic_replace "$SA_RUNTIME_DIR/unbound-disable-before.conf" "$target" 600 || :
                elif [ -f "$SA_DATA_DIR/active.conf" ]; then
                        sa_atomic_replace "$SA_DATA_DIR/active.conf" "$target" 600 || :
                fi
                if [ "$active_ext_existed" = 1 ]; then
                        sa_atomic_replace "$SA_RUNTIME_DIR/unbound-disable-before-active.conf" "$SA_UNBOUND_ACTIVE_EXT" 600 || :
                else
                        rm -f "$SA_UNBOUND_ACTIVE_EXT"
                fi
                if [ "$rpz_before_present" = 1 ]; then
                        sa_atomic_replace "$SA_RUNTIME_DIR/unbound-disable-before.rpz" "$SA_UNBOUND_RPZ" 600 || :
                fi
                if [ "$active_rpz_before_present" = 1 ]; then
                        sa_atomic_replace "$SA_RUNTIME_DIR/unbound-disable-before-active.rpz" "$SA_UNBOUND_ACTIVE_RPZ" 600 || :
                elif sa_unbound_rpz_owned "$SA_UNBOUND_ACTIVE_RPZ"; then
                        rm -f "$SA_UNBOUND_ACTIVE_RPZ" || :
                fi
                sa_reload_unbound || :
                sa_err 'Could not save disabled state; previous Unbound extension and RPZ zonefile were restored where possible'
                return 1
        fi

        rm -f "$SA_DATA_DIR/active-resolver" "$SA_DATA_DIR/active-target" "$SA_DATA_DIR/unbound-ext-was-absent" "$SA_DATA_DIR/active.rpz"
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
