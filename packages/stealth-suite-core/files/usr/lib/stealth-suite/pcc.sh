#!/bin/sh
# Dual-stack PCC dataplane: weighted new-connection classification with conntrack
# affinity. Owns only reserved marks/tables/priorities and inet stealth_suite_pcc.
SS_PCC_IP=$(printenv STEALTH_SUITE_PCC_IP_BIN 2>/dev/null) || SS_PCC_IP=
SS_PCC_NFT=$(printenv STEALTH_SUITE_PCC_NFT_BIN 2>/dev/null) || SS_PCC_NFT=
SS_PCC_PING=$(printenv STEALTH_SUITE_PCC_PING_BIN 2>/dev/null) || SS_PCC_PING=
SS_PCC_PING6=$(printenv STEALTH_SUITE_PCC_PING6_BIN 2>/dev/null) || SS_PCC_PING6=
SS_PCC_STATE=$(printenv STEALTH_SUITE_PCC_STATE_DIR 2>/dev/null) || SS_PCC_STATE=
SS_PCC_TMP=$(printenv STEALTH_SUITE_PCC_TMP 2>/dev/null) || SS_PCC_TMP=
[ -n "$SS_PCC_IP" ] || SS_PCC_IP=ip
[ -n "$SS_PCC_NFT" ] || SS_PCC_NFT=nft
[ -n "$SS_PCC_PING" ] || SS_PCC_PING=ping
[ -n "$SS_PCC_PING6" ] || SS_PCC_PING6=ping6
[ -n "$SS_PCC_STATE" ] || SS_PCC_STATE=/etc/stealth-suite/pcc
[ -n "$SS_PCC_TMP" ] || SS_PCC_TMP=/tmp/stealth-suite-pcc
SS_PCC_PENDING=$SS_PCC_STATE/pending
SS_PCC_ACTIVE=$SS_PCC_STATE/active
SS_PCC_OWNER=stealth-suite-pcc-owned

ss_pcc_get() {
        _section=$1; _option=$2; _default=$3
        _value=$(uci -q get "stealth-suite.$_section.$_option" 2>/dev/null) || _value=
        [ -n "$_value" ] && { printf '%s\n' "$_value"; return 0; }
        printf '%s\n' "$_default"
}
ss_pcc_sections() {
        uci -q show stealth-suite 2>/dev/null |
                sed -n "s/^stealth-suite\\.\\([A-Za-z0-9_][A-Za-z0-9_]*\\)=$1$/\\1/p"
}
ss_pcc_sum() { cksum "$1" | awk '{print $1 ":" $2}'; }
ss_pcc_config_sum() {
        _export_raw="$1.raw"
        uci -q export stealth-suite > "$_export_raw" || return 1
        awk '
                /^[[:space:]]*option health_monitor_enabled[[:space:]]/ { next }
                /^[[:space:]]*option health_monitor_interval[[:space:]]/ { next }
                /^stealth-suite[.]pcc[.]health_monitor_enabled=/ { next }
                /^stealth-suite[.]pcc[.]health_monitor_interval=/ { next }
                { print }
        ' "$_export_raw" > "$1" || {
                rm -f "$_export_raw" "$1"
                return 1
        }
        rm -f "$_export_raw" || return 1
        chmod 600 "$1" || return 1
        ss_pcc_sum "$1"
}
ss_pcc_prepare() {
        mkdir -p "$SS_PCC_STATE" "$SS_PCC_TMP" || return 1
        chmod 700 "$SS_PCC_STATE" "$SS_PCC_TMP" || return 1
        [ ! -L "$SS_PCC_STATE" ] && [ ! -L "$SS_PCC_TMP" ]
}
ss_pcc_lock() {
        [ "$(printenv STEALTH_SUITE_PCC_DISABLE_LOCK 2>/dev/null)" = 1 ] && return 0
        mkdir "$SS_PCC_STATE/lock" 2>/dev/null || {
                printf 'PCC transaction lock is held; refusing concurrent mutation.\n' >&2
                return 1
        }
        printf '%s\n' "$$" > "$SS_PCC_STATE/lock/pid"
}
ss_pcc_unlock() {
        [ "$(printenv STEALTH_SUITE_PCC_DISABLE_LOCK 2>/dev/null)" = 1 ] && return 0
        rm -f "$SS_PCC_STATE/lock/pid"
        rmdir "$SS_PCC_STATE/lock" 2>/dev/null || :
}
ss_pcc_token() {
        _token=$(od -An -N8 -tx1 /dev/urandom 2>/dev/null | tr -d ' \n')
        case "$_token" in ''|*[!a-f0-9]*) _token="$(date +%s)$$" ;; esac
        printf '%s\n' "$_token"
}
ss_pcc_reservation() {
        [ "$(uci -q get stealth-suite.pcc_mark_allocation 2>/dev/null)" = mark_allocation ] || {
                printf 'Reserve PCC marks/tables/priorities before applying the dataplane.\n' >&2; return 1; }
        [ "$(uci -q get stealth-suite.pcc_mark_allocation.enabled 2>/dev/null)" = 1 ] || return 1
        SS_PCC_MASK=$(uci -q get stealth-suite.pcc_mark_allocation.mark_mask 2>/dev/null) || return 1
        SS_PCC_TABLE_BASE=$(uci -q get stealth-suite.pcc_mark_allocation.table_base 2>/dev/null) || return 1
        SS_PCC_PRIORITY_BASE=$(uci -q get stealth-suite.pcc_mark_allocation.priority_base 2>/dev/null) || return 1
        SS_PCC_LANES=$(uci -q get stealth-suite.pcc_mark_allocation.lanes 2>/dev/null) || return 1
        [ "$SS_PCC_MASK" = "$SS_PCC_MARK_MASK_DEFAULT" ] || return 1
        ss_mark_hex_mask_valid "$SS_PCC_MASK" && ss_pcc_valid_lanes "$SS_PCC_LANES" || return 1
        case "$SS_PCC_TABLE_BASE:$SS_PCC_PRIORITY_BASE" in *[!0-9:]*|:*) return 1 ;; esac
        [ "$SS_PCC_TABLE_BASE" -ge "$SS_PCC_TABLE_MIN" ] &&
                [ "$((SS_PCC_TABLE_BASE + SS_PCC_LANES - 1))" -le "$SS_PCC_TABLE_MAX" ] || return 1
        [ "$SS_PCC_PRIORITY_BASE" -ge 1 ] &&
                [ "$((SS_PCC_PRIORITY_BASE + SS_PCC_LANES - 1))" -le "$SS_PCC_PRIORITY_MAX" ] || return 1
}
ss_pcc_mark_for_slot() {
        _slot=$1; set -- $SS_PCC_MARK_VALUES
        while [ "$_slot" -gt 1 ]; do shift; _slot=$((_slot - 1)); done
        [ -n "$1" ] || return 1
        printf '%s\n' "$1"
}
ss_pcc_table_state() {
        if "$SS_PCC_NFT" list table inet stealth_suite_pcc >/dev/null 2>&1; then
                _live=$("$SS_PCC_NFT" -a list table inet stealth_suite_pcc 2>/dev/null) || return 1
                printf '%s\n' "$_live" | grep -F "$SS_PCC_OWNER" >/dev/null 2>&1 || {
                        printf 'Foreign inet stealth_suite_pcc table exists; refusing to alter it.\n' >&2; return 1; }
                printf 'owned\n'
        else printf 'absent\n'; fi
}
ss_pcc_preflight() {
        ss_pcc_manager_guard || return 1
        ss_pcc_external_mask_audit "$SS_PCC_MASK" || return 1
        ss_pcc_runtime_ip_rule_audit "$SS_PCC_MASK" || return 1
        ss_pcc_runtime_nft_audit "$SS_PCC_MASK" || return 1
        ss_pcc_runtime_legacy_audit "$SS_PCC_MASK" || return 1
        ss_has "$SS_PCC_IP" && ss_has "$SS_PCC_NFT" || return 1
        [ "$(ss_pcc_table_state)" = absent ] || return 1
        SS_PCC_IPV6_ENABLED=$(ss_pcc_get pcc ipv6_enabled 0)
        case "$SS_PCC_IPV6_ENABLED" in 0|1) ;; *) return 1 ;; esac
        _rules4=$("$SS_PCC_IP" -4 rule show 2>/dev/null) || return 1
        _rules6=
        if [ "$SS_PCC_IPV6_ENABLED" = 1 ]; then
                _rules6=$("$SS_PCC_IP" -6 rule show 2>/dev/null) || return 1
        fi
        _offset=0
        while [ "$_offset" -lt "$SS_PCC_LANES" ]; do
                _table=$((SS_PCC_TABLE_BASE + _offset))
                _priority=$((SS_PCC_PRIORITY_BASE + _offset))
                _routes=$("$SS_PCC_IP" -4 route show table "$_table" 2>/dev/null) || return 1
                _routes6=
                if [ "$SS_PCC_IPV6_ENABLED" = 1 ]; then
                        _routes6=$("$SS_PCC_IP" -6 route show table "$_table" 2>/dev/null) || return 1
                fi
                [ -z "$_routes" ] || { printf 'Reserved IPv4 route table %s is occupied.\n' "$_table" >&2; return 1; }
                [ -z "$_routes6" ] || { printf 'Reserved IPv6 route table %s is occupied.\n' "$_table" >&2; return 1; }
                ss_pcc_declared_resource_conflict routing_table "$_table" && return 1
                ss_pcc_declared_resource_conflict rule_priority "$_priority" && return 1
                if ss_package_installed pbr; then
                        _pbr_priority=$(ss_mark_read_setting pbr.config.rule_priority 30000) || _pbr_priority=
                        case "$_pbr_priority" in ''|*[!0-9]*) return 1 ;; esac
                        [ "$_priority" -gt "$_pbr_priority" ] || {
                                printf 'PCC priority %s must follow configured PBR priority %s.\n' "$_priority" "$_pbr_priority" >&2
                                return 1
                        }
                fi
                for _map_file in "$(ss_system_path /etc/iproute2/rt_tables)" "$(ss_system_path /etc/iproute2/rt_tables.d)"/*.conf; do
                        [ -f "$_map_file" ] || continue
                        if awk -v id="$_table" '$1 == id { found=1 } END { exit !found }' "$_map_file"; then
                                printf 'Reserved route table %s is named in %s.\n' "$_table" "$_map_file" >&2
                                return 1
                        fi
                done
                if printf '%s\n%s\n' "$_rules4" "$_rules6" | awk -v p="$_priority:" '$1 == p { found=1 } END { exit !found }'; then
                        printf 'Reserved rule priority %s is occupied.\n' "$_priority" >&2
                        return 1
                fi
                _offset=$((_offset + 1))
        done
}
# One default route per WAN is supported. Multipath and ambiguous routes fail closed.
ss_pcc_parse_route() {
        _text=$1; _expected=$2
        _data=$(printf '%s\n' "$_text" | awk -v expected="$_expected" '
                $1 == "default" {
                        n++; gateway=""; device=""; source=""; metric=""; scope=""; bad=0
                        for (i=1; i<=NF; i++) {
                                if ($i=="via" && i<NF) gateway=$(i+1)
                                if ($i=="dev" && i<NF) device=$(i+1)
                                if ($i=="src" && i<NF) source=$(i+1)
                                if ($i=="metric" && i<NF) metric=$(i+1)
                                if ($i=="scope" && i<NF) scope=$(i+1)
                                if ($i=="nexthop" || $i=="nhid") bad=1
                        }
                        if (bad || device != expected) invalid=1
                        row=gateway "|" device "|" source "|" metric "|" scope
                }
                END { if (n!=1 || invalid) exit 1; print row }
        ') || return 1
        _gateway=$(printf '%s\n' "$_data" | cut -d '|' -f1)
        _device=$(printf '%s\n' "$_data" | cut -d '|' -f2)
        _source=$(printf '%s\n' "$_data" | cut -d '|' -f3)
        _metric=$(printf '%s\n' "$_data" | cut -d '|' -f4)
        _scope=$(printf '%s\n' "$_data" | cut -d '|' -f5)
        if [ -n "$_gateway" ]; then
                case "$_gateway" in */*) return 1 ;; esac
                ss_fw_valid_ipv4_cidr "$_gateway" || return 1
        else [ "$_scope" = link ] || return 1; fi
        [ -z "$_source" ] || { case "$_source" in */*) return 1 ;; esac; ss_fw_valid_ipv4_cidr "$_source" || return 1; }
        case "$_metric" in '' ) ;; *[!0-9]*) return 1 ;; esac
        SS_PCC_ROUTE_GW=$_gateway; SS_PCC_ROUTE_DEV=$_device
        SS_PCC_ROUTE_SRC=$_source; SS_PCC_ROUTE_METRIC=$_metric
}

ss_pcc_valid_ipv6_address() {
        _address=$1
        awk -v value="$_address" '
                function count_groups(text, parts, n, i) {
                        if (text == "") return 0
                        for (i in parts) delete parts[i]
                        n = split(text, parts, ":")
                        for (i = 1; i <= n; i++)
                                if (parts[i] == "" || length(parts[i]) > 4 || parts[i] !~ /^[[:xdigit:]]+$/)
                                        return -1
                        return n
                }
                BEGIN {
                        if (value == "" || value ~ /[^[:xdigit:]:]/) exit 1
                        rest = value
                        compressed = gsub(/::/, "X", rest)
                        if (compressed > 1) exit 1
                        if (compressed == 1) {
                                pos = index(value, "::")
                                left = substr(value, 1, pos - 1)
                                right = substr(value, pos + 2)
                                if ((length(left) && substr(left, length(left), 1) == ":") ||
                                    (length(right) && substr(right, 1, 1) == ":")) exit 1
                                lg = count_groups(left)
                                rg = count_groups(right)
                                if (lg < 0 || rg < 0 || lg + rg >= 8) exit 1
                        } else {
                                if (substr(value, 1, 1) == ":" || substr(value, length(value), 1) == ":") exit 1
                                if (count_groups(value) != 8) exit 1
                        }
                }
        '
}
ss_pcc_parse_route6() {
        _text=$1; _expected=$2
        _data=$(printf '%s\n' "$_text" | awk -v expected="$_expected" '
                $1 == "default" {
                        n++; gateway=""; device=""; source=""; metric=""; bad=0
                        for (i=1; i<=NF; i++) {
                                if ($i=="via" && i<NF) { if (gateway!="") bad=1; gateway=$(i+1) }
                                if ($i=="dev" && i<NF) { if (device!="") bad=1; device=$(i+1) }
                                if ($i=="src" && i<NF) { if (source!="") bad=1; source=$(i+1) }
                                if ($i=="metric" && i<NF) { if (metric!="") bad=1; metric=$(i+1) }
                                if ($i=="nexthop" || $i=="nhid") bad=1
                        }
                        if (bad || device != expected) invalid=1
                        row=gateway "|" device "|" source "|" metric
                }
                END { if (n!=1 || invalid) exit 1; print row }
        ') || return 1
        _gateway=$(printf '%s\n' "$_data" | cut -d '|' -f1)
        _device=$(printf '%s\n' "$_data" | cut -d '|' -f2)
        _source=$(printf '%s\n' "$_data" | cut -d '|' -f3)
        _metric=$(printf '%s\n' "$_data" | cut -d '|' -f4)
        [ -z "$_gateway" ] || ss_pcc_valid_ipv6_address "$_gateway" || return 1
        [ -z "$_source" ] || ss_pcc_valid_ipv6_address "$_source" || return 1
        case "$_metric" in '' ) ;; *[!0-9]*) return 1 ;; esac
        SS_PCC_ROUTE6_GW=$_gateway; SS_PCC_ROUTE6_DEV=$_device
        SS_PCC_ROUTE6_SRC=$_source; SS_PCC_ROUTE6_METRIC=$_metric
}
ss_pcc_local_destinations6() {
        _main_routes=$("$SS_PCC_IP" -6 route show table main 2>/dev/null) || {
                printf 'Cannot inspect IPv6 main routes; refusing PCC classification.\n' >&2
                return 1
        }
        SS_PCC_LOCAL_DESTS6=$(printf '%s\n' "$_main_routes" | awk '
                function count_groups(text, parts, n, i) {
                        if (text == "") return 0
                        for (i in parts) delete parts[i]
                        n=split(text,parts,":")
                        for (i=1;i<=n;i++)
                                if (parts[i]=="" || length(parts[i])>4 || parts[i] !~ /^[[:xdigit:]]+$/)
                                        return -1
                        return n
                }
                function valid_address(value, rest, compressed, pos, left, right, lg, rg) {
                        if (value=="" || value ~ /[^[:xdigit:]:]/) return 0
                        rest=value; compressed=gsub(/::/,"X",rest)
                        if (compressed>1) return 0
                        if (compressed==1) {
                                pos=index(value,"::"); left=substr(value,1,pos-1); right=substr(value,pos+2)
                                if ((length(left)&&substr(left,length(left),1)==":") ||
                                    (length(right)&&substr(right,1,1)==":")) return 0
                                lg=count_groups(left); rg=count_groups(right)
                                return (lg>=0 && rg>=0 && lg+rg<8)
                        }
                        if (substr(value,1,1)==":" || substr(value,length(value),1)==":") return 0
                        return count_groups(value)==8
                }
                function valid_prefix(value, part, n) {
                        n=split(value,part,"/")
                        if (n>2 || !valid_address(part[1])) return 0
                        if (n==2 && (part[2] !~ /^[0-9]+$/ || part[2]+0>128)) return 0
                        return 1
                }
                {
                        dest=$1
                        if ($1=="local" || $1=="multicast" || $1=="broadcast" || $1=="anycast") dest=$2
                        if (dest=="default" || dest=="unreachable" || dest=="prohibit" ||
                            dest=="blackhole" || dest=="throw") next
                        if (valid_prefix(dest) && !seen[dest]++) items[++count]=dest
                }
                END {
                        extras[1]="::/128"
                        extras[2]="::1/128"
                        extras[3]="fe80::/10"
                        extras[4]="ff00::/8"
                        for (i=1;i<=4;i++) if (!seen[extras[i]]++) items[++count]=extras[i]
                        if (count==0) exit 1
                        for (i=1;i<=count;i++) printf "%s%s", (i==1 ? "" : ", "), items[i]
                        printf "\n"
                }
        ') || {
                printf 'No usable IPv6 local/connected destinations were discovered.\n' >&2
                return 1
        }
        [ -n "$SS_PCC_LOCAL_DESTS6" ]
}
ss_pcc_probe_target_valid() {
        _probe_ip=$1
        case "$_probe_ip" in ''|*/*|*[!0-9.]*) return 1 ;; esac
        printf '%s\n' "$_probe_ip" | awk -F. '
                BEGIN { valid=1 }
                NF != 4 { valid=0 }
                {
                        for (i=1; i<=4; i++)
                                if ($i !~ /^[0-9]+$/ || length($i)>3 || $i+0 > 255) valid=0
                }
                END { exit !valid }
        '
}
# Probes are event-driven only: validation/apply/refresh and selected netifd
# events. No timer, cron entry or background poller is created.
ss_pcc_probe_uplink() {
        _section=$1; _device=$2
        _enabled=$(ss_pcc_get "$_section" health_check_enabled 0)
        case "$_enabled" in
                0) return 0 ;;
                1) ;;
                *) printf 'PCC uplink %s has an invalid health_check_enabled flag.\n' "$_section" >&2; return 1 ;;
        esac
        _target1=$(ss_pcc_get "$_section" health_target '')
        _target2=$(ss_pcc_get "$_section" health_target2 '')
        _timeout=$(ss_pcc_get "$_section" health_timeout 2)
        case "$_timeout" in ''|*[!0-9]*) return 1 ;; esac
        [ "$_timeout" -ge 1 ] && [ "$_timeout" -le 5 ] || {
                printf 'PCC uplink %s health timeout must be 1-5 seconds.\n' "$_section" >&2
                return 1
        }
        [ -n "$_target1" ] || [ -n "$_target2" ] || {
                printf 'PCC uplink %s requires at least one numeric IPv4 health target.\n' "$_section" >&2
                return 1
        }
        [ -z "$_target1" ] || ss_pcc_probe_target_valid "$_target1" || {
                printf 'PCC uplink %s has an invalid IPv4 health target.\n' "$_section" >&2
                return 1
        }
        [ -z "$_target2" ] || ss_pcc_probe_target_valid "$_target2" || {
                printf 'PCC uplink %s has an invalid second IPv4 health target.\n' "$_section" >&2
                return 1
        }
        [ -z "$_target1" ] || [ -z "$_target2" ] || [ "$_target1" != "$_target2" ] || {
                printf 'PCC uplink %s health targets must be distinct.\n' "$_section" >&2
                return 1
        }
        ss_has "$SS_PCC_PING" || {
                printf 'PCC uplink %s enables health checks but ping is unavailable.\n' "$_section" >&2
                return 1
        }
        _target_count=0; _success_count=0
        for _probe_target in "$_target1" "$_target2"; do
                [ -n "$_probe_target" ] || continue
                _target_count=$((_target_count + 1))
                if "$SS_PCC_PING" -I "$_device" -c 1 -W "$_timeout" "$_probe_target" >/dev/null 2>&1; then
                        _success_count=$((_success_count + 1))
                fi
        done
        if [ "$_success_count" -gt 0 ]; then
                printf 'PCC uplink %s (%s): reachability passed (%s/%s target(s)).\n' \
                        "$_section" "$_device" "$_success_count" "$_target_count"
                return 0
        fi
        printf 'PCC uplink %s (%s): no health target responded; excluding until the next refresh.\n' \
                "$_section" "$_device" >&2
        return 2
}
# IPv6 probes are independent from IPv4. An IPv6 failure excludes only
# that WAN's IPv6 lane; IPv4 classification/health remains unaffected.
ss_pcc_probe_uplink6() {
        _section=$1; _device=$2
        _enabled=$(ss_pcc_get "$_section" health_ipv6_enabled 0)
        case "$_enabled" in
                0) return 0 ;;
                1) ;;
                *) printf 'PCC uplink %s has an invalid health_ipv6_enabled flag.\n' "$_section" >&2; return 1 ;;
        esac
        _target1=$(ss_pcc_get "$_section" health_ipv6_target '')
        _target2=$(ss_pcc_get "$_section" health_ipv6_target2 '')
        _timeout=$(ss_pcc_get "$_section" health_ipv6_timeout 2)
        case "$_timeout" in ''|*[!0-9]*) return 1 ;; esac
        [ "$_timeout" -ge 1 ] && [ "$_timeout" -le 5 ] || {
                printf 'PCC uplink %s IPv6 health timeout must be 1-5 seconds.\n' "$_section" >&2
                return 1
        }
        [ -n "$_target1" ] || [ -n "$_target2" ] || {
                printf 'PCC uplink %s requires at least one numeric IPv6 health target.\n' "$_section" >&2
                return 1
        }
        [ -z "$_target1" ] || ss_pcc_valid_ipv6_address "$_target1" || {
                printf 'PCC uplink %s has an invalid numeric IPv6 health target.\n' "$_section" >&2
                return 1
        }
        [ -z "$_target2" ] || ss_pcc_valid_ipv6_address "$_target2" || {
                printf 'PCC uplink %s has an invalid second IPv6 health target.\n' "$_section" >&2
                return 1
        }
        [ -z "$_target1" ] || [ -z "$_target2" ] || [ "$_target1" != "$_target2" ] || {
                printf 'PCC uplink %s IPv6 health targets must be distinct.\n' "$_section" >&2
                return 1
        }
        ss_has "$SS_PCC_PING6" || {
                printf 'PCC uplink %s enables IPv6 health checks but ping6 is unavailable.\n' "$_section" >&2
                return 1
        }
        _target_count=0; _success_count=0
        for _probe_target in "$_target1" "$_target2"; do
                [ -n "$_probe_target" ] || continue
                _target_count=$((_target_count + 1))
                if "$SS_PCC_PING6" -I "$_device" -c 1 -W "$_timeout" "$_probe_target" >/dev/null 2>&1; then
                        _success_count=$((_success_count + 1))
                fi
        done
        if [ "$_success_count" -gt 0 ]; then
                printf 'PCC uplink %s (%s): IPv6 reachability passed (%s/%s target(s)).\n' \
                        "$_section" "$_device" "$_success_count" "$_target_count"
                return 0
        fi
        printf 'PCC uplink %s (%s): no IPv6 health target responded; excluding only its IPv6 lane until the next refresh.\n' \
                "$_section" "$_device" >&2
        return 2
}
ss_pcc_local_destinations() {
        _main_routes=$("$SS_PCC_IP" -4 route show table main 2>/dev/null) || {
                printf 'Cannot inspect IPv4 main routes; refusing PCC classification.\n' >&2
                return 1
        }
        SS_PCC_LOCAL_DESTS=$(printf '%s\n' "$_main_routes" | awk '
                function ip_number(value, octet, count) {
                        count=split(value, octet, ".")
                        if (count != 4) return -1
                        for (i=1; i<=4; i++)
                                if (octet[i] !~ /^[0-9]+$/ || octet[i] < 0 || octet[i] > 255) return -1
                        return (((octet[1]*256)+octet[2])*256+octet[3])*256+octet[4]
                }
                function add_prefix(value, parts, count, address, prefix, size, number, first, last, bit) {
                        count=split(value, parts, "/")
                        address=parts[1]
                        prefix=(count == 2 ? parts[2] : 32)
                        if (prefix !~ /^[0-9]+$/ || prefix < 0 || prefix > 32) return 0
                        prefix += 0
                        number=ip_number(address)
                        if (number < 0) return 0
                        # BusyBox awk may be built without exponentiation support.
                        # Repeated doubling is exact for the 32-bit IPv4 range.
                        size=1
                        for (bit=prefix; bit<32; bit++) size*=2
                        first=int(number/size)*size
                        last=first+size-1
                        printf "%.0f|%.0f\n", first, last
                        return 1
                }
                {
                        if ($1 == "default" || $1 == "unreachable" || $1 == "prohibit" ||
                            $1 == "blackhole" || $1 == "throw") next
                        destination=$1
                        if ($1 == "local" || $1 == "broadcast" || $1 == "multicast" || $1 == "anycast")
                                destination=$2
                        if (destination ~ /^[0-9.]+(\/[0-9]+)?$/)
                                if (add_prefix(destination)) main_count++
                }
                END {
                        if (main_count == 0) exit 1
                        add_prefix("127.0.0.0/8")
                        add_prefix("169.254.0.0/16")
                        add_prefix("224.0.0.0/4")
                        add_prefix("240.0.0.0/4")
                        add_prefix("255.255.255.255/32")
                }
        ' | sort -n -t '|' -k1,1 | awk -F'|' '
                function ip_text(number, a, b, c, d, rest) {
                        a=int(number/16777216)
                        rest=number-a*16777216
                        b=int(rest/65536)
                        rest=rest-b*65536
                        c=int(rest/256)
                        d=rest-c*256
                        return a "." b "." c "." d
                }
                NR==1 { first=$1; last=$2; next }
                $1 <= last+1 {
                        if ($2 > last) last=$2
                        next
                }
                {
                        value=(first==last ? ip_text(first) : ip_text(first) "-" ip_text(last))
                        printf "%s%s", separator, value
                        separator=", "
                        first=$1; last=$2
                }
                END {
                        if (NR>0) {
                                value=(first==last ? ip_text(first) : ip_text(first) "-" ip_text(last))
                                printf "%s%s\n", separator, value
                        }
                }
        ')
        [ -n "$SS_PCC_LOCAL_DESTS" ] || {
                printf 'No IPv4 local/connected destinations were discovered; refusing PCC classification.\n' >&2
                return 1
        }
}

# Resolve the unique enabled sqm-scripts queue for a Linux uplink device.
# The selected rate is in kbit/s; this reads UCI only and never changes SQM.
# Resolve the unique enabled sqm-scripts queue for a Linux uplink device.
# The selected rate is in kbit/s; this reads UCI only and never changes SQM.
ss_pcc_sqm_rate_for_device() {
        _sqm_device=$1
        _sqm_direction=$2
        case "$_sqm_direction" in upload|download) ;; *) return 1 ;; esac
        _sqm_config=$(uci -q show sqm 2>/dev/null) || _sqm_config=
        [ -n "$_sqm_config" ] || {
                printf 'PCC rate-derived weighting requires an available SQM configuration.\n' >&2
                return 1
        }
        _sqm_sections=$(printf '%s\n' "$_sqm_config" | awk -F= '
                $2 == "queue" {
                        id=$1
                        sub(/^sqm\./, "", id)
                        if (id ~ /^@queue\[[0-9]+\]$/ || id ~ /^[A-Za-z0-9_-]+$/)
                                print id
                }
        ')
        [ -n "$_sqm_sections" ] || {
                printf 'PCC rate-derived weighting found no SQM queue sections.\n' >&2
                return 1
        }
        _sqm_matches=0
        _sqm_rate=
        for _sqm_section in $_sqm_sections; do
                _sqm_enabled=$(uci -q get "sqm.$_sqm_section.enabled" 2>/dev/null) || _sqm_enabled=
                [ "$_sqm_enabled" = 1 ] || continue
                _sqm_iface=$(uci -q get "sqm.$_sqm_section.interface" 2>/dev/null) || _sqm_iface=
                [ "$_sqm_iface" = "$_sqm_device" ] || continue
                _sqm_matches=$((_sqm_matches + 1))
                _sqm_rate=$(uci -q get "sqm.$_sqm_section.$_sqm_direction" 2>/dev/null) || _sqm_rate=
        done
        [ "$_sqm_matches" -eq 1 ] || {
                printf 'PCC rate-derived weighting requires exactly one enabled SQM queue on %s; found %s.\n' \
                        "$_sqm_device" "$_sqm_matches" >&2
                return 1
        }
        case "$_sqm_rate" in ''|*[!0-9]*) return 1 ;; esac
        [ "$_sqm_rate" -ge 1 ] && [ "$_sqm_rate" -le 8000000 ] || {
                printf 'SQM %s rate for %s must be between 1 and 8000000 kbit/s.\n' \
                        "$_sqm_direction" "$_sqm_device" >&2
                return 1
        }
        SS_PCC_SQM_RATE=$_sqm_rate
}

# Allocate the 255 nft-map slots proportionally using largest remainder.
# Every active lane gets at least one slot; IPv4 and IPv6 normalize separately.
ss_pcc_normalize_sqm_weights() {
        _sqm_input=$1
        _sqm_output=$2
        awk -F'|' '
                {
                        if (NF != 2 || $1 !~ /^[0-9]+$/ || $2 !~ /^[0-9]+$/ ||
                            $2 < 1 || $2 > 8000000) {
                                bad=1
                                next
                        }
                        n++
                        slot[n]=$1
                        rate[n]=$2
                        total+=rate[n]
                }
                END {
                        if (bad || n < 1 || n > 4 || total <= 0) exit 1
                        budget=255-n
                        used=0
                        for (i=1; i<=n; i++) {
                                quota=budget*rate[i]/total
                                whole=int(quota)
                                weight[i]=1+whole
                                fraction[i]=quota-whole
                                used+=weight[i]
                        }
                        remain=255-used
                        for (j=1; j<=remain; j++) {
                                best=0
                                for (i=1; i<=n; i++)
                                        if (!awarded[i] &&
                                            (best==0 || fraction[i]>fraction[best]))
                                                best=i
                                if (best==0) exit 1
                                weight[best]++
                                awarded[best]=1
                        }
                        for (i=1; i<=n; i++)
                                printf "%s|%d\n", slot[i], weight[i]
                }
        ' "$_sqm_input" > "$_sqm_output" || return 1
        [ -s "$_sqm_output" ]
}

ss_pcc_build_weighted_map() {
        _pcc_rules_file=$1
        _pcc_weights_file=$2
        _pcc_map_text=
        _pcc_map_total=0
        _pcc_map_lanes=0
        while IFS='|' read -r _pcc_slot _pcc_table _pcc_priority _pcc_mark; do
                [ -n "$_pcc_slot" ] || continue
                _pcc_weight=$(awk -F'|' -v slot="$_pcc_slot" '
                        $1 == slot { count++; value=$2 }
                        END { if (count != 1) exit 1; print value }
                ' "$_pcc_weights_file") || return 1
                case "$_pcc_weight" in ''|*[!0-9]*) return 1 ;; esac
                [ "$_pcc_weight" -ge 1 ] && [ "$_pcc_weight" -le 255 ] || return 1
                _pcc_next_total=$((_pcc_map_total + _pcc_weight))
                [ "$_pcc_next_total" -le 255 ] || {
                        printf 'PCC map weights exceed the 255-slot classifier range.\n' >&2
                        return 1
                }
                if [ -n "$_pcc_map_text" ]; then _pcc_map_text="$_pcc_map_text, "; fi
                _pcc_map_text="$_pcc_map_text$_pcc_map_total-$((_pcc_next_total - 1)) : $_pcc_mark"
                _pcc_map_total=$_pcc_next_total
                _pcc_map_lanes=$((_pcc_map_lanes + 1))
        done < "$_pcc_rules_file"
        [ "$_pcc_map_lanes" -gt 0 ] || return 1
        if [ "$_pcc_map_lanes" -eq 1 ]; then
                SS_PCC_MAP_RESULT=$(awk -F'|' 'NR == 1 { print $4; exit }' "$_pcc_rules_file")
        else
                SS_PCC_MAP_RESULT="numgen random mod $_pcc_map_total map { $_pcc_map_text }"
        fi
        SS_PCC_MAP_TOTAL=$_pcc_map_total
}
ss_pcc_valid_policy_mac() {
        awk -v value="$1" 'BEGIN {
                value = tolower(value)
                n = split(value, octets, ":")
                if (n != 6) exit 1
                for (i = 1; i <= 6; i++)
                        if (length(octets[i]) != 2 || octets[i] !~ /^[[:xdigit:]][[:xdigit:]]$/)
                                exit 1
                if (substr(octets[1], 2, 1) ~ /^[13579bdf]$/) exit 1
                if (value == "00:00:00:00:00:00" || value == "ff:ff:ff:ff:ff:ff") exit 1
        }'
}
ss_pcc_policy_uplink_slot() {
        _policy_wanted_uplink=$1
        _policy_slot=0
        for _policy_uplink in $(ss_pcc_sections pcc_uplink); do
                [ "$(ss_pcc_get "$_policy_uplink" enabled 0)" = 1 ] || continue
                _policy_slot=$((_policy_slot + 1))
                if [ "$_policy_uplink" = "$_policy_wanted_uplink" ]; then
                        printf '%s\n' "$_policy_slot"
                        return 0
                fi
        done
        return 1
}
ss_pcc_policy_mark_for_uplink() {
        _policy_uplink=$1
        _policy_family=$2
        _policy_slot=$(ss_pcc_policy_uplink_slot "$_policy_uplink") || return 1
        case "$_policy_family" in
                ipv4) _policy_rules_file=$SS_PCC_TMP/rules.spec ;;
                ipv6) _policy_rules_file=$SS_PCC_TMP/rules6.spec ;;
                *) return 1 ;;
        esac
        _policy_mark=$(awk -F'|' -v slot="$_policy_slot" '
                $1 == slot { print $4; found=1; exit }
                END { if (!found) exit 1 }
        ' "$_policy_rules_file" 2>/dev/null) || return 2
        printf '%s\n' "$_policy_mark"
}
ss_pcc_policy_append() {
        _policy_mac=$1
        _policy_mark=$2
        _policy_file=$3
        if awk -F'|' -v mac="$_policy_mac" '$1 == mac { found=1 } END { exit !found }' "$_policy_file"; then
                printf 'Duplicate PCC source MAC policy for %s in one address family.\n' "$_policy_mac" >&2
                return 1
        fi
        printf '%s|%s\n' "$_policy_mac" "$_policy_mark" >> "$_policy_file"
}
ss_pcc_build_device_policies() {
        : > "$SS_PCC_TMP/policies4.spec" || return 1
        : > "$SS_PCC_TMP/policies6.spec" || return 1
        for _policy_section in $(ss_pcc_sections pcc_policy); do
                ss_fw_valid_id "$_policy_section" || return 1
                _policy_enabled=$(ss_pcc_get "$_policy_section" enabled 0)
                case "$_policy_enabled" in
                        0) continue ;;
                        1) ;;
                        *) printf 'PCC device policy %s has an invalid enabled flag.\n' "$_policy_section" >&2; return 1 ;;
                esac
                _policy_mac=$(ss_pcc_get "$_policy_section" source_mac '')
                _policy_mac=$(printf '%s' "$_policy_mac" | tr 'A-F' 'a-f')
                ss_pcc_valid_policy_mac "$_policy_mac" || {
                        printf 'PCC device policy %s requires a valid unicast source MAC.\n' "$_policy_section" >&2
                        return 1
                }
                _policy_uplink=$(ss_pcc_get "$_policy_section" uplink '')
                case "$_policy_uplink" in ''|*[!A-Za-z0-9_]*) printf 'PCC device policy %s has an invalid uplink section ID.\n' "$_policy_section" >&2; return 1 ;; esac
                _policy_family=$(ss_pcc_get "$_policy_section" family ipv4)
                case "$_policy_family" in
                        ipv4) _policy_ipv4=1; _policy_ipv6=0 ;;
                        ipv6)
                                [ "$SS_PCC_IPV6_ENABLED" = 1 ] || {
                                        printf 'PCC device policy %s selects IPv6 while IPv6 PCC is disabled.\n' "$_policy_section" >&2
                                        return 1
                                }
                                _policy_ipv4=0; _policy_ipv6=1
                                ;;
                        both) _policy_ipv4=1; _policy_ipv6=1 ;;
                        *) printf 'PCC device policy %s has an invalid address family.\n' "$_policy_section" >&2; return 1 ;;
                esac
                ss_pcc_policy_uplink_slot "$_policy_uplink" >/dev/null || {
                        printf 'PCC device policy %s must reference an enabled PCC uplink section.\n' "$_policy_section" >&2
                        return 1
                }
                if [ "$_policy_ipv4" = 1 ]; then
                        if _policy_mark=$(ss_pcc_policy_mark_for_uplink "$_policy_uplink" ipv4); then
                                ss_pcc_policy_append "$_policy_mac" "$_policy_mark" "$SS_PCC_TMP/policies4.spec" || return 1
                        else
                                _policy_rc=$?
                                [ "$_policy_rc" -eq 2 ] || return 1
                                printf 'PCC device policy %s temporarily falls back to weighted IPv4 lanes; its selected uplink has no eligible IPv4 route.\n' "$_policy_section" >&2
                        fi
                fi
                if [ "$_policy_ipv6" = 1 ] && [ "$SS_PCC_IPV6_ENABLED" = 1 ]; then
                        if _policy_mark=$(ss_pcc_policy_mark_for_uplink "$_policy_uplink" ipv6); then
                                ss_pcc_policy_append "$_policy_mac" "$_policy_mark" "$SS_PCC_TMP/policies6.spec" || return 1
                        else
                                _policy_rc=$?
                                [ "$_policy_rc" -eq 2 ] || return 1
                                printf 'PCC device policy %s temporarily falls back to weighted IPv6 lanes; its selected uplink has no eligible IPv6 route.\n' "$_policy_section" >&2
                        fi
                elif [ "$_policy_ipv6" = 1 ] && [ "$SS_PCC_IPV6_ENABLED" = 0 ]; then
                        printf 'PCC device policy %s has no IPv6 rule because IPv6 PCC is disabled.\n' "$_policy_section" >&2
                fi
        done
}
ss_pcc_build() {
        ss_pcc_prepare || return 1
        ss_pcc_local_destinations || return 1
        SS_PCC_NO_ACTIVE_ROUTES=0
        [ "$(ss_pcc_get pcc enabled 0)" = 1 ] || { printf 'PCC profile is disabled.\n' >&2; return 1; }
        SS_PCC_IPV6_ENABLED=$(ss_pcc_get pcc ipv6_enabled 0)
        case "$SS_PCC_IPV6_ENABLED" in
                0) ;;
                1) ss_pcc_local_destinations6 || return 1 ;;
                *) printf 'Invalid IPv6 PCC enable flag.\n' >&2; return 1 ;;
        esac
        SS_PCC_WEIGHT_MODE=$(ss_pcc_get pcc weight_mode manual)
        case "$SS_PCC_WEIGHT_MODE" in
                manual|sqm_upload|sqm_download) ;;
                *) printf 'Invalid PCC weight mode.\n' >&2; return 1 ;;
        esac
        SS_PCC_GROUP=$(ss_pcc_get pcc client_group '')
        ss_fw_find_interface_group "$SS_PCC_GROUP" || return 1
        _members=$(ss_fw_resolved_group_members "$SS_PCC_GROUP") || return 1
        [ -n "$_members" ] || return 1
        SS_PCC_CLIENTS=
        while IFS= read -r _member; do
                [ -n "$_member" ] || continue
                ss_fw_valid_ifname "$_member" || return 1
                if [ -z "$SS_PCC_CLIENTS" ]; then SS_PCC_CLIENTS="\"$_member\""
                else SS_PCC_CLIENTS="$SS_PCC_CLIENTS, \"$_member\""; fi
        done <<EOF_PCC_MEMBERS
$_members
EOF_PCC_MEMBERS
        SS_PCC_ROUTER_OUTPUT=$(ss_pcc_get pcc router_output_enabled 0)
        case "$SS_PCC_ROUTER_OUTPUT" in 0|1) ;; *) return 1 ;; esac
        SS_PCC_TIMEOUT=$(ss_pcc_get pcc confirm_timeout 90)
        case "$SS_PCC_TIMEOUT" in ''|*[!0-9]*) return 1 ;; esac
        [ "$SS_PCC_TIMEOUT" -ge 30 ] && [ "$SS_PCC_TIMEOUT" -le 600 ] || return 1
        : > "$SS_PCC_TMP/routes.spec" || return 1
        : > "$SS_PCC_TMP/rules.spec" || return 1
        : > "$SS_PCC_TMP/routes6.spec" || return 1
        : > "$SS_PCC_TMP/rules6.spec" || return 1
        : > "$SS_PCC_TMP/weights4.input" || return 1
        : > "$SS_PCC_TMP/weights6.input" || return 1
        _slot=0; _active4=0; _total4=0; _map4=; _active6=0; _total6=0; _map6=
        for _section in $(ss_pcc_sections pcc_uplink); do
                ss_fw_valid_id "$_section" || return 1
                [ "$(ss_pcc_get "$_section" enabled 0)" = 1 ] || continue
                _slot=$((_slot + 1)); [ "$_slot" -le "$SS_PCC_LANES" ] || return 1
                _network=$(ss_pcc_get "$_section" network '')
                case "$_network" in ''|*[!A-Za-z0-9_-]*) return 1 ;; esac
                [ "$(printf '%s' "$_network" | wc -c)" -le 64 ] || return 1
                [ "$(uci -q get "network.$_network" 2>/dev/null)" = interface ] || return 1
                _weight=$(ss_pcc_get "$_section" weight 1)
                case "$_weight" in ''|*[!0-9]*) return 1 ;; esac
                [ "$_weight" -ge 1 ] && [ "$_weight" -le 100 ] || return 1
                _device=$(ss_fw_logical_l3_device "$_network") || return 1
                [ -n "$_device" ] || { printf 'Uplink %s is down; both family slots inactive.\n' "$_network"; continue; }
                _lane_weight=$_weight
                case "$SS_PCC_WEIGHT_MODE" in
                        sqm_upload)
                                ss_pcc_sqm_rate_for_device "$_device" upload || return 1
                                _lane_weight=$SS_PCC_SQM_RATE
                                ;;
                        sqm_download)
                                ss_pcc_sqm_rate_for_device "$_device" download || return 1
                                _lane_weight=$SS_PCC_SQM_RATE
                                ;;
                esac
                _table=$((SS_PCC_TABLE_BASE + _slot - 1))
                _priority=$((SS_PCC_PRIORITY_BASE + _slot - 1))
                _mark=$(ss_pcc_mark_for_slot "$_slot") || return 1

                _route4=$("$SS_PCC_IP" -4 route show default dev "$_device" 2>/dev/null) || return 1
                if [ -n "$_route4" ]; then
                        ss_pcc_parse_route "$_route4" "$_device" || {
                                printf 'Uplink %s IPv4 route is ambiguous or unsupported.\n' "$_network" >&2
                                return 1
                        }
                        if ss_pcc_probe_uplink "$_section" "$_device"; then
                                printf '%s|%s|%s|%s|%s|%s\n' "$_slot" "$_table" "$SS_PCC_ROUTE_DEV" "$SS_PCC_ROUTE_GW" "$SS_PCC_ROUTE_SRC" "$SS_PCC_ROUTE_METRIC" >> "$SS_PCC_TMP/routes.spec" || return 1
                                printf '%s|%s|%s|%s\n' "$_slot" "$_table" "$_priority" "$_mark" >> "$SS_PCC_TMP/rules.spec" || return 1
                                printf '%s|%s\n' "$_slot" "$_lane_weight" >> "$SS_PCC_TMP/weights4.input" || return 1
                                _active4=$((_active4 + 1))
                        else
                                _probe_rc=$?
                                [ "$_probe_rc" -eq 2 ] || return "$_probe_rc"
                        fi
                else
                        printf 'Uplink %s has no IPv4 default route; IPv4 slot inactive.\n' "$_network"
                fi

                if [ "$SS_PCC_IPV6_ENABLED" = 1 ]; then
                        _route6=$("$SS_PCC_IP" -6 route show default dev "$_device" 2>/dev/null) || return 1
                        if [ -n "$_route6" ]; then
                                ss_pcc_parse_route6 "$_route6" "$_device" || {
                                        printf 'Uplink %s IPv6 route is ambiguous or unsupported.\n' "$_network" >&2
                                        return 1
                                }
                                if ss_pcc_probe_uplink6 "$_section" "$_device"; then
                                        printf '%s|%s|%s|%s|%s|%s\n' "$_slot" "$_table" "$SS_PCC_ROUTE6_DEV" "$SS_PCC_ROUTE6_GW" "$SS_PCC_ROUTE6_SRC" "$SS_PCC_ROUTE6_METRIC" >> "$SS_PCC_TMP/routes6.spec" || return 1
                                        printf '%s|%s|%s|%s\n' "$_slot" "$_table" "$_priority" "$_mark" >> "$SS_PCC_TMP/rules6.spec" || return 1
                                        printf '%s|%s\n' "$_slot" "$_lane_weight" >> "$SS_PCC_TMP/weights6.input" || return 1
                                        _active6=$((_active6 + 1))
                                else
                                        _probe6_rc=$?
                                        [ "$_probe6_rc" -eq 2 ] || return "$_probe6_rc"
                                fi
                        else
                                printf 'Uplink %s has no IPv6 default route; IPv6 slot inactive.\n' "$_network"
                        fi
                fi
        done
        if [ "$SS_PCC_WEIGHT_MODE" = manual ]; then
                cp "$SS_PCC_TMP/weights4.input" "$SS_PCC_TMP/weights4.spec" || return 1
                cp "$SS_PCC_TMP/weights6.input" "$SS_PCC_TMP/weights6.spec" || return 1
        else
                if [ -s "$SS_PCC_TMP/weights4.input" ]; then
                        ss_pcc_normalize_sqm_weights "$SS_PCC_TMP/weights4.input" "$SS_PCC_TMP/weights4.spec" || return 1
                else : > "$SS_PCC_TMP/weights4.spec" || return 1; fi
                if [ -s "$SS_PCC_TMP/weights6.input" ]; then
                        ss_pcc_normalize_sqm_weights "$SS_PCC_TMP/weights6.input" "$SS_PCC_TMP/weights6.spec" || return 1
                else : > "$SS_PCC_TMP/weights6.spec" || return 1; fi
        fi
        if [ "$_active4" -gt 0 ]; then
                ss_pcc_build_weighted_map "$SS_PCC_TMP/rules.spec" "$SS_PCC_TMP/weights4.spec" || return 1
                SS_PCC_MAP_EXPR=$SS_PCC_MAP_RESULT
                _total4=$SS_PCC_MAP_TOTAL
        else
                SS_PCC_MAP_EXPR=
                _total4=0
        fi
        if [ "$SS_PCC_IPV6_ENABLED" = 1 ] && [ "$_active6" -gt 0 ]; then
                ss_pcc_build_weighted_map "$SS_PCC_TMP/rules6.spec" "$SS_PCC_TMP/weights6.spec" || return 1
                SS_PCC_MAP_EXPR6=$SS_PCC_MAP_RESULT
                _total6=$SS_PCC_MAP_TOTAL
        else
                if [ "$SS_PCC_IPV6_ENABLED" = 1 ]; then
                        printf 'IPv6 PCC has no eligible IPv6 WAN; continuing with IPv4-only classification if an IPv4 WAN is available.\n' >&2
                fi
                SS_PCC_MAP_EXPR6=
                _active6=0; _total6=0
        fi
        if [ "$_active4" -eq 0 ] && [ "$_active6" -eq 0 ]; then
                SS_PCC_NO_ACTIVE_ROUTES=1
                printf 'No enabled PCC WAN has an eligible IPv4 or IPv6 default route.\n' >&2
                return 1
        fi
        SS_PCC_ACTIVE_LANES=$_active4; SS_PCC_TOTAL_WEIGHT=$_total4
        SS_PCC_ACTIVE_LANES6=$_active6; SS_PCC_TOTAL_WEIGHT6=$_total6
        ss_pcc_build_device_policies || return 1
}
ss_pcc_render() {
        _out=$1
        {
                printf 'table inet stealth_suite_pcc {\n comment "%s"\n' "$SS_PCC_OWNER"
                printf ' set ss_pcc_clients { type ifname; elements = { %s }; }\n' "$SS_PCC_CLIENTS"
                if [ "$SS_PCC_ACTIVE_LANES" -gt 0 ]; then
                        printf ' set ss_pcc_local_v4 { type ipv4_addr; flags interval; elements = { %s }; }\n' "$SS_PCC_LOCAL_DESTS"
                fi
                if [ "$SS_PCC_ACTIVE_LANES6" -gt 0 ]; then
                        printf ' set ss_pcc_local_v6 { type ipv6_addr; flags interval; elements = { %s }; }\n' "$SS_PCC_LOCAL_DESTS6"
                fi
                printf ' chain prerouting { type filter hook prerouting priority -151; policy accept;\n'
                if [ "$SS_PCC_ACTIVE_LANES" -gt 0 ]; then
                        while IFS='|' read -r _policy_mac _policy_mark; do
                                [ -n "$_policy_mac" ] && [ -n "$_policy_mark" ] || continue
                                printf '  meta nfproto ipv4 iifname @ss_pcc_clients ether saddr %s ip daddr != @ss_pcc_local_v4 ct state new ct direction original ct mark & %s == 0 ct mark set (ct mark & 0xf0ffffff) | %s\n' "$_policy_mac" "$SS_PCC_MASK" "$_policy_mark"
                        done < "$SS_PCC_TMP/policies4.spec"
                        printf '  meta nfproto ipv4 iifname @ss_pcc_clients ip daddr != @ss_pcc_local_v4 ct state new ct direction original ct mark & %s == 0 ct mark set (ct mark & 0xf0ffffff) | %s\n' "$SS_PCC_MASK" "$SS_PCC_MAP_EXPR"
                        printf '  meta nfproto ipv4 iifname @ss_pcc_clients ip daddr != @ss_pcc_local_v4 ct direction original ct mark & %s != 0 meta mark set (meta mark & 0xf0ffffff) | (ct mark & %s)\n' "$SS_PCC_MASK" "$SS_PCC_MASK"
                fi
                if [ "$SS_PCC_ACTIVE_LANES6" -gt 0 ]; then
                        while IFS='|' read -r _policy_mac _policy_mark; do
                                [ -n "$_policy_mac" ] && [ -n "$_policy_mark" ] || continue
                                printf '  meta nfproto ipv6 iifname @ss_pcc_clients ether saddr %s ip6 daddr != @ss_pcc_local_v6 ct state new ct direction original ct mark & %s == 0 ct mark set (ct mark & 0xf0ffffff) | %s\n' "$_policy_mac" "$SS_PCC_MASK" "$_policy_mark"
                        done < "$SS_PCC_TMP/policies6.spec"
                        printf '  meta nfproto ipv6 iifname @ss_pcc_clients ip6 daddr != @ss_pcc_local_v6 ct state new ct direction original ct mark & %s == 0 ct mark set (ct mark & 0xf0ffffff) | %s\n' "$SS_PCC_MASK" "$SS_PCC_MAP_EXPR6"
                        printf '  meta nfproto ipv6 iifname @ss_pcc_clients ip6 daddr != @ss_pcc_local_v6 ct direction original ct mark & %s != 0 meta mark set (meta mark & 0xf0ffffff) | (ct mark & %s)\n' "$SS_PCC_MASK" "$SS_PCC_MASK"
                fi
                printf ' }\n'
                if [ "$SS_PCC_ROUTER_OUTPUT" = 1 ]; then
                        printf ' chain output { type route hook output priority mangle; policy accept;\n'
                        if [ "$SS_PCC_ACTIVE_LANES" -gt 0 ]; then
                                printf '  meta nfproto ipv4 ip daddr != @ss_pcc_local_v4 ct state new ct direction original ct mark & %s == 0 ct mark set (ct mark & 0xf0ffffff) | %s\n' "$SS_PCC_MASK" "$SS_PCC_MAP_EXPR"
                                printf '  meta nfproto ipv4 ip daddr != @ss_pcc_local_v4 ct direction original ct mark & %s != 0 meta mark set (meta mark & 0xf0ffffff) | (ct mark & %s)\n' "$SS_PCC_MASK" "$SS_PCC_MASK"
                        fi
                        if [ "$SS_PCC_ACTIVE_LANES6" -gt 0 ]; then
                                printf '  meta nfproto ipv6 ip6 daddr != @ss_pcc_local_v6 ct state new ct direction original ct mark & %s == 0 ct mark set (ct mark & 0xf0ffffff) | %s\n' "$SS_PCC_MASK" "$SS_PCC_MAP_EXPR6"
                                printf '  meta nfproto ipv6 ip6 daddr != @ss_pcc_local_v6 ct direction original ct mark & %s != 0 meta mark set (meta mark & 0xf0ffffff) | (ct mark & %s)\n' "$SS_PCC_MASK" "$SS_PCC_MASK"
                        fi
                        printf ' }\n'
                fi
                printf '}\n'
        } > "$_out" || return 1
}
ss_pcc_route_add() {
        _table=$1; _dev=$2; _gw=$3; _src=$4; _metric=$5
        set -- -4 route replace default
        [ -z "$_gw" ] || set -- "$@" via "$_gw"
        set -- "$@" dev "$_dev"
        [ -z "$_src" ] || set -- "$@" src "$_src"
        [ -z "$_metric" ] || set -- "$@" metric "$_metric"
        set -- "$@" table "$_table"
        "$SS_PCC_IP" "$@"
}
ss_pcc_routes_add() {
        while IFS='|' read -r _slot _table _dev _gw _src _metric; do
                [ -n "$_slot" ] || continue
                ss_pcc_route_add "$_table" "$_dev" "$_gw" "$_src" "$_metric" || return 1
        done < "$SS_PCC_TMP/routes.spec"
}
ss_pcc_rules_add() {
        while IFS='|' read -r _slot _table _priority _mark; do
                [ -n "$_slot" ] || continue
                "$SS_PCC_IP" -4 rule add priority "$_priority" fwmark "$_mark/$SS_PCC_MASK" lookup "$_table" || return 1
        done < "$SS_PCC_TMP/rules.spec"
}
ss_pcc_capture() {
        _routes=$1; _rules=$2; _live_routes=$3; _live_rules=$4
        : > "$_live_routes" || return 1
        : > "$_live_rules" || return 1
        while IFS='|' read -r _slot _table _dev _gw _src _metric; do
                [ -n "$_slot" ] || continue
                _line=$("$SS_PCC_IP" -4 route show table "$_table" 2>/dev/null) || return 1
                printf '%s|%s\n' "$_table" "$_line" >> "$_live_routes" || return 1
        done < "$_routes"
        _all=$("$SS_PCC_IP" -4 rule show 2>/dev/null) || return 1
        while IFS='|' read -r _slot _table _priority _mark; do
                [ -n "$_slot" ] || continue
                _line=$(printf '%s\n' "$_all" | awk -v p="$_priority:" '$1==p {print;n++} END{if(n!=1)exit 1}') || return 1
                printf '%s|%s\n' "$_priority" "$_line" >> "$_live_rules" || return 1
        done < "$_rules"
}
ss_pcc_route_add6() {
        _table=$1; _dev=$2; _gw=$3; _src=$4; _metric=$5
        set -- -6 route replace default
        [ -z "$_gw" ] || set -- "$@" via "$_gw"
        set -- "$@" dev "$_dev"
        [ -z "$_src" ] || set -- "$@" src "$_src"
        [ -z "$_metric" ] || set -- "$@" metric "$_metric"
        set -- "$@" table "$_table"
        "$SS_PCC_IP" "$@"
}
ss_pcc_routes6_add() {
        while IFS='|' read -r _slot _table _dev _gw _src _metric; do
                [ -n "$_slot" ] || continue
                ss_pcc_route_add6 "$_table" "$_dev" "$_gw" "$_src" "$_metric" || return 1
        done < "$SS_PCC_TMP/routes6.spec"
}
ss_pcc_rules6_add() {
        while IFS='|' read -r _slot _table _priority _mark; do
                [ -n "$_slot" ] || continue
                "$SS_PCC_IP" -6 rule add priority "$_priority" fwmark "$_mark/$SS_PCC_MASK" lookup "$_table" || return 1
        done < "$SS_PCC_TMP/rules6.spec"
}
ss_pcc_capture6() {
        _routes=$1; _rules=$2; _live_routes=$3; _live_rules=$4
        : > "$_live_routes" || return 1
        : > "$_live_rules" || return 1
        [ -s "$_routes" ] || [ -s "$_rules" ] || return 0
        while IFS='|' read -r _slot _table _dev _gw _src _metric; do
                [ -n "$_slot" ] || continue
                _line=$("$SS_PCC_IP" -6 route show table "$_table" 2>/dev/null) || return 1
                printf '%s|%s\n' "$_table" "$_line" >> "$_live_routes" || return 1
        done < "$_routes"
        _all=$("$SS_PCC_IP" -6 rule show 2>/dev/null) || return 1
        while IFS='|' read -r _slot _table _priority _mark; do
                [ -n "$_slot" ] || continue
                _line=$(printf '%s\n' "$_all" | awk -v p="$_priority:" '$1==p {print;n++} END{if(n!=1)exit 1}') || return 1
                printf '%s|%s\n' "$_priority" "$_line" >> "$_live_rules" || return 1
        done < "$_rules"
}
ss_pcc_capture_nft() {
        "$SS_PCC_NFT" -a list table inet stealth_suite_pcc > "$1" 2>/dev/null || return 1
        grep -F "$SS_PCC_OWNER" "$1" >/dev/null 2>&1
}
ss_pcc_pending_write() {
        printf '%s|%s|%s|%s\n' "$1" "$2" "$3" "$4" > "$SS_PCC_PENDING.tmp" || return 1
        chmod 600 "$SS_PCC_PENDING.tmp" && mv "$SS_PCC_PENDING.tmp" "$SS_PCC_PENDING"
}
ss_pcc_pending_clean() {
        rm -f "$SS_PCC_PENDING" "$SS_PCC_PENDING.tmp" "$SS_PCC_STATE"/pending.*
}
ss_pcc_route_matches() {
        _table=$1; _dev=$2; _gw=$3; _src=$4; _metric=$5
        _live=$("$SS_PCC_IP" -4 route show table "$_table" 2>/dev/null) || return 1
        [ -z "$_live" ] && return 0
        printf '%s\n' "$_live" | awk -v d="$_dev" -v g="$_gw" -v s="$_src" -v m="$_metric" '
                $1 != "default" { other=1; next }
                {
                        n++; gw=""; dev=""; src=""; metric=""
                        for(i=1;i<=NF;i++) {
                                if($i=="via"&&i<NF) gw=$(i+1)
                                if($i=="dev"&&i<NF) dev=$(i+1)
                                if($i=="src"&&i<NF) src=$(i+1)
                                if($i=="metric"&&i<NF) metric=$(i+1)
                        }
                        if(gw==g&&dev==d&&src==s&&metric==m) good=1
                }
                END { if(other) exit 1; if(n==0 || (n==1&&good)) exit 0; exit 1 }
        '
}

ss_pcc_route_matches6() {
        _table=$1; _dev=$2; _gw=$3; _src=$4; _metric=$5
        _live=$("$SS_PCC_IP" -6 route show table "$_table" 2>/dev/null) || return 1
        [ -z "$_live" ] && return 0
        printf '%s\n' "$_live" | awk -v d="$_dev" -v g="$_gw" -v s="$_src" -v m="$_metric" '
                $1 != "default" { other=1; next }
                {
                        n++; gw=""; dev=""; src=""; metric=""
                        for(i=1;i<=NF;i++) {
                                if($i=="via"&&i<NF) gw=$(i+1)
                                if($i=="dev"&&i<NF) dev=$(i+1)
                                if($i=="src"&&i<NF) src=$(i+1)
                                if($i=="metric"&&i<NF) metric=$(i+1)
                        }
                        if(gw==g && dev==d && src==s && metric==m) good=1
                }
                END { if(other) exit 1; if(n==0 || (n==1 && good)) exit 0; exit 1 }
        '
}
ss_pcc_rule_matches() {
        _line=$1; _mark=$2; _mask=$3; _table=$4
        _selector=$(printf '%s\n' "$_line" | awk '{
                for (i=1;i<NF;i++) if ($i=="fwmark") { print $(i+1); exit }
        }')
        _lookup=$(printf '%s\n' "$_line" | awk '{
                for (i=1;i<NF;i++) if ($i=="lookup" || $i=="table") { print $(i+1); exit }
        }')
        [ "$_lookup" = "$_table" ] || return 1
        [ -n "$_selector" ] || return 1
        _actual_value=$(printf '%s\n' "$_selector" | cut -d/ -f1)
        _actual_mask=$(printf '%s\n' "$_selector" | cut -s -d/ -f2)
        [ -n "$_actual_mask" ] || _actual_mask=0xffffffff
        _actual_value_bits=$(ss_mark_hex_bits "$_actual_value") || return 1
        _expected_value_bits=$(ss_mark_hex_bits "$_mark") || return 1
        _actual_mask_bits=$(ss_mark_hex_bits "$_actual_mask") || return 1
        _expected_mask_bits=$(ss_mark_hex_bits "$_mask") || return 1
        [ "$_actual_value_bits" = "$_expected_value_bits" ] &&
                [ "$_actual_mask_bits" = "$_expected_mask_bits" ]
}

ss_pcc_rollback_locked() {
        _expected=$1
        [ -r "$SS_PCC_PENDING" ] || { printf 'No pending PCC transaction.\n' >&2; return 1; }
        IFS='|' read -r _token _phase _timeout _config < "$SS_PCC_PENDING"
        [ -z "$_expected" ] || [ "$_expected" = "$_token" ] || return 1
        for _file in routes6 rules6 live.routes6 live.rules6; do
                [ -r "$SS_PCC_STATE/pending.$_file" ] || : > "$SS_PCC_STATE/pending.$_file" || return 1
        done
        _state=$(ss_pcc_table_state) || return 1
        if [ "$_state" = owned ]; then
                [ -r "$SS_PCC_STATE/pending.live.nft" ] || return 1
                ss_pcc_capture_nft "$SS_PCC_TMP/rollback.live.nft" || return 1
                [ "$(ss_pcc_sum "$SS_PCC_TMP/rollback.live.nft")" = "$(ss_pcc_sum "$SS_PCC_STATE/pending.live.nft")" ] || {
                        printf 'PCC nftables table drifted; refusing rollback.\n' >&2
                        return 1
                }
        fi
        while IFS='|' read -r _slot _table _dev _gw _src _metric; do
                [ -n "$_slot" ] || continue
                ss_pcc_route_matches "$_table" "$_dev" "$_gw" "$_src" "$_metric" || return 1
        done < "$SS_PCC_STATE/pending.routes"
        while IFS='|' read -r _slot _table _dev _gw _src _metric; do
                [ -n "$_slot" ] || continue
                ss_pcc_route_matches6 "$_table" "$_dev" "$_gw" "$_src" "$_metric" || return 1
        done < "$SS_PCC_STATE/pending.routes6"
        while IFS='|' read -r _slot _table _priority _mark; do
                [ -n "$_slot" ] || continue
                _all=$("$SS_PCC_IP" -4 rule show 2>/dev/null) || return 1
                _line=$(printf '%s\n' "$_all" | awk -v p="$_priority:" '$1==p {print;n++} END{if(n>1)exit 1}') || return 1
                _expected_line=$(awk -F'|' -v p="$_priority" '$1==p {print substr($0,index($0,"|")+1)}' "$SS_PCC_STATE/pending.live.rules" 2>/dev/null)
                if [ -n "$_line" ]; then
                        if [ -n "$_expected_line" ]; then
                                [ "$_line" = "$_expected_line" ] || return 1
                        else
                                ss_pcc_rule_matches "$_line" "$_mark" "$SS_PCC_MASK" "$_table" || return 1
                        fi
                fi
        done < "$SS_PCC_STATE/pending.rules"
        while IFS='|' read -r _slot _table _priority _mark; do
                [ -n "$_slot" ] || continue
                _all=$("$SS_PCC_IP" -6 rule show 2>/dev/null) || return 1
                _line=$(printf '%s\n' "$_all" | awk -v p="$_priority:" '$1==p {print;n++} END{if(n>1)exit 1}') || return 1
                _expected_line=$(awk -F'|' -v p="$_priority" '$1==p {print substr($0,index($0,"|")+1)}' "$SS_PCC_STATE/pending.live.rules6" 2>/dev/null) || _expected_line=
                if [ -n "$_line" ]; then
                        if [ -n "$_expected_line" ]; then
                                [ "$_line" = "$_expected_line" ] || return 1
                        else
                                ss_pcc_rule_matches "$_line" "$_mark" "$SS_PCC_MASK" "$_table" || return 1
                        fi
                fi
        done < "$SS_PCC_STATE/pending.rules6"
        while IFS='|' read -r _slot _table _priority _mark; do
                [ -n "$_slot" ] || continue
                _all=$("$SS_PCC_IP" -6 rule show 2>/dev/null) || return 1
                if printf '%s\n' "$_all" | awk -v p="$_priority:" '$1==p {found=1} END{exit !found}'; then
                        "$SS_PCC_IP" -6 rule del priority "$_priority" fwmark "$_mark/$SS_PCC_MASK" lookup "$_table" >/dev/null 2>&1 || return 1
                fi
        done < "$SS_PCC_STATE/pending.rules6"
        while IFS='|' read -r _slot _table _priority _mark; do
                [ -n "$_slot" ] || continue
                _all=$("$SS_PCC_IP" -4 rule show 2>/dev/null) || return 1
                if printf '%s\n' "$_all" | awk -v p="$_priority:" '$1==p {found=1} END{exit !found}'; then
                        "$SS_PCC_IP" -4 rule del priority "$_priority" fwmark "$_mark/$SS_PCC_MASK" lookup "$_table" >/dev/null 2>&1 || return 1
                fi
        done < "$SS_PCC_STATE/pending.rules"
        while IFS='|' read -r _slot _table _dev _gw _src _metric; do
                [ -n "$_slot" ] || continue
                _line=$("$SS_PCC_IP" -4 route show table "$_table" 2>/dev/null) || return 1
                [ -z "$_line" ] || "$SS_PCC_IP" -4 route del default table "$_table" || return 1
        done < "$SS_PCC_STATE/pending.routes"
        while IFS='|' read -r _slot _table _dev _gw _src _metric; do
                [ -n "$_slot" ] || continue
                _line=$("$SS_PCC_IP" -6 route show table "$_table" 2>/dev/null) || return 1
                [ -z "$_line" ] || "$SS_PCC_IP" -6 route del default table "$_table" || return 1
        done < "$SS_PCC_STATE/pending.routes6"
        if [ "$_state" = owned ]; then
                printf 'delete table inet stealth_suite_pcc\n' > "$SS_PCC_TMP/rollback.nft" || return 1
                "$SS_PCC_NFT" -c -f "$SS_PCC_TMP/rollback.nft" &&
                        "$SS_PCC_NFT" -f "$SS_PCC_TMP/rollback.nft" || return 1
        fi
        ss_pcc_pending_clean || return 1
        printf 'PCC pending transaction rolled back.\n'
}
ss_pcc_watchdog_start() {
        _token=$1; _timeout=$2; _ready="$SS_PCC_TMP/watchdog-$_token.ready"
        _watchdog=$(printenv STEALTH_SUITE_PCC_WATCHDOG 2>/dev/null) || _watchdog=
        [ -n "$_watchdog" ] || _watchdog=/usr/lib/stealth-suite/pcc-watchdog.sh
        rm -f "$_ready"
        nohup "$_watchdog" "$_token" "$_timeout" "$_ready" >/dev/null 2>&1 </dev/null &
        sleep 1
        grep -Fx "$_token" "$_ready" >/dev/null 2>&1 || { rm -f "$_ready"; return 1; }
        rm -f "$_ready"
}
ss_pcc_apply() {
        ss_pcc_prepare && ss_pcc_lock || return 1
        [ ! -e "$SS_PCC_PENDING" ] && [ ! -e "$SS_PCC_ACTIVE" ] || {
                printf 'Resolve existing PCC state before a new apply.\n' >&2; ss_pcc_unlock; return 1; }
        ss_pcc_reservation && ss_pcc_build && ss_pcc_preflight || { ss_pcc_unlock; return 1; }
        ss_pcc_render "$SS_PCC_TMP/apply.nft" || { ss_pcc_unlock; return 1; }
        "$SS_PCC_NFT" -c -f "$SS_PCC_TMP/apply.nft" || { ss_pcc_unlock; return 1; }
        _token=$(ss_pcc_token)
        _config=$(ss_pcc_config_sum "$SS_PCC_TMP/config.export") || { ss_pcc_unlock; return 1; }
        cp "$SS_PCC_TMP/apply.nft" "$SS_PCC_STATE/pending.nft" &&
                cp "$SS_PCC_TMP/routes.spec" "$SS_PCC_STATE/pending.routes" &&
                cp "$SS_PCC_TMP/rules.spec" "$SS_PCC_STATE/pending.rules" &&
                cp "$SS_PCC_TMP/routes6.spec" "$SS_PCC_STATE/pending.routes6" &&
                cp "$SS_PCC_TMP/rules6.spec" "$SS_PCC_STATE/pending.rules6" || { ss_pcc_unlock; return 1; }
        chmod 600 "$SS_PCC_STATE"/pending.* || { ss_pcc_unlock; return 1; }
        ss_pcc_pending_write "$_token" prepared "$SS_PCC_TIMEOUT" "$_config" || { ss_pcc_pending_clean; ss_pcc_unlock; return 1; }
        ss_pcc_routes_add && ss_pcc_routes6_add || { ss_pcc_rollback_locked "$_token" || :; ss_pcc_unlock; return 1; }
        ss_pcc_pending_write "$_token" routes "$SS_PCC_TIMEOUT" "$_config" || { ss_pcc_rollback_locked "$_token" || :; ss_pcc_unlock; return 1; }
        ss_pcc_rules_add && ss_pcc_rules6_add || { ss_pcc_rollback_locked "$_token" || :; ss_pcc_unlock; return 1; }
        ss_pcc_capture "$SS_PCC_STATE/pending.routes" "$SS_PCC_STATE/pending.rules" \
                "$SS_PCC_STATE/pending.live.routes" "$SS_PCC_STATE/pending.live.rules" &&
                ss_pcc_capture6 "$SS_PCC_STATE/pending.routes6" "$SS_PCC_STATE/pending.rules6" \
                "$SS_PCC_STATE/pending.live.routes6" "$SS_PCC_STATE/pending.live.rules6" || {
                        ss_pcc_rollback_locked "$_token" || :; ss_pcc_unlock; return 1; }
        ss_pcc_pending_write "$_token" rules "$SS_PCC_TIMEOUT" "$_config" || { ss_pcc_rollback_locked "$_token" || :; ss_pcc_unlock; return 1; }
        "$SS_PCC_NFT" -f "$SS_PCC_STATE/pending.nft" || {
                ss_pcc_rollback_locked "$_token" || :; ss_pcc_unlock; return 1; }
        ss_pcc_capture_nft "$SS_PCC_STATE/pending.live.nft" || { ss_pcc_rollback_locked "$_token" || :; ss_pcc_unlock; return 1; }
        ss_pcc_pending_write "$_token" nft "$SS_PCC_TIMEOUT" "$_config" || { ss_pcc_rollback_locked "$_token" || :; ss_pcc_unlock; return 1; }
        if [ "$(printenv STEALTH_SUITE_PCC_DISABLE_WATCHDOG 2>/dev/null)" != 1 ]; then
                ss_pcc_watchdog_start "$_token" "$SS_PCC_TIMEOUT" || {
                        ss_pcc_rollback_locked "$_token" || :; ss_pcc_unlock; return 1; }
        fi
        printf 'PCC applied: IPv4 %s WAN(s), IPv6 %s WAN(s), weights %s/%s. Confirm within %s seconds or rollback.\n' \
                "$SS_PCC_ACTIVE_LANES" "$SS_PCC_ACTIVE_LANES6" "$SS_PCC_TOTAL_WEIGHT" "$SS_PCC_TOTAL_WEIGHT6" "$SS_PCC_TIMEOUT"
        ss_pcc_unlock
}
ss_pcc_confirm() {
        ss_pcc_prepare && ss_pcc_lock || return 1
        [ -r "$SS_PCC_PENDING" ] || { ss_pcc_unlock; return 1; }
        IFS='|' read -r _token _phase _timeout _config < "$SS_PCC_PENDING"
        [ "$_phase" = nft ] || { ss_pcc_unlock; return 1; }
        _current=$(ss_pcc_config_sum "$SS_PCC_TMP/confirm.export") || { ss_pcc_unlock; return 1; }
        [ "$_current" = "$_config" ] || { printf 'PCC UCI changed after apply; refusing confirmation.\n' >&2; ss_pcc_unlock; return 1; }
        ss_pcc_capture_nft "$SS_PCC_TMP/confirm.nft" || { ss_pcc_unlock; return 1; }
        [ "$(ss_pcc_sum "$SS_PCC_TMP/confirm.nft")" = "$(ss_pcc_sum "$SS_PCC_STATE/pending.live.nft")" ] || { ss_pcc_unlock; return 1; }
        for _file in routes6 rules6 live.routes6 live.rules6; do
                [ -r "$SS_PCC_STATE/pending.$_file" ] || : > "$SS_PCC_STATE/pending.$_file" || { ss_pcc_unlock; return 1; }
        done
        ss_pcc_capture "$SS_PCC_STATE/pending.routes" "$SS_PCC_STATE/pending.rules" "$SS_PCC_TMP/check.routes" "$SS_PCC_TMP/check.rules" &&
                ss_pcc_capture6 "$SS_PCC_STATE/pending.routes6" "$SS_PCC_STATE/pending.rules6" "$SS_PCC_TMP/check.routes6" "$SS_PCC_TMP/check.rules6" || { ss_pcc_unlock; return 1; }
        cmp -s "$SS_PCC_TMP/check.routes" "$SS_PCC_STATE/pending.live.routes" &&
                cmp -s "$SS_PCC_TMP/check.rules" "$SS_PCC_STATE/pending.live.rules" &&
                cmp -s "$SS_PCC_TMP/check.routes6" "$SS_PCC_STATE/pending.live.routes6" &&
                cmp -s "$SS_PCC_TMP/check.rules6" "$SS_PCC_STATE/pending.live.rules6" || { ss_pcc_unlock; return 1; }
        printf '%s|%s|%s\n' "$_token" "$_config" "$(date +%s)" > "$SS_PCC_ACTIVE.tmp" || { ss_pcc_unlock; return 1; }
        chmod 600 "$SS_PCC_ACTIVE.tmp" || { ss_pcc_unlock; return 1; }
        for _file in nft routes rules routes6 rules6 live.nft live.routes live.rules live.routes6 live.rules6; do
                cp "$SS_PCC_STATE/pending.$_file" "$SS_PCC_STATE/active.$_file" || { ss_pcc_unlock; return 1; }
                chmod 600 "$SS_PCC_STATE/active.$_file" || { ss_pcc_unlock; return 1; }
        done
        mv "$SS_PCC_ACTIVE.tmp" "$SS_PCC_ACTIVE" || { ss_pcc_unlock; return 1; }
        ss_pcc_pending_clean || { ss_pcc_unlock; return 1; }
        printf 'PCC IPv4/IPv6 dataplane confirmed.\n'
        ss_pcc_unlock
}
ss_pcc_rollback() {
        ss_pcc_prepare && ss_pcc_lock || return 1
        if [ "$#" -gt 0 ]; then _expected=$1; else _expected=; fi
        ss_pcc_rollback_locked "$_expected"
        _rc=$?; ss_pcc_unlock; return "$_rc"
}
ss_pcc_waiting_write() {
        _wait_token=$1; _wait_config=$2; _wait_at=$3
        printf '%s|%s|%s\n' "$_wait_token" "$_wait_config" "$_wait_at" > "$SS_PCC_ACTIVE.tmp" || return 1
        chmod 600 "$SS_PCC_ACTIVE.tmp" || return 1
        mv "$SS_PCC_ACTIVE.tmp" "$SS_PCC_ACTIVE" || return 1
        : > "$SS_PCC_STATE/active.waiting" || return 1
        chmod 600 "$SS_PCC_STATE/active.waiting"
}
ss_pcc_refresh() {
        ss_pcc_prepare && ss_pcc_lock || return 1
        if [ -r "$SS_PCC_PENDING" ]; then
                printf 'A PCC change is awaiting confirmation; WAN refresh is deferred. Confirm or roll back the pending change first.\n' >&2
                ss_pcc_unlock
                return 1
        fi
        [ -r "$SS_PCC_ACTIVE" ] || {
                printf 'No confirmed PCC profile exists; use Apply first.\n' >&2
                ss_pcc_unlock
                return 1
        }
        IFS='|' read -r _refresh_token _refresh_config _refresh_at < "$SS_PCC_ACTIVE"

        _refresh_old_lock=$(printenv STEALTH_SUITE_PCC_DISABLE_LOCK 2>/dev/null) || _refresh_old_lock=
        _refresh_old_watchdog=$(printenv STEALTH_SUITE_PCC_DISABLE_WATCHDOG 2>/dev/null) || _refresh_old_watchdog=
        STEALTH_SUITE_PCC_DISABLE_LOCK=1
        STEALTH_SUITE_PCC_DISABLE_WATCHDOG=1
        export STEALTH_SUITE_PCC_DISABLE_LOCK STEALTH_SUITE_PCC_DISABLE_WATCHDOG

        if [ "$(ss_pcc_get pcc enabled 0)" != 1 ]; then
                ss_pcc_disable
                _refresh_rc=$?
                if [ -n "$_refresh_old_lock" ]; then STEALTH_SUITE_PCC_DISABLE_LOCK=$_refresh_old_lock; export STEALTH_SUITE_PCC_DISABLE_LOCK; else unset STEALTH_SUITE_PCC_DISABLE_LOCK; fi
                if [ -n "$_refresh_old_watchdog" ]; then STEALTH_SUITE_PCC_DISABLE_WATCHDOG=$_refresh_old_watchdog; export STEALTH_SUITE_PCC_DISABLE_WATCHDOG; else unset STEALTH_SUITE_PCC_DISABLE_WATCHDOG; fi
                ss_pcc_unlock
                return "$_refresh_rc"
        fi

        _refresh_current=$(ss_pcc_config_sum "$SS_PCC_TMP/refresh.export") || {
                if [ -n "$_refresh_old_lock" ]; then STEALTH_SUITE_PCC_DISABLE_LOCK=$_refresh_old_lock; export STEALTH_SUITE_PCC_DISABLE_LOCK; else unset STEALTH_SUITE_PCC_DISABLE_LOCK; fi
                if [ -n "$_refresh_old_watchdog" ]; then STEALTH_SUITE_PCC_DISABLE_WATCHDOG=$_refresh_old_watchdog; export STEALTH_SUITE_PCC_DISABLE_WATCHDOG; else unset STEALTH_SUITE_PCC_DISABLE_WATCHDOG; fi
                ss_pcc_unlock
                return 1
        }
        [ "$_refresh_current" = "$_refresh_config" ] || {
                printf 'PCC configuration changed since confirmation; disable and apply it manually.\n' >&2
                if [ -n "$_refresh_old_lock" ]; then STEALTH_SUITE_PCC_DISABLE_LOCK=$_refresh_old_lock; export STEALTH_SUITE_PCC_DISABLE_LOCK; else unset STEALTH_SUITE_PCC_DISABLE_LOCK; fi
                if [ -n "$_refresh_old_watchdog" ]; then STEALTH_SUITE_PCC_DISABLE_WATCHDOG=$_refresh_old_watchdog; export STEALTH_SUITE_PCC_DISABLE_WATCHDOG; else unset STEALTH_SUITE_PCC_DISABLE_WATCHDOG; fi
                ss_pcc_unlock
                return 1
        }
        ss_pcc_reservation || {
                if [ -n "$_refresh_old_lock" ]; then STEALTH_SUITE_PCC_DISABLE_LOCK=$_refresh_old_lock; export STEALTH_SUITE_PCC_DISABLE_LOCK; else unset STEALTH_SUITE_PCC_DISABLE_LOCK; fi
                if [ -n "$_refresh_old_watchdog" ]; then STEALTH_SUITE_PCC_DISABLE_WATCHDOG=$_refresh_old_watchdog; export STEALTH_SUITE_PCC_DISABLE_WATCHDOG; else unset STEALTH_SUITE_PCC_DISABLE_WATCHDOG; fi
                ss_pcc_unlock
                return 1
        }
        if ss_pcc_build; then
                _refresh_has_routes=1
        else
                _refresh_build_rc=$?
                if [ "$SS_PCC_NO_ACTIVE_ROUTES" = 1 ]; then
                        _refresh_has_routes=0
                else
                        if [ -n "$_refresh_old_lock" ]; then STEALTH_SUITE_PCC_DISABLE_LOCK=$_refresh_old_lock; export STEALTH_SUITE_PCC_DISABLE_LOCK; else unset STEALTH_SUITE_PCC_DISABLE_LOCK; fi
                        if [ -n "$_refresh_old_watchdog" ]; then STEALTH_SUITE_PCC_DISABLE_WATCHDOG=$_refresh_old_watchdog; export STEALTH_SUITE_PCC_DISABLE_WATCHDOG; else unset STEALTH_SUITE_PCC_DISABLE_WATCHDOG; fi
                        ss_pcc_unlock
                        return "$_refresh_build_rc"
                fi
        fi

        # The old dataplane is removed only through its checksum-verified owned
        # snapshot. Re-apply is auto-confirmed only for the unchanged profile.
        ss_pcc_disable || {
                if [ -n "$_refresh_old_lock" ]; then STEALTH_SUITE_PCC_DISABLE_LOCK=$_refresh_old_lock; export STEALTH_SUITE_PCC_DISABLE_LOCK; else unset STEALTH_SUITE_PCC_DISABLE_LOCK; fi
                if [ -n "$_refresh_old_watchdog" ]; then STEALTH_SUITE_PCC_DISABLE_WATCHDOG=$_refresh_old_watchdog; export STEALTH_SUITE_PCC_DISABLE_WATCHDOG; else unset STEALTH_SUITE_PCC_DISABLE_WATCHDOG; fi
                ss_pcc_unlock
                return 1
        }

        _refresh_rc=0
        if [ "$_refresh_has_routes" = 1 ]; then
                if ss_pcc_apply && ss_pcc_confirm; then
                        _refresh_rc=0
                        printf 'Confirmed PCC profile refreshed from current WAN routes.\n'
                else
                        _refresh_rc=1
                        if [ -r "$SS_PCC_PENDING" ]; then
                                ss_pcc_rollback_locked "" || _refresh_rc=2
                        fi
                        if [ "$_refresh_rc" = 1 ] && [ ! -r "$SS_PCC_PENDING" ] && [ ! -r "$SS_PCC_ACTIVE" ]; then
                                ss_pcc_waiting_write "$_refresh_token" "$_refresh_config" "$_refresh_at" || _refresh_rc=2
                        fi
                fi
        else
                ss_pcc_waiting_write "$_refresh_token" "$_refresh_config" "$_refresh_at" || _refresh_rc=2
                if [ "$_refresh_rc" != 2 ]; then
                        _refresh_rc=0
                        printf 'Confirmed PCC profile retained; waiting for an eligible IPv4/IPv6 WAN default route.\n'
                fi
        fi

        if [ -n "$_refresh_old_lock" ]; then STEALTH_SUITE_PCC_DISABLE_LOCK=$_refresh_old_lock; export STEALTH_SUITE_PCC_DISABLE_LOCK; else unset STEALTH_SUITE_PCC_DISABLE_LOCK; fi
        if [ -n "$_refresh_old_watchdog" ]; then STEALTH_SUITE_PCC_DISABLE_WATCHDOG=$_refresh_old_watchdog; export STEALTH_SUITE_PCC_DISABLE_WATCHDOG; else unset STEALTH_SUITE_PCC_DISABLE_WATCHDOG; fi
        ss_pcc_unlock
        return "$_refresh_rc"
}

# A periodic health cycle is opt-in. It only refreshes after the generated
# IPv4/IPv6 eligible-route sets differ from the last confirmed dataplane.
# A waiting profile is unchanged while both generated families remain empty.
ss_pcc_health_check() {
        ss_pcc_prepare && ss_pcc_lock || return 1
        case "$(ss_pcc_get pcc health_monitor_enabled 0)" in
                0) printf 'PCC periodic health monitor is disabled.\n'; ss_pcc_unlock; return 0 ;;
                1) ;;
                *) printf 'Invalid PCC periodic health monitor flag.\n' >&2; ss_pcc_unlock; return 1 ;;
        esac
        [ "$(ss_pcc_health_probe_mode)" != disabled ] || {
                printf 'PCC periodic health monitor is enabled but no family health targets are configured.\n'
                ss_pcc_unlock
                return 0
        }
        if [ -r "$SS_PCC_PENDING" ]; then
                printf 'PCC transaction is pending; health check deferred.\n'
                ss_pcc_unlock
                return 0
        fi
        [ -r "$SS_PCC_ACTIVE" ] || {
                printf 'No confirmed PCC profile; health monitor idle.\n'
                ss_pcc_unlock
                return 0
        }
        IFS='|' read -r _health_token _health_config _health_at < "$SS_PCC_ACTIVE"
        _health_current=$(ss_pcc_config_sum "$SS_PCC_TMP/health.export") || {
                ss_pcc_unlock
                return 1
        }
        [ "$_health_current" = "$_health_config" ] || {
                printf 'PCC configuration changed since confirmation; health refresh is paused until Apply/Confirm.\n' >&2
                ss_pcc_unlock
                return 0
        }
        ss_pcc_reservation || {
                ss_pcc_unlock
                return 1
        }
        if ss_pcc_build; then
                :
        else
                _health_build_rc=$?
                if [ "$SS_PCC_NO_ACTIVE_ROUTES" != 1 ]; then
                        ss_pcc_unlock
                        return "$_health_build_rc"
                fi
        fi
        _health_changed=0
        if [ -r "$SS_PCC_STATE/active.waiting" ]; then
                [ ! -s "$SS_PCC_TMP/routes.spec" ] && [ ! -s "$SS_PCC_TMP/routes6.spec" ] || _health_changed=1
        else
                for _health_family in routes routes6; do
                        [ -r "$SS_PCC_STATE/active.$_health_family" ] &&
                                cmp -s "$SS_PCC_TMP/$_health_family.spec" "$SS_PCC_STATE/active.$_health_family" ||
                                _health_changed=1
                done
        fi
        ss_pcc_unlock
        if [ "$_health_changed" = 1 ]; then
                printf 'PCC upstream health changed; reconciling IPv4/IPv6 eligible WAN routes.\n'
                ss_pcc_refresh
        else
                printf 'PCC upstream health unchanged; active dataplane left untouched.\n'
        fi
}

ss_pcc_disable() {
        ss_pcc_prepare && ss_pcc_lock || return 1
        [ ! -e "$SS_PCC_PENDING" ] || { ss_pcc_unlock; return 1; }
        [ -r "$SS_PCC_ACTIVE" ] || { printf 'No confirmed PCC dataplane is active.\n'; ss_pcc_unlock; return 0; }
        if [ -r "$SS_PCC_STATE/active.waiting" ]; then
                rm -f "$SS_PCC_ACTIVE" "$SS_PCC_STATE"/active.* || { ss_pcc_unlock; return 1; }
                printf 'Waiting PCC profile disabled.\n'
                ss_pcc_unlock
                return 0
        fi
        for _file in nft routes rules live.nft live.routes live.rules; do
                cp "$SS_PCC_STATE/active.$_file" "$SS_PCC_STATE/pending.$_file" || { ss_pcc_unlock; return 1; }
        done
        for _file in routes6 rules6 live.routes6 live.rules6; do
                if [ -r "$SS_PCC_STATE/active.$_file" ]; then
                        cp "$SS_PCC_STATE/active.$_file" "$SS_PCC_STATE/pending.$_file" || { ss_pcc_unlock; return 1; }
                else
                        : > "$SS_PCC_STATE/pending.$_file" || { ss_pcc_unlock; return 1; }
                fi
        done
        IFS='|' read -r _token _config _at < "$SS_PCC_ACTIVE"
        ss_pcc_pending_write "$_token" nft 90 "$_config" || { ss_pcc_unlock; return 1; }
        ss_pcc_rollback_locked "$_token" || { ss_pcc_unlock; return 1; }
        rm -f "$SS_PCC_ACTIVE" "$SS_PCC_STATE"/active.* || { ss_pcc_unlock; return 1; }
        printf 'Confirmed PCC dataplane disabled.\n'
        ss_pcc_unlock
}
ss_pcc_health_probe_mode() {
        for _section in $(ss_pcc_sections pcc_uplink); do
                [ "$(ss_pcc_get "$_section" enabled 0)" = 1 ] || continue
                if [ "$(ss_pcc_get "$_section" health_check_enabled 0)" = 1 ] ||
                        { [ "$(ss_pcc_get pcc ipv6_enabled 0)" = 1 ] &&
                          [ "$(ss_pcc_get "$_section" health_ipv6_enabled 0)" = 1 ]; }; then
                        printf 'event_driven_only\n'
                        return 0
                fi
        done
        printf 'disabled\n'
}
ss_pcc_ipv6_health_probe_mode() {
        for _section in $(ss_pcc_sections pcc_uplink); do
                [ "$(ss_pcc_get "$_section" enabled 0)" = 1 ] || continue
                if [ "$(ss_pcc_get pcc ipv6_enabled 0)" = 1 ] &&
                        [ "$(ss_pcc_get "$_section" health_ipv6_enabled 0)" = 1 ]; then
                        printf 'event_driven_only\n'
                        return 0
                fi
        done
        printf 'disabled\n'
}
ss_pcc_status() {
        printf 'pcc_profile_enabled=%s\n' "$(ss_pcc_get pcc enabled 0)"
        if [ -r "$SS_PCC_PENDING" ]; then
                IFS='|' read -r _token _phase _timeout _config < "$SS_PCC_PENDING"
                printf 'pcc_state=pending_confirmation\npcc_phase=%s\npcc_timeout=%s\n' "$_phase" "$_timeout"
        elif [ -r "$SS_PCC_ACTIVE" ]; then
                if [ -r "$SS_PCC_STATE/active.waiting" ]; then
                        printf 'pcc_state=confirmed_waiting_for_route\n'
                else
                        printf 'pcc_state=confirmed\n'
                fi
                _state=$(ss_pcc_table_state 2>/dev/null) || _state=foreign_or_unavailable
                printf 'pcc_live_table=%s\n' "$_state"
        else
                printf 'pcc_state=inactive\n'
                _state=$(ss_pcc_table_state 2>/dev/null) || _state=foreign_or_unavailable
                printf 'pcc_live_table=%s\n' "$_state"
        fi
        _family=IPv4
        [ "$(ss_pcc_get pcc ipv6_enabled 0)" = 1 ] && _family=IPv4+IPv6
        _monitor_flag=$(ss_pcc_get pcc health_monitor_enabled 0)
        _monitor_mode=disabled
        case "$_monitor_flag" in
                1) _monitor_mode=enabled
                   [ "$(ss_pcc_health_probe_mode)" != disabled ] || _monitor_mode=enabled_no_targets ;;
                0) ;;
                *) _monitor_mode=invalid ;;
        esac
        printf 'pcc_family=%s\npcc_weight_mode=%s\npcc_affinity=conntrack_mark\npcc_active_health_probes=%s\npcc_ipv6_active_health_probes=%s\npcc_periodic_health_monitor=%s\npcc_health_monitor_interval=%s\n' \
                "$_family" "$(ss_pcc_get pcc weight_mode manual)" "$(ss_pcc_health_probe_mode)" "$(ss_pcc_ipv6_health_probe_mode)" "$_monitor_mode" "$(ss_pcc_get pcc health_monitor_interval 60)"
}
ss_pcc_dispatch() {
        if [ "$#" -gt 0 ]; then _action=$1; shift; else _action=status; fi
        case "$_action" in
                status) ss_pcc_status ;;
                validate)
                        ss_pcc_prepare && ss_pcc_lock || return 1
                        ss_pcc_reservation && ss_pcc_build && ss_pcc_preflight &&
                                ss_pcc_render "$SS_PCC_TMP/validate.nft" && "$SS_PCC_NFT" -c -f "$SS_PCC_TMP/validate.nft"
                        _rc=$?; [ "$_rc" = 0 ] && printf 'PCC profile validated; no live routes/rules/table changed.\n'
                        ss_pcc_unlock; return "$_rc"
                        ;;
                render) ss_pcc_prepare && ss_pcc_reservation && ss_pcc_build && ss_pcc_render "$SS_PCC_TMP/render.nft" && cat "$SS_PCC_TMP/render.nft" ;;
                apply) ss_pcc_apply ;;
                confirm) ss_pcc_confirm ;;
                rollback) ss_pcc_rollback "$@" ;;
                disable) ss_pcc_disable ;;
                refresh) ss_pcc_refresh ;;
                health-check) ss_pcc_health_check ;;
                *) printf 'multiwan pcc requires status, validate, render, apply, confirm, rollback, disable or refresh, health-check.\n' >&2; return 2 ;;
        esac
}
