#!/bin/sh
# On-demand presence-anchor evaluation. Advisory only: no authentication
# and no firewall, DHCP, routing or network-policy mutation.
SS_PRESENCE_UCI_BIN=${STEALTH_SUITE_UCI_BIN:-${SS_PRESENCE_UCI_BIN:-uci}}
SS_PRESENCE_STATE_DIR=${STEALTH_SUITE_PRESENCE_STATE_DIR:-${SS_PRESENCE_STATE_DIR:-/tmp/stealth-suite-presence}}
SS_PRESENCE_STATE_FILE=$SS_PRESENCE_STATE_DIR/state.tsv
SS_PRESENCE_HISTORY_FILE=$SS_PRESENCE_STATE_DIR/events.log
SS_PRESENCE_LOCK=$SS_PRESENCE_STATE_DIR/lock

ss_presence_prepare() {
        umask 077
        for _p in "$SS_PRESENCE_STATE_DIR" "$SS_PRESENCE_STATE_FILE" "$SS_PRESENCE_HISTORY_FILE" "$SS_PRESENCE_LOCK"; do
                [ ! -L "$_p" ] || { printf 'Refusing symlinked presence state path: %s\n' "$_p" >&2; return 1; }
        done
        mkdir -p "$SS_PRESENCE_STATE_DIR" || return 1
        chmod 700 "$SS_PRESENCE_STATE_DIR" 2>/dev/null || :
}
ss_presence_lock() {
        mkdir "$SS_PRESENCE_LOCK" 2>/dev/null || {
                printf 'Presence evaluation is already running or its lock needs inspection.\n' >&2
                return 1
        }
        printf '%s\n' "$$" > "$SS_PRESENCE_LOCK/pid" || { rmdir "$SS_PRESENCE_LOCK"; return 1; }
}
ss_presence_unlock() {
        rm -f "$SS_PRESENCE_LOCK/pid" 2>/dev/null || :
        rmdir "$SS_PRESENCE_LOCK" 2>/dev/null || :
}
ss_presence_now_epoch() { date +%s 2>/dev/null; }
ss_presence_local_time() { date +%H:%M 2>/dev/null; }
ss_presence_section_valid() {
        case "$1" in ''|[!A-Za-z_]*|*[!A-Za-z0-9_-]*) return 1 ;; esac
        [ "${#1}" -le 31 ]
}
ss_presence_mac_valid() {
        printf '%s\n' "$1" | awk -F: 'NF != 6 {exit 1} {for(i=1;i<=6;i++) if(length($i)!=2 || $i !~ /^[[:xdigit:]][[:xdigit:]]$/) exit 1}'
}
ss_presence_time_valid() {
        case "$1" in [01][0-9]:[0-5][0-9]|2[0-3]:[0-5][0-9]) return 0 ;; *) return 1 ;; esac
}
ss_presence_minutes() {
        ss_presence_time_valid "$1" || return 1
        printf '%s\n' "$1" | awk -F: '{printf "%d\n", $1*60+$2}'
}
ss_presence_schedule_active() {
        _start=$1 _end=$2 _time=$3
        ss_presence_time_valid "$_start" && ss_presence_time_valid "$_end" && ss_presence_time_valid "$_time" || return 1
        [ "$_start" = "$_end" ] && return 0
        _sm=$(ss_presence_minutes "$_start") || return 1
        _em=$(ss_presence_minutes "$_end") || return 1
        _tm=$(ss_presence_minutes "$_time") || return 1
        if [ "$_sm" -lt "$_em" ]; then
                [ "$_tm" -ge "$_sm" ] && [ "$_tm" -lt "$_em" ]
        else
                [ "$_tm" -ge "$_sm" ] || [ "$_tm" -lt "$_em" ]
        fi
}
ss_presence_get() {
        _section=$1 _option=$2 _default=$3
        _value=$("$SS_PRESENCE_UCI_BIN" -q get "stealth-suite.$_section.$_option" 2>/dev/null) || _value=
        [ -n "$_value" ] && { printf '%s\n' "$_value"; return 0; }
        printf '%s\n' "$_default"
}
ss_presence_observations() {
        awk -F '\t' '
          function macok(m,a,n,i) {
            n=split(m,a,":"); if(n!=6) return 0
            for(i=1;i<=6;i++) if(length(a[i])!=2 || a[i] !~ /^[[:xdigit:]][[:xdigit:]]$/) return 0
            return 1
          }
          macok(tolower($1)) && $6 != "" && $6 != "label-only" {
            m=tolower($1); print m "|observed"
            if($7=="associated (Wi-Fi)") print m "|wifi"
          }
        ' "$1" | sort -u > "$2"
}
ss_presence_history() {
        ss_presence_prepare || return 1
        printf 'Presence history (volatile; newest 128 transitions)\n'
        if [ -r "$SS_PRESENCE_HISTORY_FILE" ]; then tail -n 128 "$SS_PRESENCE_HISTORY_FILE"
        else printf 'No presence transitions recorded yet.\n'; fi
}
ss_presence_evaluate() (
        ss_presence_prepare || exit 1
        ss_presence_lock || exit 1
        _tmp=$(mktemp -d "$SS_PRESENCE_STATE_DIR/.eval.XXXXXX") || { ss_presence_unlock; exit 1; }
        trap 'rm -rf "$_tmp"; ss_presence_unlock' 0 HUP INT TERM
        ss_devices > "$_tmp/devices" 2>/dev/null || { printf 'Device inventory failed.\n' >&2; exit 1; }
        ss_presence_observations "$_tmp/devices" "$_tmp/observed" || exit 1
        _now=$(ss_presence_now_epoch) || _now=
        case "$_now" in ''|*[!0-9]*) printf 'System clock unavailable.\n' >&2; exit 1 ;; esac
        _time=$(ss_presence_local_time) || _time=
        _sections=$("$SS_PRESENCE_UCI_BIN" -q show stealth-suite 2>/dev/null |
                sed -n 's/^stealth-suite\.\([A-Za-z_][A-Za-z0-9_-]*\)=presence_anchor$/\1/p') || _sections=
        [ -n "$_sections" ] || { printf 'No presence anchor groups configured.\n'; exit 0; }
        _group_count=$(printf '%s\n' "$_sections" | awk '{ total += NF } END { print total + 0 }') || exit 1
        case "$_group_count" in ''|*[!0-9]*) printf 'Could not count presence anchor groups.\n' >&2; exit 1 ;; esac
        [ "$_group_count" -le 32 ] || {
                printf 'Presence evaluation is capped at 32 anchor groups; remove excess groups for a complete view.\n' >&2
                exit 1
        }
        : > "$_tmp/state"
        : > "$_tmp/events"
        printf 'Presence anchor evaluation (advisory; no network policy is enforced)\n'
        for _section in $_sections; do
                ss_presence_section_valid "$_section" || { printf 'Skipping invalid anchor section ID.\n' >&2; continue; }
                _enabled=$(ss_presence_get "$_section" enabled 0)
                _name=$(ss_presence_get "$_section" name "$_section")
                _name=$(printf '%s' "$_name" | tr -cd 'A-Za-z0-9 _.-' | cut -c1-48)
                [ -n "$_name" ] || _name=$_section
                _match=$(ss_presence_get "$_section" match any)
                _confidence=$(ss_presence_get "$_section" confidence wifi)
                _grace=$(ss_presence_get "$_section" grace_seconds 60)
                _schedule=$(ss_presence_get "$_section" schedule_enabled 0)
                _start=$(ss_presence_get "$_section" schedule_start 00:00)
                _end=$(ss_presence_get "$_section" schedule_end 00:00)
                _override=$(ss_presence_get "$_section" override auto)
                case "$_match" in any|all) ;; *) _match=invalid ;; esac
                case "$_confidence" in wifi|observed) ;; *) _confidence=invalid ;; esac
                case "$_grace" in ''|*[!0-9]*) _grace=invalid ;; esac
                case "$_override" in auto|force_present|force_absent) ;; *) _override=invalid ;; esac
                case "$_schedule" in 0|1) ;; *) _schedule=invalid ;; esac
                _members=$("$SS_PRESENCE_UCI_BIN" -q show "stealth-suite.$_section" 2>/dev/null |
                        awk -F= -v key="stealth-suite.$_section.members" '
                          BEGIN { q=sprintf("%c",39) }
                          $1==key { v=$2; sub("^" q,"",v); sub(q "$","",v); if(v!="") print v }
                        ')
                _count=0 _present=0 _bad=0 _member_scanned=0 _seen=" "
                for _member in $_members; do
                        _member_scanned=$((_member_scanned + 1))
                        [ "$_member_scanned" -le 64 ] || { _bad=1; break; }
                        _member=$(printf '%s' "$_member" | tr 'A-F' 'a-f')
                        ss_presence_mac_valid "$_member" || { _bad=1; continue; }
                        case "$_seen" in *" $_member "*) continue ;; esac
                        _seen="$_seen$_member "
                        _count=$((_count + 1))
                        _kind=$_confidence
                        [ "$_kind" = invalid ] && _kind=wifi
                        grep -F -x "$_member|$_kind" "$_tmp/observed" >/dev/null 2>&1 && _present=$((_present + 1))
                done
                _last=$(awk -F'|' -v id="$_section" '$1==id {print $2; exit}' "$SS_PRESENCE_STATE_FILE" 2>/dev/null) || _last=
                _previous=$(awk -F'|' -v id="$_section" '$1==id {print $3; exit}' "$SS_PRESENCE_STATE_FILE" 2>/dev/null) || _previous=
                _previous_reason=$(awk -F'|' -v id="$_section" '$1==id {print $4; exit}' "$SS_PRESENCE_STATE_FILE" 2>/dev/null) || _previous_reason=
                case "$_last" in ''|*[!0-9]*) _last=0 ;; esac
                _status=absent _reason=no_matching_observation
                if [ "$_enabled" != 1 ]; then
                        _status=disabled; _reason=disabled
                elif [ "$_bad" = 1 ] || [ "$_count" -eq 0 ] || [ "$_match" = invalid ] || [ "$_confidence" = invalid ] || [ "$_grace" = invalid ] || [ "$_override" = invalid ] || [ "$_schedule" = invalid ] || [ "$_grace" -gt 86400 ]; then
                        _status=invalid; _reason=invalid_configuration
                elif [ "$_schedule" = 1 ] && { ! ss_presence_time_valid "$_start" || ! ss_presence_time_valid "$_end" || ! ss_presence_time_valid "$_time"; }; then
                        _status=invalid; _reason=invalid_schedule
                elif [ "$_schedule" = 1 ] && ! ss_presence_schedule_active "$_start" "$_end" "$_time"; then
                        _status=scheduled_outside; _reason=outside_schedule
                elif [ "$_override" = force_present ]; then
                        _status=present; _reason=manual_force_present
                elif [ "$_override" = force_absent ]; then
                        _status=absent; _reason=manual_force_absent
                else
                        _satisfied=0
                        if [ "$_match" = all ] && [ "$_present" -eq "$_count" ]; then _satisfied=1
                        elif [ "$_match" = any ] && [ "$_present" -gt 0 ]; then _satisfied=1; fi
                        if [ "$_satisfied" = 1 ]; then
                                _status=present; _reason=live_observation; _last=$_now
                        elif [ "$_last" -gt 0 ] && [ "$_now" -ge "$_last" ] &&
                             [ "$((_now - _last))" -le "$_grace" ] &&
                             { [ "$_previous" = present ] || [ "$_previous" = grace ]; }; then
                                _status=grace; _reason=grace_window
                        fi
                fi
                printf '%s|%s|%s|%s\n' "$_section" "$_last" "$_status" "$_reason" >> "$_tmp/state"
                if [ "$_previous" != "$_status" ] || [ "$_previous_reason" != "$_reason" ]; then
                        printf '%s|%s|%s|%s\n' "$_now" "$_section" "$_status" "$_reason" >> "$_tmp/events"
                fi
                printf '  %s [%s]: %s (%s/%s members, %s/%s, grace=%ss, reason=%s)\n' \
                        "$_name" "$_section" "$_status" "$_present" "$_count" "$_match" "$_confidence" "$_grace" "$_reason"
        done
        if [ -s "$_tmp/events" ]; then
                { [ ! -r "$SS_PRESENCE_HISTORY_FILE" ] || cat "$SS_PRESENCE_HISTORY_FILE"; cat "$_tmp/events"; } |
                        tail -n 128 > "$_tmp/history" || exit 1
                chmod 600 "$_tmp/history" || exit 1
                mv "$_tmp/history" "$SS_PRESENCE_HISTORY_FILE" || exit 1
        fi
        chmod 600 "$_tmp/state" || exit 1
        mv "$_tmp/state" "$SS_PRESENCE_STATE_FILE" || exit 1
        printf 'DHCP/neighbor observations may be stale; associated Wi-Fi stations are stronger evidence but do not authenticate a device. Evaluation is bounded to 32 anchor groups and 64 member entries per group. History and grace state are volatile under /tmp.\n'
)
