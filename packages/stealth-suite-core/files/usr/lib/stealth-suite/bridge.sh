#!/bin/sh
# Independently-owned nftables bridge-family filter. It never edits inet fw4
# or the Suite's inet stealth_suite table.
SS_BR_UCI_BIN=${STEALTH_SUITE_BRIDGE_UCI_BIN:-uci}
SS_BR_NFT_BIN=${STEALTH_SUITE_BRIDGE_NFT_BIN:-nft}
SS_BR_STATE_DIR=${STEALTH_SUITE_BRIDGE_STATE_DIR:-/etc/stealth-suite/bridge-firewall}
SS_BR_TMP=${STEALTH_SUITE_BRIDGE_TMP:-/tmp/stealth-suite-bridge-firewall}
SS_BR_LOCK=${STEALTH_SUITE_BRIDGE_LOCK:-/var/lock/stealth-suite-bridge-firewall.lock}
SS_BR_PENDING=${STEALTH_SUITE_BRIDGE_PENDING:-$SS_BR_STATE_DIR/pending}
SS_BR_ACTIVE=${STEALTH_SUITE_BRIDGE_ACTIVE:-$SS_BR_STATE_DIR/active}
SS_BR_TABLE=stealth_suite_bridge
SS_BR_MARK='comment "stealth-suite-bridge-owned"'
SS_BR_WATCHDOG=${STEALTH_SUITE_BRIDGE_WATCHDOG:-/usr/lib/stealth-suite/bridge-watchdog.sh}
SS_BR_SYS_CLASS_NET=${STEALTH_SUITE_BRIDGE_SYS_CLASS_NET:-/sys/class/net}

ss_br_get() {
        _section=$1 _option=$2 _default=${3:-}
        _value=$("$SS_BR_UCI_BIN" -q get "stealth-suite.$_section.$_option" 2>/dev/null) || _value=
        [ -n "$_value" ] && { printf '%s\n' "$_value"; return 0; }
        printf '%s\n' "$_default"
}

ss_br_ids() {
        "$SS_BR_UCI_BIN" -q show stealth-suite 2>/dev/null |
                sed -n 's/^stealth-suite\.\([A-Za-z0-9_-][A-Za-z0-9_-]*\)=bridge_rule$/\1/p'
}

ss_br_valid_id() {
        case "$1" in ''|*[!A-Za-z0-9_-]*) return 1 ;; esac
        awk -v v="$1" 'BEGIN { exit (length(v) > 32) }'
}

ss_br_mac_group_ids() {
        "$SS_BR_UCI_BIN" -q show stealth-suite 2>/dev/null |
                sed -n 's/^stealth-suite\.\([A-Za-z0-9_-][A-Za-z0-9_-]*\)=mac_group$/\1/p'
}

ss_br_mac_group_members() {
        _group=$1
        ss_br_valid_id "$_group" || return 1
        "$SS_BR_UCI_BIN" -q show stealth-suite 2>/dev/null |
                awk -v key="stealth-suite.$_group.member" '
                  BEGIN { quote=sprintf("%c",39) }
                  {
                        separator=index($0,"=")
                        if (!separator || substr($0,1,separator-1)!=key) next
                        value=substr($0,separator+1)
                        sub("^" quote,"",value)
                        sub(quote "$","",value)
                        value=tolower(value)
                        n=split(value,octets,":")
                        bad=(n!=6)
                        for(i=1;i<=n;i++)
                                if(length(octets[i])!=2 || octets[i] !~ /^[[:xdigit:]][[:xdigit:]]$/) bad=1
                        if(bad) { invalid=1; next }
                        if(seen[value]++) duplicate=1
                        else print value
                  }
                  END { if(invalid || duplicate) exit 1 }
                '
}

ss_br_find_mac_group() {
        _wanted=$1
        ss_br_valid_id "$_wanted" || return 1
        for _candidate in $(ss_br_mac_group_ids); do
                [ "$_candidate" = "$_wanted" ] || continue
                [ "$(ss_br_get "$_candidate" enabled 0)" = 1 ] || return 1
                SS_BR_GROUP_MEMBERS=$(ss_br_mac_group_members "$_candidate") || return 1
                [ -n "$SS_BR_GROUP_MEMBERS" ] || return 1
                return 0
        done
        return 1
}

ss_br_render_mac_sets() {
        _groups=
        for _id in $(ss_br_ids); do
                [ "$(ss_br_get "$_id" enabled 0)" = 1 ] || continue
                for _group in "$(ss_br_get "$_id" src_mac_group '')" "$(ss_br_get "$_id" dst_mac_group '')"; do
                        [ -n "$_group" ] || continue
                        case " $_groups " in *" $_group "*) continue ;; esac
                        if [ -n "$_groups" ]; then _groups="$_groups $_group"; else _groups=$_group; fi
                done
        done
        for _group in $_groups; do
                ss_br_find_mac_group "$_group" || {
                        printf 'Bridge rule references missing, disabled, empty or invalid trusted-device MAC group: %s.\n' "$_group" >&2
                        return 1
                }
                _elements=
                for _member in $SS_BR_GROUP_MEMBERS; do
                        ss_br_valid_mac "$_member" || return 1
                        if [ -n "$_elements" ]; then _elements="$_elements, $_member"; else _elements=$_member; fi
                done
                printf '  set ss_br_mac_%s { type ether_addr; elements = { %s }; }\n' "$_group" "$_elements"
        done
}

ss_br_valid_ifname() {
        case "$1" in ''|*[!A-Za-z0-9_.:%-]*) return 1 ;; esac
        awk -v v="$1" 'BEGIN { exit (length(v) > 15) }'
}

ss_br_is_bridge_port() {
        _ifname=$1
        _ifdir="$SS_BR_SYS_CLASS_NET/$_ifname"
        [ -d "$_ifdir" ] || return 1
        [ -L "$_ifdir/master" ] || return 1
        _master_link=$(readlink "$_ifdir/master" 2>/dev/null) || return 1
        [ -n "$_master_link" ] || return 1
        _master_name=$(basename "$_master_link")
        case "$_master_name" in ''|*[!A-Za-z0-9_.:-]*) return 1 ;; esac
        [ -d "$SS_BR_SYS_CLASS_NET/$_master_name/bridge" ]
}

ss_br_valid_mac() {
        printf '%s\n' "$1" | awk -F: 'BEGIN { ok=1; seen=0 } {
                seen=1
                if (NF != 6) { ok=0; next }
                for (i=1; i<=6; i++) if ($i !~ /^[[:xdigit:]][[:xdigit:]]$/) ok=0
        } END { exit !(ok && seen) }'
}

ss_br_valid_uint() {
        case "$1" in ''|*[!0-9]*) return 1 ;; esac
        awk -v v="$1" -v lo="$2" -v hi="$3" 'BEGIN { exit (v < lo || v > hi || v != int(v)) }'
}

ss_br_valid_port_range() {
        _range=$1
        case "$_range" in ''|*[!0-9-]*) return 1 ;; esac
        case "$_range" in
                *-*)
                        _range_start=${_range%%-*}
                        _range_end=${_range#*-}
                        case "$_range_end" in *-*) return 1 ;; esac
                        ss_br_valid_uint "$_range_start" 1 65535 || return 1
                        ss_br_valid_uint "$_range_end" 1 65535 || return 1
                        [ "$_range_start" -le "$_range_end" ]
                        ;;
                *)
                        ss_br_valid_uint "$_range" 1 65535
                        ;;
        esac
}

ss_br_monotonic() {
        if [ -r /proc/uptime ]; then awk '{ printf "%d\n", $1 }' /proc/uptime
        else date +%s
        fi
}

ss_br_prepare() {
        umask 077
        for _p in "$SS_BR_STATE_DIR" "$SS_BR_TMP" "$SS_BR_LOCK" "$SS_BR_PENDING" "$SS_BR_ACTIVE"; do
                [ ! -L "$_p" ] || { printf 'Refusing symlinked bridge-firewall path: %s\n' "$_p" >&2; return 1; }
        done
        mkdir -p "$SS_BR_STATE_DIR" "$SS_BR_TMP" || return 1
        chmod 700 "$SS_BR_STATE_DIR" "$SS_BR_TMP" 2>/dev/null || :
}

ss_br_lock() {
        [ ! -L "$SS_BR_LOCK" ] || return 1
        mkdir "$SS_BR_LOCK" 2>/dev/null || { printf 'Bridge firewall transaction is locked.\n' >&2; return 1; }
        printf '%s\n' "$$" > "$SS_BR_LOCK/pid" || { rmdir "$SS_BR_LOCK"; return 1; }
}

ss_br_unlock() {
        rm -f "$SS_BR_LOCK/pid" 2>/dev/null || :
        rmdir "$SS_BR_LOCK" 2>/dev/null || :
}

ss_br_require_clean() {
        _changes=$("$SS_BR_UCI_BIN" -q changes stealth-suite 2>/dev/null) || {
                printf 'Cannot inspect staged Stealth Suite UCI edits; refusing bridge policy write.\n' >&2
                return 1
        }
        [ -z "$_changes" ] || {
                printf 'Save or revert staged Stealth Suite UCI edits before applying bridge policy.\n' >&2
                return 1
        }
}

ss_br_table_state() {
        _dump=${1:-$SS_BR_TMP/current.nft}
        if ! "$SS_BR_NFT_BIN" list tables > "$SS_BR_TMP/tables.out" 2>/dev/null; then
                printf 'error\n'; return 1
        fi
        if ! grep -Fx "table bridge $SS_BR_TABLE" "$SS_BR_TMP/tables.out" >/dev/null 2>&1; then
                printf 'absent\n'; return 0
        fi
        if ! "$SS_BR_NFT_BIN" list table bridge "$SS_BR_TABLE" > "$_dump" 2>/dev/null; then
                printf 'error\n'; return 1
        fi
        if grep -F "$SS_BR_MARK" "$_dump" >/dev/null 2>&1; then printf 'managed\n'
        else printf 'foreign\n'
        fi
}

ss_br_checksum() {
        sed 's/counter packets [0-9][0-9]* bytes [0-9][0-9]*/counter/g' "$1" |
                cksum | awk '{ print $1 ":" $2 }'
}

ss_br_valid_checksum() {
        case "$1" in ''|*[!0-9:]*|:*|*:) return 1 ;; *:*) ;; *) return 1 ;; esac
        case "${1#*:}" in *:*) return 1 ;; esac
}

# Fingerprint the committed Suite configuration used to render bridge policy.
ss_br_config_checksum() {
        _br_config_output=$1
        "$SS_BR_UCI_BIN" -q export stealth-suite > "$_br_config_output.raw" 2>/dev/null || {
                rm -f "$_br_config_output.raw" "$_br_config_output"
                return 1
        }
        chmod 600 "$_br_config_output.raw" || {
                rm -f "$_br_config_output.raw" "$_br_config_output"
                return 1
        }
        _br_config_value=$(cksum "$_br_config_output.raw" 2>/dev/null | awk '{ print $1 ":" $2 }') || {
                rm -f "$_br_config_output.raw" "$_br_config_output"
                return 1
        }
        rm -f "$_br_config_output.raw" || {
                rm -f "$_br_config_output"
                return 1
        }
        ss_br_valid_checksum "$_br_config_value" || {
                rm -f "$_br_config_output"
                return 1
        }
        printf '%s\n' "$_br_config_value"
}

ss_br_validate_rules() {
        _count=0
        for _id in $(ss_br_ids); do
                ss_br_valid_id "$_id" || { printf 'Invalid bridge rule section ID.\n' >&2; return 1; }
                [ "$(ss_br_get "$_id" enabled 0)" = 1 ] || continue
                _count=$((_count + 1))
                _chain=$(ss_br_get "$_id" chain forward)
                _iif=$(ss_br_get "$_id" iifname '')
                _oif=$(ss_br_get "$_id" oifname '')
                _src=$(ss_br_get "$_id" src_mac '')
                _dst=$(ss_br_get "$_id" dst_mac '')
                _src_group=$(ss_br_get "$_id" src_mac_group '')
                _dst_group=$(ss_br_get "$_id" dst_mac_group '')
                _type=$(ss_br_get "$_id" ethertype '')
                _vlan=$(ss_br_get "$_id" vlan_id '')
                _protocol=$(ss_br_get "$_id" protocol '')
                _dport=$(ss_br_get "$_id" dport '')
                _action=$(ss_br_get "$_id" action drop)
                _order=$(ss_br_get "$_id" order 1000)
                case "$_chain" in prerouting|input|forward|output|postrouting) ;; *) printf 'Bridge rule %s has an invalid hook.\n' "$_id" >&2; return 1 ;; esac
                case "$_chain" in
                        prerouting)
                                [ -z "$_oif" ] || {
                                        printf 'Bridge prerouting rule %s cannot select an egress bridge port before the forwarding-database decision.\n' "$_id" >&2
                                        return 1
                                }
                                ss_br_valid_ifname "$_iif" || { printf 'Bridge rule %s requires a valid ingress bridge-port device.\n' "$_id" >&2; return 1; }
                                ss_br_is_bridge_port "$_iif" || { printf 'Bridge rule %s ingress device is not currently a member of a Linux bridge.\n' "$_id" >&2; return 1; }
                                ;;
                        input)
                                [ -z "$_oif" ] || {
                                        printf 'Bridge input rule %s cannot select an egress bridge port.\n' "$_id" >&2
                                        return 1
                                }
                                ss_br_valid_ifname "$_iif" || { printf 'Bridge rule %s requires a valid ingress bridge-port device.\n' "$_id" >&2; return 1; }
                                ss_br_is_bridge_port "$_iif" || { printf 'Bridge rule %s ingress device is not currently a member of a Linux bridge.\n' "$_id" >&2; return 1; }
                                ;;
                        output|postrouting)
                                [ -z "$_iif" ] || {
                                        printf 'Bridge %s rule %s cannot select an ingress bridge port; this hook requires an egress port.\n' "$_chain" "$_id" >&2
                                        return 1
                                }
                                ss_br_valid_ifname "$_oif" || {
                                        printf 'Bridge %s rule %s requires a valid egress bridge-port device.\n' "$_chain" "$_id" >&2
                                        return 1
                                }
                                ss_br_is_bridge_port "$_oif" || {
                                        printf 'Bridge rule %s egress device is not currently a member of a Linux bridge.\n' "$_id" >&2
                                        return 1
                                }
                                ;;
                        *)
                                ss_br_valid_ifname "$_iif" || { printf 'Bridge rule %s requires a valid ingress bridge-port device.\n' "$_id" >&2; return 1; }
                                ss_br_is_bridge_port "$_iif" || { printf 'Bridge rule %s ingress device is not currently a member of a Linux bridge.\n' "$_id" >&2; return 1; }
                                if [ -n "$_oif" ]; then
                                        ss_br_valid_ifname "$_oif" || { printf 'Bridge rule %s has an invalid egress device.\n' "$_id" >&2; return 1; }
                                        ss_br_is_bridge_port "$_oif" || { printf 'Bridge rule %s egress device is not currently a member of a Linux bridge.\n' "$_id" >&2; return 1; }
                                fi
                                ;;
                esac
                if [ -n "$_src" ]; then ss_br_valid_mac "$_src" || { printf 'Bridge rule %s has an invalid source MAC.\n' "$_id" >&2; return 1; }; fi
                if [ -n "$_dst" ]; then ss_br_valid_mac "$_dst" || { printf 'Bridge rule %s has an invalid destination MAC.\n' "$_id" >&2; return 1; }; fi
                if [ -n "$_src" ] && [ -n "$_src_group" ]; then
                        printf 'Bridge rule %s must use either a source MAC or source MAC group, not both.\n' "$_id" >&2
                        return 1
                fi
                if [ -n "$_dst" ] && [ -n "$_dst_group" ]; then
                        printf 'Bridge rule %s must use either a destination MAC or destination MAC group, not both.\n' "$_id" >&2
                        return 1
                fi
                if [ -n "$_src_group" ]; then
                        ss_br_find_mac_group "$_src_group" || {
                                printf 'Bridge rule %s references missing, disabled, empty or invalid source MAC group.\n' "$_id" >&2
                                return 1
                        }
                fi
                if [ -n "$_dst_group" ]; then
                        ss_br_find_mac_group "$_dst_group" || {
                                printf 'Bridge rule %s references missing, disabled, empty or invalid destination MAC group.\n' "$_id" >&2
                                return 1
                        }
                fi
                case "$_type" in ''|ipv4|ipv6|arp) ;; *) printf 'Bridge rule %s has an unsupported EtherType selector.\n' "$_id" >&2; return 1 ;; esac
                if [ -n "$_vlan" ]; then ss_br_valid_uint "$_vlan" 1 4094 || { printf 'Bridge rule %s VLAN ID must be 1-4094.\n' "$_id" >&2; return 1; }; fi
                [ -z "$_vlan" ] || [ -z "$_type" ] || {
                        printf 'Bridge rule %s must select either a VLAN ID or an EtherType; combining these selectors is not supported.\n' "$_id" >&2
                        return 1
                }
                if [ -n "$_protocol" ] || [ -n "$_dport" ]; then
                        case "$_protocol" in tcp|udp|tcp_udp) ;; *)
                                printf 'Bridge rule %s requires TCP, UDP or TCP+UDP when a destination port is set.\n' "$_id" >&2
                                return 1 ;;
                        esac
                        ss_br_valid_port_range "$_dport" || {
                                printf 'Bridge rule %s requires a destination port/range from 1-65535.\n' "$_id" >&2
                                return 1
                        }
                        [ "$_type" != arp ] || {
                                printf 'Bridge rule %s cannot combine an ARP EtherType with a TCP/UDP port selector.\n' "$_id" >&2
                                return 1
                        }
                fi
                [ -n "$_src" ] || [ -n "$_dst" ] || [ -n "$_src_group" ] || [ -n "$_dst_group" ] ||
                        [ -n "$_type" ] || [ -n "$_vlan" ] || [ -n "$_protocol" ] || {
                        printf 'Bridge rule %s needs a MAC, EtherType, VLAN or TCP/UDP destination-port match in addition to its ingress device.\n' "$_id" >&2
                        return 1
                }
                case "$_action" in
                        accept|drop) : ;;
                        notrack)
                                [ "$_chain" = prerouting ] || {
                                        printf 'Bridge rule %s may use notrack only in prerouting, before bridge connection tracking.\n' "$_id" >&2
                                        return 1
                                }
                                ;;
                        *) printf 'Bridge rule %s action must be accept, drop or notrack.\n' "$_id" >&2; return 1 ;;
                esac
                ss_br_valid_uint "$_order" 0 65535 || { printf 'Bridge rule %s order must be 0-65535.\n' "$_id" >&2; return 1; }
        done
        [ "$_count" -gt 0 ] || { printf 'At least one enabled bridge rule is required.\n' >&2; return 1; }
}

ss_br_emit_chain() {
        _chain=$1
        _list=$(for _id in $(ss_br_ids); do
                [ "$(ss_br_get "$_id" enabled 0)" = 1 ] || continue
                [ "$(ss_br_get "$_id" chain forward)" = "$_chain" ] || continue
                _ord=$(ss_br_get "$_id" order 1000)
                printf '%05d %s\n' "$_ord" "$_id"
        done | sort -k1,1n -k2,2)
        [ -n "$_list" ] || return 0
        _priority=-200
        case "$_chain" in
                prerouting) _priority=-300 ;;
                output) _priority=200 ;;
                input|forward|postrouting) : ;;
                *) return 1 ;;
        esac
        printf '  chain %s {\n' "$_chain"
        printf '    type filter hook %s priority %s; policy accept;\n' "$_chain" "$_priority"
        printf '%s\n' "$_list" | while read -r _ord _id; do
                [ -n "$_id" ] || continue
                _iif=$(ss_br_get "$_id" iifname '')
                _oif=$(ss_br_get "$_id" oifname '')
                _src=$(ss_br_get "$_id" src_mac '')
                _dst=$(ss_br_get "$_id" dst_mac '')
                _src_group=$(ss_br_get "$_id" src_mac_group '')
                _dst_group=$(ss_br_get "$_id" dst_mac_group '')
                _type=$(ss_br_get "$_id" ethertype '')
                _vlan=$(ss_br_get "$_id" vlan_id '')
                _protocol=$(ss_br_get "$_id" protocol '')
                _dport=$(ss_br_get "$_id" dport '')
                _action=$(ss_br_get "$_id" action drop)
                [ -z "$_iif" ] || printf '    iifname "%s"' "$_iif"
                [ -z "$_oif" ] || {
                        if [ -n "$_iif" ]; then
                                printf ' oifname "%s"' "$_oif"
                        else
                                printf '    oifname "%s"' "$_oif"
                        fi
                }
                [ -z "$_src" ] || printf ' ether saddr %s' "$_src"
                [ -z "$_dst" ] || printf ' ether daddr %s' "$_dst"
                [ -z "$_src_group" ] || printf ' ether saddr @ss_br_mac_%s' "$_src_group"
                [ -z "$_dst_group" ] || printf ' ether daddr @ss_br_mac_%s' "$_dst_group"
                case "$_type" in ipv4) printf ' ether type ip' ;; ipv6) printf ' ether type ip6' ;; arp) printf ' ether type arp' ;; esac
                [ -z "$_vlan" ] || printf ' vlan id %s' "$_vlan"
                if [ -n "$_protocol" ]; then
                        if [ -n "$_vlan" ]; then
                                printf ' vlan type { ip, ip6 }'
                        elif [ -z "$_type" ]; then
                                printf ' ether type { ip, ip6 }'
                        fi
                fi
                case "$_protocol" in
                        tcp) printf ' meta l4proto tcp tcp dport %s' "$_dport" ;;
                        udp) printf ' meta l4proto udp udp dport %s' "$_dport" ;;
                        tcp_udp) printf ' meta l4proto { tcp, udp } th dport %s' "$_dport" ;;
                esac
                if [ "$_action" = notrack ]; then
                        printf ' notrack counter comment "stealth-suite-bridge-rule:%s"\n' "$_id"
                else
                        printf ' counter %s comment "stealth-suite-bridge-rule:%s"\n' "$_action" "$_id"
                fi
        done
        printf '  }\n'
}

ss_br_render_file() {
        _out=$1
        _state=$(ss_br_table_state "$SS_BR_TMP/render-current.nft") || _state=error
        case "$_state" in absent|managed) ;; foreign) printf 'Refusing foreign bridge table %s.\n' "$SS_BR_TABLE" >&2; return 1 ;; *) return 1 ;; esac
        {
                [ "$_state" != managed ] || printf 'delete table bridge %s\n' "$SS_BR_TABLE"
                printf 'table bridge %s {\n' "$SS_BR_TABLE"
                printf '  comment "stealth-suite-bridge-owned"\n'
                ss_br_render_mac_sets || return 1
                ss_br_emit_chain prerouting
                ss_br_emit_chain input
                ss_br_emit_chain forward
                ss_br_emit_chain output
                ss_br_emit_chain postrouting
                printf '}\n'
        } > "$_out"
}

ss_br_validate() {
        [ "$(ss_br_get bridge_firewall enabled 0)" = 1 ] || { printf 'Bridge firewall module is disabled.\n' >&2; return 1; }
        _timeout=$(ss_br_get bridge_firewall confirm_timeout 90)
        ss_br_valid_uint "$_timeout" 30 600 || { printf 'Bridge confirmation timeout must be 30-600 seconds.\n' >&2; return 1; }
        ss_br_require_clean || return 1
        ss_br_validate_rules || return 1
        ss_br_prepare || return 1
        ss_br_render_file "$SS_BR_TMP/candidate.nft" || return 1
        "$SS_BR_NFT_BIN" -c -f "$SS_BR_TMP/candidate.nft" || {
                printf 'nftables rejected bridge policy; no change was made.\n' >&2
                return 1
        }
        printf 'Valid bridge policy; nftables check passed. No live table was changed.\n'
}

ss_br_token() {
        _t=$(od -An -N12 -tx1 /dev/urandom 2>/dev/null | tr -d ' \n')
        case "$_t" in ''|*[!A-Fa-f0-9]*) _t="$(date +%s)$$" ;; esac
        printf '%s\n' "$_t"
}

ss_br_write_record() {
        _path=$1 _token=$2 _old=$3 _timeout=$4 _started=$5 _checksum=$6 _config_checksum=${7:-}
        _tmp="$_path.tmp.$$"
        [ ! -e "$_tmp" ] && [ ! -L "$_tmp" ] || return 1
        [ -z "$_config_checksum" ] || ss_br_valid_checksum "$_config_checksum" || return 1
        printf '%s|%s|%s|%s|%s|%s\n' "$_token" "$_old" "$_timeout" "$_started" "$_checksum" "$_config_checksum" > "$_tmp" || return 1
        chmod 600 "$_tmp" || { rm -f "$_tmp"; return 1; }
        mv "$_tmp" "$_path" || { rm -f "$_tmp"; return 1; }
}

ss_br_read_record() {
        _path=$1
        [ ! -L "$_path" ] && [ -f "$_path" ] || return 1
        IFS='|' read -r SS_BR_TOKEN SS_BR_OLD_STATE SS_BR_TIMEOUT SS_BR_STARTED SS_BR_APPLIED_CHECKSUM SS_BR_CONFIG_CHECKSUM < "$_path" || return 1
        case "$SS_BR_TOKEN" in ''|*[!A-Za-z0-9]*) return 1 ;; esac
        case "$SS_BR_OLD_STATE" in absent|managed) ;; *) return 1 ;; esac
        ss_br_valid_uint "$SS_BR_TIMEOUT" 30 600 && ss_br_valid_uint "$SS_BR_STARTED" 0 2147483647 || return 1
        case "$SS_BR_APPLIED_CHECKSUM" in waiting) ;; *) ss_br_valid_checksum "$SS_BR_APPLIED_CHECKSUM" || return 1 ;; esac
        [ -z "$SS_BR_CONFIG_CHECKSUM" ] || ss_br_valid_checksum "$SS_BR_CONFIG_CHECKSUM" || return 1
}

ss_br_restore_record() {
        _path=$1 _expected=${2:-}
        ss_br_read_record "$_path" || { printf 'Bridge transaction record is missing or invalid.\n' >&2; return 1; }
        [ -z "$_expected" ] || [ "$_expected" = "$SS_BR_TOKEN" ] || { printf 'Bridge transaction token mismatch.\n' >&2; return 1; }
        _state=$(ss_br_table_state "$SS_BR_TMP/restore-current.nft") || _state=error
        if [ "$_state" = foreign ] || [ "$_state" = error ]; then
                printf 'Refusing to restore over a foreign or unreadable bridge table.\n' >&2
                return 1
        fi
        if [ "$_state" = managed ]; then
                _current=$(ss_br_checksum "$SS_BR_TMP/restore-current.nft")
                [ "$SS_BR_APPLIED_CHECKSUM" != waiting ] && [ "$_current" = "$SS_BR_APPLIED_CHECKSUM" ] || {
                        printf 'Bridge table changed after Suite apply; refusing to overwrite drift. Journal retained.\n' >&2
                        return 1
                }
        elif [ "$SS_BR_OLD_STATE" = managed ]; then
                printf 'Expected an owned bridge table but it is absent; refusing to overwrite the administrator change. Journal retained.\n' >&2
                return 1
        fi
        : > "$SS_BR_TMP/restore.nft" || return 1
        if [ "$SS_BR_OLD_STATE" = managed ]; then
                [ -s "$SS_BR_STATE_DIR/previous.nft" ] || { printf 'Previous bridge table backup is missing.\n' >&2; return 1; }
                printf 'delete table bridge %s\n' "$SS_BR_TABLE" >> "$SS_BR_TMP/restore.nft"
                cat "$SS_BR_STATE_DIR/previous.nft" >> "$SS_BR_TMP/restore.nft" || return 1
                "$SS_BR_NFT_BIN" -c -f "$SS_BR_TMP/restore.nft" || return 1
                "$SS_BR_NFT_BIN" -f "$SS_BR_TMP/restore.nft" || return 1
        elif [ "$_state" = managed ]; then
                printf 'delete table bridge %s\n' "$SS_BR_TABLE" > "$SS_BR_TMP/restore.nft"
                "$SS_BR_NFT_BIN" -c -f "$SS_BR_TMP/restore.nft" || return 1
                "$SS_BR_NFT_BIN" -f "$SS_BR_TMP/restore.nft" || return 1
        fi
        rm -f "$_path" "$SS_BR_STATE_DIR/previous.nft" "$SS_BR_STATE_DIR/confirmed.nft"
        printf 'Bridge firewall transaction restored to its pre-apply state.\n'
}

ss_br_apply() {
        ss_br_prepare && ss_br_lock || return 1
        if [ -e "$SS_BR_PENDING" ] || [ -e "$SS_BR_ACTIVE" ]; then
                printf 'A bridge firewall transaction already exists; confirm, rollback or restore it first.\n' >&2
                ss_br_unlock; return 1
        fi
        if ! ss_br_validate; then ss_br_unlock; return 1; fi
        _state=$(ss_br_table_state "$SS_BR_TMP/old.nft") || { ss_br_unlock; return 1; }
        [ "$_state" != foreign ] || { printf 'Refusing foreign bridge table.\n' >&2; ss_br_unlock; return 1; }
        [ "$_state" != managed ] || cp "$SS_BR_TMP/old.nft" "$SS_BR_STATE_DIR/previous.nft" || { ss_br_unlock; return 1; }
        [ "$_state" = managed ] || rm -f "$SS_BR_STATE_DIR/previous.nft"
        _timeout=$(ss_br_get bridge_firewall confirm_timeout 90)
        _started=$(ss_br_monotonic)
        ss_br_valid_uint "$_started" 0 2147483647 || { ss_br_unlock; return 1; }
        _token=$(ss_br_token)
        ss_br_render_file "$SS_BR_TMP/apply.nft" || { ss_br_unlock; return 1; }
        "$SS_BR_NFT_BIN" -c -f "$SS_BR_TMP/apply.nft" || { ss_br_unlock; return 1; }
        _config_checksum=$(ss_br_config_checksum "$SS_BR_TMP/apply-config.normalized") || {
                printf 'Could not snapshot the committed Stealth Suite configuration for the bridge transaction.\n' >&2
                ss_br_unlock
                return 1
        }
        ss_br_write_record "$SS_BR_PENDING" "$_token" "$_state" "$_timeout" "$_started" waiting "$_config_checksum" || { ss_br_unlock; return 1; }
        if ! "$SS_BR_NFT_BIN" -f "$SS_BR_TMP/apply.nft"; then
                rm -f "$SS_BR_PENDING" "$SS_BR_STATE_DIR/previous.nft"
                ss_br_unlock
                printf 'Bridge nftables apply failed atomically; no change is retained.\n' >&2
                return 1
        fi
        _now_state=$(ss_br_table_state "$SS_BR_TMP/applied.nft") || _now_state=error
        [ "$_now_state" = managed ] || { ss_br_unlock; printf 'Applied bridge table could not be verified; journal retained.\n' >&2; return 1; }
        _checksum=$(ss_br_checksum "$SS_BR_TMP/applied.nft")
        ss_br_write_record "$SS_BR_PENDING" "$_token" "$_state" "$_timeout" "$_started" "$_checksum" "$_config_checksum" || { ss_br_unlock; return 1; }
        if [ "${STEALTH_SUITE_BRIDGE_DISABLE_WATCHDOG:-0}" != 1 ]; then
                _ready="$SS_BR_TMP/watchdog-$_token.ready"
                rm -f "$_ready"
                nohup "$SS_BR_WATCHDOG" "$_token" "$_timeout" "$_ready" >/dev/null 2>&1 </dev/null &
                sleep 1
                if ! grep -Fx "$_token" "$_ready" >/dev/null 2>&1; then
                        rm -f "$_ready"
                        ss_br_restore_record "$SS_BR_PENDING" "$_token" || :
                        ss_br_unlock
                        printf 'Bridge rollback watchdog failed to start; attempted immediate rollback.\n' >&2
                        return 1
                fi
                rm -f "$_ready"
        fi
        ss_br_unlock
        printf 'Bridge firewall applied. Confirm within %s seconds or it will roll back.\n' "$_timeout"
        printf 'Run: stealth-suite bridge confirm\n'
}

ss_br_confirm() {
        ss_br_prepare && ss_br_lock || return 1
        [ ! -e "$SS_BR_ACTIVE" ] || { printf 'A confirmed bridge policy already exists.\n' >&2; ss_br_unlock; return 1; }
        ss_br_read_record "$SS_BR_PENDING" || { printf 'No bridge policy is awaiting confirmation.\n' >&2; ss_br_unlock; return 1; }
        _expected=${1:-}
        [ -z "$_expected" ] || [ "$_expected" = "$SS_BR_TOKEN" ] || { ss_br_unlock; return 1; }
        _now=$(ss_br_monotonic)
        ss_br_valid_uint "$_now" 0 2147483647 || { ss_br_unlock; return 1; }
        if [ "$_now" -gt "$((SS_BR_STARTED + SS_BR_TIMEOUT))" ]; then
                printf 'Bridge confirmation deadline expired; rolling back.\n' >&2
                ss_br_restore_record "$SS_BR_PENDING" "$SS_BR_TOKEN"
                _rc=$?; ss_br_unlock; return "$_rc"
        fi
        ss_br_require_clean || { ss_br_unlock; return 1; }
        [ -n "$SS_BR_CONFIG_CHECKSUM" ] || {
                printf 'Pending bridge transaction has no UCI baseline; roll it back and apply again before confirming.\n' >&2
                ss_br_unlock
                return 1
        }
        _current_config_checksum=$(ss_br_config_checksum "$SS_BR_TMP/confirm-config.normalized") || {
                printf 'Could not export the committed Stealth Suite configuration; refusing bridge confirmation.\n' >&2
                ss_br_unlock
                return 1
        }
        [ "$_current_config_checksum" = "$SS_BR_CONFIG_CHECKSUM" ] || {
                printf 'Committed Stealth Suite configuration changed after bridge Apply; refusing confirmation. Roll back and apply the current configuration.\n' >&2
                ss_br_unlock
                return 1
        }
        ss_br_require_clean || { ss_br_unlock; return 1; }
        _state=$(ss_br_table_state "$SS_BR_TMP/confirm.nft") || _state=error
        [ "$_state" = managed ] || { printf 'Bridge table is absent, foreign or unreadable; refusing confirmation.\n' >&2; ss_br_unlock; return 1; }
        _checksum=$(ss_br_checksum "$SS_BR_TMP/confirm.nft")
        [ "$_checksum" = "$SS_BR_APPLIED_CHECKSUM" ] || { printf 'Bridge table drift detected; refusing confirmation.\n' >&2; ss_br_unlock; return 1; }
        cp "$SS_BR_TMP/confirm.nft" "$SS_BR_STATE_DIR/confirmed.nft" || { ss_br_unlock; return 1; }
        mv "$SS_BR_PENDING" "$SS_BR_ACTIVE" || { ss_br_unlock; return 1; }
        ss_br_unlock
        printf 'Bridge firewall confirmed; a boot snapshot and explicit restore record were saved.\n'
}

ss_br_rollback() {
        ss_br_prepare && ss_br_lock || return 1
        ss_br_restore_record "$SS_BR_PENDING" "${1:-}"
        _rc=$?; ss_br_unlock; return "$_rc"
}

ss_br_restore() {
        ss_br_prepare && ss_br_lock || return 1
        ss_br_restore_record "$SS_BR_ACTIVE" "${1:-}"
        _rc=$?; ss_br_unlock; return "$_rc"
}

ss_br_boot_pending() {
        ss_br_prepare && ss_br_lock || return 1
        ss_br_read_record "$SS_BR_PENDING" || {
                printf 'Pending bridge transaction record is invalid; refusing boot recovery.\\n' >&2
                ss_br_unlock
                return 1
        }
        _state=$(ss_br_table_state "$SS_BR_TMP/boot-pending.nft") || _state=error
        case "$_state" in
                foreign|error)
                        printf 'Refusing foreign or unreadable bridge table during pending boot recovery.\\n' >&2
                        ss_br_unlock
                        return 1
                        ;;
                managed)
                        ss_br_restore_record "$SS_BR_PENDING" "$SS_BR_TOKEN"
                        _rc=$?
                        ss_br_unlock
                        return "$_rc"
                        ;;
                absent)
                        # Kernel nftables tables do not survive reboot. If the
                        # pre-apply table was Suite-owned, restore its saved
                        # snapshot; if it was absent, rollback is already complete.
                        if [ "$SS_BR_OLD_STATE" = managed ]; then
                                [ -s "$SS_BR_STATE_DIR/previous.nft" ] &&
                                grep -q "^table bridge $SS_BR_TABLE" "$SS_BR_STATE_DIR/previous.nft" &&
                                grep -F "$SS_BR_MARK" "$SS_BR_STATE_DIR/previous.nft" >/dev/null || {
                                        printf 'Previous owned bridge table snapshot is missing or invalid; journal retained.\\n' >&2
                                        ss_br_unlock
                                        return 1
                                }
                                "$SS_BR_NFT_BIN" -c -f "$SS_BR_STATE_DIR/previous.nft" &&
                                "$SS_BR_NFT_BIN" -f "$SS_BR_STATE_DIR/previous.nft" || {
                                        printf 'Could not restore the pre-apply bridge table after reboot; journal retained.\\n' >&2
                                        ss_br_unlock
                                        return 1
                                }
                                _restored=$(ss_br_table_state "$SS_BR_TMP/boot-previous.nft") || _restored=error
                                [ "$_restored" = managed ] || {
                                        printf 'Previous bridge table failed post-restore ownership verification.\\n' >&2
                                        ss_br_unlock
                                        return 1
                                }
                        fi
                        rm -f "$SS_BR_PENDING" "$SS_BR_STATE_DIR/previous.nft" "$SS_BR_STATE_DIR/confirmed.nft"
                        ss_br_unlock
                        printf 'Pending bridge firewall transaction rolled back after reboot.\\n'
                        return 0
                        ;;
        esac
}

ss_br_boot() {
        ss_br_prepare || return 1
        if [ -e "$SS_BR_PENDING" ]; then
                ss_br_boot_pending
                return $?
        fi
        [ -e "$SS_BR_ACTIVE" ] || { printf 'No confirmed bridge policy to restore.\\n'; return 0; }
        ss_br_read_record "$SS_BR_ACTIVE" || { printf 'Confirmed bridge record is invalid.\\n' >&2; return 1; }
        [ -r "$SS_BR_STATE_DIR/confirmed.nft" ] || { printf 'Confirmed bridge snapshot is missing.\\n' >&2; return 1; }
        _state=$(ss_br_table_state "$SS_BR_TMP/boot-current.nft") || _state=error
        case "$_state" in
                foreign|error) printf 'Refusing foreign/unreadable bridge table on boot.\\n' >&2; return 1 ;;
                managed)
                        _checksum=$(ss_br_checksum "$SS_BR_TMP/boot-current.nft")
                        [ "$_checksum" = "$SS_BR_APPLIED_CHECKSUM" ] || { printf 'Bridge table drift detected on boot; refusing reconciliation.\\n' >&2; return 1; }
                        printf 'Confirmed bridge table is already present and unchanged.\\n'
                        return 0
                        ;;
                absent) ;;
        esac
        "$SS_BR_NFT_BIN" -c -f "$SS_BR_STATE_DIR/confirmed.nft" || return 1
        "$SS_BR_NFT_BIN" -f "$SS_BR_STATE_DIR/confirmed.nft" || return 1
        _state=$(ss_br_table_state "$SS_BR_TMP/boot-applied.nft") || _state=error
        [ "$_state" = managed ] || { printf 'Confirmed bridge table could not be restored on boot.\\n' >&2; return 1; }
        _checksum=$(ss_br_checksum "$SS_BR_TMP/boot-applied.nft")
        [ "$_checksum" = "$SS_BR_APPLIED_CHECKSUM" ] || { printf 'Restored bridge table checksum differs from its confirmed snapshot.\\n' >&2; return 1; }
        printf 'Confirmed bridge firewall policy restored on boot.\\n'
}

ss_br_disable() {
        ss_br_prepare || return 1
        [ ! -e "$SS_BR_PENDING" ] || { ss_br_rollback ""; return $?; }
        [ ! -e "$SS_BR_ACTIVE" ] || { ss_br_restore ""; return $?; }
        _state=$(ss_br_table_state "$SS_BR_TMP/disable.nft") || _state=error
        case "$_state" in absent) printf 'No bridge table is active.\n'; return 0 ;; managed|foreign) printf 'Bridge table exists without a Suite transaction record; refusing to delete it.\n' >&2; return 1 ;; *) return 1 ;; esac
}

ss_br_status() {
        ss_br_prepare || return 1
        _state=$(ss_br_table_state "$SS_BR_TMP/status.nft") || _state=error
        printf 'Bridge-family table: %s\n' "$_state"
        printf 'Owned table: bridge %s\n' "$SS_BR_TABLE"
        printf 'Module enabled: %s\n' "$(ss_br_get bridge_firewall enabled 0)"
        printf 'Confirmation timeout: %s\n' "$(ss_br_get bridge_firewall confirm_timeout 90)"
        if [ -e "$SS_BR_PENDING" ]; then ss_br_read_record "$SS_BR_PENDING" || return 1; printf 'Transaction: pending (%s seconds)\n' "$SS_BR_TIMEOUT"
        elif [ -e "$SS_BR_ACTIVE" ]; then ss_br_read_record "$SS_BR_ACTIVE" || return 1; printf 'Transaction: confirmed; explicit restore available\n'
        else printf 'Transaction: none\n'
        fi
}

# Read-only bridge-family rule counters. Only the exact Suite owner marker is read;
# this command never creates, deletes, resets or reloads bridge rules.
ss_br_stats() {
        ss_br_prepare || return 1
        _state=$(ss_br_table_state "$SS_BR_TMP/stats.nft") || _state=error
        printf 'bridge_stats=read_only\n'
        printf 'bridge_table_state=%s\n' "$_state"
        _configured=0
        for _id in $(ss_br_ids); do
                ss_br_valid_id "$_id" || continue
                [ "$(ss_br_get "$_id" enabled 0)" = 1 ] || continue
                _configured=$((_configured + 1))
        done
        printf 'bridge_rules_enabled_count=%s\n' "$_configured"
        : > "$SS_BR_TMP/stats.parsed" || return 1
        if [ "$_state" = managed ]; then
                awk '
                        {
                                marker = "comment \"stealth-suite-bridge-rule:"
                                pos = index($0, marker)
                                if (!pos) next
                                rest = substr($0, pos + length(marker))
                                ending = index(rest, "\"")
                                if (!ending) next
                                id = substr(rest, 1, ending - 1)
                                if (id !~ /^[A-Za-z0-9_-]+$/) next
                                seen[id]++
                                if (seen[id] > 1) {
                                        state[id] = "ambiguous"
                                        action[id] = "unknown"
                                        packets[id] = "unknown"
                                        bytes[id] = "unknown"
                                        next
                                }
                                before = substr($0, 1, pos - 1)
                                sub(/[[:space:]]+$/, "", before)
                                words = split(before, fields, /[[:space:]]+/)
                                action[id] = words > 0 ? fields[words] : "unknown"
                                if (action[id] != "drop" && action[id] != "accept")
                                        action[id] = "unknown"
                                counters = $0
                                if (counters ~ /counter packets [0-9][0-9]* bytes [0-9][0-9]*/) {
                                        sub(/^.*counter packets /, "", counters)
                                        packets[id] = counters
                                        sub(/[^0-9].*$/, "", packets[id])
                                        sub(/^.* bytes /, "", counters)
                                        bytes[id] = counters
                                        sub(/[^0-9].*$/, "", bytes[id])
                                        state[id] = "loaded"
                                } else {
                                        packets[id] = "unknown"
                                        bytes[id] = "unknown"
                                        state[id] = "not_instrumented"
                                }
                        }
                        END {
                                for (id in seen)
                                        printf "%s|%s|%s|%s|%s\n", id, action[id], state[id], packets[id], bytes[id]
                        }
                ' "$SS_BR_TMP/stats.nft" > "$SS_BR_TMP/stats.parsed" || return 1
        fi
        _live=$(awk 'END { print NR + 0 }' "$SS_BR_TMP/stats.parsed")
        printf 'bridge_rules_live_count=%s\n' "$_live"
        for _id in $(ss_br_ids); do
                ss_br_valid_id "$_id" || continue
                [ "$(ss_br_get "$_id" enabled 0)" = 1 ] || continue
                _line=$(awk -F'|' -v id="$_id" '$1 == id { print; found=1; exit } END { if (!found) exit 1 }' \
                        "$SS_BR_TMP/stats.parsed" 2>/dev/null) || _line=
                if [ -n "$_line" ]; then
                        _action=$(printf '%s\n' "$_line" | cut -d'|' -f2)
                        _rule_state=$(printf '%s\n' "$_line" | cut -d'|' -f3)
                        _packets=$(printf '%s\n' "$_line" | cut -d'|' -f4)
                        _bytes=$(printf '%s\n' "$_line" | cut -d'|' -f5)
                else
                        _action=unknown
                        _packets=unknown
                        _bytes=unknown
                        case "$_state" in absent) _rule_state=not_loaded ;; foreign|error) _rule_state=unknown ;; *) _rule_state=not_loaded ;; esac
                fi
                printf 'bridge_rule_%s_runtime_state=%s\n' "$_id" "$_rule_state"
                printf 'bridge_rule_%s_action=%s\n' "$_id" "$_action"
                printf 'bridge_rule_%s_packets=%s\n' "$_id" "$_packets"
                printf 'bridge_rule_%s_bytes=%s\n' "$_id" "$_bytes"
        done
        printf 'bridge_firewall_modified=0\n'
}

ss_br_dispatch() {
        _cmd=${1:-status}; shift 2>/dev/null || :
        case "$_cmd" in
                status) ss_br_status ;;
                stats) ss_br_stats ;;
                render) ss_br_prepare || return 1; ss_br_render_file "$SS_BR_TMP/render.nft" || return 1; cat "$SS_BR_TMP/render.nft" ;;
                validate) ss_br_validate ;;
                apply) ss_br_apply ;;
                confirm) ss_br_confirm "${1:-}" ;;
                rollback) ss_br_rollback "${1:-}" ;;
                restore) ss_br_restore "${1:-}" ;;
                boot) ss_br_boot ;;
                disable) ss_br_disable ;;
                *) printf 'bridge requires status, stats, render, validate, apply, confirm, rollback, restore, boot or disable\n' >&2; return 2 ;;
        esac
}
