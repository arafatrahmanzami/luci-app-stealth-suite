#!/bin/sh
# Narrow fw4 redirect (DNAT) and SNAT UCI editor.
# Sourced after fw4-manager.sh; all writes flow through ss_fm_apply().
ss_fmn_valid_ipv4() {
        awk -v value="$1" '
        BEGIN {
                n = split(value, p, "/")
                if (n > 2) exit 1
                if (n == 2 && (p[2] !~ /^[0-9]+$/ || length(p[2]) > 2 || p[2] + 0 > 32)) exit 1
                if (split(p[1], o, ".") != 4) exit 1
                for (i = 1; i <= 4; i++) {
                        if (o[i] !~ /^[0-9]+$/ || length(o[i]) > 3 || (length(o[i]) > 1 && substr(o[i], 1, 1) == "0") || o[i] + 0 > 255) exit 1
                }
                exit 0
        }'
}
ss_fmn_valid_ipv6() {
        awk -v value="$1" '
        function valid_groups(s, a, n, i) {
                if (s == "") return 0
                n = split(s, a, ":")
                for (i = 1; i <= n; i++)
                        if (length(a[i]) < 1 || length(a[i]) > 4 || a[i] !~ /^[0-9A-Fa-f]+$/) return -1
                return n
        }
        BEGIN {
                n = split(value, p, "/")
                if (n > 2 || index(p[1], ":") == 0) exit 1
                if (n == 2 && (p[2] !~ /^[0-9]+$/ || length(p[2]) > 3 || p[2] + 0 > 128)) exit 1
                addr = p[1]
                if (addr ~ /:::/ || addr ~ /.*::.*::/) exit 1
                if (index(addr, "::")) {
                        tmp = addr
                        sub(/::.*/, "|", tmp)
                        left = tmp
                        sub(/\|.*/, "", left)
                        right = addr
                        sub(/.*::/, "", right)
                        lc = valid_groups(left)
                        rc = valid_groups(right)
                        if (lc < 0 || rc < 0 || lc + rc >= 8) exit 1
                } else {
                        if (valid_groups(addr) != 8) exit 1
                }
                exit 0
        }'
}
ss_fmn_valid_ip() {
        case "$1" in
                *:*) ss_fmn_valid_ipv6 "$1" ;;
                *) ss_fmn_valid_ipv4 "$1" ;;
        esac
}
ss_fmn_valid_port() {
        awk -v value="$1" '
        BEGIN {
                n = split(value, p, /[-:]/)
                if (n < 1 || n > 2) exit 1
                for (i = 1; i <= n; i++)
                        if (p[i] !~ /^[0-9]+$/ || length(p[i]) > 5 || p[i] + 0 < 1 || p[i] + 0 > 65535) exit 1
                if (n == 2 && p[1] + 0 > p[2] + 0) exit 1
                exit 0
        }'
}
ss_fmn_valid_proto() {
        case "$1" in tcp|udp|tcpudp|all) return 0 ;; *) return 1 ;; esac
}
ss_fmn_valid_family() {
        case "$1" in ''|4|6|any) return 0 ;; *) return 1 ;; esac
}
ss_fmn_get() {
        _v=$("$SS_FM_UCI_BIN" -q get "firewall.$1.$2" 2>/dev/null) || _v=$3
        printf '%s\n' "$_v"
}
ss_fmn_seen_key() {
        case "$1" in *"|$2|"*) return 0 ;; *) return 1 ;; esac
}
ss_fmn_redirect_validate() {
        _src=$1; _dest=$2; _proto=$3; _external=$4; _address=$5; _internal=$6; _reflection=$7
        ss_fm_valid_zone_name "$_src" && ss_fm_zone_exists "$_src" || { printf 'Redirect source zone is invalid or missing.\n' >&2; return 1; }
        if [ -n "$_dest" ]; then
                ss_fm_valid_zone_name "$_dest" && ss_fm_zone_exists "$_dest" || { printf 'Redirect destination zone is invalid or missing.\n' >&2; return 1; }
                [ "$_src" != "$_dest" ] || { printf 'Redirect source and destination zones must differ.\n' >&2; return 1; }
        fi
        case "$_proto" in tcp|udp|tcpudp) : ;; *) printf 'DNAT redirects require tcp, udp or tcpudp protocol.\n' >&2; return 1 ;; esac
        ss_fmn_valid_port "$_external" || { printf 'Redirect external port must be a valid port or range.\n' >&2; return 1; }
        case "$_address" in */*) printf 'Redirect dest_ip must be a single host address, not a prefix.\n' >&2; return 1 ;; esac
        ss_fmn_valid_ip "$_address" || { printf 'Redirect dest_ip is not a valid IPv4 or IPv6 address.\n' >&2; return 1; }
        [ -z "$_internal" ] || ss_fmn_valid_port "$_internal" || { printf 'Redirect dest_port must be a valid port or range.\n' >&2; return 1; }
        ss_fm_valid_bool "$_reflection" || { printf 'Redirect reflection must be 0 or 1.\n' >&2; return 1; }
}
ss_fmn_redirect_change() {
        _action=$1; _id=$2; shift 2
        ss_fm_valid_id "$_id" || { printf 'Redirect ID must start with a letter and contain at most 16 safe characters.\n' >&2; return 1; }
        _section="ssr_$_id"
        case "$_action" in
                create)
                        ss_fm_any_section_exists "$_section" && { printf 'Suite redirect %s already exists.\n' "$_id" >&2; return 1; }
                        _src=; _dest=; _proto=tcpudp; _external=; _address=; _internal=; _reflection=1; _seen='|'
                        for _pair in "$@"; do
                                case "$_pair" in *=*) _key=${_pair%%=*}; _value=${_pair#*=} ;; *) return 1 ;; esac
                                ss_fmn_seen_key "$_seen" "$_key" && { printf 'Duplicate redirect field: %s\n' "$_key" >&2; return 1; }
                                _seen="$_seen$_key|"
                                case "$_key" in
                                        src) _src=$_value ;;
                                        dest) _dest=$_value ;;
                                        proto) _proto=$_value ;;
                                        src_dport) _external=$_value ;;
                                        dest_ip) _address=$_value ;;
                                        dest_port) _internal=$_value ;;
                                        reflection) _reflection=$_value ;;
                                        *) printf 'Unsupported redirect field: %s\n' "$_key" >&2; return 1 ;;
                                esac
                        done
                        ss_fmn_redirect_validate "$_src" "$_dest" "$_proto" "$_external" "$_address" "$_internal" "$_reflection" || return 1
                        "$SS_FM_UCI_BIN" -q set "firewall.$_section=redirect" || return 1
                        "$SS_FM_UCI_BIN" -q set "firewall.$_section.name=$_id" || return 1
                        "$SS_FM_UCI_BIN" -q set "firewall.$_section.enabled=1" || return 1
                        "$SS_FM_UCI_BIN" -q set "firewall.$_section.target=dnat" || return 1
                        "$SS_FM_UCI_BIN" -q set "firewall.$_section.src=$_src" || return 1
                        "$SS_FM_UCI_BIN" -q set "firewall.$_section.proto=$_proto" || return 1
                        "$SS_FM_UCI_BIN" -q set "firewall.$_section.src_dport=$_external" || return 1
                        "$SS_FM_UCI_BIN" -q set "firewall.$_section.dest_ip=$_address" || return 1
                        [ -z "$_dest" ] || "$SS_FM_UCI_BIN" -q set "firewall.$_section.dest=$_dest" || return 1
                        [ -z "$_internal" ] || "$SS_FM_UCI_BIN" -q set "firewall.$_section.dest_port=$_internal" || return 1
                        "$SS_FM_UCI_BIN" -q set "firewall.$_section.reflection=$_reflection"
                        ;;
                set)
                        ss_fm_section_exists "$_section" redirect || { printf 'Suite redirect %s is missing.\n' "$_id" >&2; return 1; }
                        _src=$(ss_fmn_get "$_section" src '')
                        _dest=$(ss_fmn_get "$_section" dest '')
                        _proto=$(ss_fmn_get "$_section" proto tcpudp)
                        _external=$(ss_fmn_get "$_section" src_dport '')
                        _address=$(ss_fmn_get "$_section" dest_ip '')
                        _internal=$(ss_fmn_get "$_section" dest_port '')
                        _reflection=$(ss_fmn_get "$_section" reflection 1)
                        _seen='|'
                        [ "$#" -gt 0 ] || return 2
                        for _pair in "$@"; do
                                case "$_pair" in *=*) _key=${_pair%%=*}; _value=${_pair#*=} ;; *) return 1 ;; esac
                                ss_fmn_seen_key "$_seen" "$_key" && { printf 'Duplicate redirect field: %s\n' "$_key" >&2; return 1; }
                                _seen="$_seen$_key|"
                                case "$_key" in
                                        src) _src=$_value ;;
                                        dest) _dest=$_value ;;
                                        proto) _proto=$_value ;;
                                        src_dport) _external=$_value ;;
                                        dest_ip) _address=$_value ;;
                                        dest_port) _internal=$_value ;;
                                        reflection) _reflection=$_value ;;
                                        *) printf 'Unsupported redirect field: %s\n' "$_key" >&2; return 1 ;;
                                esac
                        done
                        ss_fmn_redirect_validate "$_src" "$_dest" "$_proto" "$_external" "$_address" "$_internal" "$_reflection" || return 1
                        for _pair in "$@"; do
                                _key=${_pair%%=*}; _value=${_pair#*=}
                                if [ "$_key" = dest ] && [ -z "$_value" ]; then
                                        "$SS_FM_UCI_BIN" -q delete "firewall.$_section.dest" 2>/dev/null || :
                                else
                                        "$SS_FM_UCI_BIN" -q set "firewall.$_section.$_key=$_value" || return 1
                                fi
                        done
                        ;;
                delete)
                        [ "$#" -eq 0 ] || return 2
                        ss_fm_section_exists "$_section" redirect || { printf 'Suite redirect %s is missing.\n' "$_id" >&2; return 1; }
                        "$SS_FM_UCI_BIN" -q delete "firewall.$_section"
                        ;;
                *) return 2 ;;
        esac
}
ss_fmn_nat_validate() {
        _src=$1; _proto=$2; _target=$3; _family=$4; _src_ip=$5; _src_port=$6; _dest_ip=$7; _dest_port=$8; _rewrite_ip=$9; _rewrite_port=${10}
        ss_fm_valid_zone_name "$_src" && ss_fm_zone_exists "$_src" || { printf 'SNAT source zone is invalid or missing.\n' >&2; return 1; }
        ss_fmn_valid_proto "$_proto" || { printf 'SNAT protocol must be all, tcp, udp or tcpudp.\n' >&2; return 1; }
        case "$_target" in masquerade|snat) : ;; *) printf 'Only masquerade and fixed-address snat targets are supported.\n' >&2; return 1 ;; esac
        ss_fmn_valid_family "$_family" || { printf 'SNAT family must be 4, 6 or any.\n' >&2; return 1; }
        [ -z "$_src_ip" ] || ss_fmn_valid_ip "$_src_ip" || { printf 'SNAT src_ip is invalid.\n' >&2; return 1; }
        [ -z "$_dest_ip" ] || ss_fmn_valid_ip "$_dest_ip" || { printf 'SNAT dest_ip is invalid.\n' >&2; return 1; }
        [ -z "$_rewrite_ip" ] || ss_fmn_valid_ip "$_rewrite_ip" || { printf 'SNAT snat_ip is invalid.\n' >&2; return 1; }
        [ -z "$_src_port" ] || { case "$_proto" in tcp|udp|tcpudp) ss_fmn_valid_port "$_src_port" ;; *) return 1 ;; esac; } || { printf 'SNAT src_port requires TCP/UDP and a valid port or range.\n' >&2; return 1; }
        [ -z "$_dest_port" ] || { case "$_proto" in tcp|udp|tcpudp) ss_fmn_valid_port "$_dest_port" ;; *) return 1 ;; esac; } || { printf 'SNAT dest_port requires TCP/UDP and a valid port or range.\n' >&2; return 1; }
        [ -z "$_rewrite_port" ] || { case "$_proto" in tcp|udp|tcpudp) ss_fmn_valid_port "$_rewrite_port" ;; *) return 1 ;; esac; } || { printf 'SNAT snat_port requires TCP/UDP and a valid port or range.\n' >&2; return 1; }
        case "$_target" in
                snat) [ -n "$_rewrite_ip" ] || { printf 'Fixed-address snat requires snat_ip.\n' >&2; return 1; } ;;
                masquerade) [ -z "$_rewrite_ip" ] || { printf 'Masquerade must not specify snat_ip.\n' >&2; return 1; } ;;
        esac
        if [ "$_family" = 4 ]; then
                for _ip in "$_src_ip" "$_dest_ip" "$_rewrite_ip"; do [ -z "$_ip" ] || case "$_ip" in *:*) return 1 ;; esac; done
        elif [ "$_family" = 6 ]; then
                for _ip in "$_src_ip" "$_dest_ip" "$_rewrite_ip"; do [ -z "$_ip" ] || case "$_ip" in *:*) : ;; *) return 1 ;; esac; done
        fi
}
ss_fmn_nat_change() {
        _action=$1; _id=$2; shift 2
        ss_fm_valid_id "$_id" || { printf 'SNAT ID must start with a letter and contain at most 16 safe characters.\n' >&2; return 1; }
        _section="ssn_$_id"
        case "$_action" in
                create)
                        ss_fm_any_section_exists "$_section" && { printf 'Suite SNAT %s already exists.\n' "$_id" >&2; return 1; }
                        _src=; _proto=all; _target=masquerade; _family=; _src_ip=; _src_port=; _dest_ip=; _dest_port=; _rewrite_ip=; _rewrite_port=; _seen='|'
                        for _pair in "$@"; do
                                case "$_pair" in *=*) _key=${_pair%%=*}; _value=${_pair#*=} ;; *) return 1 ;; esac
                                ss_fmn_seen_key "$_seen" "$_key" && { printf 'Duplicate SNAT field: %s\n' "$_key" >&2; return 1; }
                                _seen="$_seen$_key|"
                                case "$_key" in
                                        src) _src=$_value ;;
                                        proto) _proto=$_value ;;
                                        target) _target=$_value ;;
                                        family) _family=$_value ;;
                                        src_ip) _src_ip=$_value ;;
                                        src_port) _src_port=$_value ;;
                                        dest_ip) _dest_ip=$_value ;;
                                        dest_port) _dest_port=$_value ;;
                                        snat_ip) _rewrite_ip=$_value ;;
                                        snat_port) _rewrite_port=$_value ;;
                                        *) printf 'Unsupported SNAT field: %s\n' "$_key" >&2; return 1 ;;
                                esac
                        done
                        ss_fmn_nat_validate "$_src" "$_proto" "$_target" "$_family" "$_src_ip" "$_src_port" "$_dest_ip" "$_dest_port" "$_rewrite_ip" "$_rewrite_port" || return 1
                        "$SS_FM_UCI_BIN" -q set "firewall.$_section=nat" || return 1
                        "$SS_FM_UCI_BIN" -q set "firewall.$_section.name=$_id" || return 1
                        "$SS_FM_UCI_BIN" -q set "firewall.$_section.enabled=1" || return 1
                        "$SS_FM_UCI_BIN" -q set "firewall.$_section.src=$_src" || return 1
                        "$SS_FM_UCI_BIN" -q set "firewall.$_section.proto=$_proto" || return 1
                        "$SS_FM_UCI_BIN" -q set "firewall.$_section.target=$_target" || return 1
                        for _key in family src_ip src_port dest_ip dest_port snat_ip snat_port; do
                                case "$_key" in
                                        family) _value=$_family ;;
                                        src_ip) _value=$_src_ip ;;
                                        src_port) _value=$_src_port ;;
                                        dest_ip) _value=$_dest_ip ;;
                                        dest_port) _value=$_dest_port ;;
                                        snat_ip) _value=$_rewrite_ip ;;
                                        snat_port) _value=$_rewrite_port ;;
                                esac
                                [ -z "$_value" ] || "$SS_FM_UCI_BIN" -q set "firewall.$_section.$_key=$_value" || return 1
                        done
                        ;;
                set)
                        ss_fm_section_exists "$_section" nat || { printf 'Suite SNAT %s is missing.\n' "$_id" >&2; return 1; }
                        _src=$(ss_fmn_get "$_section" src '')
                        _proto=$(ss_fmn_get "$_section" proto all)
                        _target=$(ss_fmn_get "$_section" target masquerade)
                        _family=$(ss_fmn_get "$_section" family '')
                        _src_ip=$(ss_fmn_get "$_section" src_ip '')
                        _src_port=$(ss_fmn_get "$_section" src_port '')
                        _dest_ip=$(ss_fmn_get "$_section" dest_ip '')
                        _dest_port=$(ss_fmn_get "$_section" dest_port '')
                        _rewrite_ip=$(ss_fmn_get "$_section" snat_ip '')
                        _rewrite_port=$(ss_fmn_get "$_section" snat_port '')
                        [ "$#" -gt 0 ] || return 2
                        _seen='|'
                        for _pair in "$@"; do
                                case "$_pair" in *=*) _key=${_pair%%=*}; _value=${_pair#*=} ;; *) return 1 ;; esac
                                ss_fmn_seen_key "$_seen" "$_key" && { printf 'Duplicate SNAT field: %s\n' "$_key" >&2; return 1; }
                                _seen="$_seen$_key|"
                                case "$_key" in
                                        src) _src=$_value ;;
                                        proto) _proto=$_value ;;
                                        target) _target=$_value ;;
                                        family) _family=$_value ;;
                                        src_ip) _src_ip=$_value ;;
                                        src_port) _src_port=$_value ;;
                                        dest_ip) _dest_ip=$_value ;;
                                        dest_port) _dest_port=$_value ;;
                                        snat_ip) _rewrite_ip=$_value ;;
                                        snat_port) _rewrite_port=$_value ;;
                                        *) printf 'Unsupported SNAT field: %s\n' "$_key" >&2; return 1 ;;
                                esac
                        done
                        ss_fmn_nat_validate "$_src" "$_proto" "$_target" "$_family" "$_src_ip" "$_src_port" "$_dest_ip" "$_dest_port" "$_rewrite_ip" "$_rewrite_port" || return 1
                        for _pair in "$@"; do
                                _key=${_pair%%=*}; _value=${_pair#*=}
                                if [ -z "$_value" ]; then
                                        "$SS_FM_UCI_BIN" -q delete "firewall.$_section.$_key" 2>/dev/null || :
                                else
                                        "$SS_FM_UCI_BIN" -q set "firewall.$_section.$_key=$_value" || return 1
                                fi
                        done
                        ;;
                delete)
                        [ "$#" -eq 0 ] || return 2
                        ss_fm_section_exists "$_section" nat || { printf 'Suite SNAT %s is missing.\n' "$_id" >&2; return 1; }
                        "$SS_FM_UCI_BIN" -q delete "firewall.$_section"
                        ;;
                *) return 2 ;;
        esac
}
ss_fmn_change() {
        _kind=$1; _action=$2; _id=$3; shift 3
        case "$_kind" in
                redirect) ss_fmn_redirect_change "$_action" "$_id" "$@" ;;
                nat) ss_fmn_nat_change "$_action" "$_id" "$@" ;;
                *) return 2 ;;
        esac
}
