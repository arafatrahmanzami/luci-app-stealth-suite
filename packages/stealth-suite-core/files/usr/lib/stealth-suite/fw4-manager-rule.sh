#!/bin/sh
# Typed, allowlisted fw4 config rule editor.
# Arbitrary nftables "extra", marks, DSCP, helper and notrack are excluded.
ss_fmr_rule_get() {
        _v=$("$SS_FM_UCI_BIN" -q get "firewall.$1.$2" 2>/dev/null) || _v=$3
        printf '%s\n' "$_v"
}
ss_fmr_seen() {
        case "$1" in *"|$2|"*) return 0 ;; *) return 1 ;; esac
}
ss_fmr_valid_proto() {
        case "$1" in tcp|udp|tcpudp|all|icmp|ipv6-icmp) return 0 ;; *) return 1 ;; esac
}
ss_fmr_valid_family() {
        case "$1" in ''|4|6|any) return 0 ;; *) return 1 ;; esac
}
ss_fmr_valid_zone_ref() {
        case "$1" in
                '') return 0 ;;
                '*') return 0 ;;
                *) ss_fm_valid_zone_name "$1" && ss_fm_zone_exists "$1" ;;
        esac
}
ss_fmr_valid_icmp_type() {
        awk -v value="$1" '
        BEGIN {
                n = split(value, p, "/")
                if (n < 1 || n > 2) exit 1
                for (i = 1; i <= n; i++)
                        if (p[i] !~ /^[0-9]+$/ || length(p[i]) > 3 || p[i] + 0 > 255) exit 1
                exit 0
        }'
}
ss_fmr_rule_validate() {
        _src=$1; _dest=$2; _family=$3; _proto=$4; _src_ip=$5; _dest_ip=$6
        _src_port=$7; _dest_port=$8; _icmp=$9; _target=${10}
        ss_fmr_valid_zone_ref "$_src" || { printf 'Firewall rule source must be * or an existing zone.\n' >&2; return 1; }
        ss_fmr_valid_zone_ref "$_dest" || { printf 'Firewall rule destination must be * or an existing zone.\n' >&2; return 1; }
        [ -n "$_src" ] || [ -n "$_dest" ] || { printf 'Firewall rule needs a source or destination zone selector.\n' >&2; return 1; }
        ss_fmr_valid_family "$_family" || { printf 'Firewall rule family must be 4, 6 or any.\n' >&2; return 1; }
        ss_fmr_valid_proto "$_proto" || { printf 'Firewall rule protocol is unsupported.\n' >&2; return 1; }
        case "$_target" in ACCEPT|REJECT|DROP) : ;; *) printf 'Firewall rule target must be ACCEPT, REJECT or DROP.\n' >&2; return 1 ;; esac
        [ -z "$_src_ip" ] || ss_fmn_valid_ip "$_src_ip" || { printf 'Firewall rule src_ip is invalid.\n' >&2; return 1; }
        [ -z "$_dest_ip" ] || ss_fmn_valid_ip "$_dest_ip" || { printf 'Firewall rule dest_ip is invalid.\n' >&2; return 1; }
        if [ -n "$_src_port" ] || [ -n "$_dest_port" ]; then
                case "$_proto" in tcp|udp|tcpudp) : ;; *) printf 'Port matches require TCP, UDP or TCP+UDP.\n' >&2; return 1 ;; esac
                [ -z "$_src_port" ] || ss_fmn_valid_port "$_src_port" || { printf 'Firewall rule src_port is invalid.\n' >&2; return 1; }
                [ -z "$_dest_port" ] || ss_fmn_valid_port "$_dest_port" || { printf 'Firewall rule dest_port is invalid.\n' >&2; return 1; }
        fi
        if [ -n "$_icmp" ]; then
                case "$_proto" in icmp|ipv6-icmp) : ;; *) printf 'icmp_type requires ICMP or IPv6-ICMP protocol.\n' >&2; return 1 ;; esac
                ss_fmr_valid_icmp_type "$_icmp" || { printf 'icmp_type must be a numeric type or type/code pair.\n' >&2; return 1; }
        fi
        if [ "$_family" = 4 ]; then
                case "$_proto" in ipv6-icmp) printf 'IPv6-ICMP cannot be restricted to IPv4.\n' >&2; return 1 ;; esac
                for _ip in "$_src_ip" "$_dest_ip"; do [ -z "$_ip" ] || case "$_ip" in *:*) printf 'IPv6 address conflicts with family=4.\n' >&2; return 1 ;; esac; done
        elif [ "$_family" = 6 ]; then
                case "$_proto" in icmp) printf 'ICMPv4 cannot be restricted to IPv6.\n' >&2; return 1 ;; esac
                for _ip in "$_src_ip" "$_dest_ip"; do [ -z "$_ip" ] || case "$_ip" in *:*) : ;; *) printf 'IPv4 address conflicts with family=6.\n' >&2; return 1 ;; esac; done
        fi
}
ss_fmr_rule_change() {
        _action=$1; _id=$2; shift 2
        ss_fm_valid_id "$_id" || { printf 'Firewall rule ID must start with a letter and contain at most 16 safe characters.\n' >&2; return 1; }
        _section="ssrule_$_id"
        case "$_action" in
                create)
                        ss_fm_any_section_exists "$_section" && { printf 'Suite rule %s already exists.\n' "$_id" >&2; return 1; }
                        _src=; _dest=; _family=; _proto=tcpudp; _src_ip=; _dest_ip=; _src_port=; _dest_port=; _icmp=; _target=DROP; _seen='|'
                        for _pair in "$@"; do
                                case "$_pair" in *=*) _key=${_pair%%=*}; _value=${_pair#*=} ;; *) return 1 ;; esac
                                ss_fmr_seen "$_seen" "$_key" && { printf 'Duplicate firewall rule field: %s\n' "$_key" >&2; return 1; }
                                _seen="$_seen$_key|"
                                case "$_key" in
                                        src) _src=$_value ;;
                                        dest) _dest=$_value ;;
                                        family) _family=$_value ;;
                                        proto) _proto=$_value ;;
                                        src_ip) _src_ip=$_value ;;
                                        dest_ip) _dest_ip=$_value ;;
                                        src_port) _src_port=$_value ;;
                                        dest_port) _dest_port=$_value ;;
                                        icmp_type) _icmp=$_value ;;
                                        target) _target=$_value ;;
                                        *) printf 'Unsupported firewall rule field: %s\n' "$_key" >&2; return 1 ;;
                                esac
                        done
                        ss_fmr_rule_validate "$_src" "$_dest" "$_family" "$_proto" "$_src_ip" "$_dest_ip" "$_src_port" "$_dest_port" "$_icmp" "$_target" || return 1
                        "$SS_FM_UCI_BIN" -q set "firewall.$_section=rule" || return 1
                        "$SS_FM_UCI_BIN" -q set "firewall.$_section.name=$_id" || return 1
                        "$SS_FM_UCI_BIN" -q set "firewall.$_section.enabled=1" || return 1
                        "$SS_FM_UCI_BIN" -q set "firewall.$_section.proto=$_proto" || return 1
                        "$SS_FM_UCI_BIN" -q set "firewall.$_section.target=$_target" || return 1
                        for _pair in "$@"; do
                                _key=${_pair%%=*}; _value=${_pair#*=}
                                "$SS_FM_UCI_BIN" -q set "firewall.$_section.$_key=$_value" || return 1
                        done
                        ;;
                set)
                        ss_fm_section_exists "$_section" rule || { printf 'Suite rule %s is missing.\n' "$_id" >&2; return 1; }
                        _src=$(ss_fmr_rule_get "$_section" src '')
                        _dest=$(ss_fmr_rule_get "$_section" dest '')
                        _family=$(ss_fmr_rule_get "$_section" family '')
                        _proto=$(ss_fmr_rule_get "$_section" proto tcpudp)
                        _src_ip=$(ss_fmr_rule_get "$_section" src_ip '')
                        _dest_ip=$(ss_fmr_rule_get "$_section" dest_ip '')
                        _src_port=$(ss_fmr_rule_get "$_section" src_port '')
                        _dest_port=$(ss_fmr_rule_get "$_section" dest_port '')
                        _icmp=$(ss_fmr_rule_get "$_section" icmp_type '')
                        _target=$(ss_fmr_rule_get "$_section" target DROP)
                        [ "$#" -gt 0 ] || return 2
                        _seen='|'
                        for _pair in "$@"; do
                                case "$_pair" in *=*) _key=${_pair%%=*}; _value=${_pair#*=} ;; *) return 1 ;; esac
                                ss_fmr_seen "$_seen" "$_key" && { printf 'Duplicate firewall rule field: %s\n' "$_key" >&2; return 1; }
                                _seen="$_seen$_key|"
                                case "$_key" in
                                        src) _src=$_value ;;
                                        dest) _dest=$_value ;;
                                        family) _family=$_value ;;
                                        proto) _proto=$_value ;;
                                        src_ip) _src_ip=$_value ;;
                                        dest_ip) _dest_ip=$_value ;;
                                        src_port) _src_port=$_value ;;
                                        dest_port) _dest_port=$_value ;;
                                        icmp_type) _icmp=$_value ;;
                                        target) _target=$_value ;;
                                        *) printf 'Unsupported firewall rule field: %s\n' "$_key" >&2; return 1 ;;
                                esac
                        done
                        ss_fmr_rule_validate "$_src" "$_dest" "$_family" "$_proto" "$_src_ip" "$_dest_ip" "$_src_port" "$_dest_port" "$_icmp" "$_target" || return 1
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
                        ss_fm_section_exists "$_section" rule || { printf 'Suite rule %s is missing.\n' "$_id" >&2; return 1; }
                        "$SS_FM_UCI_BIN" -q delete "firewall.$_section"
                        ;;
                *) return 2 ;;
        esac
}
ss_fmr_change() {
        _action=$1; _id=$2; shift 2
        ss_fmr_rule_change "$_action" "$_id" "$@"
}
