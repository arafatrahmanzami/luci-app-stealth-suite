#!/bin/sh
# Core configuration export/import. This archive is intentionally separate
# from the DNS engine's backup: it owns only /etc/config/stealth-suite.
# Import validates the complete archive, creates a pre-restore checkpoint,
# and disables activation flags before atomically replacing that one UCI file.

SS_BACKUP_DIR=${STEALTH_SUITE_BACKUP_DIR:-/tmp/stealth-suite-core-backups}
SS_BACKUP_UPLOAD_DIR=${STEALTH_SUITE_BACKUP_UPLOAD_DIR:-/tmp/stealth-suite-core-restore}
SS_BACKUP_WORK_DIR=${STEALTH_SUITE_BACKUP_WORK_DIR:-/tmp/stealth-suite-core}
SS_BACKUP_MAX_BYTES=${STEALTH_SUITE_BACKUP_MAX_BYTES:-16777216}

ss_backup_err() { printf 'ERROR: %s\n' "$*" >&2; }
ss_backup_info() { printf '%s\n' "$*"; }
ss_backup_uint() { case "$1" in ''|*[!0-9]*) return 1;; esac; [ "$1" -ge 0 ] 2>/dev/null; }
ss_backup_safe_name() {
        case "$1" in ''|.*|*[!A-Za-z0-9_.-]*) return 1;; esac
        [ "${#1}" -le 96 ] && [ "$1" != . ] && [ "$1" != .. ]
}
ss_backup_bytes() {
        if [ -f "$1" ]; then wc -c < "$1" | tr -d ' '; else return 1; fi
}
ss_backup_hash() {
        if command -v sha256sum >/dev/null 2>&1; then
                sha256sum "$1" 2>/dev/null | awk 'NR==1 { print tolower($1) }'
        elif command -v busybox >/dev/null 2>&1; then
                busybox sha256sum "$1" 2>/dev/null | awk 'NR==1 { print tolower($1) }'
        else
                return 1
        fi
}
ss_backup_file_replace() {
        source_file=$1 destination=$2 mode=${3:-600}
        destination_dir=${destination%/*}
        [ "$destination_dir" != "$destination" ] || destination_dir=.
        [ ! -L "$destination_dir" ] || return 1
        [ ! -L "$destination" ] || return 1
        mkdir -p "$destination_dir" || return 1
        temporary="$destination_dir/.${destination##*/}.restore.$$"
        rm -f "$temporary"
        cp "$source_file" "$temporary" || { rm -f "$temporary"; return 1; }
        chmod "$mode" "$temporary" || { rm -f "$temporary"; return 1; }
        mv -f "$temporary" "$destination" || { rm -f "$temporary"; return 1; }
}

ss_backup_manifest_write() {
        manifest=$1
        epoch=$(date +%s 2>/dev/null)
        ss_backup_uint "$epoch" || return 1
        {
                printf 'format=1\n'
                printf 'created_epoch=%s\n' "$epoch"
                printf 'suite_version=0.3.0\n'
                printf 'scope=core-uci-only\n'
        } > "$manifest" || return 1
        chmod 600 "$manifest" 2>/dev/null || :
}

ss_backup_checksum_write() {
        root=$1
        : > "$root/checksums.sha256" || return 1
        for rel in manifest config/stealth-suite; do
                hash=$(ss_backup_hash "$root/$rel") || { ss_backup_err 'SHA-256 support is required for core backups'; return 1; }
                [ "${#hash}" -eq 64 ] || return 1
                printf '%s  stealth-suite-core/%s\n' "$hash" "$rel" >> "$root/checksums.sha256" || return 1
        done
        chmod 600 "$root/checksums.sha256" 2>/dev/null || :
}

ss_cmd_backup_create() {
        name=${1:-}
        checkpoint_mode=${2:-validated}
        config=${STEALTH_SUITE_CONFIG:-/etc/config/stealth-suite}
        case "$SS_BACKUP_MAX_BYTES" in ''|*[!0-9]*) SS_BACKUP_MAX_BYTES=16777216;; esac
        [ "$SS_BACKUP_MAX_BYTES" -ge 1024 ] 2>/dev/null || SS_BACKUP_MAX_BYTES=16777216
        [ "$SS_BACKUP_MAX_BYTES" -le 67108864 ] 2>/dev/null || SS_BACKUP_MAX_BYTES=16777216
        [ ! -L "$SS_BACKUP_DIR" ] || { ss_backup_err 'Core backup directory is a symlink'; return 1; }
        [ ! -L "$SS_BACKUP_WORK_DIR" ] || { ss_backup_err 'Core backup work directory is a symlink'; return 1; }
        [ ! -L "$config" ] && [ -f "$config" ] || { ss_backup_err 'Stealth Suite core UCI configuration is missing or not a regular file'; return 1; }
        mkdir -p "$SS_BACKUP_DIR" "$SS_BACKUP_WORK_DIR" || return 1
        chmod 700 "$SS_BACKUP_DIR" "$SS_BACKUP_WORK_DIR" 2>/dev/null || :
        if [ -z "$name" ]; then
                stamp=$(date -u +%Y%m%dT%H%M%SZ 2>/dev/null)
                case "$stamp" in ''|*[!0-9TZ]*) stamp=$(date +%s 2>/dev/null);; esac
                name="stealth-suite-core-$stamp.tar.gz"
        fi
        ss_backup_safe_name "$name" || { ss_backup_err 'Backup name contains unsupported characters'; return 2; }
        case "$name" in stealth-suite-core-*.tar.gz) :;; *) ss_backup_err 'Core backup name must start with stealth-suite-core- and end in .tar.gz'; return 2;; esac
        destination="$SS_BACKUP_DIR/$name"
        [ ! -e "$destination" ] && [ ! -L "$destination" ] || { ss_backup_err 'Core backup already exists; choose another name'; return 1; }
        stage="$SS_BACKUP_WORK_DIR/create.$$"
        archive="$SS_BACKUP_DIR/.$name.new.$$"
        rm -rf "$stage"
        mkdir -p "$stage/stealth-suite-core/config" "$stage/validation" || return 1
        trap 'rm -rf "$stage"; rm -f "$archive"' 0 HUP INT TERM
        cp "$config" "$stage/stealth-suite-core/config/stealth-suite" || return 1
        if [ "$checkpoint_mode" != raw ]; then
                ss_backup_validate_config "$stage/stealth-suite-core/config" "$stage/validation" || { ss_backup_err 'Live core configuration failed validation; backup was not created'; return 1; }
        fi
        chmod 600 "$stage/stealth-suite-core/config/stealth-suite" || return 1
        ss_backup_manifest_write "$stage/stealth-suite-core/manifest" || return 1
        ss_backup_checksum_write "$stage/stealth-suite-core" || return 1
        uncompressed=$(du -k "$stage/stealth-suite-core" 2>/dev/null | awk 'NR==1 {print $1 * 1024}')
        ss_backup_uint "$uncompressed" || return 1
        [ "$uncompressed" -le "$SS_BACKUP_MAX_BYTES" ] || { ss_backup_err 'Core backup exceeds the configured uncompressed size limit'; return 1; }
        ( umask 077; tar -czf "$archive" -C "$stage" stealth-suite-core ) || { ss_backup_err 'Could not create core backup archive'; return 1; }
        archive_bytes=$(ss_backup_bytes "$archive") || return 1
        ss_backup_uint "$archive_bytes" || return 1
        [ "$archive_bytes" -le "$SS_BACKUP_MAX_BYTES" ] || { ss_backup_err 'Core backup exceeds the configured compressed size limit'; return 1; }
        chmod 600 "$archive" || return 1
        mv "$archive" "$destination" || return 1
        rm -rf "$stage"
        trap - 0 HUP INT TERM
        ss_backup_info "Core backup created: $destination"
        ss_backup_info 'Scope: /etc/config/stealth-suite only. DNS data and all external package configuration are kept in their separate ownership domains.'
}

ss_backup_member_allowed() {
        case "$1" in
                stealth-suite-core|stealth-suite-core/|stealth-suite-core/config|stealth-suite-core/config/|\
                stealth-suite-core/manifest|stealth-suite-core/checksums.sha256|\
                stealth-suite-core/config/stealth-suite) return 0;;
                *) return 1;;
        esac
}

ss_backup_archive_validate() {
        archive=$1 work=$2
        [ ! -L "$archive" ] && [ -f "$archive" ] || { ss_backup_err 'Restore archive must be a regular non-symlink file'; return 1; }
        bytes=$(ss_backup_bytes "$archive") || return 1
        ss_backup_uint "$bytes" || return 1
        [ "$bytes" -le "$SS_BACKUP_MAX_BYTES" ] || { ss_backup_err 'Core restore archive exceeds the compressed size limit'; return 1; }
        gzip -t "$archive" >/dev/null 2>&1 || { ss_backup_err 'Core restore archive is not a valid gzip stream'; return 1; }
        tar -tzf "$archive" > "$work/members" 2>/dev/null || { ss_backup_err 'Core restore archive is not a readable tar archive'; return 1; }
        awk '
          { p=$0; sub(/\/$/, "", p); if (p == "" || p ~ /^\// || p ~ /(^|\/)\.\.(\/|$)/ || p ~ /\\/ || seen[p]++) bad=1 }
          END { if (bad) exit 1 }
        ' "$work/members" || { ss_backup_err 'Core archive contains unsafe, duplicate or malformed member paths'; return 1; }
        while IFS= read -r member; do
                member=${member%/}
                ss_backup_member_allowed "$member" || { ss_backup_err "Core archive contains an unexpected path: $member"; return 1; }
        done < "$work/members"
        tar -tvzf "$archive" > "$work/verbose" 2>/dev/null || { ss_backup_err 'Cannot inspect core archive member types'; return 1; }
        awk -v limit="$SS_BACKUP_MAX_BYTES" '
          {
            kind=substr($1,1,1); path=$NF; sub(/\/$/, "", path)
            if (kind == "d") { if (path != "stealth-suite-core" && path != "stealth-suite-core/config") bad=1; next }
            if (kind != "-") { bad=1; next }
            if (path != "stealth-suite-core/manifest" && path != "stealth-suite-core/checksums.sha256" && path != "stealth-suite-core/config/stealth-suite") bad=1
            size=$3; if (size !~ /^[0-9]+$/) { bad=1; next }; total += size
          }
          END { if (bad || total > limit) exit 1 }
        ' "$work/verbose" || { ss_backup_err "Core archive has an unexpected member type or exceeds the configured uncompressed limit ($SS_BACKUP_MAX_BYTES bytes)"; return 1; }
        for required in stealth-suite-core/manifest stealth-suite-core/checksums.sha256 stealth-suite-core/config/stealth-suite; do
                grep -Fqx "$required" "$work/members" || { ss_backup_err "Core backup is incomplete; missing $required"; return 1; }
        done
}

ss_backup_verify_checksums() {
        root=$1
        [ -f "$root/checksums.sha256" ] && [ ! -L "$root/checksums.sha256" ] || { ss_backup_err 'Core checksum manifest is missing or invalid'; return 1; }
        awk -F '  ' '
          NF != 2 || length($1) != 64 || $1 ~ /[^0-9a-fA-F]/ { bad=1; next }
          $2 != "stealth-suite-core/manifest" && $2 != "stealth-suite-core/config/stealth-suite" { bad=1; next }
          seen[$2]++ { bad=1 }
          END { if (bad || NR != 2 || seen["stealth-suite-core/manifest"] != 1 || seen["stealth-suite-core/config/stealth-suite"] != 1) exit 1 }
        ' "$root/checksums.sha256" || { ss_backup_err 'Core checksum manifest is malformed or incomplete'; return 1; }
        for rel in manifest config/stealth-suite; do
                expected=$(awk -v name="stealth-suite-core/$rel" '$2 == name { print tolower($1) }' "$root/checksums.sha256")
                actual=$(ss_backup_hash "$root/$rel") || { ss_backup_err 'SHA-256 support is required to restore core backups'; return 1; }
                [ "${#expected}" -eq 64 ] && [ "$expected" = "$actual" ] || { ss_backup_err "Core backup checksum verification failed for $rel"; return 1; }
        done
}

ss_backup_section_type_allowed() {
        case "$1" in
                core|module|tunable|address_list|address_entry|raw_rule|filter_rule|nat_rule|masquerade_rule|\
                mac_group|ttl_rule|mangle_rule|\
                interface_group|interface_group_member|device_label|device_group|presence_anchor|presence_policy|\
                wan_policy|wan_input_policy|wan_icmp_policy|wan_zone_policy|\
                pbr_policy|pbr_route_policy|pbr_rule|\
                mwan4_policy|mwan4_strategy|mwan4_route|mwan4_rule|mwan4_member|\
                sqm_profile|sqm_instance|sqm_queue|traffic_class|qos_policy|\
                route_policy|network_profile|ownership|ownership_ledger|backend_ownership)
                        return 0;;
                *) return 1;;
        esac
}

ss_backup_validate_backend_ownership() {
        config_dir=$1 sections=$2 work=$3
        records="$work/backend-ownership.tsv"
        : > "$records" || return 1
        while IFS= read -r line; do
                case "$line" in stealth-suite.*=backend_ownership)
                        section=${line#stealth-suite.}; section=${section%=backend_ownership}
                        case "$section" in ''|*[!A-Za-z0-9_-]*) ss_backup_err 'Backend ownership record has an invalid section ID'; return 1;; esac
                        [ "${#section}" -le 63 ] || { ss_backup_err 'Backend ownership record section ID is too long'; return 1; }
                        enabled=$(uci -q -c "$config_dir" get "stealth-suite.$section.enabled" 2>/dev/null) || enabled=
                        case "$enabled" in 0|1) :;; *) ss_backup_err "Backend ownership record $section has an invalid enabled flag"; return 1;; esac
                        backend=$(uci -q -c "$config_dir" get "stealth-suite.$section.backend" 2>/dev/null) || backend=
                        case "$backend" in pbr|mwan3|mwan4|sqm|firewall|netifd|custom) :;; *) ss_backup_err "Backend ownership record $section has an unsupported backend"; return 1;; esac
                        owner=$(uci -q -c "$config_dir" get "stealth-suite.$section.owner" 2>/dev/null) || owner=
                        object_id=$(uci -q -c "$config_dir" get "stealth-suite.$section.object_id" 2>/dev/null) || object_id=
                        case "$owner" in ''|*[!A-Za-z0-9_.:-]*) ss_backup_err "Backend ownership record $section has an invalid owner name"; return 1;; esac
                        case "$object_id" in ''|*[!A-Za-z0-9_.:-]*) ss_backup_err "Backend ownership record $section has an invalid object ID"; return 1;; esac
                        [ "${#owner}" -le 48 ] && [ "${#object_id}" -le 48 ] || { ss_backup_err "Backend ownership record $section has an overlong owner/object ID"; return 1; }
                        resource=$(uci -q -c "$config_dir" get "stealth-suite.$section.resource" 2>/dev/null) || resource=
                        value=$(uci -q -c "$config_dir" get "stealth-suite.$section.value" 2>/dev/null) || value=
                        case "$resource" in
                                fwmark_mask)
                                        printf '%s\n' "$value" | awk '
                                          { v=$0; sub(/^0[xX]/, "", v); if (v == "" || length(v) > 8 || v !~ /^[[:xdigit:]]+$/ || toupper(v) !~ /[1-9A-F]/) exit 1 }
                                        ' || { ss_backup_err "Backend ownership record $section has an invalid 32-bit mark mask"; return 1; }
                                        ;;
                                routing_table|rule_priority)
                                        printf '%s\n' "$value" | awk '
                                          { if ($0 !~ /^[0-9]+$/) exit 1; n=$0+0; if (n < 1 || n > 4294967295 || int(n) != n) exit 1 }
                                        ' || { ss_backup_err "Backend ownership record $section has an invalid numeric resource value"; return 1; }
                                        ;;
                                interface)
                                        case "$value" in ''|*[!A-Za-z0-9_.:-]*) ss_backup_err "Backend ownership record $section has an invalid interface value"; return 1;; esac
                                        [ "${#value}" -le 15 ] || { ss_backup_err "Backend ownership record $section has an overlong interface value"; return 1; }
                                        ;;
                                qdisc)
                                        case "$value" in ''|*[!A-Za-z0-9_.-]*) ss_backup_err "Backend ownership record $section has an invalid qdisc value"; return 1;; esac
                                        [ "${#value}" -le 48 ] || { ss_backup_err "Backend ownership record $section has an overlong qdisc value"; return 1; }
                                        ;;
                                *) ss_backup_err "Backend ownership record $section has an unsupported resource type"; return 1;;
                        esac
                        notes=$(uci -q -c "$config_dir" get "stealth-suite.$section.notes" 2>/dev/null) || notes=
                        [ "${#notes}" -le 160 ] || { ss_backup_err "Backend ownership record $section has overlong notes"; return 1; }
                        printf '%s' "$notes" | LC_ALL=C awk '/[[:cntrl:]]/ { exit 1 }' || { ss_backup_err "Backend ownership record $section notes contain control characters"; return 1; }
                        printf '%s\t%s\t%s\t%s\n' "$backend" "$owner" "$resource" "$object_id" >> "$records" || return 1
                        ;;
                esac
        done < "$sections"
        awk -F '\t' 'NF != 4 || seen[$1 SUBSEP tolower($2) SUBSEP $3 SUBSEP tolower($4)]++ { bad=1 } END { if (bad) exit 1 }' "$records" || { ss_backup_err 'Backend ownership ledger contains duplicate or malformed records'; return 1; }
}

ss_backup_validate_device_labels() {
        config_dir=$1 work=$2
        labels="$work/device-labels.tsv"
        : > "$labels" || return 1
        show="$work/uci-show"
        uci -q -c "$config_dir" show stealth-suite > "$show" 2>/dev/null || return 1
        while IFS= read -r line; do
                case "$line" in stealth-suite.*=device_label)
                        section=${line#stealth-suite.}; section=${section%=device_label}
                        case "$section" in ''|*[!A-Za-z0-9_-]*) ss_backup_err 'Device label section has an invalid identifier'; return 1;; esac
                        mac=$(uci -q -c "$config_dir" get "stealth-suite.$section.mac" 2>/dev/null) || mac=
                        label=$(uci -q -c "$config_dir" get "stealth-suite.$section.label" 2>/dev/null) || label=
                        printf '%s\n' "$mac" | awk -F: 'NF != 6 { exit 1 } { for (i=1; i<=6; i++) if (length($i) != 2 || $i !~ /^[[:xdigit:]][[:xdigit:]]$/) exit 1 }' || { ss_backup_err "Device label $section has an invalid MAC address"; return 1; }
                        [ -n "$label" ] && [ "${#label}" -le 64 ] || { ss_backup_err "Device label $section has an empty or overlong label"; return 1; }
                        printf '%s' "$label" | LC_ALL=C awk 'index($0, sprintf("%c", 9)) || index($0, sprintf("%c", 10)) || index($0, sprintf("%c", 13)) { exit 1 }' || { ss_backup_err "Device label $section contains a control delimiter"; return 1; }
                        printf '%s\t%s\n' "$(printf '%s' "$mac" | tr 'A-F' 'a-f')" "$(printf '%s' "$label" | tr 'A-Z' 'a-z')" >> "$labels" || return 1
                        ;;
                esac
        done < "$show"
        awk -F '\t' 'NF != 2 || seen_mac[$1]++ || seen_label[$2]++ { bad=1 } END { if (bad) exit 1 }' "$labels" || { ss_backup_err 'Device labels contain duplicate MAC addresses or duplicate labels'; return 1; }
}

ss_backup_validate_config() {
        config_dir=$1 work=$2
        show="$work/config-show"
        uci -q -c "$config_dir" show stealth-suite > "$show" 2>/dev/null || { ss_backup_err 'Core UCI configuration cannot be parsed'; return 1; }
        sections="$work/config-sections"
        awk -F= '$1 ~ /^stealth-suite\.[A-Za-z0-9_-]+$/ { print $1 "=" $2 }' "$show" > "$sections" || return 1
        core_count=$(grep -Ec '^stealth-suite\.main=core$' "$sections" || :)
        [ "$core_count" -eq 1 ] || { ss_backup_err 'Core backup must contain exactly one main core section'; return 1; }
        count=0
        while IFS= read -r line; do
                case "$line" in *=*) :;; *) continue;; esac
                section=${line%%=*}; section=${section#stealth-suite.}
                type=${line#*=}
                case "$section" in ''|*[!A-Za-z0-9_-]*) ss_backup_err 'Core config contains an invalid section identifier'; return 1;; esac
                ss_backup_section_type_allowed "$type" || { ss_backup_err "Core config contains an unsupported section type: $type"; return 1; }
                count=$((count + 1)); [ "$count" -le 2048 ] || { ss_backup_err 'Core config contains too many sections'; return 1; }
        done < "$sections"
        for key in enabled safe_mode collect_statistics; do
                value=$(uci -q -c "$config_dir" get "stealth-suite.main.$key" 2>/dev/null) || value=
                [ -z "$value" ] || case "$value" in 0|1) :;; *) ss_backup_err "Core main section has invalid $key value"; return 1;; esac
        done
        retention=$(uci -q -c "$config_dir" get stealth-suite.main.diagnostics_retention_days 2>/dev/null) || retention=
        [ -z "$retention" ] || { ss_backup_uint "$retention" && [ "$retention" -ge 1 ] && [ "$retention" -le 3650 ]; } || { ss_backup_err 'Core diagnostics retention is out of range'; return 1; }
        while IFS= read -r line; do
                case "$line" in stealth-suite.*=module|stealth-suite.*=tunable)
                        section=${line#stealth-suite.}; section=${section%%=*}
                        enabled=$(uci -q -c "$config_dir" get "stealth-suite.$section.enabled" 2>/dev/null) || enabled=
                        [ -z "$enabled" ] || case "$enabled" in 0|1) :;; *) ss_backup_err "Section $section has an invalid enabled flag"; return 1;; esac
                        ;;
                esac
        done < "$sections"
        ss_backup_validate_device_labels "$config_dir" "$work" || return 1
        ss_backup_validate_backend_ownership "$config_dir" "$sections" "$work" || return 1
}

ss_backup_disable_imported_activation() {
        config_dir=$1 work=$2
        # Imported policies are retained as definitions, but every section with
        # an enabled switch is staged inactive. Runtime services are never run.
        uci -q -c "$config_dir" set stealth-suite.main.enabled=0 || return 1
        uci -q -c "$config_dir" set stealth-suite.main.safe_mode=1 || return 1
        show="$work/activation-show"
        uci -q -c "$config_dir" show stealth-suite > "$show" 2>/dev/null || return 1
        while IFS= read -r line; do
                case "$line" in stealth-suite.*=*)
                        section=${line#stealth-suite.}; section=${section%%=*}
                        type=${line#*=}
                        case "$type" in core|device_label) continue;; esac
                        value=$(uci -q -c "$config_dir" get "stealth-suite.$section.enabled" 2>/dev/null) || value=
                        if [ -n "$value" ]; then
                                uci -q -c "$config_dir" set "stealth-suite.$section.enabled=0" || return 1
                        fi
                        ;;
                esac
        done < "$show"
        uci -q -c "$config_dir" commit stealth-suite || return 1
}

ss_cmd_backup_validate() {
        archive=$1
        case "$archive" in '' ) ss_backup_err 'Backup validation requires an archive path'; return 2;; /*) :;; *) archive="$(pwd)/$archive";; esac
        case "$SS_BACKUP_MAX_BYTES" in ''|*[!0-9]*) SS_BACKUP_MAX_BYTES=16777216;; esac
        [ "$SS_BACKUP_MAX_BYTES" -ge 1024 ] 2>/dev/null || SS_BACKUP_MAX_BYTES=16777216
        [ "$SS_BACKUP_MAX_BYTES" -le 67108864 ] 2>/dev/null || SS_BACKUP_MAX_BYTES=16777216
        [ ! -L "$SS_BACKUP_WORK_DIR" ] || { ss_backup_err 'Core backup validation work directory is a symlink'; return 1; }
        mkdir -p "$SS_BACKUP_WORK_DIR" || return 1
        chmod 700 "$SS_BACKUP_WORK_DIR" 2>/dev/null || :
        work="$SS_BACKUP_WORK_DIR/validate.$"
        new="$work/new"
        rm -rf "$work"
        mkdir -p "$work" "$new" || return 1
        chmod 700 "$work" "$new" 2>/dev/null || :
        trap 'rm -rf "$work"' 0 HUP INT TERM
        ss_backup_archive_validate "$archive" "$work" || return 1
        ( umask 077; tar -xzf "$archive" -C "$new" ) || { ss_backup_err 'Could not stage core backup for validation'; return 1; }
        root="$new/stealth-suite-core"
        [ -f "$root/manifest" ] && [ ! -L "$root/manifest" ] || { ss_backup_err 'Core backup manifest is missing'; return 1; }
        grep -Fxq 'format=1' "$root/manifest" || { ss_backup_err 'Unsupported core backup format'; return 1; }
        grep -Fxq 'scope=core-uci-only' "$root/manifest" || { ss_backup_err 'Core backup has an unsupported scope'; return 1; }
        grep -Eq '^created_epoch=[0-9]+
        archive=$1
        case "$archive" in /*) :;; *) archive="$(pwd)/$archive";; esac
        config=${STEALTH_SUITE_CONFIG:-/etc/config/stealth-suite}
        case "$SS_BACKUP_MAX_BYTES" in ''|*[!0-9]*) SS_BACKUP_MAX_BYTES=16777216;; esac
        [ "$SS_BACKUP_MAX_BYTES" -ge 1024 ] 2>/dev/null || SS_BACKUP_MAX_BYTES=16777216
        [ "$SS_BACKUP_MAX_BYTES" -le 67108864 ] 2>/dev/null || SS_BACKUP_MAX_BYTES=16777216
        [ ! -L "$SS_BACKUP_WORK_DIR" ] && [ ! -L "${config%/*}" ] || { ss_backup_err 'Core restore work/config directory is a symlink'; return 1; }
        mkdir -p "$SS_BACKUP_WORK_DIR" || return 1
        chmod 700 "$SS_BACKUP_WORK_DIR" 2>/dev/null || :
        ssbr_work="$SS_BACKUP_WORK_DIR/restore.$$"
        new="$ssbr_work/new"
        rm -rf "$ssbr_work"
        mkdir -p "$ssbr_work" "$new" || return 1
        chmod 700 "$ssbr_work" "$new" 2>/dev/null || :
        trap 'rm -rf "$ssbr_work"' 0 HUP INT TERM
        ss_backup_archive_validate "$archive" "$ssbr_work" || return 1
        ( umask 077; tar -xzf "$archive" -C "$new" ) || { ss_backup_err 'Could not stage core backup archive'; return 1; }
        root="$new/stealth-suite-core"
        [ -f "$root/manifest" ] && [ ! -L "$root/manifest" ] || { ss_backup_err 'Core backup manifest is missing'; return 1; }
        grep -Fxq 'format=1' "$root/manifest" || { ss_backup_err 'Unsupported core backup format'; return 1; }
        grep -Fxq 'scope=core-uci-only' "$root/manifest" || { ss_backup_err 'Core backup has an unsupported scope'; return 1; }
        grep -Eq '^created_epoch=[0-9]+$' "$root/manifest" || { ss_backup_err 'Core backup timestamp is invalid'; return 1; }
        ss_backup_verify_checksums "$root" || return 1
        staged_config="$root/config"
        [ ! -L "$staged_config" ] && [ -f "$staged_config/stealth-suite" ] && [ ! -L "$staged_config/stealth-suite" ] || { ss_backup_err 'Core backup configuration is missing or unsafe'; return 1; }
        ss_backup_validate_config "$staged_config" "$ssbr_work" || return 1
        ss_backup_disable_imported_activation "$staged_config" "$ssbr_work" || { ss_backup_err 'Could not safely deactivate imported core policies'; return 1; }
        [ ! -L "$config" ] || { ss_backup_err 'Live core UCI config is a symlink; refusing restore'; return 1; }
        [ -f "$config" ] || { ss_backup_err 'Live core UCI config is missing; refusing in-place restore'; return 1; }
        # A pending interactive UCI delta must not be discarded by replacing
        # the backing file. Refuse rather than call `uci revert` over an admin's
        # unsaved edits.
        pending=$(uci -q changes stealth-suite 2>/dev/null) || { ss_backup_err 'Could not inspect pending core UCI changes'; return 1; }
        [ -z "$pending" ] || { ss_backup_err 'Pending Stealth Suite UCI changes exist; save or discard them before restore'; return 1; }
        # Create a verified pre-restore checkpoint before the only live write.
        stamp=$(date -u +%Y%m%dT%H%M%SZ 2>/dev/null)
        case "$stamp" in ''|*[!0-9TZ]*) stamp=$(date +%s 2>/dev/null);; esac
        if ! ss_cmd_backup_create "stealth-suite-core-pre-restore-$stamp-$$.tar.gz" raw >/dev/null; then
                trap 'rm -rf "$ssbr_work"' 0 HUP INT TERM
                ss_backup_err 'Could not create pre-restore checkpoint; live configuration was not changed'
                return 1
        fi
        # The nested backup creator has its own cleanup trap; restore ours.
        trap 'rm -rf "$ssbr_work"' 0 HUP INT TERM
        ss_backup_file_replace "$staged_config/stealth-suite" "$config" 600 || { ss_backup_err 'Atomic core configuration replacement failed; live config was not changed'; return 1; }
        ss_backup_info 'Core configuration restored. Activation switches were disabled and safe mode was enabled.'
        ss_backup_info 'Only /etc/config/stealth-suite was replaced. No DNS, firewall, routing, SQM, presence, tunables or external package service was reloaded or activated.'
        ss_backup_info 'Review the imported policies and explicitly re-enable individual modules when ready.'
        rm -rf "$ssbr_work"
        trap - 0 HUP INT TERM
}
 "$root/manifest" || { ss_backup_err 'Core backup timestamp is invalid'; return 1; }
        ss_backup_verify_checksums "$root" || return 1
        staged_config="$root/config"
        [ ! -L "$staged_config" ] && [ -f "$staged_config/stealth-suite" ] && [ ! -L "$staged_config/stealth-suite" ] || { ss_backup_err 'Core backup configuration is missing or unsafe'; return 1; }
        ss_backup_validate_config "$staged_config" "$work" || return 1
        ss_backup_disable_imported_activation "$staged_config" "$work" || { ss_backup_err 'Core backup cannot be safely deactivated'; return 1; }
        ss_backup_info 'Core backup validated. No live configuration or runtime state was changed.'
        rm -rf "$work"
        trap - 0 HUP INT TERM
}
ss_cmd_backup_restore() {
        archive=$1
        case "$archive" in /*) :;; *) archive="$(pwd)/$archive";; esac
        config=${STEALTH_SUITE_CONFIG:-/etc/config/stealth-suite}
        case "$SS_BACKUP_MAX_BYTES" in ''|*[!0-9]*) SS_BACKUP_MAX_BYTES=16777216;; esac
        [ "$SS_BACKUP_MAX_BYTES" -ge 1024 ] 2>/dev/null || SS_BACKUP_MAX_BYTES=16777216
        [ "$SS_BACKUP_MAX_BYTES" -le 67108864 ] 2>/dev/null || SS_BACKUP_MAX_BYTES=16777216
        [ ! -L "$SS_BACKUP_WORK_DIR" ] && [ ! -L "${config%/*}" ] || { ss_backup_err 'Core restore work/config directory is a symlink'; return 1; }
        mkdir -p "$SS_BACKUP_WORK_DIR" || return 1
        chmod 700 "$SS_BACKUP_WORK_DIR" 2>/dev/null || :
        ssbr_work="$SS_BACKUP_WORK_DIR/restore.$$"
        new="$ssbr_work/new"
        rm -rf "$ssbr_work"
        mkdir -p "$ssbr_work" "$new" || return 1
        chmod 700 "$ssbr_work" "$new" 2>/dev/null || :
        trap 'rm -rf "$ssbr_work"' 0 HUP INT TERM
        ss_backup_archive_validate "$archive" "$ssbr_work" || return 1
        ( umask 077; tar -xzf "$archive" -C "$new" ) || { ss_backup_err 'Could not stage core backup archive'; return 1; }
        root="$new/stealth-suite-core"
        [ -f "$root/manifest" ] && [ ! -L "$root/manifest" ] || { ss_backup_err 'Core backup manifest is missing'; return 1; }
        grep -Fxq 'format=1' "$root/manifest" || { ss_backup_err 'Unsupported core backup format'; return 1; }
        grep -Fxq 'scope=core-uci-only' "$root/manifest" || { ss_backup_err 'Core backup has an unsupported scope'; return 1; }
        grep -Eq '^created_epoch=[0-9]+$' "$root/manifest" || { ss_backup_err 'Core backup timestamp is invalid'; return 1; }
        ss_backup_verify_checksums "$root" || return 1
        staged_config="$root/config"
        [ ! -L "$staged_config" ] && [ -f "$staged_config/stealth-suite" ] && [ ! -L "$staged_config/stealth-suite" ] || { ss_backup_err 'Core backup configuration is missing or unsafe'; return 1; }
        ss_backup_validate_config "$staged_config" "$ssbr_work" || return 1
        ss_backup_disable_imported_activation "$staged_config" "$ssbr_work" || { ss_backup_err 'Could not safely deactivate imported core policies'; return 1; }
        [ ! -L "$config" ] || { ss_backup_err 'Live core UCI config is a symlink; refusing restore'; return 1; }
        [ -f "$config" ] || { ss_backup_err 'Live core UCI config is missing; refusing in-place restore'; return 1; }
        # A pending interactive UCI delta must not be discarded by replacing
        # the backing file. Refuse rather than call `uci revert` over an admin's
        # unsaved edits.
        pending=$(uci -q changes stealth-suite 2>/dev/null) || { ss_backup_err 'Could not inspect pending core UCI changes'; return 1; }
        [ -z "$pending" ] || { ss_backup_err 'Pending Stealth Suite UCI changes exist; save or discard them before restore'; return 1; }
        # Create a verified pre-restore checkpoint before the only live write.
        stamp=$(date -u +%Y%m%dT%H%M%SZ 2>/dev/null)
        case "$stamp" in ''|*[!0-9TZ]*) stamp=$(date +%s 2>/dev/null);; esac
        if ! ss_cmd_backup_create "stealth-suite-core-pre-restore-$stamp-$$.tar.gz" raw >/dev/null; then
                trap 'rm -rf "$ssbr_work"' 0 HUP INT TERM
                ss_backup_err 'Could not create pre-restore checkpoint; live configuration was not changed'
                return 1
        fi
        # The nested backup creator has its own cleanup trap; restore ours.
        trap 'rm -rf "$ssbr_work"' 0 HUP INT TERM
        ss_backup_file_replace "$staged_config/stealth-suite" "$config" 600 || { ss_backup_err 'Atomic core configuration replacement failed; live config was not changed'; return 1; }
        ss_backup_info 'Core configuration restored. Activation switches were disabled and safe mode was enabled.'
        ss_backup_info 'Only /etc/config/stealth-suite was replaced. No DNS, firewall, routing, SQM, presence, tunables or external package service was reloaded or activated.'
        ss_backup_info 'Review the imported policies and explicitly re-enable individual modules when ready.'
        rm -rf "$ssbr_work"
        trap - 0 HUP INT TERM
}
