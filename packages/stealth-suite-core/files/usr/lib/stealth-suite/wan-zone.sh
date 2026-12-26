#!/bin/sh
# Narrow fw4 zone input-policy manager.
# It changes only one named zone's input option and never edits rules/forwardings.
SS_WZ_UCI_BIN=${STEALTH_SUITE_WAN_ZONE_UCI_BIN:-uci}
SS_WZ_FW4_BIN=${STEALTH_SUITE_WAN_ZONE_FW4_BIN:-fw4}
SS_WZ_STATE_DIR=${STEALTH_SUITE_WAN_ZONE_STATE_DIR:-/etc/stealth-suite/wan-zone}
SS_WZ_TMP=${STEALTH_SUITE_WAN_ZONE_TMP:-/tmp/stealth-suite-wan-zone}
SS_WZ_LOCK=${STEALTH_SUITE_WAN_ZONE_LOCK:-/var/lock/stealth-suite-wan-zone.lock}
SS_WZ_PENDING=${STEALTH_SUITE_WAN_ZONE_PENDING:-$SS_WZ_STATE_DIR/pending}
SS_WZ_ACTIVE=${STEALTH_SUITE_WAN_ZONE_ACTIVE:-$SS_WZ_STATE_DIR/active}
SS_WZ_WATCHDOG=${STEALTH_SUITE_WAN_ZONE_WATCHDOG:-/usr/lib/stealth-suite/wan-zone-watchdog.sh}
ss_wz_get() {
        _section=$1
        _option=$2
        _default=$3
        _value=$("$SS_WZ_UCI_BIN" -q get "stealth-suite.$_section.$_option" 2>/dev/null) || _value=
        [ -n "$_value" ] && { printf '%s\n' "$_value"; return 0; }
        printf '%s\n' "$_default"
}

ss_wz_valid_zone_name() {
        case "$1" in ''|[!A-Za-z]*|*[!A-Za-z0-9_-]*) return 1 ;; esac
        awk -v value="$1" 'BEGIN { if (length(value) <= 11) exit 0; exit 1 }'
}

ss_wz_valid_section_id() {
        case "$1" in
                @zone\[*\])
                        _index=$(printf '%s\n' "$1" | sed -n 's/^@zone\[\([0-9][0-9]*\)\]$/\1/p')
                        [ -n "$_index" ] || return 1
                        ;;
                ''|*[!A-Za-z0-9_-]*) return 1 ;;
        esac
        awk -v value="$1" 'BEGIN { if (length(value) <= 32) exit 0; exit 1 }'
}

ss_wz_valid_policy() {
        case "$1" in DROP|REJECT) return 0 ;; *) return 1 ;; esac
}

ss_wz_monotonic_seconds() {
        if [ -r /proc/uptime ]; then
                awk '{ printf "%d\n", $1 }' /proc/uptime
        else
                date +%s
        fi
}

ss_wz_prepare() {
        umask 077
        for _dir in "$SS_WZ_STATE_DIR" "$SS_WZ_TMP"; do
                [ ! -L "$_dir" ] || { printf 'Refusing symlinked WAN-zone state path: %s\n' "$_dir" >&2; return 1; }
        done
        for _path in "$SS_WZ_LOCK" "$SS_WZ_PENDING" "$SS_WZ_ACTIVE"; do
                [ ! -L "$_path" ] || { printf 'Refusing symlinked WAN-zone transaction path: %s\n' "$_path" >&2; return 1; }
        done
        mkdir -p "$SS_WZ_STATE_DIR" "$SS_WZ_TMP" || return 1
        chmod 700 "$SS_WZ_STATE_DIR" "$SS_WZ_TMP" 2>/dev/null || :
}

ss_wz_lock() {
        [ ! -L "$SS_WZ_LOCK" ] || return 1
        mkdir "$SS_WZ_LOCK" 2>/dev/null || {
                printf 'Another WAN-zone transaction is running or its lock needs inspection.\n' >&2
                return 1
        }
        printf '%s\n' "$$" > "$SS_WZ_LOCK/pid" || {
                rmdir "$SS_WZ_LOCK" 2>/dev/null || :
                return 1
        }
}

ss_wz_unlock() {
        rm -f "$SS_WZ_LOCK/pid" 2>/dev/null || :
        rmdir "$SS_WZ_LOCK" 2>/dev/null || :
}

ss_wz_zone_section() {
        _wanted_zone=$1
        ss_wz_valid_zone_name "$_wanted_zone" || {
                printf 'Invalid fw4 zone name; use a letter followed by at most ten letters, digits, underscores or hyphens.\n' >&2
                return 1
        }
        _sections=$("$SS_WZ_UCI_BIN" -q show firewall 2>/dev/null |
                sed -n 's/^firewall\.\(.*\)=zone$/\1/p') || return 1
        _match_count=0
        _matched_section=
        for _candidate in $_sections; do
                ss_wz_valid_section_id "$_candidate" || {
                        printf 'Refusing an unexpected firewall zone section identifier.\n' >&2
                        return 1
                }
                _candidate_name=$("$SS_WZ_UCI_BIN" -q get "firewall.$_candidate.name" 2>/dev/null) || _candidate_name=
                if [ "$_candidate_name" = "$_wanted_zone" ]; then
                        _match_count=$((_match_count + 1))
                        _matched_section=$_candidate
                fi
        done
        [ "$_match_count" -eq 1 ] || {
                if [ "$_match_count" -gt 1 ]; then
                        printf 'More than one fw4 zone is named %s; refusing an ambiguous edit.\n' "$_wanted_zone" >&2
                else
                        printf 'No fw4 zone is named %s.\n' "$_wanted_zone" >&2
                fi
                return 1
        }
        printf '%s\n' "$_matched_section"
}

ss_wz_current_policy() {
        _section=$1
        _policy=$("$SS_WZ_UCI_BIN" -q get "firewall.$_section.input" 2>/dev/null) || _policy=
        [ -n "$_policy" ] || _policy=__unset__
        case "$_policy" in ACCEPT|REJECT|DROP|__unset__) ;; *)
                printf 'Zone input policy has an unexpected value; refusing to modify it.\n' >&2
                return 1
                ;;
        esac
        printf '%s\n' "$_policy"
}
ss_wz_require_clean_config() {
        _pending_changes=$("$SS_WZ_UCI_BIN" -q changes firewall 2>/dev/null) || {
                printf 'Cannot inspect pending firewall UCI changes; refusing to write.\n' >&2
                return 1
        }
        [ -z "$_pending_changes" ] || {
                printf 'Pending firewall UCI edits exist; save or revert them before applying a WAN-zone policy.\n' >&2
                return 1
        }
}

ss_wz_set_policy() {
        _section=$1
        _policy=$2
        ss_wz_valid_section_id "$_section" || return 1
        ss_wz_require_clean_config || return 1
        case "$_policy" in
                ACCEPT|REJECT|DROP)
                        "$SS_WZ_UCI_BIN" -q set "firewall.$_section.input=$_policy" || return 1
                        ;;
                __unset__)
                        "$SS_WZ_UCI_BIN" -q delete "firewall.$_section.input" 2>/dev/null || :
                        ;;
                *) return 1 ;;
        esac
        "$SS_WZ_UCI_BIN" -q commit firewall || return 1
        _actual=$(ss_wz_current_policy "$_section") || return 1
        [ "$_actual" = "$_policy" ] || {
                printf 'Committed fw4 zone input policy does not match the requested transaction value.\n' >&2
                return 1
        }
}

ss_wz_fw4_check() {
        command -v "$SS_WZ_FW4_BIN" >/dev/null 2>&1 || {
                printf 'fw4 is not available; no WAN-zone change was made.\n' >&2
                return 1
        }
        "$SS_WZ_FW4_BIN" check || {
                printf 'fw4 check failed; the configuration must pass before it is reloaded.\n' >&2
                return 1
        }
}

ss_wz_fw4_reload() {
        "$SS_WZ_FW4_BIN" reload || {
                printf 'fw4 reload failed; the transaction record is retained for safe recovery.\n' >&2
                return 1
        }
}

ss_wz_validate_config() {
        [ "$(ss_wz_get wan_zone enabled 0)" = 1 ] || {
                printf 'The fw4 WAN-zone policy module is disabled in Stealth Suite.\n' >&2
                return 1
        }
        _zone=$(ss_wz_get wan_zone zone wan)
        SS_WZ_TARGET_POLICY=$(ss_wz_get wan_zone input_policy DROP)
        _timeout=$(ss_wz_get wan_zone confirm_timeout 90)
        ss_wz_valid_zone_name "$_zone" || { printf 'Invalid selected fw4 zone name.\n' >&2; return 1; }
        ss_wz_valid_policy "$SS_WZ_TARGET_POLICY" || { printf 'Only DROP or REJECT may be applied; ACCEPT is not offered by this hardening module.\n' >&2; return 1; }
        case "$_timeout" in ''|*[!0-9]*) printf 'Invalid WAN-zone confirmation timeout.\n' >&2; return 1 ;; esac
        [ "$_timeout" -ge 30 ] && [ "$_timeout" -le 600 ] || {
                printf 'WAN-zone confirmation timeout must be 30-600 seconds.\n' >&2
                return 1
        }
        _section=$(ss_wz_zone_section "$_zone") || return 1
        _current=$(ss_wz_current_policy "$_section") || return 1
        ss_wz_fw4_check || return 1
        printf 'Valid: fw4 zone %s input policy %s (current: %s); fw4 check passed. No configuration was changed.\n' "$_zone" "$SS_WZ_TARGET_POLICY" "$_current"
}

ss_wz_write_record() {
        _path=$1
        _token=$2
        _zone=$3
        _section=$4
        _original=$5
        _applied=$6
        _timeout=$7
        _started=$8
        _tmp="$_path.tmp.$$"
        [ ! -e "$_tmp" ] && [ ! -L "$_tmp" ] || return 1
        printf '%s|%s|%s|%s|%s|%s|%s\n' "$_token" "$_zone" "$_section" "$_original" "$_applied" "$_timeout" "$_started" > "$_tmp" || return 1
        chmod 600 "$_tmp" || { rm -f "$_tmp"; return 1; }
        mv "$_tmp" "$_path" || { rm -f "$_tmp"; return 1; }
}

ss_wz_read_record() {
        _record=$1
        [ ! -L "$_record" ] && [ -f "$_record" ] || return 1
        IFS='|' read -r SS_WZ_TOKEN SS_WZ_ZONE SS_WZ_SECTION SS_WZ_ORIGINAL SS_WZ_APPLIED SS_WZ_TIMEOUT SS_WZ_STARTED < "$_record" || return 1
        case "$SS_WZ_TOKEN" in ''|*[!A-Za-z0-9_-]*) return 1 ;; esac
        awk -v value="$SS_WZ_TOKEN" 'BEGIN { if (length(value) <= 80) exit 0; exit 1 }' || return 1
        ss_wz_valid_zone_name "$SS_WZ_ZONE" && ss_wz_valid_section_id "$SS_WZ_SECTION" || return 1
        case "$SS_WZ_ORIGINAL" in ACCEPT|REJECT|DROP|__unset__) ;; *) return 1 ;; esac
        ss_wz_valid_policy "$SS_WZ_APPLIED" || return 1
        case "$SS_WZ_TIMEOUT:$SS_WZ_STARTED" in *[!0-9:]*) return 1 ;; esac
        [ "$SS_WZ_TIMEOUT" -ge 30 ] && [ "$SS_WZ_TIMEOUT" -le 600 ] && [ "$SS_WZ_STARTED" -ge 0 ] 2>/dev/null
}

ss_wz_token() {
        _token=$(od -An -N8 -tx1 /dev/urandom 2>/dev/null | tr -d ' \n')
        case "$_token" in ''|*[!a-f0-9]*) _token="$(date +%s)$$" ;; esac
        printf '%s\n' "$_token"
}

ss_wz_restore_record() {
        _record=$1
        _expected_token=$2
        ss_wz_read_record "$_record" || {
                printf 'WAN-zone transaction record is missing, unsafe or malformed.\n' >&2
                return 1
        }
        [ -z "$_expected_token" ] || [ "$_expected_token" = "$SS_WZ_TOKEN" ] || {
                printf 'WAN-zone transaction token mismatch.\n' >&2
                return 1
        }
        _section=$(ss_wz_zone_section "$SS_WZ_ZONE") || return 1
        _current=$(ss_wz_current_policy "$_section") || return 1
        if [ "$_current" = "$SS_WZ_APPLIED" ]; then
                ss_wz_set_policy "$_section" "$SS_WZ_ORIGINAL" || {
                        printf 'Could not restore the original fw4 zone input option; journal retained.\n' >&2
                        return 1
                }
        elif [ "$_current" != "$SS_WZ_ORIGINAL" ]; then
                printf 'fw4 zone input policy changed after Stealth Suite applied it; refusing to overwrite the administrator change. Journal retained.\n' >&2
                return 1
        fi
        ss_wz_fw4_check || return 1
        ss_wz_fw4_reload || return 1
        rm -f "$_record" || {
                printf 'Policy restored, but the transaction record could not be removed.\n' >&2
                return 1
        }
        printf 'fw4 zone %s input policy restored to %s; fw4 reloaded.\n' "$SS_WZ_ZONE" "$SS_WZ_ORIGINAL"
}

ss_wz_apply() {
        ss_wz_prepare || return 1
        ss_wz_lock || return 1
        if [ -e "$SS_WZ_PENDING" ] || [ -e "$SS_WZ_ACTIVE" ]; then
                printf 'A WAN-zone policy is already pending or confirmed; confirm, roll back or restore it first.\n' >&2
                ss_wz_unlock
                return 1
        fi
        [ "$(ss_wz_get wan_zone enabled 0)" = 1 ] || {
                printf 'Enable the fw4 WAN-zone policy module before applying.\n' >&2
                ss_wz_unlock
                return 1
        }
        ss_wz_require_clean_config || { ss_wz_unlock; return 1; }
        _zone=$(ss_wz_get wan_zone zone wan)
        SS_WZ_TARGET_POLICY=$(ss_wz_get wan_zone input_policy DROP)
        _timeout=$(ss_wz_get wan_zone confirm_timeout 90)
        if ! ss_wz_valid_zone_name "$_zone" || ! ss_wz_valid_policy "$SS_WZ_TARGET_POLICY"; then
                printf 'Invalid WAN-zone settings; only a named zone and DROP/REJECT are accepted.\n' >&2
                ss_wz_unlock
                return 1
        fi
        case "$_timeout" in ''|*[!0-9]*) ss_wz_unlock; return 1 ;; esac
        [ "$_timeout" -ge 30 ] && [ "$_timeout" -le 600 ] || { ss_wz_unlock; return 1; }
        _section=$(ss_wz_zone_section "$_zone") || { ss_wz_unlock; return 1; }
        _original=$(ss_wz_current_policy "$_section") || { ss_wz_unlock; return 1; }
        ss_wz_fw4_check || { ss_wz_unlock; return 1; }
        _token=$(ss_wz_token)
        _started=$(ss_wz_monotonic_seconds)
        case "$_started" in ''|*[!0-9]*) printf 'Could not read a monotonic transaction timestamp.\n' >&2; ss_wz_unlock; return 1 ;; esac
        ss_wz_write_record "$SS_WZ_PENDING" "$_token" "$_zone" "$_section" "$_original" "$SS_WZ_TARGET_POLICY" "$_timeout" "$_started" || {
                printf 'Could not persist the WAN-zone rollback record; no change was made.\n' >&2
                ss_wz_unlock
                return 1
        }
        if ! ss_wz_set_policy "$_section" "$SS_WZ_TARGET_POLICY"; then
                ss_wz_restore_record "$SS_WZ_PENDING" "$_token" || :
                ss_wz_unlock
                return 1
        fi
        if ! ss_wz_fw4_check; then
                ss_wz_set_policy "$_section" "$_original" || :
                if ss_wz_fw4_check && ss_wz_fw4_reload; then rm -f "$SS_WZ_PENDING"; fi
                ss_wz_unlock
                return 1
        fi
        if ! ss_wz_fw4_reload; then
                if ss_wz_set_policy "$_section" "$_original" && ss_wz_fw4_check && ss_wz_fw4_reload; then
                        rm -f "$SS_WZ_PENDING"
                fi
                ss_wz_unlock
                return 1
        fi
        if [ "${STEALTH_SUITE_WZ_DISABLE_WATCHDOG:-0}" != 1 ]; then
                _ready="$SS_WZ_TMP/watchdog-$_token.ready"
                rm -f "$_ready"
                nohup "$SS_WZ_WATCHDOG" "$_token" "$_timeout" "$_ready" >/dev/null 2>&1 </dev/null &
                sleep 1
                if ! grep -Fx "$_token" "$_ready" >/dev/null 2>&1; then
                        rm -f "$_ready"
                        printf 'Could not start WAN-zone rollback watchdog; rolling back now.\n' >&2
                        ss_wz_restore_record "$SS_WZ_PENDING" "$_token" || :
                        ss_wz_unlock
                        return 1
                fi
                rm -f "$_ready"
        fi
        ss_wz_unlock
        printf 'fw4 zone %s input policy set to %s. Confirm within %s seconds or it will roll back.\n' "$_zone" "$SS_WZ_TARGET_POLICY" "$_timeout"
        printf 'Run: stealth-suite wan-zone confirm\n'
}

ss_wz_confirm() {
        ss_wz_prepare && ss_wz_lock || return 1
        if [ -e "$SS_WZ_ACTIVE" ]; then
                printf 'A confirmed WAN-zone policy already exists; restore it before another apply.\n' >&2
                ss_wz_unlock
                return 1
        fi
        ss_wz_read_record "$SS_WZ_PENDING" || {
                printf 'No valid WAN-zone policy is awaiting confirmation.\n' >&2
                ss_wz_unlock
                return 1
        }
        _expected=
        [ "$#" -lt 1 ] || _expected=$1
        [ -z "$_expected" ] || [ "$_expected" = "$SS_WZ_TOKEN" ] || { ss_wz_unlock; return 1; }
        _now=$(ss_wz_monotonic_seconds)
        case "$_now" in ''|*[!0-9]*) ss_wz_unlock; return 1 ;; esac
        if [ "$_now" -gt "$((SS_WZ_STARTED + SS_WZ_TIMEOUT))" ]; then
                printf 'Confirmation deadline expired; rolling back instead.\n' >&2
                ss_wz_restore_record "$SS_WZ_PENDING" "$SS_WZ_TOKEN"
                _rc=$?
                ss_wz_unlock
                return "$_rc"
        fi
        _section=$(ss_wz_zone_section "$SS_WZ_ZONE") || { ss_wz_unlock; return 1; }
        _current=$(ss_wz_current_policy "$_section") || { ss_wz_unlock; return 1; }
        [ "$_current" = "$SS_WZ_APPLIED" ] || {
                printf 'The selected fw4 zone policy changed before confirmation; refusing to confirm.\n' >&2
                ss_wz_unlock
                return 1
        }
        ss_wz_fw4_check || { ss_wz_unlock; return 1; }
        mv "$SS_WZ_PENDING" "$SS_WZ_ACTIVE" || { ss_wz_unlock; return 1; }
        ss_wz_unlock
        printf 'WAN-zone input policy confirmed and ownership record retained for explicit restore.\n'
}

ss_wz_rollback() {
        ss_wz_prepare && ss_wz_lock || return 1
        _expected=
        [ "$#" -lt 1 ] || _expected=$1
        ss_wz_restore_record "$SS_WZ_PENDING" "$_expected"
        _rc=$?
        ss_wz_unlock
        return "$_rc"
}

ss_wz_restore() {
        ss_wz_prepare && ss_wz_lock || return 1
        _expected=
        [ "$#" -lt 1 ] || _expected=$1
        ss_wz_restore_record "$SS_WZ_ACTIVE" "$_expected"
        _rc=$?
        ss_wz_unlock
        return "$_rc"
}

ss_wz_boot() {
        [ -e "$SS_WZ_PENDING" ] || {
                printf 'No pending WAN-zone rollback exists.\n'
                return 0
        }
        ss_wz_rollback ""
}

ss_wz_status() {
        ss_wz_prepare || return 1
        printf 'fw4 WAN-zone policy manager\n'
        printf 'Module enabled: %s\n' "$(ss_wz_get wan_zone enabled 0)"
        printf 'Configured zone: %s\n' "$(ss_wz_get wan_zone zone wan)"
        printf 'Requested input policy: %s\n' "$(ss_wz_get wan_zone input_policy DROP)"
        if [ -r "$SS_WZ_PENDING" ]; then
                ss_wz_read_record "$SS_WZ_PENDING" || { printf 'Pending record: invalid\n'; return 1; }
                printf 'Transaction: pending confirmation (%s seconds)\n' "$SS_WZ_TIMEOUT"
        elif [ -r "$SS_WZ_ACTIVE" ]; then
                ss_wz_read_record "$SS_WZ_ACTIVE" || { printf 'Active record: invalid\n'; return 1; }
                printf 'Transaction: confirmed; explicit restore available\n'
        else
                printf 'Transaction: none\n'
        fi
        _zone=$(ss_wz_get wan_zone zone wan)
        if _section=$(ss_wz_zone_section "$_zone" 2>/dev/null); then
                _current=$(ss_wz_current_policy "$_section" 2>/dev/null) || _current=unknown
                printf 'Current fw4 input policy: %s\n' "$_current"
        else
                printf 'Current fw4 input policy: zone unavailable or ambiguous\n'
        fi
}

ss_wz_dispatch() {
        _command=status
        _argument=
        [ "$#" -lt 1 ] || _command=$1
        [ "$#" -lt 2 ] || _argument=$2
        case "$_command" in
                status) ss_wz_status ;;
                validate) ss_wz_prepare && ss_wz_validate_config ;;
                apply) ss_wz_apply ;;
                confirm) ss_wz_confirm "$_argument" ;;
                rollback) ss_wz_rollback "$_argument" ;;
                restore) ss_wz_restore "$_argument" ;;
                boot) ss_wz_boot ;;
                *) printf 'wan-zone requires status, validate, apply, confirm, rollback, restore or boot\n' >&2; return 2 ;;
        esac
}
