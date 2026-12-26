sa_cache_candidate_ok() {
        section="$1"; candidate="$2"
        max_total=$(sa_bounded_uint "$(sa_cfg max_total_bytes)" 1024 134217728 8388608)
        total=$(sa_file_bytes "$candidate")
        for f in "$SA_CACHE_DIR"/*.rules; do
                [ -f "$f" ] || continue
                [ "$f" = "$SA_CACHE_DIR/$section.rules" ] && continue
                cache_id=${f##*/}; cache_id=${cache_id%.rules}
                sa_cache_source_enabled "$cache_id" || continue
                size=$(sa_file_bytes "$f"); sa_uint "$size" || return 1
                total=$((total + size))
        done
        [ "$total" -le "$max_total" ] || { sa_err "Feed $section would exceed the normalized cache budget ($total > $max_total bytes); previous cache retained"; return 1; }
}

sa_count_enabled_source() {
        section="$1"
        config_get enabled "$section" enabled 0
        [ "$enabled" = 1 ] && SA_SOURCE_COUNT=$((SA_SOURCE_COUNT + 1))
        return 0
}

sa_refresh_one_source() {
        section="$1"
        config_get name "$section" name "$section"
        config_get url "$section" url ''
        config_get action "$section" action block
        config_get enabled "$section" enabled 0
        config_get timeout "$section" timeout ''
        config_get retries "$section" retries ''
        config_get expected_sha "$section" sha256 ''
        [ "$enabled" = 1 ] || return 0
        sa_valid_id "$section" || { sa_err "Invalid source section id: $section"; SA_REFRESH_ERRORS=$((SA_REFRESH_ERRORS + 1)); return 0; }
        [ -n "$url" ] || { sa_err "Source $section has no URL"; SA_REFRESH_ERRORS=$((SA_REFRESH_ERRORS + 1)); return 0; }
        case "$action" in allow|block) :;; *) sa_err "Source $section has invalid action"; SA_REFRESH_ERRORS=$((SA_REFRESH_ERRORS + 1)); return 0;; esac
        timeout=$(sa_bounded_uint "$timeout" 1 1800 "$(sa_cfg timeout)")
        timeout=$(sa_bounded_uint "$timeout" 1 1800 30)
        retries=$(sa_bounded_uint "$retries" 0 5 "$(sa_cfg retries)")
        retries=$(sa_bounded_uint "$retries" 0 5 2)
        max_source=$(sa_bounded_uint "$(sa_cfg max_source_bytes)" 1024 104857600 4194304)
        if [ -n "$expected_sha" ]; then
                case "$expected_sha" in *[!0-9A-Fa-f]* ) sa_err "Invalid SHA-256 value for source $section"; SA_REFRESH_ERRORS=$((SA_REFRESH_ERRORS + 1)); return 0;; esac
                [ ${#expected_sha} -eq 64 ] || { sa_err "Invalid SHA-256 length for source $section"; SA_REFRESH_ERRORS=$((SA_REFRESH_ERRORS + 1)); return 0; }
        fi
        raw="$SA_RUNTIME_DIR/raw.$section"
        parsed="$SA_RUNTIME_DIR/parsed.$section"
        ok=0
        attempt=1
        while [ "$attempt" -le "$((retries + 1))" ]; do
                rm -f "$raw" "$parsed"
                if sa_download "$url" "$raw" "$timeout" "$max_source"; then
                        if [ -n "$expected_sha" ]; then
                                actual=$(sa_hash_file "$raw") || actual=''
                                [ -n "$actual" ] && [ "$(printf '%s' "$expected_sha" | tr 'A-F' 'a-f')" = "$actual" ] || {
                                        sa_err "SHA-256 mismatch for source $section"
                                        attempt=$((attempt + 1)); continue
                                }
                        fi
                        if sa_normalize_file "$action" "$raw" "$parsed"; then
                                if ! LC_ALL=C sort -u "$parsed" > "$parsed.sorted" || ! mv "$parsed.sorted" "$parsed"; then
                                        rm -f "$parsed.sorted"
                                        attempt=$((attempt + 1)); continue
                                fi
                                if [ -s "$parsed" ]; then
                                        count=$(sa_file_lines "$parsed")
                                        if [ "$count" -gt 0 ] && sa_cache_candidate_ok "$section" "$parsed"; then ok=1; break; fi
                                fi
                        fi
                fi
                attempt=$((attempt + 1))
        done
        if [ "$ok" -eq 1 ]; then
                target="$SA_CACHE_DIR/$section.rules"
                tmp="$target.new.$$"
                if cp "$parsed" "$tmp" && chmod 600 "$tmp"; then
                        if [ "${SA_CACHE_TXN_ACTIVE:-0}" = 1 ]; then
                                sa_cache_txn_prepare "$section" || ok=0
                        fi
                        if [ "$ok" -eq 1 ]; then
                                mv "$tmp" "$target" || ok=0
                        fi
                else
                        ok=0
                fi
                if [ "$ok" -ne 1 ]; then
                        rm -f "$tmp"
                        if [ -f "$SA_CACHE_TXN_DIR/old/$section.rules" ]; then
                                mv "$SA_CACHE_TXN_DIR/old/$section.rules" "$target" || :
                        else
                                rm -f "$SA_CACHE_TXN_DIR/new/$section" "$target"
                        fi
                fi
        fi
        if [ "$ok" -eq 1 ]; then
                printf 'id=%s\nstatus=ok\nentries=%s\nupdated=%s\n' "$section" "$count" "$(date +%s)" > "$SA_DATA_DIR/source.$section.status"
                sa_history_record "$section" ok "$count" || sa_log "Could not record history for feed $section"
                sa_log "Updated feed $section ($count entries)"
                SA_REFRESH_OK=$((SA_REFRESH_OK + 1))
        else
                printf 'id=%s\nstatus=error\nentries=0\nupdated=%s\n' "$section" "$(date +%s)" > "$SA_DATA_DIR/source.$section.status"
                sa_history_record "$section" error 0 || sa_log "Could not record history for feed $section"
                sa_err "Feed $section failed; last successful cache retained"
                SA_REFRESH_ERRORS=$((SA_REFRESH_ERRORS + 1))
        fi
        rm -f "$raw" "$parsed"
}

sa_cache_size_ok() {
        max_total=$(sa_bounded_uint "$(sa_cfg max_total_bytes)" 1024 134217728 8388608)
        total=0
        for f in "$SA_CACHE_DIR"/*.rules; do
                [ -f "$f" ] || continue
                cache_id=${f##*/}; cache_id=${cache_id%.rules}
                sa_cache_source_enabled "$cache_id" || continue
                size=$(sa_file_bytes "$f"); sa_uint "$size" || return 1
                total=$((total + size))
        done
        [ "$total" -le "$max_total" ] || { sa_err "Normalized feed cache exceeds configured budget ($total > $max_total bytes)"; return 1; }
}

sa_cmd_refresh() {
        sa_mkdirs || return 1
        if [ "${SA_REFRESH_LOCK_HELD:-0}" != 1 ]; then
                sa_refresh_lock_acquire || return 1
        fi
        trap 'sa_refresh_process_cleanup' 0
        trap 'exit 1' HUP INT TERM
        sa_cache_txn_begin || return 1
        paused=$(sa_cfg paused); [ "$paused" != 1 ] || { sa_err 'Refresh is paused'; return 1; }
        date +%s > "$SA_DATA_DIR/last_attempt_epoch" 2>/dev/null || :
        sa_wan_ready || return 1
        command -v config_load >/dev/null 2>&1 || . "$SA_UCI_FUNCTIONS"
        sa_prepare_enabled_sources || return 1
        SA_SOURCE_COUNT=0
        config_foreach sa_count_enabled_source source
        max_sources=$(sa_bounded_uint "$(sa_cfg max_sources)" 1 256 32)
        [ "$SA_SOURCE_COUNT" -le "$max_sources" ] || {
                sa_err "Enabled feed count exceeds configured source limit ($SA_SOURCE_COUNT > $max_sources)"
                return 1
        }
        SA_REFRESH_OK=0; SA_REFRESH_ERRORS=0
        config_foreach sa_refresh_one_source source
        sa_cache_size_ok || return 1
        cache_found=''
        for cache in "$SA_CACHE_DIR"/*.rules; do
                [ -s "$cache" ] || continue
                cache_id=${cache##*/}; cache_id=${cache_id%.rules}
                if sa_cache_source_enabled "$cache_id"; then cache_found="$cache"; break; fi
        done
        [ "$SA_REFRESH_OK" -gt 0 ] || [ -n "$cache_found" ] || {
                sa_err 'No successful feeds and no usable cached feeds'; return 1;
        }
        [ "$SA_REFRESH_OK" -gt 0 ] && date +%s > "$SA_DATA_DIR/last_refresh_epoch" 2>/dev/null || :
        enabled=$(sa_cfg enabled)
        if [ "$enabled" = 1 ]; then
                if ! sa_apply_fragment; then
                        sa_history_record policy activation-error 0 || :
                        return 1
                fi
        else
                sa_info "Feeds refreshed: $SA_REFRESH_OK succeeded, $SA_REFRESH_ERRORS failed; protection remains disabled"
        fi
        sa_cache_txn_commit || { sa_history_record policy cache-commit-error 0 || :; sa_err 'Could not finalize feed-cache transaction'; return 1; }
        [ "$SA_REFRESH_OK" -gt 0 ] || { sa_err 'No feed was refreshed successfully; previous cached policy retained'; return 1; }
        # The active resolver is known only after the first successful apply.
        # Rebuild the scheduler now so opt-in Unbound statistics are included.
        sa_schedule_update || sa_log 'Automatic refresh/statistics schedule could not be updated after refresh'
        sa_info "Refresh completed: $SA_REFRESH_OK succeeded, $SA_REFRESH_ERRORS failed"
        return 0
}

sa_cmd_apply() {
        enabled=$(sa_cfg enabled)
        [ "$enabled" = 1 ] || { sa_err 'Protection is disabled'; return 1; }
        sa_refresh_lock_acquire || return 1
        trap 'sa_refresh_lock_release' 0
        trap 'exit 1' HUP INT TERM
        sa_cache_txn_recover || return 1
        enabled=$(sa_cfg enabled)
        [ "$enabled" = 1 ] || { sa_err 'Protection is disabled'; return 1; }
        # Pausing stops scheduled/download refreshes, not enforcement of the
        # already cached policy. It may still collect opt-in Unbound counters.
        if sa_apply_fragment; then
                sa_schedule_update || sa_log 'Automatic refresh/statistics schedule could not be updated after apply'
                return 0
        fi
        return 1
}

