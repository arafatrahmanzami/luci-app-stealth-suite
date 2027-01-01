#!/bin/sh
# Transactional netifd bridge controls. All edits are allowlisted UCI options;
# no direct bridge/sysfs mutation and no arbitrary network UCI writes.
SS_BN_UCI_BIN=${STEALTH_SUITE_BRIDGE_NETWORK_UCI_BIN:-uci}
SS_BN_UBUS_BIN=${STEALTH_SUITE_BRIDGE_NETWORK_UBUS_BIN:-ubus}
SS_BN_CONFIG=${STEALTH_SUITE_BRIDGE_NETWORK_CONFIG:-/etc/config/network}
SS_BN_SUITE_CONFIG=${STEALTH_SUITE_BRIDGE_NETWORK_SUITE_CONFIG:-/etc/config/stealth-suite}
SS_BN_STATE_DIR=${STEALTH_SUITE_BRIDGE_NETWORK_STATE_DIR:-/etc/stealth-suite/bridge-network}
SS_BN_TMP=${STEALTH_SUITE_BRIDGE_NETWORK_TMP:-/tmp/stealth-suite-bridge-network}
SS_BN_LOCK=${STEALTH_SUITE_BRIDGE_NETWORK_LOCK:-/var/lock/stealth-suite-bridge-network.lock}
SS_BN_PENDING=${STEALTH_SUITE_BRIDGE_NETWORK_PENDING:-$SS_BN_STATE_DIR/pending}
SS_BN_ACTIVE=${STEALTH_SUITE_BRIDGE_NETWORK_ACTIVE:-$SS_BN_STATE_DIR/active}
SS_BN_BACKUP=${STEALTH_SUITE_BRIDGE_NETWORK_BACKUP:-$SS_BN_STATE_DIR/network.pending.original}
SS_BN_ACTIVE_BACKUP=${STEALTH_SUITE_BRIDGE_NETWORK_ACTIVE_BACKUP:-$SS_BN_STATE_DIR/network.confirmed.original}
SS_BN_WATCHDOG=${STEALTH_SUITE_BRIDGE_NETWORK_WATCHDOG:-/usr/lib/stealth-suite/bridge-network-watchdog.sh}
SS_BN_SYS_CLASS_NET=${STEALTH_SUITE_BRIDGE_NETWORK_SYS_CLASS_NET:-/sys/class/net}
SS_BN_BRIDGE_BIN=${STEALTH_SUITE_BRIDGE_NETWORK_BRIDGE_BIN:-bridge}
SS_BN_SWCONFIG_BIN=${STEALTH_SUITE_BRIDGE_NETWORK_SWCONFIG_BIN:-swconfig}

ss_bn_get() {
        _section=$1 _option=$2 _default=${3:-}
        _value=$("$SS_BN_UCI_BIN" -q get "stealth-suite.$_section.$_option" 2>/dev/null) || _value=
        [ -n "$_value" ] && { printf '%s\n' "$_value"; return 0; }
        printf '%s\n' "$_default"
}

ss_bn_ids() {
        _type=$1
        "$SS_BN_UCI_BIN" -q show stealth-suite 2>/dev/null |
                sed -n "s/^stealth-suite\\.\\([A-Za-z0-9_-][A-Za-z0-9_-]*\\)=$_type$/\\1/p"
}

ss_bn_valid_id() {
        case "$1" in ''|*[!A-Za-z0-9_-]*) return 1 ;; esac
        awk -v v="$1" 'BEGIN { exit (length(v) > 24) }'
}

ss_bn_valid_ifname() {
        case "$1" in .|..) return 1 ;; esac
        case "$1" in ''|*[!A-Za-z0-9_.:%-]*) return 1 ;; esac
        awk -v v="$1" 'BEGIN { exit (length(v) > 15) }'
}

ss_bn_valid_bool() {
        case "$1" in 0|1) return 0 ;; *) return 1 ;; esac
}

# netifd parses the isolate flag on device sections independently of
# device type. Permit plain bridge ports and typed 802.1Q/802.1ad VLAN devices;
# keep other typed devices out of this manager's UCI edits.
ss_bn_port_device_type_supported() {
        case "$1" in ''|8021q|8021ad) return 0 ;; *) return 1 ;; esac
}

ss_bn_valid_version() {
        _kind=$1 _value=$2
        case "$_kind:$_value" in igmp:2|igmp:3|mld:1|mld:2) return 0 ;; *) return 1 ;; esac
}

ss_bn_valid_ports_csv() {
        [ -n "$1" ] || return 1
        awk -F, '
                NF < 1 || NF > 16 { exit 1 }
                {
                        for (i = 1; i <= NF; i++) {
                                if ($i == "" || $i == "." || $i == ".." || length($i) > 15 || $i !~ /^[A-Za-z0-9_.:%-]+$/) exit 1
                                for (j = 1; j < i; j++) if ($j == $i) exit 1
                        }
                }
        ' <<EOF_PORTS
$1
EOF_PORTS
}

ss_bn_valid_managed_ports() {
        [ -n "$1" ] || return 0
        awk -F, '
                NF < 1 || NF > 64 { exit 1 }
                {
                        for (i = 1; i <= NF; i++) {
                                if ($i == "" || $i == "." || $i == ".." || length($i) > 15 || $i !~ /^[A-Za-z0-9_.:%-]+$/) exit 1
                                for (j = 1; j < i; j++) if ($j == $i) exit 1
                        }
                }
        ' <<EOF_MANAGED_PORTS
$1
EOF_MANAGED_PORTS
}

ss_bn_capture_suite_intent() {
        _before=$(ss_bn_suite_checksum) || return 1
        _ports=$(ss_bn_policy_ports) || return 1
        _after=$(ss_bn_suite_checksum) || return 1
        [ "$_before" = "$_after" ] || {
                printf 'Stealth Suite bridge policy changed during inventory; refusing a mixed transaction snapshot.\n' >&2
                return 1
        }
        SS_BN_SUITE_EXPECTED=$_after
        SS_BN_MANAGED_PORTS=$_ports
}

ss_bn_policy_ports() {
        _ports= _seen='|' _count=0
        for _id in $(ss_bn_ids bridge_port_policy); do
                [ "$(ss_bn_get "$_id" enabled 0)" = 1 ] || continue
                _csv=$(ss_bn_get "$_id" ports '')
                ss_bn_valid_ports_csv "$_csv" || return 1
                _old_ifs=$IFS; IFS=,
                for _port in $_csv; do
                        ss_bn_valid_ifname "$_port" || { IFS=$_old_ifs; return 1; }
                        case "$_seen" in *"|$_port|"*) IFS=$_old_ifs; printf 'Bridge port %s appears in more than one managed isolation policy.\n' "$_port" >&2; return 1 ;; esac
                        _seen="$_seen$_port|"
                        _ports=${_ports:+$_ports,}$_port
                        _count=$((_count + 1))
                        [ "$_count" -le 64 ] || { IFS=$_old_ifs; printf 'Managed bridge-port inventory exceeds 64 ports.\n' >&2; return 1; }
                done
                IFS=$_old_ifs
        done
        printf '%s\n' "$_ports"
}

ss_bn_file_checksum() {
        [ -f "$1" ] && [ ! -L "$1" ] || return 1
        _sum=$(cksum "$1") || return 1
        set -- $_sum
        [ "$#" -ge 2 ] || return 1
        printf '%s:%s\n' "$1" "$2"
}

ss_bn_checksum() {
        ss_bn_file_checksum "$SS_BN_CONFIG"
}

ss_bn_suite_checksum() {
        [ -f "$SS_BN_SUITE_CONFIG" ] && [ ! -L "$SS_BN_SUITE_CONFIG" ] || return 1
        _show=$("$SS_BN_UCI_BIN" -q show stealth-suite 2>/dev/null) || return 1
        _tmp=$(mktemp "$SS_BN_TMP/bridge-policy.XXXXXX") || return 1
        printf '%s\n' "$_show" | awk '
                {
                        saved[NR]=$0
                        eq=index($0, "=")
                        if (!eq) next
                        key=substr($0, 1, eq-1)
                        prefix="stealth-suite."
                        if (substr(key, 1, length(prefix)) != prefix) next
                        rest=substr(key, length(prefix)+1)
                        dot=index(rest, ".")
                        if (dot == 0) section_type[rest]=substr($0, eq+1)
                }
                END {
                        prefix="stealth-suite."
                        for (i=1; i<=NR; i++) {
                                line=saved[i]
                                eq=index(line, "=")
                                if (!eq) continue
                                key=substr(line, 1, eq-1)
                                if (substr(key, 1, length(prefix)) != prefix) continue
                                rest=substr(key, length(prefix)+1)
                                dot=index(rest, ".")
                                section=(dot == 0 ? rest : substr(rest, 1, dot-1))
                                if (section == "bridge_manager" ||
                                    section_type[section] == "bridge_control" ||
                                    section_type[section] == "bridge_port_policy")
                                        print line
                        }
                }
        ' > "$_tmp" || { rm -f "$_tmp"; return 1; }
        _sum=$(ss_bn_file_checksum "$_tmp") || { rm -f "$_tmp"; return 1; }
        rm -f "$_tmp" || return 1
        printf '%s\n' "$_sum"
}

ss_bn_prepare() {
        umask 077
        for _path in "$SS_BN_STATE_DIR" "$SS_BN_TMP" "$SS_BN_LOCK" "$SS_BN_PENDING" "$SS_BN_ACTIVE" "$SS_BN_BACKUP" "$SS_BN_ACTIVE_BACKUP" "$SS_BN_CONFIG" "$SS_BN_SUITE_CONFIG"; do
                [ ! -L "$_path" ] || { printf 'Refusing symlinked bridge-network manager path: %s\n' "$_path" >&2; return 1; }
        done
        [ -f "$SS_BN_CONFIG" ] || { printf 'Network UCI file is unavailable; refusing bridge management.\n' >&2; return 1; }
        mkdir -p "$SS_BN_STATE_DIR" "$SS_BN_TMP" || return 1
        chmod 700 "$SS_BN_STATE_DIR" "$SS_BN_TMP" 2>/dev/null || :
}

ss_bn_lock() {
        [ ! -L "$SS_BN_LOCK" ] || return 1
        if ! mkdir "$SS_BN_LOCK" 2>/dev/null; then
                [ -d "$SS_BN_LOCK" ] && [ ! -L "$SS_BN_LOCK" ] || return 1
                [ -f "$SS_BN_LOCK/pid" ] && [ ! -L "$SS_BN_LOCK/pid" ] || {
                        printf 'Bridge-network lock has no safe owner PID; manual inspection is required.\n' >&2
                        return 1
                }
                _owner=$(cat "$SS_BN_LOCK/pid" 2>/dev/null) || return 1
                case "$_owner" in ''|*[!0-9]*) return 1 ;; esac
                [ "$_owner" -gt 1 ] 2>/dev/null || return 1
                if kill -0 "$_owner" 2>/dev/null; then
                        printf 'Another bridge-network transaction is still running (PID %s).\n' "$_owner" >&2
                        return 1
                fi
                rm -f "$SS_BN_LOCK/pid" || return 1
                rmdir "$SS_BN_LOCK" 2>/dev/null || {
                        printf 'Bridge-network lock contains unexpected state; manual inspection is required.\n' >&2
                        return 1
                }
                mkdir "$SS_BN_LOCK" 2>/dev/null || return 1
        fi
        printf '%s\n' "$$" > "$SS_BN_LOCK/pid" || { rm -f "$SS_BN_LOCK/pid"; rmdir "$SS_BN_LOCK" 2>/dev/null || :; return 1; }
}

ss_bn_unlock() {
        rm -f "$SS_BN_LOCK/pid" 2>/dev/null || :
        rmdir "$SS_BN_LOCK" 2>/dev/null || :
}

ss_bn_clean_config() {
        _changes=$("$SS_BN_UCI_BIN" -q changes network 2>/dev/null) || {
                printf 'Cannot inspect pending network UCI edits; refusing to write.\n' >&2
                return 1
        }
        [ -z "$_changes" ] || {
                printf 'Uncommitted network UCI edits exist. Commit or revert them before using bridge controls.\n' >&2
                return 1
        }
        _changes=$("$SS_BN_UCI_BIN" -q changes stealth-suite 2>/dev/null) || {
                printf 'Cannot inspect pending Stealth Suite UCI edits; refusing to write.\n' >&2
                return 1
        }
        [ -z "$_changes" ] || {
                printf 'Uncommitted Stealth Suite UCI edits exist. Commit or revert them before using bridge controls.\n' >&2
                return 1
        }
}

ss_bn_find_bridge_section() {
        _wanted=$1
        ss_bn_valid_ifname "$_wanted" || return 1
        _found= _count=0
        _sections=$("$SS_BN_UCI_BIN" -q show network 2>/dev/null | awk -F= '
                substr($1, 1, 8) != "network." { next }
                { section = substr($1, 9) }
                index(section, ".") != 0 { next }
                $2 == "device" || $2 == "bridge" { print section }
        ') || return 1
        # UCI anonymous selectors contain brackets (for example @device[3]).
        # Disable pathname expansion while iterating those names so files in the
        # caller's working directory cannot rewrite a selector.
        case $- in *f*) _glob_restore=0 ;; *) set -f; _glob_restore=1 ;; esac
        for _section in $_sections; do
                _name=$("$SS_BN_UCI_BIN" -q get "network.$_section.name" 2>/dev/null) || _name=
                [ "$_name" = "$_wanted" ] || continue
                _section_type=$("$SS_BN_UCI_BIN" -q get "network.$_section.type" 2>/dev/null) || _section_type=
                _uci_type=$("$SS_BN_UCI_BIN" -q show network 2>/dev/null | grep -F -x "network.$_section=device" >/dev/null 2>&1 && printf device || printf bridge)
                if [ "$_uci_type" = bridge ] || [ "$_section_type" = bridge ]; then
                        _count=$((_count + 1)); _found=$_section
                fi
        done
        [ "$_glob_restore" = 0 ] || set +f
        [ "$_count" -eq 1 ] || return 1
        printf '%s\n' "$_found"
}

ss_bn_bridge_ports() {
        _section=$1
        _network_show=$("$SS_BN_UCI_BIN" -q show network 2>/dev/null) || return 1
        _ports=$(printf '%s\n' "$_network_show" | awk -v key="network.$_section.ports" '
                function parse_value(value, rest, token, end_quote) {
                        rest=value
                        sub(/^[[:space:]]+/, "", rest)
                        if (rest == "") { bad=1; return }
                        while (length(rest) > 0) {
                                sub(/^[[:space:]]+/, "", rest)
                                if (rest == "") break
                                if (substr(rest,1,1) == quote) {
                                        rest=substr(rest,2)
                                        end_quote=index(rest,quote)
                                        if (!end_quote) { bad=1; return }
                                        token=substr(rest,1,end_quote-1)
                                        rest=substr(rest,end_quote+1)
                                } else {
                                        if (rest ~ /[[:space:]]/) { bad=1; return }
                                        token=rest
                                        rest=""
                                }
                                if (token !~ /^[A-Za-z0-9_.:%-]+$/) { bad=1; return }
                                print token
                        }
                }
                BEGIN { quote=sprintf("%c",39) }
                index($0,key"=") == 1 {
                        value=substr($0,length(key)+2)
                        parse_value(value)
                }
                END { if (bad) exit 1 }
        ') || return 1
        # Check before replacing record separators: tr would turn an empty
        # result into one space, which must not count as bridge membership.
        [ -n "$_ports" ] || {
                printf 'Bridge section %s has no valid configured ports.\n' "$_section" >&2
                return 1
        }
        _ports=$(printf '%s\n' "$_ports" | tr '\n' ' ') || return 1
        # tr preserves one separator after the last token; remove it before
        # returning the normalized port list to validators and UCI readers.
        _ports=${_ports% }
        case "$_ports" in *[![:space:]]*) ;; *) return 1 ;; esac
        printf '%s\n' "$_ports"
}
ss_bn_is_bridge_port() {
        _bridge=$1 _port=$2
        _bridgedir="$SS_BN_SYS_CLASS_NET/$_bridge/bridge"
        _portdir="$SS_BN_SYS_CLASS_NET/$_port"
        [ -d "$_bridgedir" ] && [ -d "$_portdir" ] || return 1
        [ -L "$_portdir/master" ] || return 1
        _master=$(readlink "$_portdir/master" 2>/dev/null) || return 1
        [ "$(basename "$_master")" = "$_bridge" ] || return 1
        [ -d "$_portdir/brport" ]
}

ss_bn_find_port_section() {
        _wanted=$1
        _found= _count=0
        _sections=$("$SS_BN_UCI_BIN" -q show network 2>/dev/null | awk -F= '
                substr($1, 1, 8) != "network." { next }
                { section = substr($1, 9) }
                index(section, ".") != 0 { next }
                $2 == "device" { print section }
        ') || return 1
        _old_ifs=$IFS
        IFS=$(printf ' \011\012.')
        IFS=${IFS%.}
        case $- in *f*) _glob_restore=0 ;; *) set -f; _glob_restore=1 ;; esac
        for _section in $_sections; do
                _name=$("$SS_BN_UCI_BIN" -q get "network.$_section.name" 2>/dev/null) || _name=
                [ "$_name" = "$_wanted" ] || continue
                _type=$("$SS_BN_UCI_BIN" -q get "network.$_section.type" 2>/dev/null) || _type=
                ss_bn_port_device_type_supported "$_type" || {
                        IFS=$_old_ifs
                        [ "$_glob_restore" = 0 ] || set +f
                        printf 'Port %s has unsupported UCI device type %s for bridge isolation.\n' "$_wanted" "$_type" >&2
                        return 1
                }
                _count=$((_count + 1)); _found=$_section
        done
        IFS=$_old_ifs
        [ "$_glob_restore" = 0 ] || set +f
        [ "$_count" -le 1 ] || { printf 'Multiple network device sections match bridge port %s.\n' "$_wanted" >&2; return 1; }
        if [ "$_count" -eq 1 ]; then printf '%s\n' "$_found"; return 0; fi
        _new=$("$SS_BN_UCI_BIN" -q add network device 2>/dev/null) || return 1
        case "$_new" in ''|*[!A-Za-z0-9_-]*) return 1 ;; esac
        "$SS_BN_UCI_BIN" -q set "network.$_new.name=$_wanted" || return 1
        printf '%s\n' "$_new"
}

# netifd only sets the isolated bridge-port bit when true. It does not
# reliably clear a previously set bit when the UCI option becomes false.
# Use iproute2's bridge netlink operation to reconcile both states.
ss_bn_lookup_port_section() {
        _wanted=$1
        _network_show=$("$SS_BN_UCI_BIN" -q show network 2>/dev/null) || return 1
        _sections=$(printf '%s\n' "$_network_show" | awk -F= '
                substr($1, 1, 8) != "network." { next }
                { section = substr($1, 9) }
                index(section, ".") != 0 { next }
                $2 == "device" { print section }
        ') || return 1
        _found= _count=0
        _old_ifs=$IFS
        IFS=$(printf ' \011\012.')
        IFS=${IFS%.}
        case $- in *f*) _glob_restore=0 ;; *) set -f; _glob_restore=1 ;; esac
        for _section in $_sections; do
                _name=$("$SS_BN_UCI_BIN" -q get "network.$_section.name" 2>/dev/null) || _name=
                [ "$_name" = "$_wanted" ] || continue
                _type=$("$SS_BN_UCI_BIN" -q get "network.$_section.type" 2>/dev/null) || _type=
                ss_bn_port_device_type_supported "$_type" || {
                        IFS=$_old_ifs
                        [ "$_glob_restore" = 0 ] || set +f
                        return 1
                }
                _count=$((_count + 1)); _found=$_section
        done
        IFS=$_old_ifs
        [ "$_glob_restore" = 0 ] || set +f
        [ "$_count" -le 1 ] || { printf 'Multiple network device sections match bridge port %s.\n' "$_wanted" >&2; return 1; }
        [ "$_count" -eq 0 ] || printf '%s\n' "$_found"
}

ss_bn_port_isolate_config() {
        _section=$(ss_bn_lookup_port_section "$1") || return 1
        if [ -n "$_section" ]; then
                _value=$("$SS_BN_UCI_BIN" -q get "network.$_section.isolate" 2>/dev/null) || _value=0
        else
                _value=0
        fi
        [ -n "$_value" ] || _value=0
        ss_bn_valid_bool "$_value" || return 1
        printf '%s\n' "$_value"
}

ss_bn_set_port_isolation() {
        _port=$1 _wanted=$2
        ss_bn_valid_ifname "$_port" && ss_bn_valid_bool "$_wanted" || return 1
        if [ "$_wanted" = 1 ]; then _mode=on; else _mode=off; fi
        "$SS_BN_BRIDGE_BIN" link set dev "$_port" isolated "$_mode" || {
                printf 'Could not set bridge isolation state for port %s; retaining the network snapshot for rollback.\n' "$_port" >&2
                return 1
        }
        _file="$SS_BN_SYS_CLASS_NET/$_port/brport/isolated"
        [ -r "$_file" ] || { printf 'Kernel bridge isolation state is unavailable after changing port %s.\n' "$_port" >&2; return 1; }
        _actual=$(cat "$_file" 2>/dev/null) || return 1
        ss_bn_valid_bool "$_actual" || { printf 'Kernel bridge isolation state is invalid after changing port %s.\n' "$_port" >&2; return 1; }
        [ "$_actual" = "$_wanted" ] || {
                printf 'Kernel bridge port %s isolation remained %s after requesting %s; recovery snapshot retained.\n' "$_port" "$_actual" "$_wanted" >&2
                return 1
        }
}

ss_bn_sync_port_isolation() {
        _source=${1:-network}
        case "$_source" in
                suite)
                        for _id in $(ss_bn_ids bridge_port_policy); do
                                [ "$(ss_bn_get "$_id" enabled 0)" = 1 ] || continue
                                _wanted=$(ss_bn_get "$_id" isolate '')
                                _csv=$(ss_bn_get "$_id" ports '')
                                _old_ifs=$IFS; IFS=,
                                for _port in $_csv; do
                                        ss_bn_set_port_isolation "$_port" "$_wanted" || { IFS=$_old_ifs; return 1; }
                                done
                                IFS=$_old_ifs
                        done
                        ;;
                network)
                        _csv=${2:-}
                        [ -n "$_csv" ] || return 0
                        ss_bn_valid_managed_ports "$_csv" || { printf 'Saved bridge-port journal is malformed; refusing partial restore.\n' >&2; return 1; }
                        _old_ifs=$IFS; IFS=,
                        for _port in $_csv; do
                                _wanted=$(ss_bn_port_isolate_config "$_port") || { IFS=$_old_ifs; return 1; }
                                ss_bn_set_port_isolation "$_port" "$_wanted" || { IFS=$_old_ifs; return 1; }
                        done
                        IFS=$_old_ifs
                        ;;
                *) printf 'Invalid bridge isolation reconciliation source.\n' >&2; return 1 ;;
        esac
}

ss_bn_validate() {
        [ "$(ss_bn_get bridge_manager enabled 0)" = 1 ] || {
                printf 'Bridge network manager is disabled; enable it explicitly before validation or apply.\n' >&2
                return 1
        }
        _control_count=0 _port_count=0 _seen_bridges='|' _seen_ports='|'
        for _id in $(ss_bn_ids bridge_control); do
                [ "$(ss_bn_get "$_id" enabled 0)" = 1 ] || continue
                _bridge=$(ss_bn_get "$_id" bridge '')
                _bridge_section=$(ss_bn_find_bridge_section "$_bridge") || {
                        printf 'Bridge control %s requires one named netifd bridge device section for %s.\n' "$_id" "$_bridge" >&2
                        return 1
                }
                [ -d "$SS_BN_SYS_CLASS_NET/$_bridge/bridge" ] || {
                        printf 'Bridge %s is not currently present in sysfs.\n' "$_bridge" >&2; return 1
                }
                case "$_seen_bridges" in *"|$_bridge|"*) printf 'Only one bridge_control section per bridge is supported (%s).\n' "$_bridge" >&2; return 1 ;; esac
                _seen_bridges="$_seen_bridges$_bridge|"
                _any=0
                for _field in stp igmp_snooping multicast_querier snoop_igmp_version snoop_mld_version; do
                        _value=$(ss_bn_get "$_id" "$_field" '')
                        [ -n "$_value" ] || continue
                        _any=1
                        case "$_field" in
                                stp|igmp_snooping|multicast_querier) ss_bn_valid_bool "$_value" || { printf 'Bridge control %s has invalid %s value.\n' "$_id" "$_field" >&2; return 1; } ;;
                                snoop_igmp_version) ss_bn_valid_version igmp "$_value" || { printf 'IGMP snooping version must be 2 or 3.\n' >&2; return 1; } ;;
                                snoop_mld_version) ss_bn_valid_version mld "$_value" || { printf 'MLD snooping version must be 1 or 2.\n' >&2; return 1; } ;;
                        esac
                done
                [ "$_any" -eq 1 ] || { printf 'Bridge control %s has no settings to manage.\n' "$_id" >&2; return 1; }
                _control_count=$((_control_count + 1))
        done
        for _id in $(ss_bn_ids bridge_port_policy); do
                [ "$(ss_bn_get "$_id" enabled 0)" = 1 ] || continue
                _bridge=$(ss_bn_get "$_id" bridge '')
                _bridge_section=$(ss_bn_find_bridge_section "$_bridge") || {
                        printf 'Port policy %s requires one named netifd bridge device section for %s.\n' "$_id" "$_bridge" >&2
                        return 1
                }
                _value=$(ss_bn_get "$_id" isolate '')
                ss_bn_valid_bool "$_value" || { printf 'Port policy %s isolate must be 0 or 1.\n' "$_id" >&2; return 1; }
                _csv=$(ss_bn_get "$_id" ports '')
                ss_bn_valid_ports_csv "$_csv" || { printf 'Port policy %s needs a comma-separated list of 1-16 unique Linux bridge ports.\n' "$_id" >&2; return 1; }
                _bridge_ports=$(ss_bn_bridge_ports "$_bridge_section") || { printf 'Bridge %s has no explicit netifd ports list; refusing isolation changes.\n' "$_bridge" >&2; return 1; }
                _old_ifs=$IFS; IFS=,
                for _port in $_csv; do
                        ss_bn_valid_ifname "$_port" || { IFS=$_old_ifs; return 1; }
                        case " $_bridge_ports " in *" $_port "*) : ;; *) IFS=$_old_ifs; printf 'Port %s is not a configured member of bridge %s.\n' "$_port" "$_bridge" >&2; return 1 ;; esac
                        ss_bn_is_bridge_port "$_bridge" "$_port" || { IFS=$_old_ifs; printf 'Port %s is not currently attached to bridge %s.\n' "$_port" "$_bridge" >&2; return 1; }
                        command -v "$SS_BN_BRIDGE_BIN" >/dev/null 2>&1 || { IFS=$_old_ifs; printf 'Port isolation requires the iproute2 bridge utility (ip-bridge package).\n' >&2; return 1; }
                        _configured_isolate=$(ss_bn_port_isolate_config "$_port") || { IFS=$_old_ifs; printf 'Cannot read the saved isolation state for port %s.\n' "$_port" >&2; return 1; }
                        _runtime_isolate=$(cat "$SS_BN_SYS_CLASS_NET/$_port/brport/isolated" 2>/dev/null) || { IFS=$_old_ifs; printf 'Kernel isolation state is unavailable for port %s.\n' "$_port" >&2; return 1; }
                        ss_bn_valid_bool "$_runtime_isolate" || { IFS=$_old_ifs; printf 'Kernel isolation state is invalid for port %s.\n' "$_port" >&2; return 1; }
                        [ "$_configured_isolate" = "$_runtime_isolate" ] || { IFS=$_old_ifs; printf 'Port %s runtime isolation differs from network UCI; reconcile it before managing this port.\n' "$_port" >&2; return 1; }
                        case "$_seen_ports" in *"|$_bridge/$_port|"*) IFS=$_old_ifs; printf 'Port %s on bridge %s is configured by more than one policy.\n' "$_port" "$_bridge" >&2; return 1 ;; esac
                        _seen_ports="$_seen_ports$_bridge/$_port|"
                        _port_count=$((_port_count + 1))
                done
                IFS=$_old_ifs
        done
        [ "$((_control_count + _port_count))" -gt 0 ] || { printf 'No enabled bridge controls or port-isolation policies are configured.\n' >&2; return 1; }
        printf 'Bridge controls validated: %s bridge setting section(s), %s bridge-port policy member(s).\n' "$_control_count" "$_port_count"
}

ss_bn_write_record() {
        _path=$1 _token=$2 _checksum=$3 _suite_checksum=$4 _original_checksum=$5 _timeout=$6 _started=$7 _ports=${8:-}
        ss_bn_valid_managed_ports "$_ports" || return 1
        ss_bn_valid_checksum "$_checksum" && ss_bn_valid_checksum "$_suite_checksum" &&
                ss_bn_valid_checksum "$_original_checksum" || return 1
        [ -n "$_ports" ] || _ports=none
        _tmp="$_path.tmp.$$"
        [ ! -e "$_tmp" ] && [ ! -L "$_tmp" ] || return 1
        printf 'v3|%s|%s|%s|%s|%s|%s|%s\n' "$_token" "$_checksum" "$_suite_checksum" "$_original_checksum" "$_timeout" "$_started" "$_ports" > "$_tmp" || return 1
        chmod 600 "$_tmp" || { rm -f "$_tmp"; return 1; }
        mv "$_tmp" "$_path" || { rm -f "$_tmp"; return 1; }
}


ss_bn_valid_checksum() {
        case "$1" in *:*) ;; *) return 1 ;; esac
        _sum=${1%%:*}; _bytes=${1#*:}
        case "$_sum" in ''|*[!0-9]*) return 1 ;; esac
        case "$_bytes" in ''|*[!0-9]*) return 1 ;; esac
}

ss_bn_read_record() {
        _record=$1
        [ -f "$_record" ] && [ ! -L "$_record" ] || return 1
        [ "$(wc -l < "$_record" 2>/dev/null)" = 1 ] || return 1
        IFS='|' read -r _format _field2 _field3 _field4 _field5 _field6 _field7 _field8 _extra < "$_record" || return 1
        case "$_format" in
                v3)
                        SS_BN_RECORD_VERSION=3
                        SS_BN_TOKEN=$_field2
                        SS_BN_EXPECTED=$_field3
                        SS_BN_SUITE_EXPECTED=$_field4
                        SS_BN_ORIGINAL_EXPECTED=$_field5
                        SS_BN_TIMEOUT=$_field6
                        SS_BN_STARTED=$_field7
                        SS_BN_PORTS=$_field8
                        [ -z "$_extra" ] && [ -n "$SS_BN_PORTS" ] || return 1
                        [ "$SS_BN_PORTS" != none ] || SS_BN_PORTS=
                        ss_bn_valid_managed_ports "$SS_BN_PORTS" || return 1
                        ss_bn_valid_checksum "$SS_BN_SUITE_EXPECTED" || return 1
                        ss_bn_valid_checksum "$SS_BN_ORIGINAL_EXPECTED" || return 1
                        ;;
                v2)
                        SS_BN_RECORD_VERSION=2
                        SS_BN_TOKEN=$_field2
                        SS_BN_EXPECTED=$_field3
                        SS_BN_SUITE_EXPECTED=$_field4
                        SS_BN_ORIGINAL_EXPECTED=
                        SS_BN_TIMEOUT=$_field5
                        SS_BN_STARTED=$_field6
                        SS_BN_PORTS=$_field7
                        [ -z "$_field8" ] && [ -z "$_extra" ] && [ -n "$SS_BN_PORTS" ] || return 1
                        [ "$SS_BN_PORTS" != none ] || SS_BN_PORTS=
                        ss_bn_valid_managed_ports "$SS_BN_PORTS" || return 1
                        ss_bn_valid_checksum "$SS_BN_SUITE_EXPECTED" || return 1
                        ;;
                *)
                        # Legacy v1 records use a lowercase hex/random token.
                        case "$_format" in ''|*[!a-f0-9]*) return 1 ;; esac
                        SS_BN_RECORD_VERSION=1
                        SS_BN_TOKEN=$_format
                        SS_BN_EXPECTED=$_field2
                        SS_BN_SUITE_EXPECTED=
                        SS_BN_ORIGINAL_EXPECTED=
                        SS_BN_TIMEOUT=$_field3
                        SS_BN_STARTED=$_field4
                        SS_BN_PORTS=
                        [ -z "$_field5" ] && [ -z "$_field6" ] && [ -z "$_field7" ] && [ -z "$_field8" ] && [ -z "$_extra" ] || return 1
                        ;;
        esac
        case "$SS_BN_TOKEN" in ''|*[!A-Za-z0-9_-]*) return 1 ;; esac
        ss_bn_valid_checksum "$SS_BN_EXPECTED" || return 1
        case "$SS_BN_TIMEOUT" in ''|*[!0-9]*) return 1 ;; esac
        case "$SS_BN_STARTED" in ''|*[!0-9]*) return 1 ;; esac
        [ "$SS_BN_TIMEOUT" -ge 30 ] && [ "$SS_BN_TIMEOUT" -le 600 ] && [ "$SS_BN_STARTED" -ge 0 ] 2>/dev/null
}

ss_bn_now() {
        if [ -r /proc/uptime ]; then awk '{ printf "%d\n", $1 }' /proc/uptime; else date +%s; fi
}

ss_bn_network_reload() {
        command -v "$SS_BN_UBUS_BIN" >/dev/null 2>&1 || { printf 'ubus is unavailable; refusing to claim network configuration was applied.\n' >&2; return 1; }
        "$SS_BN_UBUS_BIN" call network reload >/dev/null 2>&1 || { printf 'netifd network reload failed.\n' >&2; return 1; }
}

ss_bn_verify_runtime() {
        for _id in $(ss_bn_ids bridge_control); do
                [ "$(ss_bn_get "$_id" enabled 0)" = 1 ] || continue
                _bridge=$(ss_bn_get "$_id" bridge '')
                _dir="$SS_BN_SYS_CLASS_NET/$_bridge/bridge"
                [ -d "$_dir" ] || { printf 'Bridge %s disappeared after network reload.\n' "$_bridge" >&2; return 1; }
                for _pair in stp:stp_state igmp_snooping:multicast_snooping multicast_querier:multicast_querier snoop_igmp_version:multicast_igmp_version snoop_mld_version:multicast_mld_version; do
                        _field=${_pair%%:*}; _file=${_pair#*:}; _wanted=$(ss_bn_get "$_id" "$_field" '')
                        [ -n "$_wanted" ] || continue
                        [ -r "$_dir/$_file" ] || { printf 'Kernel bridge attribute %s is unavailable on %s.\n' "$_file" "$_bridge" >&2; return 1; }
                        _actual=$(cat "$_dir/$_file" 2>/dev/null) || return 1
                        [ "$_actual" = "$_wanted" ] || { printf 'Bridge %s runtime %s is %s, expected %s.\n' "$_bridge" "$_field" "$_actual" "$_wanted" >&2; return 1; }
                done
        done
        for _id in $(ss_bn_ids bridge_port_policy); do
                [ "$(ss_bn_get "$_id" enabled 0)" = 1 ] || continue
                _bridge=$(ss_bn_get "$_id" bridge '')
                _wanted=$(ss_bn_get "$_id" isolate '')
                _csv=$(ss_bn_get "$_id" ports '')
                _old_ifs=$IFS; IFS=,
                for _port in $_csv; do
                        ss_bn_is_bridge_port "$_bridge" "$_port" || { IFS=$_old_ifs; printf 'Bridge port %s is no longer attached to bridge %s after network reload.\n' "$_port" "$_bridge" >&2; return 1; }
                        _file="$SS_BN_SYS_CLASS_NET/$_port/brport/isolated"
                        [ -r "$_file" ] || { IFS=$_old_ifs; printf 'Kernel bridge-port isolation attribute is unavailable on %s.\n' "$_port" >&2; return 1; }
                        _actual=$(cat "$_file" 2>/dev/null) || { IFS=$_old_ifs; return 1; }
                        [ "$_actual" = "$_wanted" ] || { IFS=$_old_ifs; printf 'Bridge port %s isolation is %s, expected %s.\n' "$_port" "$_actual" "$_wanted" >&2; return 1; }
                done
                IFS=$_old_ifs
        done
}

ss_bn_restore_file() {
        _backup=${1:-$SS_BN_BACKUP}
        _managed_ports=${2:-}
        [ -f "$_backup" ] && [ ! -L "$_backup" ] || { printf 'Bridge-network snapshot is missing or unsafe; refusing to restore.\n' >&2; return 1; }
        _tmp="${SS_BN_CONFIG}.stealth-suite.$$"
        [ ! -e "$_tmp" ] && [ ! -L "$_tmp" ] || return 1
        cp -p "$_backup" "$_tmp" && mv "$_tmp" "$SS_BN_CONFIG" || { rm -f "$_tmp"; return 1; }
        "$SS_BN_UCI_BIN" -q revert network >/dev/null 2>&1 || :
        ss_bn_network_reload || { printf 'Original network file restored, but netifd reload failed; snapshot retained.\n' >&2; return 1; }
        ss_bn_sync_port_isolation network "$_managed_ports" || { printf 'Original network file restored, but bridge port isolation could not be reconciled; snapshot retained.\n' >&2; return 1; }
}

ss_bn_restore_record() {
        _record=$1 _expected_token=$2
        ss_bn_read_record "$_record" || { printf 'Bridge-network transaction record is missing, unsafe or malformed.\n' >&2; return 1; }
        [ -z "$_expected_token" ] || [ "$_expected_token" = "$SS_BN_TOKEN" ] || { printf 'Bridge-network transaction token mismatch.\n' >&2; return 1; }
        case "$_record" in "$SS_BN_ACTIVE") _record_backup=$SS_BN_ACTIVE_BACKUP ;; *) _record_backup=$SS_BN_BACKUP ;; esac
        _current=$(ss_bn_checksum) || return 1
        _original=$(ss_bn_file_checksum "$_record_backup") || return 1
        if [ "$SS_BN_RECORD_VERSION" = 3 ] && [ "$_original" != "$SS_BN_ORIGINAL_EXPECTED" ]; then
                printf 'Bridge-network recovery snapshot checksum mismatch; refusing to restore unverified network configuration.\n' >&2
                return 1
        fi
        _managed_ports=$SS_BN_PORTS
        if [ -z "$_managed_ports" ] && [ "$SS_BN_RECORD_VERSION" = 1 ]; then
                _managed_ports=$(ss_bn_policy_ports) || return 1
        fi
        if [ "$_current" = "$SS_BN_EXPECTED" ]; then
                ss_bn_restore_file "$_record_backup" "$_managed_ports" || return 1
        elif [ "$_current" = "$_original" ]; then
                ss_bn_network_reload || { printf 'Network file is restored, but netifd reload still fails; recovery journal retained.\n' >&2; return 1; }
                ss_bn_sync_port_isolation network "$_managed_ports" || { printf 'Network file is restored, but bridge port isolation still needs reconciliation; recovery journal retained.\n' >&2; return 1; }
        else
                printf 'Network UCI changed after the Suite transaction; preserving administrator edits and retaining the journal.\n' >&2
                return 1
        fi
        rm -f "$_record_backup" "$_record" || return 1
        printf 'Original network UCI configuration restored and netifd reloaded.\n'
}

ss_bn_token() {
        _token=$(od -An -N8 -tx1 /dev/urandom 2>/dev/null | tr -d ' \n')
        case "$_token" in ''|*[!a-f0-9]*) _token="$(date +%s)$$" ;; esac
        printf '%s\n' "$_token"
}

ss_bn_start_watchdog() {
        _token=$1 _timeout=$2 _ready="$SS_BN_TMP/watchdog-ready.$$"
        rm -f "$_ready"
        [ -x "$SS_BN_WATCHDOG" ] || { printf 'Bridge-network rollback watchdog is unavailable.\n' >&2; return 1; }
        sh "$SS_BN_WATCHDOG" "$_token" "$_timeout" "$_ready" >/dev/null 2>&1 &
        _pid=$!
        _tries=0
        while [ "$_tries" -lt 20 ]; do
                [ -r "$_ready" ] && { _got=$(cat "$_ready" 2>/dev/null); [ "$_got" = "$_token" ] && { rm -f "$_ready"; return 0; }; }
                kill -0 "$_pid" 2>/dev/null || break
                sleep 0.1
                _tries=$((_tries + 1))
        done
        rm -f "$_ready"
        printf 'Bridge-network watchdog did not become ready; refusing to leave the network edit pending.\n' >&2
        return 1
}

ss_bn_apply_network_changes() {
        for _id in $(ss_bn_ids bridge_control); do
                [ "$(ss_bn_get "$_id" enabled 0)" = 1 ] || continue
                _bridge=$(ss_bn_get "$_id" bridge '')
                _section=$(ss_bn_find_bridge_section "$_bridge") || return 1
                for _field in stp igmp_snooping multicast_querier snoop_igmp_version snoop_mld_version; do
                        _value=$(ss_bn_get "$_id" "$_field" '')
                        [ -n "$_value" ] || continue
                        "$SS_BN_UCI_BIN" -q set "network.$_section.$_field=$_value" || return 1
                done
        done
        for _id in $(ss_bn_ids bridge_port_policy); do
                [ "$(ss_bn_get "$_id" enabled 0)" = 1 ] || continue
                _bridge=$(ss_bn_get "$_id" bridge '')
                _section=$(ss_bn_find_bridge_section "$_bridge") || return 1
                _ports=$(ss_bn_bridge_ports "$_section") || return 1
                _isolate=$(ss_bn_get "$_id" isolate '')
                _csv=$(ss_bn_get "$_id" ports '')
                _old_ifs=$IFS; IFS=,
                for _port in $_csv; do
                        case " $_ports " in *" $_port "*) : ;; *) IFS=$_old_ifs; return 1 ;; esac
                        _port_section=$(ss_bn_find_port_section "$_port") || { IFS=$_old_ifs; return 1; }
                        "$SS_BN_UCI_BIN" -q set "network.$_port_section.isolate=$_isolate" || { IFS=$_old_ifs; return 1; }
                done
                IFS=$_old_ifs
        done
}

ss_bn_apply() {
        ss_bn_prepare && ss_bn_lock || return 1
        if [ -e "$SS_BN_PENDING" ] || [ -e "$SS_BN_BACKUP" ]; then
                printf 'A bridge-network transaction is pending or its snapshot needs recovery.\n' >&2
                ss_bn_unlock; return 1
        fi
        ss_bn_clean_config || { ss_bn_unlock; return 1; }
        if [ -e "$SS_BN_ACTIVE" ]; then
                ss_bn_read_record "$SS_BN_ACTIVE" || { printf 'Confirmed bridge-network record is invalid; refusing to replace it.\n' >&2; ss_bn_unlock; return 1; }
                _active_checksum=$(ss_bn_checksum) || { ss_bn_unlock; return 1; }
                [ "$_active_checksum" = "$SS_BN_EXPECTED" ] || { printf 'Network config drifted since confirmation; preserving the administrator edit.\n' >&2; ss_bn_unlock; return 1; }
                [ -f "$SS_BN_ACTIVE_BACKUP" ] && [ ! -L "$SS_BN_ACTIVE_BACKUP" ] || { printf 'Confirmed bridge-network snapshot is missing or unsafe.\n' >&2; ss_bn_unlock; return 1; }
        elif [ -e "$SS_BN_ACTIVE_BACKUP" ]; then
                printf 'A confirmed bridge-network snapshot exists without its record; manual recovery is required.\n' >&2
                ss_bn_unlock; return 1
        fi
        _timeout=$(ss_bn_get bridge_manager confirm_timeout 90)
        case "$_timeout" in ''|*[!0-9]*) printf 'Invalid bridge-network confirmation timeout.\n' >&2; ss_bn_unlock; return 1 ;; esac
        [ "$_timeout" -ge 30 ] && [ "$_timeout" -le 600 ] || { printf 'Bridge-network confirmation timeout must be 30-600 seconds.\n' >&2; ss_bn_unlock; return 1; }
        _suite_before_validate=$(ss_bn_suite_checksum) || { ss_bn_unlock; return 1; }
        if ! ss_bn_validate; then ss_bn_unlock; return 1; fi
        ss_bn_capture_suite_intent || { ss_bn_unlock; return 1; }
        _managed_ports=$SS_BN_MANAGED_PORTS
        _suite_checksum=$SS_BN_SUITE_EXPECTED
        [ "$_suite_checksum" = "$_suite_before_validate" ] || {
                printf 'Stealth Suite bridge policy changed during validation; refusing to apply stale validation results.\n' >&2
                ss_bn_unlock; return 1
        }
        _snapshot_tmp=$(mktemp "${SS_BN_BACKUP}.next.XXXXXX") || { ss_bn_unlock; return 1; }
        cp -p "$SS_BN_CONFIG" "$_snapshot_tmp" || { rm -f "$_snapshot_tmp"; ss_bn_unlock; return 1; }
        _original_checksum=$(ss_bn_file_checksum "$_snapshot_tmp") || { rm -f "$_snapshot_tmp"; ss_bn_unlock; return 1; }
        "$SS_BN_UCI_BIN" -q revert network >/dev/null 2>&1 || :
        if ! ss_bn_apply_network_changes; then
                "$SS_BN_UCI_BIN" -q revert network >/dev/null 2>&1 || :
                rm -f "$_snapshot_tmp"; ss_bn_unlock; return 1
        fi
        if ! mv "$_snapshot_tmp" "$SS_BN_BACKUP"; then
                "$SS_BN_UCI_BIN" -q revert network >/dev/null 2>&1 || :
                rm -f "$_snapshot_tmp"; ss_bn_unlock; return 1
        fi
        if ! "$SS_BN_UCI_BIN" -q commit network; then
                "$SS_BN_UCI_BIN" -q revert network >/dev/null 2>&1 || :
                if ss_bn_restore_file "$SS_BN_BACKUP" "$_managed_ports"; then rm -f "$SS_BN_BACKUP"; fi
                ss_bn_unlock; return 1
        fi
        _new_checksum=$(ss_bn_checksum) || {
                if ss_bn_restore_file "$SS_BN_BACKUP" "$_managed_ports"; then rm -f "$SS_BN_BACKUP"; fi
                ss_bn_unlock; return 1
        }
        _suite_after_commit=$(ss_bn_suite_checksum) || {
                if ss_bn_restore_file "$SS_BN_BACKUP" "$_managed_ports"; then rm -f "$SS_BN_BACKUP"; fi
                ss_bn_unlock; return 1
        }
        if [ "$_suite_after_commit" != "$_suite_checksum" ]; then
                printf 'Stealth Suite bridge policy changed during network commit; restored the network snapshot. Re-validate and apply the current policy.\n' >&2
                if ss_bn_restore_file "$SS_BN_BACKUP" "$_managed_ports"; then rm -f "$SS_BN_BACKUP"; fi
                ss_bn_unlock; return 1
        fi
        _token=$(ss_bn_token); _started=$(ss_bn_now)
        if ! ss_bn_write_record "$SS_BN_PENDING" "$_token" "$_new_checksum" "$_suite_checksum" "$_original_checksum" "$_timeout" "$_started" "$_managed_ports"; then
                if ss_bn_restore_file "$SS_BN_BACKUP" "$_managed_ports"; then rm -f "$SS_BN_BACKUP"; fi
                ss_bn_unlock; return 1
        fi
        if ! ss_bn_start_watchdog "$_token" "$_timeout"; then
                if ss_bn_restore_record "$SS_BN_PENDING" "$_token"; then :; else printf 'Bridge-network recovery snapshot retained at %s.\n' "$SS_BN_BACKUP" >&2; fi
                ss_bn_unlock; return 1
        fi
        if ! ss_bn_network_reload || ! ss_bn_sync_port_isolation suite || ! ss_bn_verify_runtime; then
                printf 'Bridge controls did not pass runtime verification; rolling back the network UCI snapshot.\n' >&2
                ss_bn_restore_record "$SS_BN_PENDING" "$_token" || :
                ss_bn_unlock; return 1
        fi
        ss_bn_unlock
        printf 'Bridge network settings applied with timed rollback. Confirm using: stealth-suite bridge-network confirm %s\n' "$_token"
        printf 'Confirmation timeout: %s seconds. Verify wired/wireless management access, loop prevention and multicast before confirming.\n' "$_timeout"
}

ss_bn_confirm() {
        ss_bn_prepare && ss_bn_lock || return 1
        ss_bn_read_record "$SS_BN_PENDING" || { printf 'No valid pending bridge-network transaction exists.\n' >&2; ss_bn_unlock; return 1; }
        [ -z "${1:-}" ] || [ "$1" = "$SS_BN_TOKEN" ] || { printf 'Bridge-network transaction token mismatch.\n' >&2; ss_bn_unlock; return 1; }
        _now=$(ss_bn_now); _deadline=$((SS_BN_STARTED + SS_BN_TIMEOUT))
        [ "$_now" -lt "$_deadline" ] || { printf 'Confirmation deadline expired; rolling back.\n' >&2; ss_bn_restore_record "$SS_BN_PENDING" "$SS_BN_TOKEN"; _rc=$?; ss_bn_unlock; return "$_rc"; }
        _current=$(ss_bn_checksum) || { ss_bn_unlock; return 1; }
        [ "$_current" = "$SS_BN_EXPECTED" ] || { printf 'Network configuration drifted; refusing confirmation.\n' >&2; ss_bn_unlock; return 1; }
        [ "$SS_BN_RECORD_VERSION" = 3 ] || { printf 'Pending bridge transaction uses a legacy journal; allow its watchdog rollback and re-apply.\n' >&2; ss_bn_unlock; return 1; }
        _suite_current=$(ss_bn_suite_checksum) || { ss_bn_unlock; return 1; }
        [ "$_suite_current" = "$SS_BN_SUITE_EXPECTED" ] || { printf 'Stealth Suite bridge policy changed after Apply; refusing confirmation. Roll back and re-apply the current policy.\n' >&2; ss_bn_unlock; return 1; }
        ss_bn_clean_config || { ss_bn_unlock; return 1; }
        ss_bn_verify_runtime || { printf 'Bridge runtime no longer matches the staged settings; refusing confirmation.\n' >&2; ss_bn_unlock; return 1; }
        _next=$(mktemp "${SS_BN_ACTIVE_BACKUP}.next.XXXXXX") || { ss_bn_unlock; return 1; }
        cp -p "$SS_BN_BACKUP" "$_next" || { rm -f "$_next"; ss_bn_unlock; return 1; }
        _previous=
        if [ -e "$SS_BN_ACTIVE_BACKUP" ]; then
                [ -f "$SS_BN_ACTIVE_BACKUP" ] && [ ! -L "$SS_BN_ACTIVE_BACKUP" ] || { rm -f "$_next"; ss_bn_unlock; return 1; }
                _previous=$(mktemp "${SS_BN_ACTIVE_BACKUP}.previous.XXXXXX") || { rm -f "$_next"; ss_bn_unlock; return 1; }
                if ! mv "$SS_BN_ACTIVE_BACKUP" "$_previous"; then rm -f "$_next" "$_previous"; ss_bn_unlock; return 1; fi
        fi
        if ! mv "$_next" "$SS_BN_ACTIVE_BACKUP"; then [ -z "$_previous" ] || mv "$_previous" "$SS_BN_ACTIVE_BACKUP"; rm -f "$_next"; ss_bn_unlock; return 1; fi
        if ! mv "$SS_BN_PENDING" "$SS_BN_ACTIVE"; then rm -f "$SS_BN_ACTIVE_BACKUP"; [ -z "$_previous" ] || mv "$_previous" "$SS_BN_ACTIVE_BACKUP"; ss_bn_unlock; return 1; fi
        [ -z "$_previous" ] || rm -f "$_previous"
        rm -f "$SS_BN_BACKUP" || { printf 'Confirmed bridge controls are active, but the pending snapshot needs cleanup.\n' >&2; ss_bn_unlock; return 1; }
        ss_bn_unlock
        printf 'Bridge network settings confirmed. Previous network snapshot is available through restore.\n'
}

ss_bn_rollback() {
        ss_bn_prepare && ss_bn_lock || return 1
        _expected=${1:-}
        ss_bn_restore_record "$SS_BN_PENDING" "$_expected"
        _rc=$?; ss_bn_unlock; return "$_rc"
}

ss_bn_restore() {
        ss_bn_prepare && ss_bn_lock || return 1
        _expected=${1:-}
        ss_bn_restore_record "$SS_BN_ACTIVE" "$_expected"
        _rc=$?; ss_bn_unlock; return "$_rc"
}

ss_bn_boot() {
        if [ -e "$SS_BN_PENDING" ]; then
                ss_bn_rollback ""
                return $?
        fi
        if [ -e "$SS_BN_BACKUP" ]; then
                printf 'Pending bridge-network snapshot exists without a matching transaction record; refusing automatic overwrite and requiring recovery review.\n' >&2
                return 1
        fi
        if [ -e "$SS_BN_ACTIVE" ] || [ -e "$SS_BN_ACTIVE_BACKUP" ]; then
                if [ ! -f "$SS_BN_ACTIVE" ] || [ -L "$SS_BN_ACTIVE" ] ||
                   [ ! -f "$SS_BN_ACTIVE_BACKUP" ] || [ -L "$SS_BN_ACTIVE_BACKUP" ]; then
                        printf 'Confirmed bridge-network record and restore snapshot are incomplete or unsafe; manual recovery is required.\n' >&2
                        return 1
                fi
                ss_bn_read_record "$SS_BN_ACTIVE" || {
                        printf 'Confirmed bridge-network record is malformed; manual recovery is required.\n' >&2
                        return 1
                }
                _current=$(ss_bn_checksum) || return 1
                if [ "$_current" != "$SS_BN_EXPECTED" ]; then
                        printf 'Confirmed bridge-network config drift detected; preserving administrator changes and keeping the restore snapshot.\n'
                        return 0
                fi
                printf 'Previously confirmed bridge-network settings remain configured; no pending rollback exists.\n'
                return 0
        fi
        printf 'No pending bridge-network rollback exists.\n'
}

ss_bn_status() {
        ss_bn_prepare || return 1
        printf 'Stealth Suite bridge network controls\n'
        printf 'Netifd/UCI ownership only; no direct sysfs writes.\n'
        printf 'Bridge controls: %s configured section(s); port isolation policies: %s section(s).\n' "$(ss_bn_ids bridge_control | wc -l | tr -d ' ')" "$(ss_bn_ids bridge_port_policy | wc -l | tr -d ' ')"
        if [ -r "$SS_BN_PENDING" ]; then
                ss_bn_read_record "$SS_BN_PENDING" || { printf 'Transaction: pending record invalid\n'; return 1; }
                printf 'Transaction: pending confirmation (%s seconds)\n' "$SS_BN_TIMEOUT"
        elif [ -e "$SS_BN_ACTIVE" ] || [ -e "$SS_BN_ACTIVE_BACKUP" ]; then
                if [ ! -f "$SS_BN_ACTIVE" ] || [ -L "$SS_BN_ACTIVE" ] ||
                   [ ! -f "$SS_BN_ACTIVE_BACKUP" ] || [ -L "$SS_BN_ACTIVE_BACKUP" ]; then
                        printf 'Transaction: confirmed record/snapshot mismatch; recovery required\n'
                        return 1
                fi
                ss_bn_read_record "$SS_BN_ACTIVE" || { printf 'Transaction: confirmed record invalid\n'; return 1; }
                _current=$(ss_bn_checksum) || return 1
                _suite_current=$(ss_bn_suite_checksum 2>/dev/null) || _suite_current=
                if [ "$_current" != "$SS_BN_EXPECTED" ]; then
                        printf 'Transaction: confirmed but network UCI drift detected; administrator changes preserved\n'
                elif [ "$SS_BN_RECORD_VERSION" -ge 2 ] && [ "$_suite_current" != "$SS_BN_SUITE_EXPECTED" ]; then
                        printf 'Transaction: confirmed but Suite policy drift detected; explicit restore remains available\n'
                else
                        printf 'Transaction: confirmed; explicit restore available\n'
                fi
        elif [ -e "$SS_BN_BACKUP" ]; then
                printf 'Transaction: recovery required (orphan snapshot retained)\n'
        else
                printf 'Transaction: none\n'
        fi
        printf 'Network config checksum: %s\n' "$(ss_bn_checksum 2>/dev/null || printf unavailable)"
}

# Compare live switch VLAN rows with netifd UCI rows without changing either.
# This is evidence only: a match does not certify VLAN isolation or CPU-port roles.
ss_bn_legacy_switch_vlan_compare() {
        _switch=$1 _runtime=$2 _uci=$3
        printf '%s\n' '__SS_RUNTIME__' "$_runtime" '__SS_UCI__' "$_uci" |
                awk -v wanted_switch="$_switch" '
                        function norm_ports(value, n, items, i, j, tmp, out) {
                                gsub(/[\047]/, "", value)
                                gsub(/^[ \t]+|[ \t]+$/, "", value)
                                if (value == "") return ""
                                n = split(value, items, /[ \t]+/)
                                for (i = 1; i <= n; i++) {
                                        for (j = i + 1; j <= n; j++) {
                                                if (items[j] < items[i]) {
                                                        tmp = items[i]; items[i] = items[j]; items[j] = tmp
                                                }
                                        }
                                }
                                out = ""
                                for (i = 1; i <= n; i++) out = out (out == "" ? "" : " ") items[i]
                                return out
                        }
                        $0 == "__SS_RUNTIME__" { phase = "runtime"; next }
                        $0 == "__SS_UCI__" { phase = "uci"; next }
                        phase == "runtime" && /^VLAN [0-9]+:/ {
                                vlan = $2
                                sub(/:$/, "", vlan)
                                runtime_present[vlan]++
                                runtime_vid[vlan] = vlan
                                next
                        }
                        phase == "runtime" && /^[ \t]*vid:/ {
                                if (vlan != "" && $2 ~ /^[0-9]+$/) runtime_vid[vlan] = $2
                                next
                        }
                        phase == "runtime" && /^[ \t]*ports:/ {
                                ports = $0
                                sub(/^[ \t]*ports:[ \t]*/, "", ports)
                                runtime_ports[vlan] = norm_ports(ports)
                                next
                        }
                        phase == "uci" {
                                eq = index($0, "=")
                                if (!eq) next
                                key = substr($0, 1, eq - 1)
                                value = substr($0, eq + 1)
                                if (substr(key, 1, 8) != "network.") next
                                rest = substr(key, 9)
                                dot = index(rest, ".")
                                if (!dot) {
                                        if (value == "switch" || value == "switch_vlan")
                                                section_type[rest] = value
                                        next
                                }
                                section = substr(rest, 1, dot - 1)
                                option = substr(rest, dot + 1)
                                gsub(/[\047]/, "", value)
                                if (section_type[section] == "switch") {
                                        if (option == "name") switch_name[section] = value
                                        else if (option == "enable_vlan") switch_enable[section] = value
                                        next
                                }
                                if (section_type[section] != "switch_vlan") next
                                if (option == "device") uci_device[section] = value
                                else if (option == "vlan") uci_vlan[section] = value
                                else if (option == "vid") uci_vid[section] = value
                                else if (option == "ports") uci_ports[section] = norm_ports(value)
                        }
                        END {
                                for (section in section_type) {
                                        if (section_type[section] == "switch" &&
                                            switch_name[section] == wanted_switch) {
                                                switch_sections++
                                                switch_enabled = switch_enable[section]
                                        }
                                        if (section_type[section] != "switch_vlan" ||
                                            uci_device[section] != wanted_switch) continue
                                        vlan_id = uci_vlan[section]
                                        if (vlan_id == "") vlan_id = uci_vid[section]
                                        if (vlan_id !~ /^[0-9]+$/) { malformed++; continue }
                                        uci_rows++
                                        uci_count[vlan_id]++
                                        uci_vid_by_vlan[vlan_id] = uci_vid[section]
                                        if (uci_vid_by_vlan[vlan_id] == "") uci_vid_by_vlan[vlan_id] = vlan_id
                                        uci_ports_by_vlan[vlan_id] = uci_ports[section]
                                }
                                if (switch_sections == 0) switch_global = "missing"
                                else if (switch_sections > 1) switch_global = "ambiguous"
                                else if (switch_enabled == "1") switch_global = "enabled"
                                else if (switch_enabled == "0") switch_global = "disabled"
                                else switch_global = "unknown"
                                printf "legacy_switch_global_consistency=%s result=%s\n", wanted_switch, switch_global
                                for (vlan_id in runtime_present) {
                                        runtime_rows++
                                        if (runtime_present[vlan_id] != 1) {
                                                printf "legacy_switch_vlan_compare=%s vlan=%s result=ambiguous_runtime\n", wanted_switch, vlan_id
                                                mismatches++
                                                continue
                                        }
                                        if (uci_count[vlan_id] == 0) {
                                                printf "legacy_switch_vlan_compare=%s vlan=%s result=missing_uci\n", wanted_switch, vlan_id
                                                mismatches++
                                                continue
                                        }
                                        if (uci_count[vlan_id] > 1) {
                                                printf "legacy_switch_vlan_compare=%s vlan=%s result=ambiguous_uci\n", wanted_switch, vlan_id
                                                mismatches++
                                                continue
                                        }
                                        if (runtime_vid[vlan_id] != uci_vid_by_vlan[vlan_id] ||
                                            runtime_ports[vlan_id] == "" ||
                                            uci_ports_by_vlan[vlan_id] == "" ||
                                            runtime_ports[vlan_id] != uci_ports_by_vlan[vlan_id]) {
                                                printf "legacy_switch_vlan_compare=%s vlan=%s result=mismatch runtime_vid=%s uci_vid=%s runtime_ports=%s uci_ports=%s\n", wanted_switch, vlan_id, runtime_vid[vlan_id], uci_vid_by_vlan[vlan_id], runtime_ports[vlan_id], uci_ports_by_vlan[vlan_id]
                                                mismatches++
                                        } else {
                                                printf "legacy_switch_vlan_compare=%s vlan=%s result=match\n", wanted_switch, vlan_id
                                                matches++
                                        }
                                }
                                for (vlan_id in uci_count) {
                                        if (!runtime_present[vlan_id]) {
                                                printf "legacy_switch_vlan_compare=%s vlan=%s result=missing_runtime\n", wanted_switch, vlan_id
                                                mismatches++
                                        }
                                }
                                if (runtime_rows == 0 && uci_rows == 0) result = "unknown"
                                else if (switch_global == "missing" || switch_global == "ambiguous" ||
                                         switch_global == "unknown") result = "unknown"
                                else if (switch_global == "disabled" || mismatches > 0 ||
                                         runtime_rows != uci_rows || malformed > 0) result = "mismatch"
                                else result = "match"
                                printf "legacy_switch_vlan_consistency=%s result=%s runtime_rows=%d uci_rows=%d matching_rows=%d switch_sections=%d enable_vlan=%s\n", wanted_switch, result, runtime_rows, uci_rows, matches, switch_sections, switch_enabled
                        }
                '
}

# Read legacy swconfig state and matching netifd switch sections. Inventory only:
# never invoke swconfig set, UCI writes, bridge mutations or network reloads.
ss_bn_legacy_switch_preflight() {
        printf '\nLegacy swconfig switch inventory (read-only)\n'
        _runtime_available=1
        if ! command -v "$SS_BN_SWCONFIG_BIN" >/dev/null 2>&1; then
                printf 'legacy_switch_runtime=unavailable (swconfig utility missing)\n'
                _runtime_available=0
        else
                _list=$("$SS_BN_SWCONFIG_BIN" list 2>&1) || {
                        printf 'legacy_switch_runtime=unavailable (swconfig list failed)\n'
                        _runtime_available=0
                }
        fi
        if [ "$_runtime_available" = 1 ]; then
                _switches=$(printf '%s\n' "$_list" | awk '$1 == "Found:" { print $2 }')
                [ -n "$_switches" ] || printf 'legacy_switch_runtime=no-switch-reported\n'
                case $- in *f*) _glob_restore=0 ;; *) set -f; _glob_restore=1 ;; esac
                for _switch in $_switches; do
                        case "$_switch" in ''|*[!A-Za-z0-9_.:-]*) continue ;; esac
                        printf 'legacy_switch=%s\n' "$_switch"
                        _show=$("$SS_BN_SWCONFIG_BIN" dev "$_switch" show 2>&1) || {
                                printf 'legacy_switch=%s state=read-failed\n' "$_switch"
                                continue
                        }
                        _switch_uci_show=$("$SS_BN_UCI_BIN" -q show network 2>/dev/null) || _switch_uci_show=
                        if [ -n "$_switch_uci_show" ]; then
                                ss_bn_legacy_switch_vlan_compare "$_switch" "$_show" "$_switch_uci_show"
                        else
                                printf 'legacy_switch_vlan_consistency=%s result=unknown (UCI unavailable)\\n' "$_switch"
                        fi
                        printf '%s\n' "$_show" | awk '
                                /^Port [0-9]+:/ {
                                        port=$2
                                        sub(/:$/, "", port)
                                        next
                                }
                                /^[ \t]*pvid:/ && port != "" {
                                        if ($2 ~ /^[0-9]+$/)
                                                print "legacy_switch_port=" port " pvid=" $2
                                        next
                                }
                                /^[ \t]*link:/ && port != "" {
                                        state=$3
                                        sub(/^link:/, "", state)
                                        if (state != "up" && state != "down") state="unknown"
                                        print "legacy_switch_link=" port " state=" state
                                        next
                                }
                                /^VLAN [0-9]+:/ {
                                        vlan=$2
                                        sub(/:$/, "", vlan)
                                        vid=vlan
                                        next
                                }
                                /^[ \t]*vid:/ {
                                        if ($2 ~ /^[0-9]+$/) vid=$2
                                        next
                                }
                                /^[ \t]*ports:/ {
                                        ports=$0
                                        sub(/^[ \t]*ports:[ \t]*/, "", ports)
                                        gsub(/[^A-Za-z0-9_.:%* ,!@+-]/, "", ports)
                                        if (vlan ~ /^[0-9]+$/ && vid ~ /^[0-9]+$/)
                                                print "legacy_switch_vlan=" vlan " vid=" vid " ports=" ports
                                        next
                                }
                        '
                done

        [ "$_glob_restore" = 0 ] || set +f
        fi
        printf '\nConfigured netifd legacy switch sections (selected fields only)\n'
        if ! command -v "$SS_BN_UCI_BIN" >/dev/null 2>&1; then
                printf 'legacy_switch_uci=unavailable (uci utility missing)\n'
                return 0
        fi
        _uci_show=$("$SS_BN_UCI_BIN" -q show network 2>/dev/null) || {
                printf 'legacy_switch_uci=unavailable (uci show failed)\n'
                return 0
        }
        printf '%s\n' "$_uci_show" | awk -F= '
                {
                        key=$1
                        value=substr($0, index($0, "=")+1)
                        if (substr(key, 1, 8) != "network.") next
                        rest=substr(key, 9)
                        dot=index(rest, ".")
                        if (dot == 0) {
                                if (value == "switch" || value == "switch_vlan") {
                                        section_type[rest]=value
                                        print "uci_switch_section=" rest " type=" value
                                }
                                next
                        }
                        section=substr(rest, 1, dot-1)
                        option=substr(rest, dot+1)
                        kind=section_type[section]
                        if (kind != "switch" && kind != "switch_vlan") next
                        if (option != "name" && option != "enable_vlan" &&
                            option != "device" && option != "vlan" &&
                            option != "vid" && option != "ports") next
                        gsub(/[^A-Za-z0-9_.:%* ,!@+=-]/, "", value)
                        print "uci_" kind " " option "=" value
                }
        '
}

# A non-mutating preflight for switch/bridge VLAN planning. This deliberately
# reports DSA evidence and live VLAN state without guessing CPU-port mappings.
ss_bn_vlan_preflight() {
        printf 'DSA / legacy switch / bridge VLAN preflight (read-only; no UCI or kernel changes)\n'
        _root=$SS_BN_SYS_CLASS_NET
        [ -d "$_root" ] || { printf 'sysfs_net=unavailable path=%s\n' "$_root"; return 0; }
        _bridges=0
        for _bridge_path in "$_root"/*/bridge; do
                [ -d "$_bridge_path" ] || continue
                _bridge=$(basename "$(dirname "$_bridge_path")")
                case "$_bridge" in ''|*[!A-Za-z0-9_.:-]*) continue ;; esac
                _bridges=$((_bridges + 1))
                _vlan_filtering=$(cat "$_bridge_path/vlan_filtering" 2>/dev/null || printf unknown)
                _default_pvid=$(cat "$_bridge_path/default_pvid" 2>/dev/null || printf unknown)
                _stp=$(cat "$_bridge_path/stp_state" 2>/dev/null || printf unknown)
                _snoop=$(cat "$_bridge_path/multicast_snooping" 2>/dev/null || printf unknown)
                printf 'bridge=%s vlan_filtering=%s default_pvid=%s stp_state=%s multicast_snooping=%s\n' \
                        "$_bridge" "$_vlan_filtering" "$_default_pvid" "$_stp" "$_snoop"
                _dsa_count=0 _missing_dsa=0 _switch_id=
                _port_count=0
                for _port_path in "$_root/$_bridge/brif/"*; do
                        [ -e "$_port_path" ] || continue
                        _port=$(basename "$_port_path")
                        case "$_port" in ''|*[!A-Za-z0-9_.:-]*) continue ;; esac
                        _port_count=$((_port_count + 1))
                        _net_path="$_root/$_port"
                        _phys_port=unknown _phys_switch=unknown _kind=not-dsa-evidence
                        if [ -e "$_net_path/phys_port_name" ] || [ -e "$_net_path/phys_switch_id" ]; then
                                if [ -r "$_net_path/phys_port_name" ] && [ -r "$_net_path/phys_switch_id" ]; then
                                        _phys_port=$(cat "$_net_path/phys_port_name" 2>/dev/null || printf unknown)
                                        _phys_switch=$(cat "$_net_path/phys_switch_id" 2>/dev/null || printf unknown)
                                        case "$_phys_port" in ''|*[!A-Za-z0-9_.:-]*) _phys_port=invalid ;; esac
                                        case "$_phys_switch" in ''|*[!A-Za-z0-9_.:-]*) _phys_switch=invalid ;; esac
                                        if [ "$_phys_port" != invalid ] && [ "$_phys_switch" != invalid ]; then
                                                _kind=dsa-user-port
                                                _dsa_count=$((_dsa_count + 1))
                                                if [ -n "$_switch_id" ] && [ "$_switch_id" != "$_phys_switch" ]; then
                                                        _missing_dsa=2
                                                else
                                                        _switch_id=$_phys_switch
                                                fi
                                        else
                                                _kind=dsa-identity-invalid
                                                _missing_dsa=1
                                        fi
                                else
                                        _kind=dsa-identity-incomplete
                                        _missing_dsa=1
                                fi
                        fi
                        printf '  bridge_port=%s kind=%s phys_port_name=%s phys_switch_id=%s\n' \
                                "$_port" "$_kind" "$_phys_port" "$_phys_switch"
                done
                if [ "$_port_count" -eq 0 ]; then
                        _profile=empty-bridge
                elif [ "$_missing_dsa" -eq 2 ]; then
                        _profile=mixed-dsa-switch-ids
                elif [ "$_missing_dsa" -eq 1 ]; then
                        _profile=incomplete-dsa-identity
                elif [ "$_dsa_count" -gt 0 ]; then
                        _profile=dsa-switch-evidence
                elif command -v "$SS_BN_SWCONFIG_BIN" >/dev/null 2>&1; then
                        _swconfig=$("$SS_BN_SWCONFIG_BIN" list 2>/dev/null | sed -n '1,8p' | tr '\n' ';')
                        case "$_swconfig" in *Found:*) _profile=legacy-swconfig-evidence ;; *) _profile=switch-type-unknown ;; esac
                else
                        _profile=switch-type-unknown
                fi
                [ -n "$_switch_id" ] || _switch_id=unknown
                printf '  switch_profile=%s dsa_user_ports=%s switch_id=%s total_bridge_ports=%s\n' \
                        "$_profile" "$_dsa_count" "$_switch_id" "$_port_count"
        done
        [ "$_bridges" -gt 0 ] || printf 'No Linux bridge devices with readable bridge sysfs state were found.\n'
        ss_bn_legacy_switch_preflight
        printf '\nLive kernel bridge VLAN membership (read-only)\n'
        if command -v "$SS_BN_BRIDGE_BIN" >/dev/null 2>&1; then
                "$SS_BN_BRIDGE_BIN" vlan show 2>&1 | sed -n '1,200p'
        else
                printf 'bridge_vlan_runtime=unavailable (iproute2 bridge utility missing)\n'
        fi
        printf '\nConfigured netifd bridge-vlan sections (selected fields only)\n'
        if command -v "$SS_BN_UCI_BIN" >/dev/null 2>&1; then
                _sections=$("$SS_BN_UCI_BIN" -q show network 2>/dev/null | awk -F= '
                        {
                                if (substr($1,1,8) != "network.") next
                                section=substr($1,9)
                                if (index(section,".") != 0) next
                                if ($2 == "bridge-vlan") print section
                        }
                ')
                case $- in *f*) _glob_restore=0 ;; *) set -f; _glob_restore=1 ;; esac
                _section_count=0
                for _section in $_sections; do
                        _section_count=$((_section_count + 1))
                        _device=$("$SS_BN_UCI_BIN" -q get "network.$_section.device" 2>/dev/null || printf unknown)
                        _vid=$("$SS_BN_UCI_BIN" -q get "network.$_section.vlan" 2>/dev/null || printf unknown)
                        _local=$("$SS_BN_UCI_BIN" -q get "network.$_section.local" 2>/dev/null || printf unset)
                        _local_pvid=$("$SS_BN_UCI_BIN" -q get "network.$_section.local_pvid" 2>/dev/null || printf unset)
                        _ports=$("$SS_BN_UCI_BIN" -q get "network.$_section.ports" 2>/dev/null || printf '')
                        _device=$(printf '%s' "$_device" | tr -cd 'A-Za-z0-9_.:-')
                        _vid=$(printf '%s' "$_vid" | tr -cd '0-9')
                        _local=$(printf '%s' "$_local" | tr -cd 'A-Za-z0-9_')
                        _local_pvid=$(printf '%s' "$_local_pvid" | tr -cd 'A-Za-z0-9_')
                        _ports=$(printf '%s' "$_ports" | tr -cd 'A-Za-z0-9_.:%* ,-')
                        [ -n "$_device" ] || _device=unknown
                        [ -n "$_vid" ] || _vid=unknown
                        [ -n "$_local" ] || _local=unset
                        [ -n "$_local_pvid" ] || _local_pvid=unset
                        [ -n "$_ports" ] || _ports=-
                        printf '  section=%s bridge=%s vlan=%s local=%s local_pvid=%s ports=%s\n' \
                                "$_section" "$_device" "$_vid" "$_local" "$_local_pvid" "$_ports"
                done
                [ "$_glob_restore" = 0 ] || set +f
                [ "$_section_count" -gt 0 ] || printf '  no configured bridge-vlan sections\n'
        else
                printf 'netifd_vlan_config=unavailable (uci utility missing)\n'
        fi
        printf '\nNo CPU-port mapping is inferred. This report does not create VLANs, change PVIDs, edit network UCI, or reload netifd.\n'
        printf 'A VLAN apply must be gated on matching DSA identity or verified legacy-switch port/VLAN membership, an explicit VLAN 1 baseline and live runtime read-back.\n'
}

ss_bn_dispatch() {
        _command=${1:-status}; shift 1 2>/dev/null || :
        case "$_command" in
                status) ss_bn_status ;;
                preflight) ss_bn_vlan_preflight ;;
                validate) ss_bn_prepare && ss_bn_clean_config && ss_bn_validate ;;
                apply) ss_bn_apply ;;
                confirm) ss_bn_confirm "${1:-}" ;;
                rollback) ss_bn_rollback "${1:-}" ;;
                restore) ss_bn_restore "${1:-}" ;;
                boot) ss_bn_boot ;;
                *) printf 'bridge-network requires status, preflight, validate, apply, confirm, rollback, restore or boot.\n' >&2; return 2 ;;
        esac
}
