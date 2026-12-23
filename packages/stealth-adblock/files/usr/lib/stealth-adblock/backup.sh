#!/bin/sh
# Safe, versioned Stealth Suite configuration backup/restore.
# Archives contain configuration, local rules and normalized feed caches only.
# Active resolver fragments, crontab contents, query data and unrelated files
# are deliberately excluded; restore never blindly extracts over the system.

sa_backup_name_valid() {
        case "$1" in
                ''|.*|*[!A-Za-z0-9_.-]*) return 1 ;;
        esac
        [ "${#1}" -le 96 ] && [ "$1" != '.' ] && [ "$1" != '..' ]
}

sa_backup_manifest_write() {
        manifest="$1"
        epoch=$(date +%s 2>/dev/null)
        sa_uint "$epoch" || return 1
        {
                printf 'format=1\n'
                printf 'created_epoch=%s\n' "$epoch"
                printf 'suite_version=0.1.0\n'
        } > "$manifest"
        chmod 600 "$manifest" 2>/dev/null || :
}

sa_backup_hash_manifest() {
        root="$1"
        out="$root/stealth-suite/checksums.sha256"
        : > "$out" || return 1
        for rel in \
                manifest \
                config/stealth-adblock \
                data/local.allow \
                data/local.block \
                data/temporary.allow; do
                file="$root/stealth-suite/$rel"
                [ -f "$file" ] || return 1
                hash=$(sa_hash_file "$file") || { sa_err 'SHA-256 support is required to create or restore backups'; return 1; }
                printf '%s  stealth-suite/%s\n' "$hash" "$rel" >> "$out" || return 1
        done
        for file in "$root"/stealth-suite/data/cache/*.rules; do
                [ -f "$file" ] || continue
                rel=${file#"$root/"}
                hash=$(sa_hash_file "$file") || return 1
                printf '%s  %s\n' "$hash" "$rel" >> "$out" || return 1
        done
        chmod 600 "$out" 2>/dev/null || :
}

sa_backup_create_cache_copy() {
        stage="$1"
        max=$(sa_bounded_uint "$(sa_cfg max_total_bytes)" 1024 134217728 8388608)
        [ "$max" -le 8388608 ] || max=8388608
        total=0
        mkdir -p "$stage/stealth-suite/data/cache" || return 1
        for file in "$SA_CACHE_DIR"/*.rules; do
                [ -e "$file" ] || continue
                [ ! -L "$file" ] || { sa_err 'A symlink exists in the feed cache; refusing to include it'; return 1; }
                [ -f "$file" ] || { sa_err 'A non-regular object exists in the feed cache; refusing to include it'; return 1; }
                base=${file##*/}; id=${base%.rules}
                sa_valid_id "$id" || { sa_err "Unexpected cache filename '$base'; refusing to include it"; return 1; }
                bytes=$(sa_file_bytes "$file") || return 1
                sa_uint "$bytes" || return 1
                total=$((total + bytes))
                [ "$total" -le "$max" ] || { sa_err "Feed cache is larger than configured max_total_bytes ($max); reduce cache size before backing up"; return 1; }
                cp "$file" "$stage/stealth-suite/data/cache/$base" || return 1
        done
}

sa_cmd_backup_create() {
        name="$1"
        [ ! -L "$SA_BACKUP_DIR" ] || { sa_err 'Backup directory is a symlink; refusing to use it'; return 1; }
        [ ! -L "$SA_DATA_DIR" ] && [ ! -L "$SA_CACHE_DIR" ] || { sa_err 'Persistent data/cache directory is a symlink; refusing to back it up'; return 1; }
        mkdir -p "$SA_BACKUP_DIR" || return 1
        chmod 700 "$SA_BACKUP_DIR" 2>/dev/null || :
        if [ -z "$name" ]; then
                stamp=$(date -u +%Y%m%dT%H%M%SZ 2>/dev/null)
                case "$stamp" in *[!0-9TZ]*|'') stamp=$(date +%s 2>/dev/null) ;; esac
                name="stealth-suite-$stamp.tar.gz"
        fi
        sa_backup_name_valid "$name" || { sa_err 'Backup name may contain only letters, digits, dot, underscore and hyphen'; return 2; }
        case "$name" in stealth-suite-*.tar.gz) :;; *) sa_err 'Backup name must start with stealth-suite- and end with .tar.gz'; return 2;; esac
        destination="$SA_BACKUP_DIR/$name"
        [ ! -e "$destination" ] && [ ! -L "$destination" ] || { sa_err 'Backup file already exists; choose a different name'; return 1; }
        stage="$SA_RUNTIME_DIR/backup-build.$$"
        archive="$SA_BACKUP_DIR/.$name.new.$$"
        rm -rf "$stage"
        mkdir -p "$stage/stealth-suite/config" "$stage/stealth-suite/data" || return 1
        trap 'rm -rf "$stage"; rm -f "$archive"' 0 HUP INT TERM
        [ ! -L "$SA_UCI_CONFIG" ] && [ -f "$SA_UCI_CONFIG" ] || { sa_err "UCI configuration file '$SA_UCI_CONFIG' is missing or not a regular file"; return 1; }
        cp "$SA_UCI_CONFIG" "$stage/stealth-suite/config/stealth-adblock" || return 1
        for pair in 'local.allow:local.allow' 'local.block:local.block' 'temporary.allow:temporary.allow'; do
                source_name=${pair%%:*}; target_name=${pair#*:}
                source="$SA_DATA_DIR/$source_name"
                [ ! -L "$source" ] || { sa_err "Refusing to back up symlinked $source_name"; return 1; }
                if [ -f "$source" ]; then
                        cp "$source" "$stage/stealth-suite/data/$target_name" || return 1
                else
                        : > "$stage/stealth-suite/data/$target_name" || return 1
                fi
        done
        sa_backup_create_cache_copy "$stage" || return 1
        sa_backup_manifest_write "$stage/stealth-suite/manifest" || return 1
        sa_backup_hash_manifest "$stage" || return 1
        bytes=$(du -k "$stage/stealth-suite" 2>/dev/null | awk 'NR==1 {print $1 * 1024}')
        sa_uint "$bytes" || bytes=0
        [ "$bytes" -le "$SA_BACKUP_MAX_BYTES" ] || { sa_err "Backup exceeds the maximum uncompressed size ($SA_BACKUP_MAX_BYTES bytes)"; return 1; }
        ( umask 077; tar -czf "$archive" -C "$stage" stealth-suite ) || { sa_err 'Could not create backup archive'; return 1; }
        archive_bytes=$(sa_file_bytes "$archive") || return 1
        [ "$archive_bytes" -le "$SA_BACKUP_MAX_BYTES" ] || { sa_err 'Compressed backup exceeds the configured archive size limit'; return 1; }
        chmod 600 "$archive" || return 1
        mv "$archive" "$destination" || return 1
        rm -rf "$stage"
        trap - 0 HUP INT TERM
        sa_info "Backup created: $destination"
        sa_info 'Contains Stealth Suite settings, local rules and normalized feed caches. Feed URLs may contain private credentials; keep the archive private.'
}

sa_backup_member_allowed() {
        case "$1" in
                stealth-suite|stealth-suite/|stealth-suite/config|stealth-suite/config/|stealth-suite/data|stealth-suite/data/|stealth-suite/data/cache|stealth-suite/data/cache/|\
                stealth-suite/manifest|stealth-suite/checksums.sha256|\
                stealth-suite/config/stealth-adblock|\
                stealth-suite/data/local.allow|stealth-suite/data/local.block|stealth-suite/data/temporary.allow)
                        return 0 ;;
                stealth-suite/data/cache/*.rules)
                        base=${1##*/}; id=${base%.rules}; sa_valid_id "$id" ;;
                *) return 1 ;;
        esac
}

sa_backup_archive_validate() {
        archive="$1"; work="$2"
        [ ! -L "$archive" ] && [ -f "$archive" ] || { sa_err 'Restore archive must be a regular file, not a symlink'; return 1; }
        bytes=$(sa_file_bytes "$archive") || return 1
        sa_uint "$bytes" || return 1
        [ "$bytes" -le "$SA_BACKUP_MAX_BYTES" ] || { sa_err 'Restore archive exceeds the maximum compressed size'; return 1; }
        gzip -t "$archive" >/dev/null 2>&1 || { sa_err 'Restore archive is not a valid gzip stream'; return 1; }
        tar -tzf "$archive" > "$work/members" 2>/dev/null || { sa_err 'Restore archive is not a readable tar archive'; return 1; }
        awk '
          { name=$0; sub(/\/$/, "", name); if (name == "" || name ~ /^\// || name ~ /(^|\/)\.\.(\/|$)/ || name ~ /\\/ || seen[name]++) bad=1 }
          END { if (bad) exit 1 }
        ' "$work/members" || { sa_err 'Archive contains unsafe, duplicate or malformed member paths'; return 1; }
        while IFS= read -r member; do
                member=${member%/}
                sa_backup_member_allowed "$member" || { sa_err "Archive contains an unexpected path: $member"; return 1; }
        done < "$work/members"
        # Only directories and regular files are accepted. Links, devices,
        # FIFOs, sparse files and special tar metadata entries are rejected.
        tar -tvzf "$archive" > "$work/verbose" 2>/dev/null || { sa_err 'Cannot inspect archive member types'; return 1; }
        awk -v max_bytes=16777216 '
          {
            kind=substr($1,1,1); path=$NF
            sub(/\/$/, "", path)
            if (kind == "d") {
              if (path != "stealth-suite" && path != "stealth-suite/config" && path != "stealth-suite/data" && path != "stealth-suite/data/cache") bad=1
              next
            }
            if (kind != "-") { bad=1; next }
            if (path != "stealth-suite/manifest" && path != "stealth-suite/checksums.sha256" && path != "stealth-suite/config/stealth-adblock" && path != "stealth-suite/data/local.allow" && path != "stealth-suite/data/local.block" && path != "stealth-suite/data/temporary.allow" && path !~ /^stealth-suite\/data\/cache\/[A-Za-z0-9_-]+[.]rules$/) bad=1
            size=$3
            if (size !~ /^[0-9]+$/) { bad=1; next }
            total += size
          }
          END { if (bad || total > max_bytes) exit 1 }
        ' "$work/verbose" || { sa_err 'Archive contains an unexpected path/type, a non-regular object, or exceeds the 16 MiB uncompressed limit'; return 1; }
        for required in \
                stealth-suite/manifest \
                stealth-suite/checksums.sha256 \
                stealth-suite/config/stealth-adblock \
                stealth-suite/data/local.allow \
                stealth-suite/data/local.block \
                stealth-suite/data/temporary.allow; do
                grep -Fqx "$required" "$work/members" || { sa_err "Backup is incomplete; missing $required"; return 1; }
        done
}

sa_backup_checksum_check_file() {
        root="$1"; rel="$2"
        expected=$(awk -v name="stealth-suite/$rel" '$2 == name { print tolower($1) }' "$root/checksums.sha256")
        [ "${#expected}" -eq 64 ] || { sa_err "Backup checksum is missing or duplicated for $rel"; return 1; }
        actual=$(sa_hash_file "$root/$rel") || { sa_err 'SHA-256 support is required to restore backups'; return 1; }
        [ "$actual" = "$expected" ] || { sa_err "Backup checksum verification failed for $rel"; return 1; }
}

sa_backup_verify_checksums() {
        root="$1"
        checks="$root/checksums.sha256"
        [ -f "$checks" ] && [ ! -L "$checks" ] || { sa_err 'Backup checksum manifest is missing or invalid'; return 1; }
        awk -F '  ' '
          NF != 2 || length($1) != 64 || $1 ~ /[^0-9A-Fa-f]/ || $2 == "" { bad=1; next }
          $2 != "stealth-suite/manifest" && $2 != "stealth-suite/config/stealth-adblock" && $2 != "stealth-suite/data/local.allow" && $2 != "stealth-suite/data/local.block" && $2 != "stealth-suite/data/temporary.allow" && $2 !~ /^stealth-suite\/data\/cache\/[A-Za-z0-9_-]+[.]rules$/ { bad=1; next }
          seen[$2]++ { bad=1 }
          END { if (bad) exit 1; print NR }
        ' "$checks" > "$SA_RUNTIME_DIR/restore-checksum-count.$$" || { sa_err 'Backup checksum manifest contains malformed, duplicate or unexpected paths'; return 1; }
        expected_count=5
        for file in "$root"/data/cache/*.rules; do
                [ -f "$file" ] || continue
                expected_count=$((expected_count + 1))
        done
        listed_count=$(cat "$SA_RUNTIME_DIR/restore-checksum-count.$$" 2>/dev/null)
        [ "$listed_count" = "$expected_count" ] || { sa_err 'Backup checksum manifest does not cover every expected file'; return 1; }
        for rel in manifest config/stealth-adblock data/local.allow data/local.block data/temporary.allow; do
                sa_backup_checksum_check_file "$root" "$rel" || return 1
        done
        for file in "$root"/data/cache/*.rules; do
                [ -f "$file" ] || continue
                rel=${file#"$root/"}
                sa_backup_checksum_check_file "$root" "$rel" || return 1
        done
}

sa_backup_validate_domain_file() {
        file="$1"; kind="$2"; work="$3"
        awk -v kind="$kind" '
          /^[[:space:]]*$/ { next }
          {
            if (kind == "temporary") {
              if (NF != 2 || $2 !~ /^[0-9]+$/ || $2 == 0) bad=1
              domain=$1
            } else {
              if (NF != 1) bad=1
              domain=$1
            }
            if (length(domain) < 3 || length(domain) > 253 || domain !~ /^[A-Za-z0-9.-]+$/ || domain !~ /\./ || domain ~ /\.\./ || domain ~ /^\./ || domain ~ /\.$/ || domain ~ /^[0-9.]+$/) bad=1
            n=split(domain, labels, ".")
            for (i=1; i<=n; i++) if (length(labels[i]) < 1 || length(labels[i]) > 63 || labels[i] !~ /^[A-Za-z0-9]/ || labels[i] !~ /[A-Za-z0-9]$/ || labels[i] !~ /^[A-Za-z0-9-]+$/) bad=1
          }
          END { if (bad) exit 1 }
        ' "$file" || { sa_err "Backup contains invalid $kind rules"; return 1; }
}

sa_backup_validate_cache() {
        file="$1"
        awk '
          NF != 2 || $1 !~ /^[AB]$/ || length($2) < 3 || length($2) > 253 || $2 !~ /^[a-z0-9.-]+$/ || $2 !~ /\./ || $2 ~ /\.\./ || $2 ~ /^\./ || $2 ~ /\.$/ || $2 ~ /^[0-9.]+$/ { bad=1 }
          { n=split($2, labels, "."); for (i=1; i<=n; i++) if (length(labels[i]) < 1 || length(labels[i]) > 63 || labels[i] !~ /^[a-z0-9]/ || labels[i] !~ /[a-z0-9]$/ || labels[i] !~ /^[a-z0-9-]+$/) bad=1 }
          END { if (bad) exit 1 }
        ' "$file" || { sa_err "Backup contains malformed normalized feed cache: ${file##*/}"; return 1; }
}

sa_backup_validate_config_uint() {
        config_dir="$1"; key="$2"; minimum="$3"; maximum="$4"; optional="${5:-0}"
        value=$(uci -q -c "$config_dir" get "stealth-adblock.main.$key" 2>/dev/null)
        if [ -z "$value" ] && [ "$optional" = 1 ]; then return 0; fi
        sa_uint "$value" && [ "$value" -ge "$minimum" ] && [ "$value" -le "$maximum" ] || {
                sa_err "Backup has an invalid core setting: $key"; return 1;
        }
}

sa_backup_validate_source() {
        config_dir="$1"; section="$2"
        sa_valid_id "$section" || { sa_err "Backup contains an invalid source identifier: $section"; return 1; }
        enabled=$(uci -q -c "$config_dir" get "stealth-adblock.$section.enabled" 2>/dev/null)
        case "$enabled" in 0|1) :;; *) sa_err "Backup source $section has an invalid enabled flag"; return 1;; esac
        action=$(uci -q -c "$config_dir" get "stealth-adblock.$section.action" 2>/dev/null); [ -n "$action" ] || action=block
        case "$action" in block|allow) :;; *) sa_err "Backup source $section has an invalid action"; return 1;; esac
        category=$(uci -q -c "$config_dir" get "stealth-adblock.$section.category" 2>/dev/null); [ -n "$category" ] || category=ads
        case "$category" in ads|tracking|analytics|malware|phishing|threat-intelligence|fraud|telemetry|cryptomining|custom) :;; *) sa_err "Backup source $section has an invalid category"; return 1;; esac
        name=$(uci -q -c "$config_dir" get "stealth-adblock.$section.name" 2>/dev/null)
        [ "${#name}" -le 128 ] || { sa_err "Backup source $section has an excessively long name"; return 1; }
        url=$(uci -q -c "$config_dir" get "stealth-adblock.$section.url" 2>/dev/null)
        if [ "$enabled" = 1 ] || [ -n "$url" ]; then
                case "$url" in http://*|https://*) :;; *) sa_err "Backup source $section must use an HTTP(S) URL"; return 1;; esac
                case "$url" in *[[:space:]]*) sa_err "Backup source $section URL contains whitespace"; return 1;; esac
                [ "${#url}" -le 2048 ] || { sa_err "Backup source $section URL is too long"; return 1; }
        fi
        digest=$(uci -q -c "$config_dir" get "stealth-adblock.$section.sha256" 2>/dev/null)
        if [ -n "$digest" ]; then
                case "$digest" in *[!0-9A-Fa-f]*) sa_err "Backup source $section has an invalid SHA-256 digest"; return 1;; esac
                [ "${#digest}" -eq 64 ] || { sa_err "Backup source $section has an invalid SHA-256 digest length"; return 1; }
        fi
        timeout=$(uci -q -c "$config_dir" get "stealth-adblock.$section.timeout" 2>/dev/null)
        [ -z "$timeout" ] || { sa_uint "$timeout" && [ "$timeout" -ge 1 ] && [ "$timeout" -le 1800 ]; } || { sa_err "Backup source $section has an invalid timeout"; return 1; }
        retries=$(uci -q -c "$config_dir" get "stealth-adblock.$section.retries" 2>/dev/null)
        [ -z "$retries" ] || { sa_uint "$retries" && [ "$retries" -le 5 ]; } || { sa_err "Backup source $section has an invalid retry count"; return 1; }
        return 0
}

sa_backup_validate_config() {
        config_dir="$1"
        show_file="$SA_RUNTIME_DIR/restore-config-show.$$"
        uci -q -c "$config_dir" show stealth-adblock > "$show_file" 2>/dev/null || { sa_err 'Backup UCI configuration cannot be parsed'; return 1; }
        grep -Fqx 'stealth-adblock.main=core' "$show_file" || { sa_err 'Backup has no main core section'; return 1; }
        section_lines="$SA_RUNTIME_DIR/restore-config-sections.$$"
        awk -F= '$1 ~ /^stealth-adblock\.[A-Za-z0-9_-]+$/ { print $1 "=" $2 }' "$show_file" > "$section_lines" || return 1
        core_count=$(grep -Ec '^stealth-adblock\.main=core$' "$section_lines" || :)
        [ "$core_count" -eq 1 ] || { sa_err 'Backup must contain exactly one main core section'; return 1; }
        source_count=$(grep -Ec '^stealth-adblock\.[A-Za-z0-9_-]+=source$' "$section_lines" || :)
        [ "$source_count" -le 256 ] || { sa_err 'Backup contains too many feed sources'; return 1; }
        if grep -Ev '^stealth-adblock\.main=core$|^stealth-adblock\.[A-Za-z0-9_-]+=source$' "$section_lines" >/dev/null 2>&1; then
                sa_err 'Backup contains an unsupported UCI section type'; return 1
        fi
        enabled=$(uci -q -c "$config_dir" get stealth-adblock.main.enabled 2>/dev/null)
        case "$enabled" in 0|1) :;; *) sa_err 'Backup has an invalid protection enabled value'; return 1;; esac
        paused=$(uci -q -c "$config_dir" get stealth-adblock.main.paused 2>/dev/null)
        [ -z "$paused" ] || case "$paused" in 0|1) :;; *) sa_err 'Backup has an invalid pause state'; return 1;; esac
        resolver=$(uci -q -c "$config_dir" get stealth-adblock.main.resolver 2>/dev/null)
        case "$resolver" in ''|auto|dnsmasq|unbound|smartdns) :;; *) sa_err 'Backup selects an unsupported resolver'; return 1;; esac
        for setting in refresh_on_boot require_wan block_ipv6 statistics_enabled; do
                value=$(uci -q -c "$config_dir" get "stealth-adblock.main.$setting" 2>/dev/null)
                [ -z "$value" ] || case "$value" in 0|1) :;; *) sa_err "Backup has an invalid core setting: $setting"; return 1;; esac
        done
        sa_backup_validate_config_uint "$config_dir" boot_delay 0 600 1 || return 1
        sa_backup_validate_config_uint "$config_dir" refresh_interval 60 2592000 1 || return 1
        sa_backup_validate_config_uint "$config_dir" timeout 1 1800 1 || return 1
        sa_backup_validate_config_uint "$config_dir" retries 0 5 1 || return 1
        sa_backup_validate_config_uint "$config_dir" max_source_bytes 1024 104857600 1 || return 1
        sa_backup_validate_config_uint "$config_dir" max_total_bytes 1024 134217728 1 || return 1
        sa_backup_validate_config_uint "$config_dir" max_entries 1 5000000 1 || return 1
        sa_backup_validate_config_uint "$config_dir" min_valid_entries 0 5000000 1 || return 1
        sa_backup_validate_config_uint "$config_dir" statistics_interval_minutes 60 1440 1 || return 1
        sa_backup_validate_config_uint "$config_dir" statistics_retention_days 1 3650 1 || return 1
        sa_backup_validate_config_uint "$config_dir" history_retention_days 1 3650 1 || return 1
        sa_backup_validate_config_uint "$config_dir" max_sources 1 256 1 || return 1
        # Validate all section IDs/types and every source, including disabled
        # ones, before any persistent file is changed.
        while IFS= read -r line; do
                case "$line" in
                        stealth-adblock.main=core) :;;
                        stealth-adblock.*=source)
                                section=${line#stealth-adblock.}; section=${section%=source}
                                sa_backup_validate_source "$config_dir" "$section" || return 1
                                ;;
                esac
        done < "$section_lines"
        return 0
}

sa_cmd_backup_validate() {
        archive="$1"
        case "$archive" in '' ) sa_err 'Backup validation requires an archive path'; return 2;; /*) :;; *) archive="$(pwd)/$archive";; esac
        [ ! -L "$SA_RUNTIME_DIR" ] || { sa_err 'Runtime directory is a symlink; refusing validation'; return 1; }
        work="$SA_RUNTIME_DIR/validate.$"
        new="$work/new"
        rm -rf "$work"
        mkdir -p "$work" "$new" || return 1
        chmod 700 "$work" "$new" 2>/dev/null || :
        trap 'rm -rf "$work"' 0 HUP INT TERM
        sa_backup_archive_validate "$archive" "$work" || return 1
        ( umask 077; tar -xzf "$archive" -C "$new" ) || { sa_err 'Could not stage DNS backup for validation'; return 1; }
        root="$new/stealth-suite"
        [ -f "$root/manifest" ] && [ ! -L "$root/manifest" ] || { sa_err 'Backup manifest is missing or invalid'; return 1; }
        grep -Fxq 'format=1' "$root/manifest" || { sa_err 'Unsupported backup format version'; return 1; }
        grep -Eq '^created_epoch=[0-9]+
        old="$1"
        # Restore the previous persistent data set without touching any
        # unrelated files or the currently active resolver fragment.
        for name in local.allow local.block temporary.allow; do
                [ -f "$old/data/$name" ] || continue
                sa_atomic_replace "$old/data/$name" "$SA_DATA_DIR/$name" 600 || sa_err "Could not roll back $name"
        done
        for file in "$SA_CACHE_DIR"/*.rules; do
                [ -f "$file" ] || continue
                rm -f "$file"
        done
        for file in "$old/data/cache"/*.rules; do
                [ -f "$file" ] || continue
                sa_atomic_replace "$file" "$SA_CACHE_DIR/${file##*/}" 600 || sa_err "Could not roll back cache ${file##*/}"
        done
        if [ -f "$old/config/stealth-adblock" ]; then
                sa_atomic_replace "$old/config/stealth-adblock" "$SA_UCI_CONFIG" 600 || sa_err 'Could not roll back UCI configuration'
        else
                rm -f "$SA_UCI_CONFIG" || sa_err 'Could not remove newly created UCI config during rollback'
        fi
        uci -q revert stealth-adblock >/dev/null 2>&1 || :
        sa_schedule_update >/dev/null 2>&1 || sa_err 'Could not restore the previous refresh schedule'
}

sa_cmd_backup_restore() {
        archive="$1"
        case "$archive" in /*) :;; *) archive="$(pwd)/$archive";; esac
        work="$SA_RUNTIME_DIR/restore.$$"
        old="$work/old"
        new="$work/new"
        [ -n "$archive" ] || { sa_err 'Restore archive path is required'; return 2; }
        [ ! -L "$SA_RUNTIME_DIR" ] || { sa_err 'Runtime directory is a symlink; refusing restore'; return 1; }
        sa_refresh_lock_acquire || return 1
        trap 'sa_refresh_lock_release; rm -rf "$work"' 0
        trap 'exit 1' HUP INT TERM
        rm -rf "$work"
        mkdir -p "$work" "$old/config" "$old/data/cache" "$new" || return 1
        sa_backup_archive_validate "$archive" "$work" || return 1
        ( umask 077; tar -xzf "$archive" -C "$new" ) || { sa_err 'Could not stage backup archive'; return 1; }
        root="$new/stealth-suite"
        [ -f "$root/manifest" ] && [ ! -L "$root/manifest" ] || { sa_err 'Backup manifest is missing or invalid'; return 1; }
        grep -Fxq 'format=1' "$root/manifest" || { sa_err 'Unsupported backup format version'; return 1; }
        grep -Eq '^created_epoch=[0-9]+$' "$root/manifest" || { sa_err 'Backup manifest has an invalid creation timestamp'; return 1; }
        sa_backup_verify_checksums "$root" || return 1
        sa_backup_validate_config "$root/config" || return 1
        for name in local.allow local.block temporary.allow; do
                sa_backup_validate_domain_file "$root/data/$name" "$(case "$name" in local.allow) printf allow;; local.block) printf block;; *) printf temporary;; esac)" "$work" || return 1
        done
        cache_bytes=0
        [ ! -L "$SA_DATA_DIR" ] && [ ! -L "$SA_CACHE_DIR" ] || { sa_err 'Persistent data/cache directory is a symlink; refusing restore'; return 1; }
        mkdir -p "$root/data/cache" "$SA_CACHE_DIR" || return 1
        for file in "$root"/data/cache/*.rules; do
                [ -f "$file" ] || continue
                [ ! -L "$file" ] || { sa_err 'Backup contains a symlinked feed cache'; return 1; }
                base=${file##*/}; id=${base%.rules}; sa_valid_id "$id" || { sa_err 'Backup contains an invalid feed cache name'; return 1; }
                sa_backup_validate_cache "$file" || return 1
                size=$(sa_file_bytes "$file") || return 1
                cache_bytes=$((cache_bytes + size))
                [ "$cache_bytes" -le 8388608 ] || { sa_err 'Backup feed cache exceeds 8 MiB restore safety limit'; return 1; }
        done
        # Preserve run-control state so restore cannot unexpectedly switch or
        # enable/disable the live resolver. Other settings, feed definitions,
        # cache and local rules are restored; the administrator can Apply later.
        current_enabled=$(uci -q get stealth-adblock.main.enabled 2>/dev/null); case "$current_enabled" in 0|1) :;; *) current_enabled=0;; esac
        current_paused=$(uci -q get stealth-adblock.main.paused 2>/dev/null); case "$current_paused" in 0|1) :;; *) current_paused=0;; esac
        current_resolver=$(uci -q get stealth-adblock.main.resolver 2>/dev/null); case "$current_resolver" in auto|dnsmasq|unbound|smartdns) :;; *) current_resolver=auto;; esac
        for key in enabled paused resolver; do
                case "$key" in enabled) val=$current_enabled;; paused) val=$current_paused;; resolver) val=$current_resolver;; esac
                uci -q -c "$root/config" set "stealth-adblock.main.$key=$val" || { sa_err "Could not preserve current runtime option $key in restored config"; return 1; }
        done
        uci -q -c "$root/config" commit stealth-adblock || { sa_err 'Could not finalize restored UCI configuration'; return 1; }
        # Snapshot the current files and caches first. No existing backup or
        # unrelated /etc file is removed by this transaction.
        [ ! -L "$SA_UCI_CONFIG" ] || { sa_err 'Live UCI config is a symlink; refusing restore'; return 1; }
        [ -f "$SA_UCI_CONFIG" ] && cp "$SA_UCI_CONFIG" "$old/config/stealth-adblock" || { [ ! -e "$SA_UCI_CONFIG" ] || return 1; }
        for name in local.allow local.block temporary.allow; do
                [ ! -L "$SA_DATA_DIR/$name" ] || { sa_err "Live $name is a symlink; refusing restore"; return 1; }
                [ -f "$SA_DATA_DIR/$name" ] || { sa_err "Live $name is missing or not a regular file"; return 1; }
                cp "$SA_DATA_DIR/$name" "$old/data/$name" || return 1
        done
        for file in "$SA_CACHE_DIR"/*.rules; do
                [ -e "$file" ] || continue
                [ ! -L "$file" ] && [ -f "$file" ] || { sa_err 'Live cache contains a non-regular object; refusing restore'; return 1; }
                cp "$file" "$old/data/cache/${file##*/}" || return 1
        done
        # Install each file through a same-directory temporary file, and roll
        # all persistent files back if any replacement fails.
        if ! sa_atomic_replace "$root/config/stealth-adblock" "$SA_UCI_CONFIG" 600; then
                sa_err 'Could not install restored UCI configuration'; return 1
        fi
        for name in local.allow local.block temporary.allow; do
                if ! sa_atomic_replace "$root/data/$name" "$SA_DATA_DIR/$name" 600; then
                        sa_backup_restore_rollback "$old"; sa_err 'Restore failed while installing local rules; previous files restored'; return 1
                fi
        done
        for file in "$SA_CACHE_DIR"/*.rules; do
                [ -e "$file" ] || continue
                rm -f "$file" || { sa_backup_restore_rollback "$old"; sa_err 'Could not replace existing cache set; previous files restored'; return 1; }
        done
        for file in "$root"/data/cache/*.rules; do
                [ -f "$file" ] || continue
                if ! sa_atomic_replace "$file" "$SA_CACHE_DIR/${file##*/}" 600; then
                        sa_backup_restore_rollback "$old"; sa_err 'Restore failed while installing feed caches; previous files restored'; return 1
                fi
        done
        uci -q revert stealth-adblock >/dev/null 2>&1 || :
        sa_schedule_update >/dev/null 2>&1 || sa_log 'Backup restored, but the managed cron schedule could not be refreshed; review the scheduler'
        sa_info 'Backup restored. Current enabled/paused/resolver state and the active DNS fragment were left unchanged.'
        sa_info 'Review the restored feed sources and local rules, then use Apply to activate the restored policy. Use Disable separately to turn protection off.'
}
 "$root/manifest" || { sa_err 'Backup manifest has an invalid creation timestamp'; return 1; }
        sa_backup_verify_checksums "$root" || return 1
        sa_backup_validate_config "$root/config" || return 1
        for name in local.allow local.block temporary.allow; do
                sa_backup_validate_domain_file "$root/data/$name" "$(case "$name" in local.allow) printf allow;; local.block) printf block;; *) printf temporary;; esac)" "$work" || return 1
        done
        cache_bytes=0
        [ -d "$root/data/cache" ] && [ ! -L "$root/data/cache" ] || { sa_err 'Backup cache directory is missing or unsafe'; return 1; }
        for file in "$root"/data/cache/*.rules; do
                [ -f "$file" ] || continue
                [ ! -L "$file" ] || { sa_err 'Backup contains a symlinked feed cache'; return 1; }
                base=${file##*/}; id=${base%.rules}; sa_valid_id "$id" || { sa_err 'Backup contains an invalid feed cache name'; return 1; }
                sa_backup_validate_cache "$file" || return 1
                size=$(sa_file_bytes "$file") || return 1
                cache_bytes=$((cache_bytes + size))
                [ "$cache_bytes" -le 8388608 ] || { sa_err 'Backup feed cache exceeds 8 MiB restore safety limit'; return 1; }
        done
        sa_info 'DNS backup validated. No live configuration, local rules, cache or resolver state was changed.'
        rm -rf "$work"
        trap - 0 HUP INT TERM
}
sa_backup_restore_rollback() {
        old="$1"
        # Restore the previous persistent data set without touching any
        # unrelated files or the currently active resolver fragment.
        for name in local.allow local.block temporary.allow; do
                [ -f "$old/data/$name" ] || continue
                sa_atomic_replace "$old/data/$name" "$SA_DATA_DIR/$name" 600 || sa_err "Could not roll back $name"
        done
        for file in "$SA_CACHE_DIR"/*.rules; do
                [ -f "$file" ] || continue
                rm -f "$file"
        done
        for file in "$old/data/cache"/*.rules; do
                [ -f "$file" ] || continue
                sa_atomic_replace "$file" "$SA_CACHE_DIR/${file##*/}" 600 || sa_err "Could not roll back cache ${file##*/}"
        done
        if [ -f "$old/config/stealth-adblock" ]; then
                sa_atomic_replace "$old/config/stealth-adblock" "$SA_UCI_CONFIG" 600 || sa_err 'Could not roll back UCI configuration'
        else
                rm -f "$SA_UCI_CONFIG" || sa_err 'Could not remove newly created UCI config during rollback'
        fi
        uci -q revert stealth-adblock >/dev/null 2>&1 || :
        sa_schedule_update >/dev/null 2>&1 || sa_err 'Could not restore the previous refresh schedule'
}

sa_cmd_backup_restore() {
        archive="$1"
        case "$archive" in /*) :;; *) archive="$(pwd)/$archive";; esac
        work="$SA_RUNTIME_DIR/restore.$$"
        old="$work/old"
        new="$work/new"
        [ -n "$archive" ] || { sa_err 'Restore archive path is required'; return 2; }
        [ ! -L "$SA_RUNTIME_DIR" ] || { sa_err 'Runtime directory is a symlink; refusing restore'; return 1; }
        sa_refresh_lock_acquire || return 1
        trap 'sa_refresh_lock_release; rm -rf "$work"' 0
        trap 'exit 1' HUP INT TERM
        rm -rf "$work"
        mkdir -p "$work" "$old/config" "$old/data/cache" "$new" || return 1
        sa_backup_archive_validate "$archive" "$work" || return 1
        ( umask 077; tar -xzf "$archive" -C "$new" ) || { sa_err 'Could not stage backup archive'; return 1; }
        root="$new/stealth-suite"
        [ -f "$root/manifest" ] && [ ! -L "$root/manifest" ] || { sa_err 'Backup manifest is missing or invalid'; return 1; }
        grep -Fxq 'format=1' "$root/manifest" || { sa_err 'Unsupported backup format version'; return 1; }
        grep -Eq '^created_epoch=[0-9]+$' "$root/manifest" || { sa_err 'Backup manifest has an invalid creation timestamp'; return 1; }
        sa_backup_verify_checksums "$root" || return 1
        sa_backup_validate_config "$root/config" || return 1
        for name in local.allow local.block temporary.allow; do
                sa_backup_validate_domain_file "$root/data/$name" "$(case "$name" in local.allow) printf allow;; local.block) printf block;; *) printf temporary;; esac)" "$work" || return 1
        done
        cache_bytes=0
        [ ! -L "$SA_DATA_DIR" ] && [ ! -L "$SA_CACHE_DIR" ] || { sa_err 'Persistent data/cache directory is a symlink; refusing restore'; return 1; }
        mkdir -p "$root/data/cache" "$SA_CACHE_DIR" || return 1
        for file in "$root"/data/cache/*.rules; do
                [ -f "$file" ] || continue
                [ ! -L "$file" ] || { sa_err 'Backup contains a symlinked feed cache'; return 1; }
                base=${file##*/}; id=${base%.rules}; sa_valid_id "$id" || { sa_err 'Backup contains an invalid feed cache name'; return 1; }
                sa_backup_validate_cache "$file" || return 1
                size=$(sa_file_bytes "$file") || return 1
                cache_bytes=$((cache_bytes + size))
                [ "$cache_bytes" -le 8388608 ] || { sa_err 'Backup feed cache exceeds 8 MiB restore safety limit'; return 1; }
        done
        # Preserve run-control state so restore cannot unexpectedly switch or
        # enable/disable the live resolver. Other settings, feed definitions,
        # cache and local rules are restored; the administrator can Apply later.
        current_enabled=$(uci -q get stealth-adblock.main.enabled 2>/dev/null); case "$current_enabled" in 0|1) :;; *) current_enabled=0;; esac
        current_paused=$(uci -q get stealth-adblock.main.paused 2>/dev/null); case "$current_paused" in 0|1) :;; *) current_paused=0;; esac
        current_resolver=$(uci -q get stealth-adblock.main.resolver 2>/dev/null); case "$current_resolver" in auto|dnsmasq|unbound|smartdns) :;; *) current_resolver=auto;; esac
        for key in enabled paused resolver; do
                case "$key" in enabled) val=$current_enabled;; paused) val=$current_paused;; resolver) val=$current_resolver;; esac
                uci -q -c "$root/config" set "stealth-adblock.main.$key=$val" || { sa_err "Could not preserve current runtime option $key in restored config"; return 1; }
        done
        uci -q -c "$root/config" commit stealth-adblock || { sa_err 'Could not finalize restored UCI configuration'; return 1; }
        # Snapshot the current files and caches first. No existing backup or
        # unrelated /etc file is removed by this transaction.
        [ ! -L "$SA_UCI_CONFIG" ] || { sa_err 'Live UCI config is a symlink; refusing restore'; return 1; }
        [ -f "$SA_UCI_CONFIG" ] && cp "$SA_UCI_CONFIG" "$old/config/stealth-adblock" || { [ ! -e "$SA_UCI_CONFIG" ] || return 1; }
        for name in local.allow local.block temporary.allow; do
                [ ! -L "$SA_DATA_DIR/$name" ] || { sa_err "Live $name is a symlink; refusing restore"; return 1; }
                [ -f "$SA_DATA_DIR/$name" ] || { sa_err "Live $name is missing or not a regular file"; return 1; }
                cp "$SA_DATA_DIR/$name" "$old/data/$name" || return 1
        done
        for file in "$SA_CACHE_DIR"/*.rules; do
                [ -e "$file" ] || continue
                [ ! -L "$file" ] && [ -f "$file" ] || { sa_err 'Live cache contains a non-regular object; refusing restore'; return 1; }
                cp "$file" "$old/data/cache/${file##*/}" || return 1
        done
        # Install each file through a same-directory temporary file, and roll
        # all persistent files back if any replacement fails.
        if ! sa_atomic_replace "$root/config/stealth-adblock" "$SA_UCI_CONFIG" 600; then
                sa_err 'Could not install restored UCI configuration'; return 1
        fi
        for name in local.allow local.block temporary.allow; do
                if ! sa_atomic_replace "$root/data/$name" "$SA_DATA_DIR/$name" 600; then
                        sa_backup_restore_rollback "$old"; sa_err 'Restore failed while installing local rules; previous files restored'; return 1
                fi
        done
        for file in "$SA_CACHE_DIR"/*.rules; do
                [ -e "$file" ] || continue
                rm -f "$file" || { sa_backup_restore_rollback "$old"; sa_err 'Could not replace existing cache set; previous files restored'; return 1; }
        done
        for file in "$root"/data/cache/*.rules; do
                [ -f "$file" ] || continue
                if ! sa_atomic_replace "$file" "$SA_CACHE_DIR/${file##*/}" 600; then
                        sa_backup_restore_rollback "$old"; sa_err 'Restore failed while installing feed caches; previous files restored'; return 1
                fi
        done
        uci -q revert stealth-adblock >/dev/null 2>&1 || :
        sa_schedule_update >/dev/null 2>&1 || sa_log 'Backup restored, but the managed cron schedule could not be refreshed; review the scheduler'
        sa_info 'Backup restored. Current enabled/paused/resolver state and the active DNS fragment were left unchanged.'
        sa_info 'Review the restored feed sources and local rules, then use Apply to activate the restored policy. Use Disable separately to turn protection off.'
}
