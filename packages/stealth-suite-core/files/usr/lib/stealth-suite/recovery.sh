#!/bin/sh
# Coordinated DNS/core recovery. Active firewall/tunables runtime, resolver
# fragments and external package configuration are deliberately not imported.

SS_RECOVERY_BACKUP_DIR=${STEALTH_SUITE_RECOVERY_BACKUP_DIR:-/tmp/stealth-suite-recovery-backups}
SS_RECOVERY_STATE_DIR=${STEALTH_SUITE_RECOVERY_STATE_DIR:-/etc/stealth-suite/recovery}
SS_RECOVERY_WORK_DIR=${STEALTH_SUITE_RECOVERY_WORK_DIR:-/tmp/stealth-suite-recovery}
SS_RECOVERY_LOCK=${STEALTH_SUITE_RECOVERY_LOCK:-/var/lock/stealth-suite-recovery.lock}
SS_RECOVERY_PENDING=${STEALTH_SUITE_RECOVERY_PENDING:-$SS_RECOVERY_STATE_DIR/pending}
SS_RECOVERY_MAX_BYTES=${STEALTH_SUITE_RECOVERY_MAX_BYTES:-67108864}
SS_RECOVERY_CORE_CLI=${STEALTH_SUITE_CLI:-/usr/sbin/stealth-suite}
SS_RECOVERY_DNS_CLI=${STEALTH_ADBLOCK_CLI:-/usr/sbin/stealth-adblock}
SS_RECOVERY_DNS_RUNTIME=${STEALTH_ADBLOCK_RUNTIME_DIR:-/tmp/stealth-adblock}
SS_RECOVERY_FW_PENDING=${STEALTH_SUITE_FW_PENDING:-/etc/stealth-suite/firewall/pending}
SS_RECOVERY_FW_LOCK=${STEALTH_SUITE_FW_LOCK:-/var/lock/stealth-suite-firewall.lock}
SS_RECOVERY_TUNABLE_LOCK=${STEALTH_SUITE_TUNABLE_LOCK:-/tmp/stealth-suite-tunables.lock}
SS_RECOVERY_TOKEN_COUNTER=${SS_RECOVERY_TOKEN_COUNTER:-0}

ss_recovery_err() { printf 'ERROR: %s\n' "$*" >&2; }
ss_recovery_info() { printf '%s\n' "$*"; }
ss_recovery_uint() { case "$1" in ''|*[!0-9]*) return 1;; esac; [ "$1" -ge 0 ] 2>/dev/null; }
ss_recovery_token_valid() { case "$1" in ''|*[!A-Za-z0-9_-]*) return 1;; esac; [ "${#1}" -le 80 ]; }
ss_recovery_name_valid() { case "$1" in ''|.*|*[!A-Za-z0-9_.-]*) return 1;; esac; [ "${#1}" -le 96 ] && [ "$1" != . ] && [ "$1" != .. ]; }

ss_recovery_token() {
        _srt_now=$(date -u +%Y%m%dT%H%M%SZ 2>/dev/null)
        case "$_srt_now" in ''|*[!0-9TZ]*) _srt_now=$(date +%s 2>/dev/null);; esac
        case "$SS_RECOVERY_TOKEN_COUNTER" in ''|*[!0-9]*) SS_RECOVERY_TOKEN_COUNTER=0;; esac
        SS_RECOVERY_TOKEN_COUNTER=$((SS_RECOVERY_TOKEN_COUNTER + 1))
        _srt_random=$(od -An -N4 -tx1 /dev/urandom 2>/dev/null | tr -d ' \n')
        case "$_srt_random" in ''|*[!0-9a-f]*) _srt_random="$SS_RECOVERY_TOKEN_COUNTER";; esac
        _srt_token="$_srt_now-$_srt_random-$SS_RECOVERY_TOKEN_COUNTER"
        ss_recovery_token_valid "$_srt_token" || return 1
        printf '%s\n' "$_srt_token"
}
ss_recovery_prepare() {
        umask 077
        case "$SS_RECOVERY_MAX_BYTES" in ''|*[!0-9]*) SS_RECOVERY_MAX_BYTES=67108864;; esac
        [ "$SS_RECOVERY_MAX_BYTES" -ge 1024 ] 2>/dev/null || SS_RECOVERY_MAX_BYTES=67108864
        [ "$SS_RECOVERY_MAX_BYTES" -le 67108864 ] 2>/dev/null || SS_RECOVERY_MAX_BYTES=67108864
        for _srp_dir in "$SS_RECOVERY_BACKUP_DIR" "$SS_RECOVERY_STATE_DIR" "$SS_RECOVERY_WORK_DIR"; do
                [ ! -L "$_srp_dir" ] || { ss_recovery_err "Refusing symlinked recovery directory: $_srp_dir"; return 1; }
        done
        [ ! -L "$SS_RECOVERY_LOCK" ] && [ ! -L "$SS_RECOVERY_PENDING" ] || { ss_recovery_err 'Refusing symlinked recovery lock or journal'; return 1; }
        mkdir -p "$SS_RECOVERY_BACKUP_DIR" "$SS_RECOVERY_STATE_DIR" "$SS_RECOVERY_WORK_DIR" || return 1
        chmod 700 "$SS_RECOVERY_BACKUP_DIR" "$SS_RECOVERY_STATE_DIR" "$SS_RECOVERY_WORK_DIR" 2>/dev/null || :
}
ss_recovery_lock() {
        [ ! -L "$SS_RECOVERY_LOCK" ] || return 1
        mkdir "$SS_RECOVERY_LOCK" 2>/dev/null || { ss_recovery_err 'Another coordinated recovery transaction is running or its lock needs inspection'; return 1; }
        printf '%s\n' "$$" > "$SS_RECOVERY_LOCK/pid" || { rmdir "$SS_RECOVERY_LOCK" 2>/dev/null || :; return 1; }
}
ss_recovery_unlock() { rm -f "$SS_RECOVERY_LOCK/pid" 2>/dev/null || :; rmdir "$SS_RECOVERY_LOCK" 2>/dev/null || :; }

ss_recovery_require_components() {
        [ -x "$SS_RECOVERY_CORE_CLI" ] || { ss_recovery_err 'Stealth Suite core CLI is unavailable'; return 1; }
        [ -x "$SS_RECOVERY_DNS_CLI" ] || { ss_recovery_err 'Stealth AdBlock CLI is unavailable'; return 1; }
        command -v uci >/dev/null 2>&1 && command -v tar >/dev/null 2>&1 && command -v gzip >/dev/null 2>&1 || { ss_recovery_err 'uci, tar and gzip are required'; return 1; }
}
ss_recovery_check_idle() {
        _srci_work=$1 _srci_allow_pending=${2:-0}
        if [ "$_srci_allow_pending" != 1 ] && [ -e "$SS_RECOVERY_PENDING" ]; then
                ss_recovery_err 'An interrupted coordinated restore is pending; run recovery status or recovery rollback first'; return 1
        fi
        [ ! -e "$SS_RECOVERY_FW_PENDING" ] || { ss_recovery_err 'A firewall confirmation/rollback transaction is pending'; return 1; }
        [ ! -e "$SS_RECOVERY_FW_LOCK" ] || { ss_recovery_err 'Firewall transaction lock exists'; return 1; }
        [ ! -e "$SS_RECOVERY_TUNABLE_LOCK" ] || { ss_recovery_err 'Tunables transaction lock exists'; return 1; }
        [ ! -e "$SS_RECOVERY_DNS_RUNTIME/refresh.lock" ] || { ss_recovery_err 'DNS refresh is active'; return 1; }
        uci -q changes stealth-suite > "$_srci_work/core-delta" 2>/dev/null || { ss_recovery_err 'Cannot inspect pending core UCI changes'; return 1; }
        uci -q changes stealth-adblock > "$_srci_work/dns-delta" 2>/dev/null || { ss_recovery_err 'Cannot inspect pending DNS UCI changes'; return 1; }
        [ ! -s "$_srci_work/core-delta" ] && [ ! -s "$_srci_work/dns-delta" ] || { ss_recovery_err 'Pending UCI edits exist; save or revert them before recovery'; return 1; }
}

ss_recovery_write_manifest() {
        _srwm_epoch=$(date +%s 2>/dev/null)
        ss_recovery_uint "$_srwm_epoch" || return 1
        cat > "$1/manifest" <<EOF
format=1
created_epoch=$_srwm_epoch
suite_version=0.3.0
scope=core-plus-dns-config
runtime_policy=preserve-current-live-state
EOF
        chmod 600 "$1/manifest" 2>/dev/null || :
}
ss_recovery_write_runtime_policy() {
        cat > "$1/runtime-policy" <<'POLICY'
policy_version=1
firewall_runtime=preserve-current-not-imported
tunables_runtime=preserve-current-not-imported
active_resolver_fragments=preserve-current-not-imported
external_package_configuration=excluded
service_activation=never
POLICY
        chmod 600 "$1/runtime-policy" 2>/dev/null || :
}
ss_recovery_write_checksums() {
        _srwc_root=$1
        : > "$_srwc_root/checksums.sha256" || return 1
        for _srwc_rel in manifest runtime-policy components/core.tar.gz components/dns.tar.gz; do
                _srwc_hash=$(ss_backup_hash "$_srwc_root/$_srwc_rel") || return 1
                [ "${#_srwc_hash}" -eq 64 ] || return 1
                printf '%s  stealth-suite-recovery/%s\n' "$_srwc_hash" "$_srwc_rel" >> "$_srwc_root/checksums.sha256" || return 1
        done
        chmod 600 "$_srwc_root/checksums.sha256" 2>/dev/null || :
}
ss_recovery_build_components() {
        _srbc_root=$1 _srbc_token=$2
        _srbc_stage="$_srbc_root.stage.$$"
        _srbc_core_dir="$_srbc_stage/core-build"
        _srbc_dns_dir="$_srbc_stage/dns-build"
        mkdir -p "$_srbc_root/components" "$_srbc_core_dir" "$_srbc_dns_dir" "$_srbc_stage/core-work" "$_srbc_stage/dns-runtime" || return 1
        _srbc_core_name="stealth-suite-core-$_srbc_token.tar.gz"
        _srbc_dns_name="stealth-suite-$_srbc_token.tar.gz"
        STEALTH_SUITE_BACKUP_DIR="$_srbc_core_dir" STEALTH_SUITE_BACKUP_WORK_DIR="$_srbc_stage/core-work" \
                "$SS_RECOVERY_CORE_CLI" backup create "$_srbc_core_name" || { ss_recovery_err 'Core component backup creation failed'; rm -rf "$_srbc_stage"; return 1; }
        STEALTH_ADBLOCK_BACKUP_DIR="$_srbc_dns_dir" STEALTH_ADBLOCK_RUNTIME_DIR="$_srbc_stage/dns-runtime" \
                "$SS_RECOVERY_DNS_CLI" backup create "$_srbc_dns_name" || { ss_recovery_err 'DNS component backup creation failed'; rm -rf "$_srbc_stage"; return 1; }
        [ -s "$_srbc_core_dir/$_srbc_core_name" ] && [ ! -L "$_srbc_core_dir/$_srbc_core_name" ] || { rm -rf "$_srbc_stage"; return 1; }
        [ -s "$_srbc_dns_dir/$_srbc_dns_name" ] && [ ! -L "$_srbc_dns_dir/$_srbc_dns_name" ] || { rm -rf "$_srbc_stage"; return 1; }
        cp "$_srbc_core_dir/$_srbc_core_name" "$_srbc_root/components/core.tar.gz" || { rm -rf "$_srbc_stage"; return 1; }
        cp "$_srbc_dns_dir/$_srbc_dns_name" "$_srbc_root/components/dns.tar.gz" || { rm -rf "$_srbc_stage"; return 1; }
        chmod 600 "$_srbc_root/components/core.tar.gz" "$_srbc_root/components/dns.tar.gz" || { rm -rf "$_srbc_stage"; return 1; }
        ss_recovery_validate_components "$_srbc_root" "$_srbc_stage/validation"
        _srbc_rc=$?
        rm -rf "$_srbc_stage"
        return "$_srbc_rc"
}
ss_recovery_validate_components() {
        _srvc_root=$1 _srvc_work=$2
        mkdir -p "$_srvc_work/core" "$_srvc_work/dns" || return 1
        STEALTH_SUITE_BACKUP_WORK_DIR="$_srvc_work/core" "$SS_RECOVERY_CORE_CLI" backup validate "$_srvc_root/components/core.tar.gz" || { ss_recovery_err 'Core component backup validation failed'; return 1; }
        STEALTH_ADBLOCK_RUNTIME_DIR="$_srvc_work/dns" "$SS_RECOVERY_DNS_CLI" backup validate "$_srvc_root/components/dns.tar.gz" || { ss_recovery_err 'DNS component backup validation failed'; return 1; }
}
ss_recovery_pack_root() {
        _srpr_root=$1 _srpr_archive=$2
        ss_recovery_write_manifest "$_srpr_root" || return 1
        ss_recovery_write_runtime_policy "$_srpr_root" || return 1
        ss_recovery_write_checksums "$_srpr_root" || return 1
        _srpr_size=$(du -k "$_srpr_root" 2>/dev/null | awk 'NR==1 { print $1 * 1024 }')
        ss_recovery_uint "$_srpr_size" && [ "$_srpr_size" -le "$SS_RECOVERY_MAX_BYTES" ] || return 1
        ( umask 077; tar -czf "$_srpr_archive" -C "$(dirname "$_srpr_root")" "$(basename "$_srpr_root")" ) || return 1
        _srpr_size=$(wc -c < "$_srpr_archive" | tr -d ' ')
        ss_recovery_uint "$_srpr_size" && [ "$_srpr_size" -le "$SS_RECOVERY_MAX_BYTES" ] || return 1
        chmod 600 "$_srpr_archive"
}
ss_recovery_member_allowed() {
        case "$1" in
                stealth-suite-recovery|stealth-suite-recovery/|stealth-suite-recovery/components|stealth-suite-recovery/components/|\
                stealth-suite-recovery/manifest|stealth-suite-recovery/runtime-policy|stealth-suite-recovery/checksums.sha256|\
                stealth-suite-recovery/components/core.tar.gz|stealth-suite-recovery/components/dns.tar.gz) return 0;;
                *) return 1;;
        esac
}
ss_recovery_verify_checksums() {
        _srvc_root=$1
        awk -F '  ' '
          NF != 2 || length($1) != 64 || $1 ~ /[^0-9a-fA-F]/ { bad=1; next }
          $2 != "stealth-suite-recovery/manifest" && $2 != "stealth-suite-recovery/runtime-policy" &&
          $2 != "stealth-suite-recovery/components/core.tar.gz" && $2 != "stealth-suite-recovery/components/dns.tar.gz" { bad=1; next }
          seen[$2]++ { bad=1 }
          END { if (bad || NR != 4 || !seen["stealth-suite-recovery/manifest"] || !seen["stealth-suite-recovery/runtime-policy"] || !seen["stealth-suite-recovery/components/core.tar.gz"] || !seen["stealth-suite-recovery/components/dns.tar.gz"]) exit 1 }
        ' "$_srvc_root/checksums.sha256" || return 1
        for _srvc_rel in manifest runtime-policy components/core.tar.gz components/dns.tar.gz; do
                _srvc_expected=$(awk -v n="stealth-suite-recovery/$_srvc_rel" '$2 == n { print tolower($1) }' "$_srvc_root/checksums.sha256")
                _srvc_actual=$(ss_backup_hash "$_srvc_root/$_srvc_rel") || return 1
                [ "${#_srvc_expected}" -eq 64 ] && [ "$_srvc_expected" = "$_srvc_actual" ] || { ss_recovery_err "Recovery checksum failed: $_srvc_rel"; return 1; }
        done
}
ss_recovery_bundle_validate() {
        _srbv_archive=$1 _srbv_work=$2
        case "$_srbv_archive" in /*) :;; *) _srbv_archive="$(pwd)/$_srbv_archive";; esac
        [ ! -L "$_srbv_archive" ] && [ -f "$_srbv_archive" ] || { ss_recovery_err 'Recovery archive must be a regular non-symlink file'; return 1; }
        _srbv_size=$(wc -c < "$_srbv_archive" | tr -d ' ')
        ss_recovery_uint "$_srbv_size" && [ "$_srbv_size" -le "$SS_RECOVERY_MAX_BYTES" ] || return 1
        gzip -t "$_srbv_archive" >/dev/null 2>&1 || return 1
        mkdir -p "$_srbv_work" || return 1
        tar -tzf "$_srbv_archive" > "$_srbv_work/members" 2>/dev/null || return 1
        awk '{ p=$0; sub(/\/$/, "", p); if (p=="" || p ~ /^\// || p ~ /(^|\/)\.\.(\/|$)/ || p ~ /\\/ || seen[p]++) bad=1 } END { if (bad) exit 1 }' "$_srbv_work/members" || return 1
        while IFS= read -r _srbv_member; do _srbv_member=${_srbv_member%/}; ss_recovery_member_allowed "$_srbv_member" || { ss_recovery_err "Unexpected recovery archive path: $_srbv_member"; return 1; }; done < "$_srbv_work/members"
        tar -tvzf "$_srbv_archive" > "$_srbv_work/verbose" 2>/dev/null || return 1
        awk -v max="$SS_RECOVERY_MAX_BYTES" '
          { kind=substr($1,1,1); path=$NF; sub(/\/$/, "", path)
            if (kind=="d") { if (path!="stealth-suite-recovery" && path!="stealth-suite-recovery/components") bad=1; next }
            if (kind!="-") { bad=1; next }
            if (path!="stealth-suite-recovery/manifest" && path!="stealth-suite-recovery/runtime-policy" && path!="stealth-suite-recovery/checksums.sha256" && path!="stealth-suite-recovery/components/core.tar.gz" && path!="stealth-suite-recovery/components/dns.tar.gz") bad=1
            if ($3 !~ /^[0-9]+$/) { bad=1; next }; total += $3
          }
          END { if (bad || total>max) exit 1 }
        ' "$_srbv_work/verbose" || return 1
        for _srbv_need in stealth-suite-recovery/manifest stealth-suite-recovery/runtime-policy stealth-suite-recovery/checksums.sha256 stealth-suite-recovery/components/core.tar.gz stealth-suite-recovery/components/dns.tar.gz; do grep -Fqx "$_srbv_need" "$_srbv_work/members" || return 1; done
        ( umask 077; tar -xzf "$_srbv_archive" -C "$_srbv_work" ) || return 1
        SS_RECOVERY_STAGED_ROOT="$_srbv_work/stealth-suite-recovery"
        grep -Fxq 'format=1' "$SS_RECOVERY_STAGED_ROOT/manifest" || return 1
        grep -Fxq 'scope=core-plus-dns-config' "$SS_RECOVERY_STAGED_ROOT/manifest" || return 1
        grep -Fxq 'runtime_policy=preserve-current-live-state' "$SS_RECOVERY_STAGED_ROOT/manifest" || return 1
        grep -Eq '^created_epoch=[0-9]+$' "$SS_RECOVERY_STAGED_ROOT/manifest" || return 1
        for _srbv_policy in firewall_runtime=preserve-current-not-imported tunables_runtime=preserve-current-not-imported active_resolver_fragments=preserve-current-not-imported external_package_configuration=excluded service_activation=never; do grep -Fxq "$_srbv_policy" "$SS_RECOVERY_STAGED_ROOT/runtime-policy" || return 1; done
        ss_recovery_verify_checksums "$SS_RECOVERY_STAGED_ROOT" || return 1
        ss_recovery_validate_components "$SS_RECOVERY_STAGED_ROOT" "$_srbv_work/component-validation"
}
ss_recovery_journal_write() {
        _srjw_token=$1 _srjw_phase=$2 _srjw_checkpoint=$3
        ss_recovery_token_valid "$_srjw_token" || return 1
        case "$_srjw_phase" in prepared|restoring-dns|dns-restored|restoring-core|core-restored|rollback-required|rollback-core-restored) :;; *) return 1;; esac
        [ "$_srjw_checkpoint" = "checkpoint-$_srjw_token.tar.gz" ] || return 1
        _srjw_tmp="$SS_RECOVERY_PENDING.tmp.$$"
        {
                printf 'format=1\n'
                printf 'token=%s\n' "$_srjw_token"
                printf 'phase=%s\n' "$_srjw_phase"
                printf 'checkpoint=%s\n' "$_srjw_checkpoint"
        } > "$_srjw_tmp" || return 1
        chmod 600 "$_srjw_tmp" && mv -f "$_srjw_tmp" "$SS_RECOVERY_PENDING"
}
ss_recovery_journal_read() {
        [ -f "$SS_RECOVERY_PENDING" ] && [ ! -L "$SS_RECOVERY_PENDING" ] || return 1
        awk -F= '
          NF!=2 { bad=1; next }
          $1=="format" && $2=="1" && !f++ { next }
          $1=="token" && $2 ~ /^[A-Za-z0-9_-]+$/ && !t++ { next }
          $1=="phase" && $2 ~ /^(prepared|restoring-dns|dns-restored|restoring-core|core-restored|rollback-required|rollback-core-restored)$/ && !p++ { next }
          $1=="checkpoint" && $2 ~ /^checkpoint-[A-Za-z0-9_-]+[.]tar[.]gz$/ && !c++ { next }
          { bad=1 }
          END { if (bad || NR!=4 || f!=1 || t!=1 || p!=1 || c!=1) exit 1 }
        ' "$SS_RECOVERY_PENDING" || { ss_recovery_err 'Recovery journal is malformed'; return 1; }
        SS_RECOVERY_JOURNAL_TOKEN=$(sed -n 's/^token=//p' "$SS_RECOVERY_PENDING")
        SS_RECOVERY_JOURNAL_PHASE=$(sed -n 's/^phase=//p' "$SS_RECOVERY_PENDING")
        SS_RECOVERY_JOURNAL_CHECKPOINT=$(sed -n 's/^checkpoint=//p' "$SS_RECOVERY_PENDING")
        ss_recovery_token_valid "$SS_RECOVERY_JOURNAL_TOKEN" && [ "$SS_RECOVERY_JOURNAL_CHECKPOINT" = "checkpoint-$SS_RECOVERY_JOURNAL_TOKEN.tar.gz" ]
}
ss_recovery_checkpoint_create() {
        _srcp_token=$1 _srcp_work=$2
        _srcp_parent="$_srcp_work/checkpoint"
        _srcp_root="$_srcp_parent/stealth-suite-recovery"
        SS_RECOVERY_LAST_CHECKPOINT="$SS_RECOVERY_STATE_DIR/checkpoint-$_srcp_token.tar.gz"
        _srcp_tmp="$SS_RECOVERY_STATE_DIR/.checkpoint-$_srcp_token.tar.gz.tmp"
        [ ! -e "$SS_RECOVERY_LAST_CHECKPOINT" ] && [ ! -L "$SS_RECOVERY_LAST_CHECKPOINT" ] || return 1
        mkdir -p "$_srcp_parent" "$_srcp_root" || return 1
        ss_recovery_build_components "$_srcp_root" "pre-$_srcp_token" || return 1
        ss_recovery_pack_root "$_srcp_root" "$_srcp_tmp" || return 1
        mv "$_srcp_tmp" "$SS_RECOVERY_LAST_CHECKPOINT" && chmod 600 "$SS_RECOVERY_LAST_CHECKPOINT"
}
ss_recovery_status() {
        [ -e "$SS_RECOVERY_PENDING" ] || { ss_recovery_info 'No interrupted coordinated recovery transaction is pending.'; return 0; }
        ss_recovery_journal_read || { ss_recovery_err 'Recovery journal is malformed; manual inspection required'; return 1; }
        _srs_checkpoint="$SS_RECOVERY_STATE_DIR/$SS_RECOVERY_JOURNAL_CHECKPOINT"
        [ -f "$_srs_checkpoint" ] && [ ! -L "$_srs_checkpoint" ] || { ss_recovery_err 'Pending recovery checkpoint is missing or unsafe'; return 1; }
        printf 'Pending coordinated recovery:\n  token=%s\n  phase=%s\n  checkpoint=%s\n' "$SS_RECOVERY_JOURNAL_TOKEN" "$SS_RECOVERY_JOURNAL_PHASE" "$_srs_checkpoint"
        printf 'Current firewall, tunables and active resolver runtime are preserved. Run recovery rollback to restore pre-transaction DNS/core configuration in safe mode.\n'
}
ss_recovery_restore_dns() { "$SS_RECOVERY_DNS_CLI" backup restore "$1"; }
ss_recovery_restore_core() { "$SS_RECOVERY_CORE_CLI" backup restore "$1"; }

ss_recovery_restore() {
        _srr_archive=$1
        case "$_srr_archive" in '' ) ss_recovery_err 'Recovery restore requires an archive path'; return 2;; /*) :;; *) _srr_archive="$(pwd)/$_srr_archive";; esac
        ss_recovery_prepare && ss_recovery_require_components && ss_recovery_lock || return 1
        _srr_work="$SS_RECOVERY_WORK_DIR/restore.$$"
        rm -rf "$_srr_work"; mkdir -p "$_srr_work" || { ss_recovery_unlock; return 1; }
        if ! ss_recovery_check_idle "$_srr_work"; then rm -rf "$_srr_work"; ss_recovery_unlock; return 1; fi
        if ! ss_recovery_bundle_validate "$_srr_archive" "$_srr_work/incoming"; then rm -rf "$_srr_work"; ss_recovery_unlock; return 1; fi
        _srr_incoming="$SS_RECOVERY_STAGED_ROOT"
        _srr_token=$(ss_recovery_token) || { rm -rf "$_srr_work"; ss_recovery_unlock; return 1; }
        if ! ss_recovery_checkpoint_create "$_srr_token" "$_srr_work"; then ss_recovery_err 'Pre-restore checkpoint failed; neither component was changed'; rm -rf "$_srr_work"; ss_recovery_unlock; return 1; fi
        _srr_checkpoint="checkpoint-$_srr_token.tar.gz"
        if ! ss_recovery_journal_write "$_srr_token" prepared "$_srr_checkpoint"; then ss_recovery_err 'Could not persist recovery journal; neither component was changed'; rm -rf "$_srr_work"; ss_recovery_unlock; return 1; fi
        if ! ss_recovery_bundle_validate "$SS_RECOVERY_LAST_CHECKPOINT" "$_srr_work/checkpoint"; then
                ss_recovery_journal_write "$_srr_token" rollback-required "$_srr_checkpoint" || :
                ss_recovery_err 'Pre-restore checkpoint failed validation; journal retained'
                rm -rf "$_srr_work"; ss_recovery_unlock; return 1
        fi
        _srr_checkpoint_root="$SS_RECOVERY_STAGED_ROOT"
        ss_recovery_journal_write "$_srr_token" restoring-dns "$_srr_checkpoint" || { rm -rf "$_srr_work"; ss_recovery_unlock; return 1; }
        if ! ss_recovery_restore_dns "$_srr_incoming/components/dns.tar.gz"; then
                ss_recovery_err 'DNS restore failed; attempting DNS checkpoint rollback'
                if ss_recovery_restore_dns "$_srr_checkpoint_root/components/dns.tar.gz"; then rm -f "$SS_RECOVERY_PENDING"; else ss_recovery_journal_write "$_srr_token" rollback-required "$_srr_checkpoint" || :; fi
                rm -rf "$_srr_work"; ss_recovery_unlock; return 1
        fi
        ss_recovery_journal_write "$_srr_token" dns-restored "$_srr_checkpoint" || { ss_recovery_err 'DNS restored; journal retained for manual rollback'; rm -rf "$_srr_work"; ss_recovery_unlock; return 1; }
        ss_recovery_journal_write "$_srr_token" restoring-core "$_srr_checkpoint" || { rm -rf "$_srr_work"; ss_recovery_unlock; return 1; }
        if ! ss_recovery_restore_core "$_srr_incoming/components/core.tar.gz"; then
                ss_recovery_err 'Core restore failed; rolling DNS back to the pre-restore checkpoint'
                if ss_recovery_restore_dns "$_srr_checkpoint_root/components/dns.tar.gz"; then rm -f "$SS_RECOVERY_PENDING"; else ss_recovery_journal_write "$_srr_token" rollback-required "$_srr_checkpoint" || :; fi
                rm -rf "$_srr_work"; ss_recovery_unlock; return 1
        fi
        ss_recovery_journal_write "$_srr_token" core-restored "$_srr_checkpoint" || { ss_recovery_err 'Both components restored; journal retained for manual rollback'; rm -rf "$_srr_work"; ss_recovery_unlock; return 1; }
        rm -f "$SS_RECOVERY_PENDING" || { ss_recovery_err 'Both components restored but journal could not be cleared'; rm -rf "$_srr_work"; ss_recovery_unlock; return 1; }
        ss_recovery_info 'Coordinated DNS/core restore completed.'
        ss_recovery_info 'Imported core modules remain disabled in safe mode; current firewall/tunables runtime, active resolver fragments and external package configuration were not imported or reloaded.'
        ss_recovery_info "Durable pre-restore checkpoint retained at: $SS_RECOVERY_LAST_CHECKPOINT"
        rm -rf "$_srr_work"; ss_recovery_unlock
}
ss_recovery_rollback() {
        ss_recovery_prepare && ss_recovery_require_components && ss_recovery_lock || return 1
        _srrb_work="$SS_RECOVERY_WORK_DIR/rollback.$$"
        rm -rf "$_srrb_work"; mkdir -p "$_srrb_work" || { ss_recovery_unlock; return 1; }
        ss_recovery_journal_read || { ss_recovery_err 'No valid pending recovery journal'; rm -rf "$_srrb_work"; ss_recovery_unlock; return 1; }
        ss_recovery_check_idle "$_srrb_work" 1 || { rm -rf "$_srrb_work"; ss_recovery_unlock; return 1; }
        _srrb_checkpoint="$SS_RECOVERY_STATE_DIR/$SS_RECOVERY_JOURNAL_CHECKPOINT"
        if ! ss_recovery_bundle_validate "$_srrb_checkpoint" "$_srrb_work/checkpoint"; then ss_recovery_err 'Checkpoint failed validation; journal retained'; rm -rf "$_srrb_work"; ss_recovery_unlock; return 1; fi
        _srrb_root="$SS_RECOVERY_STAGED_ROOT"
        if ! ss_recovery_restore_core "$_srrb_root/components/core.tar.gz"; then ss_recovery_err 'Core checkpoint restore failed; journal retained'; rm -rf "$_srrb_work"; ss_recovery_unlock; return 1; fi
        ss_recovery_journal_write "$SS_RECOVERY_JOURNAL_TOKEN" rollback-core-restored "$SS_RECOVERY_JOURNAL_CHECKPOINT" || { rm -rf "$_srrb_work"; ss_recovery_unlock; return 1; }
        if ! ss_recovery_restore_dns "$_srrb_root/components/dns.tar.gz"; then ss_recovery_err 'DNS checkpoint restore failed; journal retained for retry'; rm -rf "$_srrb_work"; ss_recovery_unlock; return 1; fi
        rm -f "$SS_RECOVERY_PENDING" || { rm -rf "$_srrb_work"; ss_recovery_unlock; return 1; }
        ss_recovery_info "Pre-restore checkpoint rolled back. Current firewall/tunables runtime remains untouched. Checkpoint retained: $_srrb_checkpoint"
        rm -rf "$_srrb_work"; ss_recovery_unlock
}
ss_recovery_create() {
        _src_name=${1:-}
        ss_recovery_prepare && ss_recovery_require_components && ss_recovery_lock || return 1
        _src_work="$SS_RECOVERY_WORK_DIR/create.$$"
        rm -rf "$_src_work"; mkdir -p "$_src_work" || { ss_recovery_unlock; return 1; }
        ss_recovery_check_idle "$_src_work" || { rm -rf "$_src_work"; ss_recovery_unlock; return 1; }
        if [ -z "$_src_name" ]; then _src_token=$(ss_recovery_token) || { rm -rf "$_src_work"; ss_recovery_unlock; return 1; }; _src_name="stealth-suite-recovery-$_src_token.tar.gz"; fi
        ss_recovery_name_valid "$_src_name" || { ss_recovery_err 'Invalid recovery backup name'; rm -rf "$_src_work"; ss_recovery_unlock; return 2; }
        case "$_src_name" in stealth-suite-recovery-*.tar.gz) :;; *) ss_recovery_err 'Name must begin stealth-suite-recovery- and end in .tar.gz'; rm -rf "$_src_work"; ss_recovery_unlock; return 2;; esac
        _src_destination="$SS_RECOVERY_BACKUP_DIR/$_src_name"
        [ ! -e "$_src_destination" ] && [ ! -L "$_src_destination" ] || { ss_recovery_err 'Recovery backup already exists'; rm -rf "$_src_work"; ss_recovery_unlock; return 1; }
        _src_token=$(ss_recovery_token) || { rm -rf "$_src_work"; ss_recovery_unlock; return 1; }
        _src_root="$_src_work/stealth-suite-recovery"; mkdir -p "$_src_root" || { rm -rf "$_src_work"; ss_recovery_unlock; return 1; }
        if ! ss_recovery_build_components "$_src_root" "$_src_token"; then rm -rf "$_src_work"; ss_recovery_unlock; return 1; fi
        _src_tmp="$SS_RECOVERY_BACKUP_DIR/.$_src_name.new.$$"
        if ! ss_recovery_pack_root "$_src_root" "$_src_tmp"; then rm -f "$_src_tmp"; rm -rf "$_src_work"; ss_recovery_unlock; return 1; fi
        mv "$_src_tmp" "$_src_destination" || { rm -f "$_src_tmp"; rm -rf "$_src_work"; ss_recovery_unlock; return 1; }
        ss_recovery_info "Coordinated DNS/core recovery bundle created: $_src_destination"
        ss_recovery_info 'Included: core UCI, DNS UCI, local allow/block/temporary rules and normalized feed cache. Excluded: active firewall table, tunables runtime, active resolver fragments and external package configuration.'
        rm -rf "$_src_work"; ss_recovery_unlock
}
ss_recovery_dispatch() {
        case "${1:-}" in
                create) ss_recovery_create "${2:-}" ;;
                validate) [ -n "${2:-}" ] || { ss_recovery_err 'recovery validate requires an archive'; return 2; }; ss_recovery_prepare || return 1; ss_recovery_require_components || return 1; _srd_work="$SS_RECOVERY_WORK_DIR/validate.$$"; mkdir -p "$_srd_work" || return 1; ss_recovery_bundle_validate "$2" "$_srd_work" && ss_recovery_info 'Recovery archive validated; no live configuration was changed.'; _srd_rc=$?; rm -rf "$_srd_work"; return "$_srd_rc" ;;
                restore) [ -n "${2:-}" ] || { ss_recovery_err 'recovery restore requires an archive'; return 2; }; ss_recovery_restore "$2" ;;
                status) ss_recovery_status ;;
                rollback) ss_recovery_rollback ;;
                *) ss_recovery_err 'recovery requires create [NAME.tar.gz], validate ARCHIVE.tar.gz, restore ARCHIVE.tar.gz, status or rollback'; return 2 ;;
        esac
}
