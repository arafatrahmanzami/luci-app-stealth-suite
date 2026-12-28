#!/bin/sh
# Transactional, allowlisted UCI manager for fw4 zones and named forwardings.
# It never edits nftables directly and never writes another section implicitly.
SS_FM_UCI_BIN=${STEALTH_SUITE_FW4_MANAGER_UCI_BIN:-uci}
SS_FM_FW4_BIN=${STEALTH_SUITE_FW4_MANAGER_FW4_BIN:-fw4}
SS_FM_CONFIG=${STEALTH_SUITE_FW4_MANAGER_CONFIG:-/etc/config/firewall}
SS_FM_STATE_DIR=${STEALTH_SUITE_FW4_MANAGER_STATE_DIR:-/etc/stealth-suite/fw4-manager}
SS_FM_TMP=${STEALTH_SUITE_FW4_MANAGER_TMP:-/tmp/stealth-suite-fw4-manager}
SS_FM_LOCK=${STEALTH_SUITE_FW4_MANAGER_LOCK:-/var/lock/stealth-suite-fw4-manager.lock}
SS_FM_PENDING=${STEALTH_SUITE_FW4_MANAGER_PENDING:-$SS_FM_STATE_DIR/pending}
SS_FM_ACTIVE=${STEALTH_SUITE_FW4_MANAGER_ACTIVE:-$SS_FM_STATE_DIR/active}
SS_FM_BACKUP=${STEALTH_SUITE_FW4_MANAGER_BACKUP:-$SS_FM_STATE_DIR/firewall.pending.original}
SS_FM_ACTIVE_BACKUP=${STEALTH_SUITE_FW4_MANAGER_ACTIVE_BACKUP:-$SS_FM_STATE_DIR/firewall.confirmed.original}
SS_FM_WATCHDOG=${STEALTH_SUITE_FW4_MANAGER_WATCHDOG:-/usr/lib/stealth-suite/fw4-manager-watchdog.sh}

ss_fm_checksum() {
        [ -f "$SS_FM_CONFIG" ] && [ ! -L "$SS_FM_CONFIG" ] || return 1
        cksum "$SS_FM_CONFIG" | awk '{ print $1 ":" $2 }'
}

ss_fm_prepare() {
        umask 077
        for _path in "$SS_FM_STATE_DIR" "$SS_FM_TMP" "$SS_FM_LOCK" "$SS_FM_PENDING" "$SS_FM_ACTIVE" "$SS_FM_BACKUP" "$SS_FM_ACTIVE_BACKUP" "$SS_FM_CONFIG"; do
                [ ! -L "$_path" ] || { printf 'Refusing symlinked fw4 manager path: %s\n' "$_path" >&2; return 1; }
        done
        [ -f "$SS_FM_CONFIG" ] || { printf 'Firewall UCI file is unavailable; refusing fw4 management.\n' >&2; return 1; }
        mkdir -p "$SS_FM_STATE_DIR" "$SS_FM_TMP" || return 1
        chmod 700 "$SS_FM_STATE_DIR" "$SS_FM_TMP" 2>/dev/null || :
}

ss_fm_lock() {
        [ ! -L "$SS_FM_LOCK" ] || return 1
        mkdir "$SS_FM_LOCK" 2>/dev/null || {
                printf 'Another fw4 manager transaction is running or its lock needs inspection.\n' >&2
                return 1
        }
        printf '%s\n' "$$" > "$SS_FM_LOCK/pid" || { rmdir "$SS_FM_LOCK" 2>/dev/null || :; return 1; }
}

ss_fm_unlock() {
        rm -f "$SS_FM_LOCK/pid" 2>/dev/null || :
        rmdir "$SS_FM_LOCK" 2>/dev/null || :
}

ss_fm_valid_id() {
        case "$1" in ''|[!A-Za-z]*|*[!A-Za-z0-9_-]*) return 1 ;; esac
        awk -v value="$1" 'BEGIN { if (length(value) <= 16) exit 0; exit 1 }'
}

ss_fm_valid_zone_name() {
        case "$1" in ''|[!A-Za-z]*|*[!A-Za-z0-9_-]*) return 1 ;; esac
        awk -v value="$1" 'BEGIN { if (length(value) <= 11) exit 0; exit 1 }'
}

ss_fm_valid_policy() {
        case "$1" in ACCEPT|REJECT|DROP) return 0 ;; *) return 1 ;; esac
}

ss_fm_valid_bool() {
        case "$1" in 0|1) return 0 ;; *) return 1 ;; esac
}

ss_fm_valid_network_csv() {
        [ -n "$1" ] || return 1
        awk -F, '
                NF < 1 || NF > 8 { exit 1 }
                {
                        for (i = 1; i <= NF; i++) {
                                if ($i == "" || length($i) > 15 || $i !~ /^[A-Za-z0-9_.-]+$/) exit 1
                                for (j = 1; j < i; j++) if ($j == $i) exit 1
                        }
                }
        ' <<EOF_CSV
$1
EOF_CSV
}

ss_fm_section_exists() {
        _section=$1
        _type=$2
        "$SS_FM_UCI_BIN" -q show firewall 2>/dev/null | grep -Fx "firewall.$_section=$_type" >/dev/null 2>&1
}

ss_fm_any_section_exists() {
        _section=$1
        "$SS_FM_UCI_BIN" -q show firewall 2>/dev/null | grep -E "^firewall\.$_section=" >/dev/null 2>&1
}

ss_fm_zone_section() {
        _wanted=$1
        ss_fm_valid_zone_name "$_wanted" || return 1
        _sections=$("$SS_FM_UCI_BIN" -q show firewall 2>/dev/null | sed -n 's/^firewall\.\([^.=]*\)=zone$/\1/p') || return 1
        _count=0
        _found=
        for _section in $_sections; do
                case "$_section" in ''|*[!A-Za-z0-9_@\[\]-]*) return 1 ;; esac
                _name=$("$SS_FM_UCI_BIN" -q get "firewall.$_section.name" 2>/dev/null) || _name=
                if [ "$_name" = "$_wanted" ]; then _count=$((_count + 1)); _found=$_section; fi
        done
        [ "$_count" -eq 1 ] || return 1
        printf '%s\n' "$_found"
}

ss_fm_clean_config() {
        _changes=$("$SS_FM_UCI_BIN" -q changes firewall 2>/dev/null) || {
                printf 'Cannot inspect pending firewall UCI changes; refusing to write.\n' >&2
                return 1
        }
        [ -z "$_changes" ] || {
                printf 'Uncommitted firewall UCI edits exist. Commit or revert them before using the fw4 manager.\n' >&2
                return 1
        }
}

ss_fm_fw4_check() {
        command -v "$SS_FM_FW4_BIN" >/dev/null 2>&1 || { printf 'fw4 is unavailable.\n' >&2; return 1; }
        "$SS_FM_FW4_BIN" check || { printf 'fw4 check failed; the edit will not be activated.\n' >&2; return 1; }
}

ss_fm_fw4_reload() {
        "$SS_FM_FW4_BIN" reload || { printf 'fw4 reload failed.\n' >&2; return 1; }
}

ss_fm_token() {
        _token=$(od -An -N8 -tx1 /dev/urandom 2>/dev/null | tr -d ' \n')
        case "$_token" in ''|*[!a-f0-9]*) _token="$(date +%s)$$" ;; esac
        printf '%s\n' "$_token"
}

ss_fm_now() {
        if [ -r /proc/uptime ]; then awk '{ printf "%d\n", $1 }' /proc/uptime; else date +%s; fi
}

ss_fm_write_record() {
        _path=$1; _token=$2; _checksum=$3; _timeout=$4; _started=$5
        _tmp="$_path.tmp.$$"
        [ ! -e "$_tmp" ] && [ ! -L "$_tmp" ] || return 1
        printf '%s|%s|%s|%s\n' "$_token" "$_checksum" "$_timeout" "$_started" > "$_tmp" || return 1
        chmod 600 "$_tmp" || { rm -f "$_tmp"; return 1; }
        mv "$_tmp" "$_path" || { rm -f "$_tmp"; return 1; }
}

ss_fm_read_record() {
        _record=$1
        [ -f "$_record" ] && [ ! -L "$_record" ] || return 1
        IFS='|' read -r SS_FM_TOKEN SS_FM_EXPECTED SS_FM_TIMEOUT SS_FM_STARTED < "$_record" || return 1
        case "$SS_FM_TOKEN" in ''|*[!A-Za-z0-9_-]*) return 1 ;; esac
        case "$SS_FM_EXPECTED" in *[!0-9:]*) return 1 ;; esac
        case "$SS_FM_TIMEOUT:$SS_FM_STARTED" in *[!0-9:]*) return 1 ;; esac
        [ "$SS_FM_TIMEOUT" -ge 30 ] && [ "$SS_FM_TIMEOUT" -le 600 ] && [ "$SS_FM_STARTED" -ge 0 ] 2>/dev/null
}
ss_fm_restore_file() {
        _backup=${1:-$SS_FM_BACKUP}
        [ -f "$_backup" ] && [ ! -L "$_backup" ] || {
                printf 'The fw4 manager backup is missing or unsafe; refusing to restore.\n' >&2
                return 1
        }
        _tmp="${SS_FM_CONFIG}.stealth-suite.$$"
        [ ! -e "$_tmp" ] && [ ! -L "$_tmp" ] || return 1
        cp -p "$_backup" "$_tmp" && mv "$_tmp" "$SS_FM_CONFIG" || { rm -f "$_tmp"; return 1; }
        "$SS_FM_UCI_BIN" -q revert firewall >/dev/null 2>&1 || :
        ss_fm_fw4_check && ss_fm_fw4_reload || {
                printf 'Original firewall file was restored, but fw4 validation/reload failed; backup retained.\n' >&2
                return 1
        }
}

ss_fm_restore_record() {
        _record=$1; _expected_token=$2
        ss_fm_read_record "$_record" || { printf 'fw4 manager transaction record is missing, unsafe or malformed.\n' >&2; return 1; }
        [ -z "$_expected_token" ] || [ "$_expected_token" = "$SS_FM_TOKEN" ] || { printf 'fw4 manager transaction token mismatch.\n' >&2; return 1; }
        case "$_record" in
                "$SS_FM_ACTIVE") _record_backup=$SS_FM_ACTIVE_BACKUP ;;
                *) _record_backup=$SS_FM_BACKUP ;;
        esac
        _current=$(ss_fm_checksum) || return 1
        _original=$(cksum "$_record_backup" | awk '{ print $1 ":" $2 }') || return 1
        if [ "$_current" = "$SS_FM_EXPECTED" ]; then
                ss_fm_restore_file "$_record_backup" || return 1
        elif [ "$_current" = "$_original" ]; then
                # File restoration succeeded before an earlier reload failure.
                # Keep the journal and matching snapshot until retry succeeds.
                ss_fm_fw4_check && ss_fm_fw4_reload || {
                        printf 'Firewall file is restored, but fw4 validation/reload still fails; recovery journal retained.\n' >&2
                        return 1
                }
        else
                printf 'Firewall configuration changed after the Suite transaction; preserving the administrator edit and retaining the journal.\n' >&2
                return 1
        fi
        rm -f "$_record_backup" "$_record" || return 1
        printf 'Original firewall UCI configuration restored and fw4 reloaded.\n'
}
ss_fm_networks_available() {
        _section=$1
        _csv=$2
        [ -n "$_csv" ] || return 0
        _show=$("$SS_FM_UCI_BIN" -q show firewall 2>/dev/null) || return 1
        _old_ifs=$IFS; IFS=,
        for _network in $_csv; do
                _matches=$(printf '%s\n' "$_show" | grep -F ".network='$_network'" | grep -F -v "firewall.$_section.") || _matches=
                [ -z "$_matches" ] || {
                        IFS=$_old_ifs
                        printf 'Network %s is already assigned to another fw4 zone.\n' "$_network" >&2
                        return 1
                }
        done
        IFS=$_old_ifs
}

ss_fm_validate_zone_fields() {
        _id=$1; shift
        _count=0
        _ss_fm_seen_keys='|'
        for _pair in "$@"; do
                case "$_pair" in *=*) _key=${_pair%%=*}; _value=${_pair#*=} ;; *) return 1 ;; esac
                case "$_ss_fm_seen_keys" in *"|$_key|"*) return 1 ;; esac
                _ss_fm_seen_keys="$_ss_fm_seen_keys$_key|"
                _count=$((_count + 1))
                case "$_key" in
                        name) [ "$_value" = "$_id" ] || return 1 ;;
                        network) [ -z "$_value" ] || ss_fm_valid_network_csv "$_value" || return 1 ;;
                        input|output|forward) ss_fm_valid_policy "$_value" || return 1 ;;
                        masq|mtu_fix) ss_fm_valid_bool "$_value" || return 1 ;;
                        *) return 1 ;;
                esac
        done
        [ "$_count" -gt 0 ]
}

ss_fm_apply_zone_fields() {
        _section=$1; shift
        for _pair in "$@"; do
                _key=${_pair%%=*}; _value=${_pair#*=}
                if [ "$_key" = network ]; then
                        "$SS_FM_UCI_BIN" -q delete "firewall.$_section.network" 2>/dev/null || :
                        if [ -n "$_value" ]; then
                                _old_ifs=$IFS; IFS=,
                                for _network in $_value; do "$SS_FM_UCI_BIN" -q add_list "firewall.$_section.network=$_network" || { IFS=$_old_ifs; return 1; }; done
                                IFS=$_old_ifs
                        fi
                else
                        "$SS_FM_UCI_BIN" -q set "firewall.$_section.$_key=$_value" || return 1
                fi
        done
}

ss_fm_zone_change() {
        _action=$1; _id=$2; shift 2
        ss_fm_valid_zone_name "$_id" || { printf 'Zone name must start with a letter and be at most 11 safe characters.\n' >&2; return 1; }
        case "$_action" in
                create)
                        _section="ssz_$_id"
                        ss_fm_any_section_exists "$_section" && { printf 'Suite zone %s already exists.\n' "$_id" >&2; return 1; }
                        [ -n "$(ss_fm_zone_section "$_id" 2>/dev/null || :)" ] && { printf 'A zone named %s already exists.\n' "$_id" >&2; return 1; }
                        ss_fm_validate_zone_fields "$_id" "$@" || { printf 'Invalid zone fields. Allowed: network, input, output, forward, masq, mtu_fix; name must equal the zone ID.\n' >&2; return 1; }
                        _network=
                        for _pair in "$@"; do [ "${_pair%%=*}" != network ] || _network=${_pair#*=}; done
                        [ -n "$_network" ] || { printf 'A new zone requires at least one network.\n' >&2; return 1; }
                        ss_fm_networks_available "$_section" "$_network" || return 1
                        "$SS_FM_UCI_BIN" -q set "firewall.$_section=zone" || return 1
                        "$SS_FM_UCI_BIN" -q set "firewall.$_section.name=$_id" || return 1
                        "$SS_FM_UCI_BIN" -q set "firewall.$_section.input=DROP" || return 1
                        "$SS_FM_UCI_BIN" -q set "firewall.$_section.output=ACCEPT" || return 1
                        "$SS_FM_UCI_BIN" -q set "firewall.$_section.forward=DROP" || return 1
                        "$SS_FM_UCI_BIN" -q set "firewall.$_section.masq=0" || return 1
                        "$SS_FM_UCI_BIN" -q set "firewall.$_section.mtu_fix=0" || return 1
                        ss_fm_apply_zone_fields "$_section" "$@"
                        ;;
                set)
                        _section=$(ss_fm_zone_section "$_id") || { printf 'Zone %s is missing or ambiguous.\n' "$_id" >&2; return 1; }
                        ss_fm_validate_zone_fields "$_id" "$@" || { printf 'Invalid zone fields.\n' >&2; return 1; }
                        for _pair in "$@"; do
                                [ "${_pair%%=*}" != network ] || ss_fm_networks_available "$_section" "${_pair#*=}" || return 1
                        done
                        ss_fm_apply_zone_fields "$_section" "$@"
                        ;;
                delete)
                        [ "$#" -eq 0 ] || return 2
                        case "$_id" in lan|wan) printf 'Refusing to delete the built-in %s zone.\n' "$_id" >&2; return 1 ;; esac
                        _section=$(ss_fm_zone_section "$_id") || { printf 'Zone %s is missing or ambiguous.\n' "$_id" >&2; return 1; }
                        if "$SS_FM_UCI_BIN" -q show firewall 2>/dev/null | grep -E "\\.(src|dest)='$_id'$" >/dev/null 2>&1; then
                                printf 'Zone %s is referenced by another firewall section; remove or retarget those references first.\n' "$_id" >&2
                                return 1
                        fi
                        "$SS_FM_UCI_BIN" -q delete "firewall.$_section"
                        ;;
                *) return 2 ;;
        esac
}

ss_fm_zone_exists() {
        [ -n "$(ss_fm_zone_section "$1" 2>/dev/null || :)" ]
}

ss_fm_forwarding_change() {
        _action=$1; _id=$2; shift 2
        ss_fm_valid_id "$_id" || { printf 'Forwarding ID must start with a letter and contain at most 16 safe characters.\n' >&2; return 1; }
        _section="ssf_$_id"
        case "$_action" in
                create)
                        ss_fm_any_section_exists "$_section" && { printf 'Suite forwarding %s already exists.\n' "$_id" >&2; return 1; }
                        _src=
                        _dest=
                        _ss_fm_seen_keys='|'
                        for _pair in "$@"; do
                                case "$_pair" in src=*) _key=src; _src=${_pair#src=} ;; dest=*) _key=dest; _dest=${_pair#dest=} ;; *) return 1 ;; esac
                                case "$_ss_fm_seen_keys" in *"|$_key|"*) return 1 ;; esac
                                _ss_fm_seen_keys="$_ss_fm_seen_keys$_key|"
                        done
                        ss_fm_valid_zone_name "$_src" && ss_fm_valid_zone_name "$_dest" && [ "$_src" != "$_dest" ] || { printf 'Forwarding requires distinct valid src and dest zones.\n' >&2; return 1; }
                        ss_fm_zone_exists "$_src" && ss_fm_zone_exists "$_dest" || { printf 'Both forwarding zones must exist.\n' >&2; return 1; }
                        [ "$#" -eq 2 ] || return 1
                        "$SS_FM_UCI_BIN" -q set "firewall.$_section=forwarding" || return 1
                        "$SS_FM_UCI_BIN" -q set "firewall.$_section.src=$_src" || return 1
                        "$SS_FM_UCI_BIN" -q set "firewall.$_section.dest=$_dest"
                        ;;
                set)
                        ss_fm_section_exists "$_section" forwarding || { printf 'Suite forwarding %s is missing.\n' "$_id" >&2; return 1; }
                        _src=$("$SS_FM_UCI_BIN" -q get "firewall.$_section.src" 2>/dev/null) || _src=
                        _dest=$("$SS_FM_UCI_BIN" -q get "firewall.$_section.dest" 2>/dev/null) || _dest=
                        [ "$#" -gt 0 ] || return 2
                        _ss_fm_seen_keys='|'
                        for _pair in "$@"; do
                                case "$_pair" in
                                        src=*) _key=src; _src=${_pair#src=} ;;
                                        dest=*) _key=dest; _dest=${_pair#dest=} ;;
                                        *) return 1 ;;
                                esac
                                case "$_ss_fm_seen_keys" in *"|$_key|"*) return 1 ;; esac
                                _ss_fm_seen_keys="$_ss_fm_seen_keys$_key|"
                        done
                        ss_fm_valid_zone_name "$_src" && ss_fm_valid_zone_name "$_dest" && [ "$_src" != "$_dest" ] || return 1
                        ss_fm_zone_exists "$_src" && ss_fm_zone_exists "$_dest" || { printf 'Both forwarding zones must exist.\n' >&2; return 1; }
                        for _pair in "$@"; do
                                _key=${_pair%%=*}; _value=${_pair#*=}
                                "$SS_FM_UCI_BIN" -q set "firewall.$_section.$_key=$_value" || return 1
                        done
                        ;;
                delete)
                        [ "$#" -eq 0 ] || return 2
                        ss_fm_section_exists "$_section" forwarding || { printf 'Suite forwarding %s is missing.\n' "$_id" >&2; return 1; }
                        "$SS_FM_UCI_BIN" -q delete "firewall.$_section"
                        ;;
                *) return 2 ;;
        esac
}

ss_fm_defaults_section() {
        _sections=$("$SS_FM_UCI_BIN" -q show firewall 2>/dev/null | sed -n 's/^firewall\.\([^.=]*\)=defaults$/\1/p') || return 1
        _count=0
        _found=
        for _section in $_sections; do
                case "$_section" in ''|*[!A-Za-z0-9_@\[\]-]*) return 1 ;; esac
                _count=$((_count + 1))
                _found=$_section
        done
        [ "$_count" -eq 1 ] || {
                printf 'Exactly one firewall defaults section is required; found %s.\n' "$_count" >&2
                return 1
        }
        printf '%s\n' "$_found"
}

ss_fm_offload_get() {
        _section=$1
        _option=$2
        _value=$("$SS_FM_UCI_BIN" -q get "firewall.$_section.$_option" 2>/dev/null) || _value=
        [ -n "$_value" ] || _value=0
        ss_fm_valid_bool "$_value" || {
                printf 'Firewall defaults option %s is not a valid 0/1 value.\n' "$_option" >&2
                return 1
        }
        printf '%s\n' "$_value"
}

ss_fm_offload_change() {
        _action=$1
        _id=$2
        shift 2
        [ "$_action" = set ] && [ "$_id" = defaults ] || {
                printf 'Flow offload supports only: offload set defaults software=0|1 hardware=0|1.\n' >&2
                return 1
        }
        [ "$#" -gt 0 ] || { printf 'Specify software=0|1 and/or hardware=0|1.\n' >&2; return 1; }
        _section=$(ss_fm_defaults_section) || return 1
        _software=$(ss_fm_offload_get "$_section" flow_offloading) || return 1
        _hardware=$(ss_fm_offload_get "$_section" flow_offloading_hw) || return 1
        _seen='|'
        for _pair in "$@"; do
                case "$_pair" in *=*) _key=${_pair%%=*}; _value=${_pair#*=} ;; *) return 1 ;; esac
                case "$_seen" in *"|$_key|"*) printf 'Duplicate flow-offload option: %s.\n' "$_key" >&2; return 1 ;; esac
                _seen="$_seen$_key|"
                case "$_key" in
                        software) ss_fm_valid_bool "$_value" || { printf 'software must be 0 or 1.\n' >&2; return 1; }; _software=$_value ;;
                        hardware) ss_fm_valid_bool "$_value" || { printf 'hardware must be 0 or 1.\n' >&2; return 1; }; _hardware=$_value ;;
                        *) printf 'Unsupported flow-offload option: %s.\n' "$_key" >&2; return 1 ;;
                esac
        done
        [ "$_hardware" != 1 ] || [ "$_software" = 1 ] || {
                printf 'Hardware flow offload requires software flow offload. To disable both, set software=0 hardware=0 together.\n' >&2
                return 1
        }
        for _pair in "$@"; do
                _key=${_pair%%=*}
                _value=${_pair#*=}
                case "$_key" in
                        software) "$SS_FM_UCI_BIN" -q set "firewall.$_section.flow_offloading=$_value" || return 1 ;;
                        hardware) "$SS_FM_UCI_BIN" -q set "firewall.$_section.flow_offloading_hw=$_value" || return 1 ;;
                esac
        done
}

ss_fm_offload_status() {
        _section=$(ss_fm_defaults_section 2>/dev/null) || {
                printf 'Flow offload UCI defaults: unavailable (missing or ambiguous defaults section)\n'
                return 0
        }
        _software=$(ss_fm_offload_get "$_section" flow_offloading 2>/dev/null) || _software=unknown
        _hardware=$(ss_fm_offload_get "$_section" flow_offloading_hw 2>/dev/null) || _hardware=unknown
        printf 'Flow offload UCI request: software=%s hardware=%s\n' "$_software" "$_hardware"
}
ss_fm_change() {
        _kind=$1; _action=$2; _id=$3; shift 3
        case "$_kind" in
                zone) ss_fm_zone_change "$_action" "$_id" "$@" ;;
                forwarding) ss_fm_forwarding_change "$_action" "$_id" "$@" ;;
                redirect|nat) ss_fmn_change "$_kind" "$_action" "$_id" "$@" ;;
                rule) ss_fmr_change "$_action" "$_id" "$@" ;;
                offload) ss_fm_offload_change "$_action" "$_id" "$@" ;;
                *) printf 'fw4 manager supports zones, forwardings, typed filter rules, redirects, SNAT and flow-offload defaults only.\n' >&2; return 2 ;;
        esac
}

ss_fm_apply() {
        ss_fm_prepare && ss_fm_lock || return 1
        if [ -e "$SS_FM_PENDING" ] || [ -e "$SS_FM_BACKUP" ]; then
                printf 'A fw4 manager transaction is pending or its snapshot needs recovery.\n' >&2
                ss_fm_unlock; return 1
        fi
        ss_fm_clean_config || { ss_fm_unlock; return 1; }
        if [ -e "$SS_FM_ACTIVE" ]; then
                ss_fm_read_record "$SS_FM_ACTIVE" || { printf 'The confirmed fw4 manager record is invalid; refusing to replace it.\n' >&2; ss_fm_unlock; return 1; }
                _active_checksum=$(ss_fm_checksum) || { ss_fm_unlock; return 1; }
                [ "$_active_checksum" = "$SS_FM_EXPECTED" ] || { printf 'Firewall configuration drifted since confirmation; preserving the active record and administrator edit.\n' >&2; ss_fm_unlock; return 1; }
                [ -f "$SS_FM_ACTIVE_BACKUP" ] && [ ! -L "$SS_FM_ACTIVE_BACKUP" ] || {
                        printf 'The confirmed transaction backup is missing or unsafe; refusing to continue.\n' >&2
                        ss_fm_unlock; return 1
                }
        elif [ -e "$SS_FM_ACTIVE_BACKUP" ]; then
                printf 'A confirmed firewall snapshot exists without its transaction record; manual recovery is required.\n' >&2
                ss_fm_unlock; return 1
        fi
        _timeout=${STEALTH_SUITE_FW4_MANAGER_CONFIRM_TIMEOUT:-90}
        case "$_timeout" in ''|*[!0-9]*) printf 'Invalid fw4 manager confirmation timeout.\n' >&2; ss_fm_unlock; return 1 ;; esac
        [ "$_timeout" -ge 30 ] && [ "$_timeout" -le 600 ] || { printf 'fw4 manager confirmation timeout must be 30-600 seconds.\n' >&2; ss_fm_unlock; return 1; }
        ss_fm_fw4_check || { ss_fm_unlock; return 1; }

        # Snapshot the committed file before staging. Pending and confirmed
        # snapshots are separate so failed changes preserve the last restore point.
        _snapshot_tmp=$(mktemp "${SS_FM_BACKUP}.next.XXXXXX") || {
                printf 'Could not create a unique firewall snapshot; refusing to stage the edit.\n' >&2
                ss_fm_unlock; return 1
        }
        cp -p "$SS_FM_CONFIG" "$_snapshot_tmp" || {
                rm -f "$_snapshot_tmp"
                ss_fm_unlock; return 1
        }
        "$SS_FM_UCI_BIN" -q revert firewall >/dev/null 2>&1 || :
        if ! ss_fm_change "$@"; then
                "$SS_FM_UCI_BIN" -q revert firewall >/dev/null 2>&1 || :
                rm -f "$_snapshot_tmp"
                ss_fm_unlock; return 1
        fi
        if ! mv "$_snapshot_tmp" "$SS_FM_BACKUP"; then
                "$SS_FM_UCI_BIN" -q revert firewall >/dev/null 2>&1 || :
                rm -f "$_snapshot_tmp"
                ss_fm_unlock; return 1
        fi
        if ! "$SS_FM_UCI_BIN" -q commit firewall; then
                "$SS_FM_UCI_BIN" -q revert firewall >/dev/null 2>&1 || :
                if ss_fm_restore_file "$SS_FM_BACKUP"; then rm -f "$SS_FM_BACKUP"; else printf 'Firewall recovery backup retained at %s.\n' "$SS_FM_BACKUP" >&2; fi
                ss_fm_unlock; return 1
        fi
        _new_checksum=$(ss_fm_checksum) || {
                if ss_fm_restore_file "$SS_FM_BACKUP"; then rm -f "$SS_FM_BACKUP"; else printf 'Could not checksum committed firewall config; recovery backup retained at %s.\n' "$SS_FM_BACKUP" >&2; fi
                ss_fm_unlock; return 1
        }
        _old_checksum=$(cksum "$SS_FM_BACKUP" | awk '{ print $1 ":" $2 }')
        [ "$_new_checksum" != "$_old_checksum" ] || {
                printf 'The requested fw4 edit did not change the committed configuration.\n' >&2
                rm -f "$SS_FM_BACKUP"; ss_fm_unlock; return 1
        }
        _token=$(ss_fm_token)
        _started=$(ss_fm_now)
        case "$_started" in ''|*[!0-9]*)
                if ss_fm_restore_file "$SS_FM_BACKUP"; then rm -f "$SS_FM_BACKUP"; else printf 'Could not read a transaction timestamp; recovery backup retained at %s.\n' "$SS_FM_BACKUP" >&2; fi
                ss_fm_unlock; return 1
                ;;
        esac
        ss_fm_write_record "$SS_FM_PENDING" "$_token" "$_new_checksum" "$_timeout" "$_started" || {
                if ss_fm_restore_file "$SS_FM_BACKUP"; then rm -f "$SS_FM_BACKUP"; else printf 'Could not write rollback journal; recovery backup retained at %s.\n' "$SS_FM_BACKUP" >&2; fi
                ss_fm_unlock; return 1
        }
        if ! ss_fm_fw4_check; then
                ss_fm_restore_record "$SS_FM_PENDING" "$_token" || :
                ss_fm_unlock; return 1
        fi
        if [ "${STEALTH_SUITE_FM_DISABLE_WATCHDOG:-0}" != 1 ]; then
                _ready="$SS_FM_TMP/watchdog-$_token.ready"
                rm -f "$_ready"
                STEALTH_SUITE_CLI_BIN=${STEALTH_SUITE_CLI_BIN:-/usr/sbin/stealth-suite} nohup "$SS_FM_WATCHDOG" "$_token" "$_timeout" "$_ready" >/dev/null 2>&1 </dev/null &
                sleep 1
                if ! grep -Fx "$_token" "$_ready" >/dev/null 2>&1; then
                        rm -f "$_ready"
                        printf 'Could not start fw4 manager rollback watchdog; restoring now.\n' >&2
                        ss_fm_restore_record "$SS_FM_PENDING" "$_token" || :
                        ss_fm_unlock; return 1
                fi
                rm -f "$_ready"
        fi
        if ! ss_fm_fw4_reload; then
                ss_fm_restore_record "$SS_FM_PENDING" "$_token" || :
                ss_fm_unlock; return 1
        fi
        ss_fm_unlock
        printf 'fw4 %s %s transaction applied. Confirm within %s seconds or it will roll back.\n' "$1" "$3" "$_timeout"
        printf 'Run: stealth-suite fw4-manager confirm\n'
}
ss_fm_confirm() {
        ss_fm_prepare && ss_fm_lock || return 1
        ss_fm_read_record "$SS_FM_PENDING" || { printf 'No valid fw4 manager transaction is pending.\n' >&2; ss_fm_unlock; return 1; }
        [ -f "$SS_FM_BACKUP" ] && [ ! -L "$SS_FM_BACKUP" ] || { printf 'Pending firewall snapshot is missing or unsafe.\n' >&2; ss_fm_unlock; return 1; }
        _expected=
        [ "$#" -lt 1 ] || _expected=$1
        [ -z "$_expected" ] || [ "$_expected" = "$SS_FM_TOKEN" ] || { ss_fm_unlock; return 1; }
        _now=$(ss_fm_now)
        if [ "$_now" -gt "$((SS_FM_STARTED + SS_FM_TIMEOUT))" ]; then
                printf 'Confirmation deadline expired; rolling back.\n' >&2
                ss_fm_restore_record "$SS_FM_PENDING" "$SS_FM_TOKEN"
                _rc=$?; ss_fm_unlock; return "$_rc"
        fi
        _current=$(ss_fm_checksum) || { ss_fm_unlock; return 1; }
        [ "$_current" = "$SS_FM_EXPECTED" ] || { printf 'Firewall configuration drifted; refusing confirmation.\n' >&2; ss_fm_unlock; return 1; }
        ss_fm_fw4_check || { ss_fm_unlock; return 1; }

        _next=$(mktemp "${SS_FM_ACTIVE_BACKUP}.next.XXXXXX") || { ss_fm_unlock; return 1; }
        cp -p "$SS_FM_BACKUP" "$_next" || { rm -f "$_next"; ss_fm_unlock; return 1; }
        _previous=
        if [ -e "$SS_FM_ACTIVE_BACKUP" ]; then
                [ -f "$SS_FM_ACTIVE_BACKUP" ] && [ ! -L "$SS_FM_ACTIVE_BACKUP" ] || { rm -f "$_next"; ss_fm_unlock; return 1; }
                _previous=$(mktemp "${SS_FM_ACTIVE_BACKUP}.previous.XXXXXX") || { rm -f "$_next"; ss_fm_unlock; return 1; }
                if ! mv "$SS_FM_ACTIVE_BACKUP" "$_previous"; then
                        rm -f "$_next" "$_previous"; ss_fm_unlock; return 1
                fi
        fi
        if ! mv "$_next" "$SS_FM_ACTIVE_BACKUP"; then
                [ -z "$_previous" ] || mv "$_previous" "$SS_FM_ACTIVE_BACKUP"
                rm -f "$_next"; ss_fm_unlock; return 1
        fi
        if ! mv "$SS_FM_PENDING" "$SS_FM_ACTIVE"; then
                rm -f "$SS_FM_ACTIVE_BACKUP"
                [ -z "$_previous" ] || mv "$_previous" "$SS_FM_ACTIVE_BACKUP"
                ss_fm_unlock; return 1
        fi
        [ -z "$_previous" ] || rm -f "$_previous"
        rm -f "$SS_FM_BACKUP" || { printf 'Confirmed transaction is active, but obsolete pending snapshot needs cleanup.\n' >&2; ss_fm_unlock; return 1; }
        ss_fm_unlock
        printf 'fw4 manager transaction confirmed; previous confirmed snapshot replaced.\n'
}
ss_fm_rollback() {
        ss_fm_prepare && ss_fm_lock || return 1
        _expected=
        [ "$#" -lt 1 ] || _expected=$1
        ss_fm_restore_record "$SS_FM_PENDING" "$_expected"
        _rc=$?; ss_fm_unlock; return "$_rc"
}

ss_fm_restore() {
        ss_fm_prepare && ss_fm_lock || return 1
        _expected=
        [ "$#" -lt 1 ] || _expected=$1
        ss_fm_restore_record "$SS_FM_ACTIVE" "$_expected"
        _rc=$?; ss_fm_unlock; return "$_rc"
}

ss_fm_boot() {
        [ -e "$SS_FM_PENDING" ] || { printf 'No pending fw4 manager rollback exists.\n'; return 0; }
        ss_fm_rollback ""
}

ss_fm_status() {
        ss_fm_prepare || return 1
        printf 'Suite fw4 UCI manager\n'
        printf 'Managed objects: zones, forwardings, filter rules, DNAT redirects, SNAT/masquerade and flow-offload defaults\n'
        ss_fm_offload_status
        if [ -r "$SS_FM_PENDING" ]; then
                ss_fm_read_record "$SS_FM_PENDING" || { printf 'Pending transaction: invalid\n'; return 1; }
                printf 'Transaction: pending confirmation (%s seconds)\n' "$SS_FM_TIMEOUT"
        elif [ -r "$SS_FM_ACTIVE" ]; then
                ss_fm_read_record "$SS_FM_ACTIVE" || { printf 'Active transaction: invalid\n'; return 1; }
                printf 'Transaction: confirmed; explicit restore available\n'
        elif [ -e "$SS_FM_BACKUP" ] || [ -e "$SS_FM_ACTIVE_BACKUP" ]; then
                printf 'Transaction: recovery required (orphan backup retained)\n'
        else
                printf 'Transaction: none\n'
        fi
        printf 'Firewall config checksum: %s\n' "$(ss_fm_checksum 2>/dev/null || printf unavailable)"
}

ss_fm_dispatch() {
        _command=${1:-status}; shift 1 2>/dev/null || :
        case "$_command" in
                status) ss_fm_status ;;
                zone|forwarding|rule|redirect|nat|offload)
                        _kind=$_command
                        _action=${1:-}; _id=${2:-}
                        [ -n "$_action" ] && [ -n "$_id" ] || { printf 'Usage: stealth-suite fw4-manager %s create|set|delete ID [key=value ...]\n' "$_kind" >&2; return 2; }
                        shift 2
                        ss_fm_apply "$_kind" "$_action" "$_id" "$@"
                        ;;
                confirm) ss_fm_confirm "${1:-}" ;;
                rollback) ss_fm_rollback "${1:-}" ;;
                restore) ss_fm_restore "${1:-}" ;;
                boot) ss_fm_boot ;;
                *) printf 'fw4-manager requires status, zone, forwarding, rule, redirect, nat, offload, confirm, rollback, restore or boot.\n' >&2; return 2 ;;
        esac
}
