#!/bin/sh
# Typed, additive nftables policy engine. It owns only inet stealth_suite.

SS_NFT_BIN=${STEALTH_SUITE_NFT_BIN:-nft}
SS_UCI_BIN=${STEALTH_SUITE_UCI_BIN:-uci}
SS_UBUS_BIN=${STEALTH_SUITE_UBUS_BIN:-ubus}
SS_JSONFILTER_BIN=${STEALTH_SUITE_JSONFILTER_BIN:-jsonfilter}
SS_FW_STATE_DIR=${STEALTH_SUITE_FW_STATE_DIR:-/etc/stealth-suite/firewall}
SS_FW_TMP=${STEALTH_SUITE_FW_TMP:-/tmp/stealth-suite-firewall}
SS_FW_LOCK=${STEALTH_SUITE_FW_LOCK:-/var/lock/stealth-suite-firewall.lock}
SS_FW_PENDING=${STEALTH_SUITE_FW_PENDING:-$SS_FW_STATE_DIR/pending}
SS_FW_PENDING_CONFIG=${STEALTH_SUITE_FW_PENDING_CONFIG:-$SS_FW_STATE_DIR/pending.config}
SS_FW_TABLE_FAMILY=inet
SS_FW_TABLE_NAME=stealth_suite
SS_FW_OWNER_MARK='comment "stealth-suite-owned"'

ss_fw_get() {
        _section=$1 _option=$2 _default=${3:-}
        _value=$("$SS_UCI_BIN" -q get "stealth-suite.$_section.$_option" 2>/dev/null) || _value=
        [ -n "$_value" ] && { printf '%s\n' "$_value"; return 0; }
        printf '%s\n' "$_default"
}

ss_fw_set_enabled() {
        _enabled=$1
        case "$_enabled" in 0|1) ;; *) return 1 ;; esac
        "$SS_UCI_BIN" -q set "stealth-suite.firewall.enabled=$_enabled" || return 1
        "$SS_UCI_BIN" -q commit stealth-suite || return 1
}

ss_fw_sections() {
        _type=$1
        "$SS_UCI_BIN" -q show stealth-suite 2>/dev/null |
                sed -n "s/^stealth-suite\\.\\([A-Za-z0-9_][A-Za-z0-9_]*\\)=$_type$/\\1/p"
}

ss_fw_valid_id() {
        case "$1" in ''|[!A-Za-z_]*|*[!A-Za-z0-9_]*) return 1 ;; esac
        [ "${#1}" -le 31 ]
}

ss_fw_valid_ifname() {
        case "$1" in ''|*[!abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_.:-]*) return 1 ;; esac
        [ "${#1}" -le 15 ]
}

ss_fw_valid_ipv4_cidr() {
        awk -v value="$1" 'BEGIN {
                n = split(value, p, "/"); if (n > 2 || p[1] == "") exit 1
                o = split(p[1], a, "."); if (o != 4) exit 1
                for (i = 1; i <= 4; i++) {
                        if (a[i] !~ /^[0-9]+$/ || length(a[i]) > 3 || a[i] + 0 > 255) exit 1
                        if (length(a[i]) > 1 && substr(a[i], 1, 1) == "0") exit 1
                }
                if (n == 2 && (p[2] !~ /^[0-9]+$/ || p[2] + 0 > 32)) exit 1
        }'
}

# Strict IPv6 literal/prefix validation implemented in POSIX awk so the router
# does not need Python, Perl, or a network-side helper. Dotted IPv4-embedded
# forms are intentionally excluded from this first dual-stack rule profile.
ss_fw_valid_ipv6_cidr() {
        awk -v value="$1" '
                function count_groups(text, parts, i, n) {
                        if (text == "") return 0
                        n = split(text, parts, ":")
                        for (i = 1; i <= n; i++)
                                if (parts[i] == "" || length(parts[i]) > 4 || parts[i] !~ /^[[:xdigit:]]+$/)
                                        return -1
                        return n
                }
                BEGIN {
                        slash = index(value, "/")
                        if (slash) {
                                addr = substr(value, 1, slash - 1)
                                prefix = substr(value, slash + 1)
                                if (addr == "" || prefix == "" || index(prefix, "/") || prefix !~ /^[0-9]+$/) exit 1
                                if (length(prefix) > 1 && substr(prefix, 1, 1) == "0") exit 1
                                if (prefix + 0 > 128) exit 1
                        } else {
                                addr = value
                        }
                        if (addr == "" || addr ~ /[^:[:xdigit:]]/) exit 1
                        remainder = addr
                        compressed = gsub(/::/, "X", remainder)
                        if (compressed > 1) exit 1
                        if (compressed == 1) {
                                pos = index(addr, "::")
                                left = substr(addr, 1, pos - 1)
                                right = substr(addr, pos + 2)
                                if ((length(left) && substr(left, length(left), 1) == ":") ||
                                    (length(right) && substr(right, 1, 1) == ":")) exit 1
                                lg = count_groups(left)
                                rg = count_groups(right)
                                if (lg < 0 || rg < 0 || lg + rg >= 8) exit 1
                        } else {
                                if (substr(addr, 1, 1) == ":" || substr(addr, length(addr), 1) == ":") exit 1
                                groups = count_groups(addr)
                                if (groups != 8) exit 1
                        }
                }
        '
}

# Expand IPv6 into one stable lowercase eight-hextet representation.
# This lets duplicate policer detection treat compressed and zero-padded
# spellings of the same client address as the same target.
ss_fw_canonical_ipv6() {
        awk -v value="$1" '
                BEGIN {
                        address = tolower(value)
                        remainder = address
                        compressed = gsub(/::/, "X", remainder)
                        if (compressed > 1) exit 1
                        if (compressed == 1) {
                                pos = index(address, "::")
                                left = substr(address, 1, pos - 1)
                                right = substr(address, pos + 2)
                                nleft = (left == "" ? 0 : split(left, left_parts, ":"))
                                nright = (right == "" ? 0 : split(right, right_parts, ":"))
                                zeros = 8 - nleft - nright
                                if (zeros < 1) exit 1
                                count = 0
                                for (i = 1; i <= nleft; i++) parts[++count] = left_parts[i]
                                for (i = 1; i <= zeros; i++) parts[++count] = "0"
                                for (i = 1; i <= nright; i++) parts[++count] = right_parts[i]
                        } else {
                                if (split(address, parts, ":") != 8) exit 1
                        }
                        output = ""
                        for (i = 1; i <= 8; i++) {
                                if (length(parts[i]) < 1 || length(parts[i]) > 4 || parts[i] ~ /[^0-9a-f]/) exit 1
                                sub(/^0+/, "", parts[i])
                                if (parts[i] == "") parts[i] = "0"
                                output = output (i == 1 ? "" : ":") parts[i]
                        }
                        print output
                }
        '
}

ss_fw_valid_u8() {
        awk -v value="$1" 'BEGIN {
                if (value !~ /^(0|[1-9][0-9]*)$/ || length(value) > 3 || value + 0 > 255) exit 1
        }'
}

# TTL and Hop Limit must be positive; zero would make the packet expire.
ss_fw_valid_ttl_value() {
        awk -v value="$1" 'BEGIN {
                if (value !~ /^[1-9][0-9]*$/ || length(value) > 3 || value + 0 > 255) exit 1
        }'
}

# DSCP uses the six-bit differentiated services code point, not the ECN bits.
ss_fw_valid_dscp_value() {
        awk -v value="$1" 'BEGIN {
                if (value !~ /^(0|[1-9][0-9]*)$/ || length(value) > 2 || value + 0 > 63) exit 1
        }'
}

# Fixed TCP MSS is intentionally bounded to a conventional IPv4 minimum and
# the 16-bit TCP option width; administrators choose a path-appropriate value.
ss_fw_valid_mss_value() {
        awk -v value="$1" 'BEGIN {
                if (value !~ /^[1-9][0-9]*$/ || length(value) > 5 || value + 0 < 536 || value + 0 > 65535) exit 1
        }'
}

ss_fw_valid_rate_limit_rate() {
        awk -v value="$1" 'BEGIN {
                if (value !~ /^[1-9][0-9]*$/ || length(value) > 7 || value + 0 > 1000000) exit 1
        }'
}

ss_fw_valid_rate_limit_burst() {
        awk -v value="$1" 'BEGIN {
                if (value !~ /^[0-9]+$/ || length(value) > 5 || value + 0 < 4 || value + 0 > 65536) exit 1
        }'
}

# Only exact host selectors are accepted. Subnets would share one bucket
# across multiple clients and must instead be handled by a network shaper.
ss_fw_rate_limit_host() {
        _ssrl_host_family=$1
        _ssrl_host_address=$2
        case "$_ssrl_host_family" in
                ipv4)
                        case "$_ssrl_host_address" in
                                */32) _ssrl_host_address=${_ssrl_host_address%/32} ;;
                                */*) return 1 ;;
                        esac
                        ss_fw_valid_ipv4_cidr "$_ssrl_host_address" || return 1
                        [ "$_ssrl_host_address" != 0.0.0.0 ] && [ "$_ssrl_host_address" != 255.255.255.255 ] || return 1
                        ;;
                ipv6)
                        case "$_ssrl_host_address" in
                                */128) _ssrl_host_address=${_ssrl_host_address%/128} ;;
                                */*) return 1 ;;
                        esac
                        ss_fw_valid_ipv6_cidr "$_ssrl_host_address" || return 1
                        _ssrl_host_address=$(ss_fw_canonical_ipv6 "$_ssrl_host_address") || return 1
                        [ "$_ssrl_host_address" != 0:0:0:0:0:0:0:0 ] && [ "$_ssrl_host_address" != 0:0:0:0:0:0:0:1 ] || return 1
                        case "$_ssrl_host_address" in ff*) return 1 ;; esac
                        ;;
                *) return 1 ;;
        esac
        printf '%s\n' "$_ssrl_host_address"
}

ss_fw_valid_rule_order() {
        awk -v value="$1" 'BEGIN {
                if (value !~ /^(0|[1-9][0-9]*)$/ || length(value) > 5 || value + 0 > 65535) exit 1
        }'
}

# Return enabled rule section IDs sorted within one generated hook. The
# original UCI enumeration index is the explicit tie-breaker, so equal order
# values retain the administrator's section order on POSIX and BusyBox sort.
ss_fw_ordered_sections() {
        _order_type=$1
        _order_chain=$2
        _order_file="$SS_FW_TMP/order.$_order_type.$_order_chain.$$"
        _sorted_file="$_order_file.sorted"
        : > "$_order_file" || return 1
        _order_index=0
        if [ "$_order_type" = nat_postrouting ]; then
                # SNAT and masquerade are different UCI section types but
                # share one generated nftables postrouting NAT chain. Read
                # their headers together so explicit order and UCI tie order
                # apply across both families of rule.
                for _order_header in $("$SS_UCI_BIN" -q show stealth-suite 2>/dev/null | awk -F'[.=]' '
                        $1 == "stealth-suite" && ($3 == "nat_rule" || $3 == "masquerade_rule") { print $3 "|" $2 }
                '); do
                        _order_section_type=${_order_header%%|*}
                        _order_section=${_order_header#*|}
                        _order_index=$((_order_index + 1))
                        [ "$(ss_fw_get "$_order_section" enabled 0)" = 1 ] || continue
                        case "$_order_section_type" in
                                nat_rule)
                                        _order_action=$(ss_fw_get "$_order_section" action '')
                                        case "$_order_action" in
                                                snat) ;;
                                                dnat|redirect) continue ;;
                                                *) printf 'Unsupported NAT action in %s.\n' "$_order_section" >&2; rm -f "$_order_file" "$_sorted_file"; return 1 ;;
                                        esac
                                        ;;
                                masquerade_rule) ;;
                                *) printf 'Unsupported postrouting NAT section type: %s\n' "$_order_section_type" >&2; rm -f "$_order_file" "$_sorted_file"; return 1 ;;
                        esac
                        _order_value=$(ss_fw_get "$_order_section" order 1000)
                        ss_fw_valid_rule_order "$_order_value" || {
                                printf 'Invalid rule order in %s (expected an integer from 0 to 65535).\n' "$_order_section" >&2
                                rm -f "$_order_file" "$_sorted_file"
                                return 1
                        }
                        printf '%s|%s|%s:%s\n' "$_order_value" "$_order_index" "$_order_section_type" "$_order_section" >> "$_order_file" || {
                                rm -f "$_order_file" "$_sorted_file"
                                return 1
                        }
                done
        else
                for _order_section in $(ss_fw_sections "$_order_type"); do
                        _order_index=$((_order_index + 1))
                        [ "$(ss_fw_get "$_order_section" enabled 0)" = 1 ] || continue
                        case "$_order_type" in
                                raw_rule)
                                        _order_section_chain=$(ss_fw_get "$_order_section" chain '')
                                        case "$_order_section_chain" in prerouting|input|forward|output|postrouting) ;; *) printf 'Unsupported raw hook in rule %s.\n' "$_order_section" >&2; rm -f "$_order_file" "$_sorted_file"; return 1 ;; esac
                                        ;;
                                filter_rule)
                                        _order_section_chain=$(ss_fw_get "$_order_section" chain '')
                                        case "$_order_section_chain" in prerouting|input|forward|output|postrouting) ;; *) printf 'Unsupported filter hook in rule %s.\n' "$_order_section" >&2; rm -f "$_order_file" "$_sorted_file"; return 1 ;; esac
                                        ;;
                                ttl_rule|mangle_rule)
                                        _order_section_chain=$(ss_fw_get "$_order_section" chain '')
                                        case "$_order_section_chain" in prerouting|input|forward|output|postrouting) ;; *) printf 'Unsupported mangle hook in rule %s.\n' "$_order_section" >&2; rm -f "$_order_file" "$_sorted_file"; return 1 ;; esac
                                        ;;
                                nat_rule)
                                        _order_action=$(ss_fw_get "$_order_section" action '')
                                        case "$_order_action" in dnat|redirect) _order_section_chain=prerouting ;; snat) _order_section_chain=postrouting ;; *) printf 'Unsupported NAT action in %s.\n' "$_order_section" >&2; rm -f "$_order_file" "$_sorted_file"; return 1 ;; esac
                                        ;;
                                masquerade_rule) _order_section_chain=postrouting ;;
                                rate_limit_rule) _order_section_chain=forward ;;
                                *) printf 'Unsupported ordered rule type: %s\n' "$_order_type" >&2; rm -f "$_order_file" "$_sorted_file"; return 1 ;;
                        esac
                        [ "$_order_section_chain" = "$_order_chain" ] || continue
                        _order_value=$(ss_fw_get "$_order_section" order 1000)
                        ss_fw_valid_rule_order "$_order_value" || {
                                printf 'Invalid rule order in %s (expected an integer from 0 to 65535).\n' "$_order_section" >&2
                                rm -f "$_order_file" "$_sorted_file"
                                return 1
                        }
                        printf '%s|%s|%s\n' "$_order_value" "$_order_index" "$_order_section" >> "$_order_file" || {
                                rm -f "$_order_file" "$_sorted_file"
                                return 1
                        }
                done
        fi
        if [ -s "$_order_file" ]; then
                LC_ALL=C sort -t '|' -k1,1n -k2,2n "$_order_file" > "$_sorted_file" || {
                        rm -f "$_order_file" "$_sorted_file"
                        return 1
                }
                cut -d '|' -f3 "$_sorted_file" || {
                        rm -f "$_order_file" "$_sorted_file"
                        return 1
                }
        fi
        rm -f "$_order_file" "$_sorted_file"
}

ss_fw_valid_port() {
        awk -v value="$1" 'BEGIN {
                n = split(value, p, "-"); if (n > 2 || n < 1) exit 1
                for (i = 1; i <= n; i++) if (p[i] !~ /^[0-9]+$/ || p[i] + 0 < 1 || p[i] + 0 > 65535) exit 1
                if (n == 2 && p[1] + 0 > p[2] + 0) exit 1
        }'
}

ss_fw_valid_states() {
        _states=$1
        [ -n "$_states" ] || return 0
        case "$_states" in ,*|*,|*,,*) return 1 ;; esac
        case "$_states" in *[!a-z,]*) return 1 ;; esac
        _old_ifs=$IFS; IFS=,
        set -- $_states
        IFS=$_old_ifs
        [ "$#" -gt 0 ] || return 1
        for _state do
                case "$_state" in new|established|related|invalid|untracked) ;; *) return 1 ;; esac
        done
}

ss_fw_table_state() {
        _dump=${1:-$SS_FW_TMP/current.nft}
        if ! "$SS_NFT_BIN" list tables > "$SS_FW_TMP/tables.out" 2>/dev/null; then
                printf 'error\n'
                return 1
        fi
        if ! grep -Fx "table $SS_FW_TABLE_FAMILY $SS_FW_TABLE_NAME" "$SS_FW_TMP/tables.out" >/dev/null 2>&1; then
                printf 'absent\n'
                return 0
        fi
        if ! "$SS_NFT_BIN" list table "$SS_FW_TABLE_FAMILY" "$SS_FW_TABLE_NAME" > "$_dump" 2>/dev/null; then
                printf 'error\n'
                return 1
        fi
        if grep -F "$SS_FW_OWNER_MARK" "$_dump" >/dev/null 2>&1; then
                printf 'managed\n'
        else
                printf 'foreign\n'
        fi
}

ss_fw_prepare_dirs() {
        umask 077
        [ ! -L "$SS_FW_STATE_DIR" ] || { printf 'Refusing symlinked firewall state directory.\n' >&2; return 1; }
        [ ! -L "$SS_FW_TMP" ] || { printf 'Refusing symlinked firewall temporary directory.\n' >&2; return 1; }
        [ ! -L "$SS_FW_LOCK" ] || { printf 'Refusing symlinked firewall lock path.\n' >&2; return 1; }
        mkdir -p "$SS_FW_STATE_DIR" "$SS_FW_TMP" 2>/dev/null || return 1
        chmod 700 "$SS_FW_STATE_DIR" "$SS_FW_TMP" 2>/dev/null || return 1
}

ss_fw_lock() {
        [ ! -L "$SS_FW_LOCK" ] || { printf 'Refusing symlinked firewall lock.\n' >&2; return 1; }
        if ! mkdir "$SS_FW_LOCK" 2>/dev/null; then
                printf 'Firewall transaction is locked; inspect %s.\n' "$SS_FW_LOCK" >&2
                return 1
        fi
        printf '%s\n' "$$" > "$SS_FW_LOCK/pid"
        return 0
}

ss_fw_unlock() {
        rm -f "$SS_FW_LOCK/pid" 2>/dev/null || :
        rmdir "$SS_FW_LOCK" 2>/dev/null || :
}

ss_fw_require_managed_or_absent() {
        _state=$(ss_fw_table_state "$SS_FW_TMP/current.nft") || {
                printf 'Cannot inspect nftables tables.\n' >&2; return 1;
        }
        case "$_state" in
                absent|managed) SS_FW_CURRENT_STATE=$_state ;;
                foreign)
                        printf 'Refusing to replace foreign table %s %s; ownership marker is missing.\n' "$SS_FW_TABLE_FAMILY" "$SS_FW_TABLE_NAME" >&2
                        return 1 ;;
                *) printf 'Could not determine Stealth Suite table state.\n' >&2; return 1 ;;
        esac
}

ss_fw_list_family() {
        _wanted_list=$1
        _wanted_family=$(ss_fw_get "$_wanted_list" family ipv4)
        case "$_wanted_family" in ipv4|ipv6) printf '%s\n' "$_wanted_family" ;; *) return 1 ;; esac
}

ss_fw_find_list() {
        _wanted=$1
        _expected_family=${2:-}
        ss_fw_valid_id "$_wanted" || return 1
        for _list in $(ss_fw_sections address_list); do
                [ "$_list" = "$_wanted" ] || continue
                [ "$(ss_fw_get "$_list" enabled 1)" = 1 ] || return 1
                _list_family=$(ss_fw_list_family "$_list") || return 1
                [ -z "$_expected_family" ] || [ "$_list_family" = "$_expected_family" ] || return 1
                return 0
        done
        return 1
}

ss_fw_group_members() {
        _group=$1
        ss_fw_valid_id "$_group" || return 1
        "$SS_UCI_BIN" -q show stealth-suite 2>/dev/null |
                awk -v key="stealth-suite.$_group.member" '
                        {
                                separator = index($0, "=")
                                if (!separator || substr($0, 1, separator - 1) != key) next
                                value = substr($0, separator + 1)
                                sub(/^\047/, "", value)
                                sub(/\047$/, "", value)
                                if (length(value) < 1 || length(value) > 15 || value !~ /^[-A-Za-z0-9_.:]+$/) {
                                        invalid = 1
                                } else if (seen[value]++) {
                                        duplicate = 1
                                } else {
                                        print value
                                }
                        }
                        END { if (invalid || duplicate) exit 1 }
                '
}

# Logical netifd interface names are not nftables ifname values. Resolve the
# current layer-3 kernel device only during an explicit render/validate/apply.
# A down link contributes no member; it never falls back to an unrelated
# physical port or guesses a device name.
ss_fw_group_networks() {
        _group=$1
        ss_fw_valid_id "$_group" || return 1
        "$SS_UCI_BIN" -q show stealth-suite 2>/dev/null |
                awk -v key="stealth-suite.$_group.network" '
                        {
                                separator = index($0, "=")
                                if (!separator || substr($0, 1, separator - 1) != key) next
                                value = substr($0, separator + 1)
                                sub(/^\047/, "", value)
                                sub(/\047$/, "", value)
                                if (length(value) < 1 || length(value) > 64 || value !~ /^[A-Za-z0-9_-]+$/) {
                                        invalid = 1
                                } else if (seen[value]++) {
                                        duplicate = 1
                                } else {
                                        print value
                                }
                        }
                        END { if (invalid || duplicate) exit 1 }
                '
}

ss_fw_logical_l3_device() {
        _network=$1
        case "$_network" in ''|*[!A-Za-z0-9_-]*) return 1 ;; esac
        [ "${#_network}" -le 64 ] || return 1
        ss_has "$SS_UBUS_BIN" || { printf 'ubus is required to resolve logical network members.\n' >&2; return 1; }
        ss_has "$SS_JSONFILTER_BIN" || { printf 'jsonfilter is required to resolve logical network members.\n' >&2; return 1; }
        _status=$("$SS_UBUS_BIN" call "network.interface.$_network" status 2>/dev/null) || return 0
        # jsonfilter 2026.03.12 may fail on piped stdin; -s parses a captured string.
        _up=$("$SS_JSONFILTER_BIN" -s "$_status" -e '@.up' 2>/dev/null | sed -n '1p')
        case "$_up" in true|1) ;; *) return 0 ;; esac
        _device=$("$SS_JSONFILTER_BIN" -s "$_status" -e '@.l3_device' 2>/dev/null | sed -n '1p')
        [ -n "$_device" ] || return 0
        ss_fw_valid_ifname "$_device" || { printf 'Invalid l3_device returned for logical interface %s.\n' "$_network" >&2; return 1; }
        printf '%s\n' "$_device"
}
ss_fw_resolved_group_members() {
        _group=$1
        _static=$(ss_fw_group_members "$_group") || return 1
        _networks=$(ss_fw_group_networks "$_group") || return 1
        _all=' '
        _resolved=
        for _device in $_static; do
                case "$_all" in *" $_device "*) continue ;; esac
                _all="$_all$_device "
                if [ -n "$_resolved" ]; then _resolved="$_resolved
$_device"; else _resolved=$_device; fi
        done
        for _network in $_networks; do
                _device=$(ss_fw_logical_l3_device "$_network") || return 1
                [ -n "$_device" ] || continue
                case "$_all" in *" $_device "*) continue ;; esac
                _all="$_all$_device "
                if [ -n "$_resolved" ]; then _resolved="$_resolved
$_device"; else _resolved=$_device; fi
        done
        printf '%s\n' "$_resolved"
}

ss_fw_find_interface_group() {
        _wanted_group=$1
        ss_fw_valid_id "$_wanted_group" || return 1
        for _candidate_group in $(ss_fw_sections interface_group); do
                [ "$_candidate_group" = "$_wanted_group" ] || continue
                [ "$(ss_fw_get "$_candidate_group" enabled 0)" = 1 ] || return 1
                _candidate_members=$(ss_fw_group_members "$_candidate_group") || return 1
                _candidate_networks=$(ss_fw_group_networks "$_candidate_group") || return 1
                [ -n "$_candidate_members" ] || [ -n "$_candidate_networks" ] || return 1
                return 0
        done
        return 1
}

ss_fw_valid_mac() {
        awk -v value="$1" 'BEGIN {
                n = split(value, octets, ":")
                if (n != 6) exit 1
                for (i = 1; i <= 6; i++)
                        if (length(octets[i]) != 2 || octets[i] !~ /^[[:xdigit:]][[:xdigit:]]$/)
                                exit 1
        }'
}

ss_fw_mac_group_members() {
        _group=$1
        ss_fw_valid_id "$_group" || return 1
        "$SS_UCI_BIN" -q show stealth-suite 2>/dev/null |
                awk -v key="stealth-suite.$_group.member" '
                        {
                                separator = index($0, "=")
                                if (!separator || substr($0, 1, separator - 1) != key) next
                                value = substr($0, separator + 1)
                                sub(/^\047/, "", value)
                                sub(/\047$/, "", value)
                                value = tolower(value)
                                n = split(value, octets, ":")
                                if (n != 6) {
                                        invalid = 1
                                } else {
                                        for (i = 1; i <= 6; i++)
                                                if (length(octets[i]) != 2 || octets[i] !~ /^[[:xdigit:]][[:xdigit:]]$/)
                                                        invalid = 1
                                }
                                if (invalid) next
                                if (seen[value]++) duplicate = 1
                                else print value
                        }
                        END { if (invalid || duplicate) exit 1 }
                '
}

ss_fw_find_mac_group() {
        _wanted_group=$1
        ss_fw_valid_id "$_wanted_group" || return 1
        for _candidate_group in $(ss_fw_sections mac_group); do
                [ "$_candidate_group" = "$_wanted_group" ] || continue
                [ "$(ss_fw_get "$_candidate_group" enabled 0)" = 1 ] || return 1
                _candidate_members=$(ss_fw_mac_group_members "$_candidate_group") || return 1
                [ -n "$_candidate_members" ] || return 1
                return 0
        done
        return 1
}

ss_fw_render_mac_groups() {
        for _group in $(ss_fw_sections mac_group); do
                [ "$(ss_fw_get "$_group" enabled 0)" = 1 ] || continue
                ss_fw_valid_id "$_group" || { printf 'Invalid MAC group identifier: %s\n' "$_group" >&2; return 1; }
                for _list in $(ss_fw_sections address_list); do
                        [ "$_list" != "mac_$_group" ] || { printf 'MAC group %s collides with address-list set name ss_mac_%s.\n' "$_group" "$_group" >&2; return 1; }
                done
                _members=$(ss_fw_mac_group_members "$_group") || { printf 'Invalid or duplicate MAC address in group %s.\n' "$_group" >&2; return 1; }
                [ -n "$_members" ] || { printf 'Enabled MAC group %s has no members.\n' "$_group" >&2; return 1; }
                _elements=
                for _member in $_members; do
                        ss_fw_valid_mac "$_member" || { printf 'Invalid MAC address in group %s.\n' "$_group" >&2; return 1; }
                        if [ -n "$_elements" ]; then _elements="$_elements, $_member"; else _elements=$_member; fi
                done
                printf ' set ss_mac_%s { type ether_addr; elements = { %s }; }\n' "$_group" "$_elements"
        done
}


ss_fw_render_interface_groups() {
        for _group in $(ss_fw_sections interface_group); do
                [ "$(ss_fw_get "$_group" enabled 0)" = 1 ] || continue
                ss_fw_valid_id "$_group" || { printf 'Invalid interface-group identifier: %s\n' "$_group" >&2; return 1; }
                for _list in $(ss_fw_sections address_list); do
                        [ "$_list" != "if_$_group" ] || { printf 'Interface group %s collides with address-list set name ss_if_%s.\n' "$_group" "$_group" >&2; return 1; }
                done
                _static_members=$(ss_fw_group_members "$_group") || { printf 'Invalid or duplicate member in interface group %s.\n' "$_group" >&2; return 1; }
                _logical_members=$(ss_fw_group_networks "$_group") || { printf 'Invalid or duplicate logical network in interface group %s.\n' "$_group" >&2; return 1; }
                [ -n "$_static_members" ] || [ -n "$_logical_members" ] || { printf 'Enabled interface group %s has no members.\n' "$_group" >&2; return 1; }
                _members=$(ss_fw_resolved_group_members "$_group") || { printf 'Could not resolve interface group %s.\n' "$_group" >&2; return 1; }
                _elements=
                _seen=' '
                for _member in $_members; do
                        ss_fw_valid_ifname "$_member" || { printf 'Invalid member interface in group %s.\n' "$_group" >&2; return 1; }
                        case "$_seen" in *" $_member "*) continue ;; esac
                        _seen="$_seen$_member "
                        if [ -n "$_elements" ]; then _elements="$_elements, \"$_member\""; else _elements="\"$_member\""; fi
                done
                if [ -n "$_elements" ]; then
                        printf ' set ss_if_%s { type ifname; elements = { %s }; }\n' "$_group" "$_elements"
                else
                        printf ' set ss_if_%s { type ifname; }\n' "$_group"
                fi
        done
}

ss_fw_render_sets() {
        for _list in $(ss_fw_sections address_list); do
                [ "$(ss_fw_get "$_list" enabled 1)" = 1 ] || continue
                ss_fw_valid_id "$_list" || { printf 'Invalid address-list identifier: %s\n' "$_list" >&2; return 1; }
                _family=$(ss_fw_list_family "$_list") || { printf 'Address list %s has an unsupported family.\n' "$_list" >&2; return 1; }
                case "$_family" in
                        ipv4) _set_type=ipv4_addr ;;
                        ipv6) _set_type=ipv6_addr ;;
                esac
                printf ' set ss_%s { type %s; flags interval;' "$_list" "$_set_type"
                _entries=
                for _entry in $(ss_fw_sections address_entry); do
                        [ "$(ss_fw_get "$_entry" enabled 1)" = 1 ] || continue
                        [ "$(ss_fw_get "$_entry" list '')" = "$_list" ] || continue
                        _addr=$(ss_fw_get "$_entry" address '')
                        case "$_family" in
                                ipv4) ss_fw_valid_ipv4_cidr "$_addr" || { printf '\nInvalid IPv4 address in %s: %s\n' "$_entry" "$_addr" >&2; return 1; } ;;
                                ipv6) ss_fw_valid_ipv6_cidr "$_addr" || { printf '\nInvalid IPv6 address/prefix in %s: %s\n' "$_entry" "$_addr" >&2; return 1; } ;;
                        esac
                        if [ -n "$_entries" ]; then _entries="$_entries, $_addr"; else _entries=$_addr; fi
                done
                [ -z "$_entries" ] || printf ' elements = { %s };' "$_entries"
                printf ' }\n'
        done
        ss_fw_render_interface_groups || return 1
        ss_fw_render_mac_groups || return 1
}

ss_fw_validate_address_entries() {
        for _entry in $(ss_fw_sections address_entry); do
                [ "$(ss_fw_get "$_entry" enabled 1)" = 1 ] || continue
                _list=$(ss_fw_get "$_entry" list '')
                ss_fw_find_list "$_list" || {
                        printf 'Enabled address entry %s references a missing or disabled list.\n' "$_entry" >&2
                        return 1
                }
                _entry_family=$(ss_fw_list_family "$_list") || return 1
                _addr=$(ss_fw_get "$_entry" address '')
                case "$_entry_family" in
                        ipv4) ss_fw_valid_ipv4_cidr "$_addr" || { printf 'Invalid IPv4 address in %s: %s\n' "$_entry" "$_addr" >&2; return 1; } ;;
                        ipv6) ss_fw_valid_ipv6_cidr "$_addr" || { printf 'Invalid IPv6 address/prefix in %s: %s\n' "$_entry" "$_addr" >&2; return 1; } ;;
                esac
        done
}

ss_fw_rule_match() {
        _section=$1
        SS_FW_MATCH=
        _family=$(ss_fw_get "$_section" family ipv4)
        case "$_family" in
                ipv4) SS_FW_MATCH='meta nfproto ipv4' ;;
                ipv6) SS_FW_MATCH='meta nfproto ipv6' ;;
                *) printf 'Unsupported address family in rule %s.\n' "$_section" >&2; return 1 ;;
        esac
        _iif=$(ss_fw_get "$_section" iifname '')
        _oif=$(ss_fw_get "$_section" oifname '')
        _iif_group=$(ss_fw_get "$_section" iif_group '')
        _oif_group=$(ss_fw_get "$_section" oif_group '')
        if [ -n "$_iif" ] && [ -n "$_iif_group" ]; then printf 'Rule %s selects both an input device and an input interface group.\n' "$_section" >&2; return 1; fi
        if [ -n "$_oif" ] && [ -n "$_oif_group" ]; then printf 'Rule %s selects both an output device and an output interface group.\n' "$_section" >&2; return 1; fi
        if [ -n "$_iif" ]; then ss_fw_valid_ifname "$_iif" || { printf 'Invalid input interface in %s.\n' "$_section" >&2; return 1; }; SS_FW_MATCH="$SS_FW_MATCH iifname \"$_iif\""; fi
        if [ -n "$_oif" ]; then ss_fw_valid_ifname "$_oif" || { printf 'Invalid output interface in %s.\n' "$_section" >&2; return 1; }; SS_FW_MATCH="$SS_FW_MATCH oifname \"$_oif\""; fi
        if [ -n "$_iif_group" ]; then ss_fw_find_interface_group "$_iif_group" || { printf 'Unknown, disabled or invalid input interface group in %s.\n' "$_section" >&2; return 1; }; SS_FW_MATCH="$SS_FW_MATCH iifname @ss_if_$_iif_group"; fi
        if [ -n "$_oif_group" ]; then ss_fw_find_interface_group "$_oif_group" || { printf 'Unknown, disabled or invalid output interface group in %s.\n' "$_section" >&2; return 1; }; SS_FW_MATCH="$SS_FW_MATCH oifname @ss_if_$_oif_group"; fi
        _src=$(ss_fw_get "$_section" src_addr '')
        _dst=$(ss_fw_get "$_section" dst_addr '')
        _src_list=$(ss_fw_get "$_section" src_list '')
        _dst_list=$(ss_fw_get "$_section" dst_list '')
        case "$_family" in
                ipv4)
                        _addr_expr=ip
                        if [ -n "$_src" ]; then ss_fw_valid_ipv4_cidr "$_src" || { printf 'Invalid source IPv4 address in %s.\n' "$_section" >&2; return 1; }; SS_FW_MATCH="$SS_FW_MATCH ip saddr $_src"; fi
                        if [ -n "$_dst" ]; then ss_fw_valid_ipv4_cidr "$_dst" || { printf 'Invalid destination IPv4 address in %s.\n' "$_section" >&2; return 1; }; SS_FW_MATCH="$SS_FW_MATCH ip daddr $_dst"; fi
                        ;;
                ipv6)
                        _addr_expr=ip6
                        if [ -n "$_src" ]; then ss_fw_valid_ipv6_cidr "$_src" || { printf 'Invalid source IPv6 address/prefix in %s.\n' "$_section" >&2; return 1; }; SS_FW_MATCH="$SS_FW_MATCH ip6 saddr $_src"; fi
                        if [ -n "$_dst" ]; then ss_fw_valid_ipv6_cidr "$_dst" || { printf 'Invalid destination IPv6 address/prefix in %s.\n' "$_section" >&2; return 1; }; SS_FW_MATCH="$SS_FW_MATCH ip6 daddr $_dst"; fi
                        ;;
        esac
        if [ -n "$_src_list" ]; then ss_fw_find_list "$_src_list" "$_family" || { printf 'Unknown, disabled or wrong-family source list in %s.\n' "$_section" >&2; return 1; }; SS_FW_MATCH="$SS_FW_MATCH $_addr_expr saddr @ss_${_src_list}"; fi
        if [ -n "$_dst_list" ]; then ss_fw_find_list "$_dst_list" "$_family" || { printf 'Unknown, disabled or wrong-family destination list in %s.\n' "$_section" >&2; return 1; }; SS_FW_MATCH="$SS_FW_MATCH $_addr_expr daddr @ss_${_dst_list}"; fi
        _proto=$(ss_fw_get "$_section" protocol all)
        case "$_proto" in
                all) ;;
                tcp|udp) SS_FW_MATCH="$SS_FW_MATCH meta l4proto $_proto" ;;
                tcp_udp) SS_FW_MATCH="$SS_FW_MATCH meta l4proto { tcp, udp }" ;;
                icmp)
                        [ "$_family" = ipv4 ] || { printf 'ICMP is IPv4-only; use ICMPv6 for IPv6 rule %s.\n' "$_section" >&2; return 1; }
                        SS_FW_MATCH="$SS_FW_MATCH meta l4proto icmp"
                        _icmp_header=icmp
                        ;;
                icmpv6)
                        [ "$_family" = ipv6 ] || { printf 'ICMPv6 requires an IPv6 rule family in %s.\n' "$_section" >&2; return 1; }
                        SS_FW_MATCH="$SS_FW_MATCH meta l4proto ipv6-icmp"
                        _icmp_header=icmpv6
                        ;;
                *) printf 'Invalid or unsupported protocol in %s.\n' "$_section" >&2; return 1 ;;
        esac
        _icmp_type=$(ss_fw_get "$_section" icmp_type '')
        _icmp_code=$(ss_fw_get "$_section" icmp_code '')
        if [ -n "$_icmp_type" ] || [ -n "$_icmp_code" ]; then
                case "$_proto" in icmp|icmpv6) ;; *) printf 'ICMP type/code selectors require ICMP or ICMPv6 in %s.\n' "$_section" >&2; return 1 ;; esac
                if [ -n "$_icmp_type" ]; then ss_fw_valid_u8 "$_icmp_type" || { printf 'Invalid ICMP type (expected 0-255) in %s.\n' "$_section" >&2; return 1; }; SS_FW_MATCH="$SS_FW_MATCH $_icmp_header type $_icmp_type"; fi
                if [ -n "$_icmp_code" ]; then ss_fw_valid_u8 "$_icmp_code" || { printf 'Invalid ICMP code (expected 0-255) in %s.\n' "$_section" >&2; return 1; }; SS_FW_MATCH="$SS_FW_MATCH $_icmp_header code $_icmp_code"; fi
        fi
        _sport=$(ss_fw_get "$_section" sport '')
        _dport=$(ss_fw_get "$_section" dport '')
        if [ -n "$_sport" ] || [ -n "$_dport" ]; then
                case "$_proto" in tcp|udp|tcp_udp) ;; *) printf 'Ports require TCP, UDP or TCP+UDP in %s.\n' "$_section" >&2; return 1 ;; esac
        fi
        if [ -n "$_sport" ]; then
                ss_fw_valid_port "$_sport" || { printf 'Invalid source port in %s.\n' "$_section" >&2; return 1; }
                if [ "$_proto" = tcp_udp ]; then
                        SS_FW_MATCH="$SS_FW_MATCH th sport $_sport"
                else
                        SS_FW_MATCH="$SS_FW_MATCH $_proto sport $_sport"
                fi
        fi
        if [ -n "$_dport" ]; then
                ss_fw_valid_port "$_dport" || { printf 'Invalid destination port in %s.\n' "$_section" >&2; return 1; }
                case "$_proto" in
                        tcp|udp) SS_FW_MATCH="$SS_FW_MATCH $_proto dport $_dport" ;;
                        tcp_udp) SS_FW_MATCH="$SS_FW_MATCH th dport $_dport" ;;
                esac
        fi
        _states=$(ss_fw_get "$_section" ct_state '')
        if [ -n "$_states" ]; then
                ss_fw_valid_states "$_states" || { printf 'Invalid connection-state selector in %s.\n' "$_section" >&2; return 1; }
                _state_expr=$(printf '%s' "$_states" | sed 's/,/, /g')
                SS_FW_MATCH="$SS_FW_MATCH ct state { $_state_expr }"
        fi
        [ -n "$SS_FW_MATCH" ] || SS_FW_MATCH="meta nfproto $_family"
}


ss_fw_valid_single_port() {
        case "$1" in ''|*[!0-9]*) return 1 ;; esac
        [ "$1" -ge 1 ] 2>/dev/null && [ "$1" -le 65535 ] 2>/dev/null
}

ss_fw_render_nat_rules_for_chain() {
        _wanted_chain=$1
        if [ -n "${2:-}" ]; then _ordered_rules=$2; else _ordered_rules=$(ss_fw_ordered_sections nat_rule "$_wanted_chain") || return 1; fi
        for _rule in $_ordered_rules; do
                [ "$(ss_fw_get "$_rule" enabled 0)" = 1 ] || continue
                ss_fw_valid_id "$_rule" || { printf 'Invalid NAT-rule identifier: %s\n' "$_rule" >&2; return 1; }
                _action=$(ss_fw_get "$_rule" action '')
                _family=$(ss_fw_get "$_rule" family ipv4)
                case "$_family" in ipv4) _nat_addr=ip ;; ipv6) _nat_addr=ip6 ;; *) printf 'Unsupported NAT address family in %s.\n' "$_rule" >&2; return 1 ;; esac
                case "$_action" in
                        dnat|redirect) _chain=prerouting ;;
                        snat) _chain=postrouting ;;
                        *) printf 'Unsupported NAT action in %s.\n' "$_rule" >&2; return 1 ;;
                esac
                [ "$_chain" = "$_wanted_chain" ] || continue
                ss_fw_rule_match "$_rule" || return 1
                _iif=$(ss_fw_get "$_rule" iifname '')
                _oif=$(ss_fw_get "$_rule" oifname '')
                _iif_group=$(ss_fw_get "$_rule" iif_group '')
                _oif_group=$(ss_fw_get "$_rule" oif_group '')
                _proto=$(ss_fw_get "$_rule" protocol all)
                _to_addr=$(ss_fw_get "$_rule" to_addr '')
                _to_port=$(ss_fw_get "$_rule" to_port '')
                case "$_action" in
                        dnat)
                                { [ -n "$_iif" ] || [ -n "$_iif_group" ]; } && [ -z "$_oif" ] && [ -z "$_oif_group" ] || { printf 'DNAT rule %s requires an input device/group and must not select an output device/group.\n' "$_rule" >&2; return 1; }
                                case "$_family" in
                                        ipv4) case "$_to_addr" in */*) printf 'DNAT target must be one IPv4 address, not a prefix, in %s.\n' "$_rule" >&2; return 1 ;; esac
                                              ss_fw_valid_ipv4_cidr "$_to_addr" || { printf 'Invalid DNAT target IPv4 address in %s.\n' "$_rule" >&2; return 1; } ;;
                                        ipv6) case "$_to_addr" in */*) printf 'DNAT target must be one IPv6 address, not a prefix, in %s.\n' "$_rule" >&2; return 1 ;; esac
                                              ss_fw_valid_ipv6_cidr "$_to_addr" || { printf 'Invalid DNAT target IPv6 address in %s.\n' "$_rule" >&2; return 1; } ;;
                                esac
                                if [ -n "$_to_port" ]; then
                                        case "$_proto" in tcp|udp|tcp_udp) ;; *) printf 'DNAT target ports require TCP, UDP or TCP+UDP in %s.\n' "$_rule" >&2; return 1 ;; esac
                                        ss_fw_valid_single_port "$_to_port" || { printf 'Invalid DNAT target port in %s.\n' "$_rule" >&2; return 1; }
                                        if [ "$_family" = ipv6 ]; then _target="[$_to_addr]:$_to_port"; else _target="$_to_addr:$_to_port"; fi
                                else
                                        _target=$_to_addr
                                fi
                                printf '  %s counter dnat %s to %s\n' "$SS_FW_MATCH" "$_nat_addr" "$_target"
                                ;;
                        snat)
                                { [ -n "$_oif" ] || [ -n "$_oif_group" ]; } || { printf 'SNAT rule %s requires an output device or group.\n' "$_rule" >&2; return 1; }
                                case "$_family" in
                                        ipv4) case "$_to_addr" in */*) printf 'SNAT target must be one IPv4 address, not a prefix, in %s.\n' "$_rule" >&2; return 1 ;; esac
                                              ss_fw_valid_ipv4_cidr "$_to_addr" || { printf 'Invalid SNAT target IPv4 address in %s.\n' "$_rule" >&2; return 1; } ;;
                                        ipv6) case "$_to_addr" in */*) printf 'SNAT target must be one IPv6 address, not a prefix, in %s.\n' "$_rule" >&2; return 1 ;; esac
                                              ss_fw_valid_ipv6_cidr "$_to_addr" || { printf 'Invalid SNAT target IPv6 address in %s.\n' "$_rule" >&2; return 1; } ;;
                                esac
                                if [ -n "$_to_port" ]; then
                                        case "$_proto" in tcp|udp|tcp_udp) ;; *) printf 'SNAT target ports require TCP, UDP or TCP+UDP in %s.\n' "$_rule" >&2; return 1 ;; esac
                                        ss_fw_valid_single_port "$_to_port" || { printf 'Invalid SNAT target port in %s.\n' "$_rule" >&2; return 1; }
                                        if [ "$_family" = ipv6 ]; then _target="[$_to_addr]:$_to_port"; else _target="$_to_addr:$_to_port"; fi
                                else
                                        _target=$_to_addr
                                fi
                                printf '  %s counter snat %s to %s\n' "$SS_FW_MATCH" "$_nat_addr" "$_target"
                                ;;
                        redirect)
                                { [ -n "$_iif" ] || [ -n "$_iif_group" ]; } && [ -z "$_oif" ] && [ -z "$_oif_group" ] || { printf 'Redirect rule %s requires an input device/group and must not select an output device/group.\n' "$_rule" >&2; return 1; }
                                [ -z "$_to_addr" ] || { printf 'Redirect rule %s must not specify a target address.\n' "$_rule" >&2; return 1; }
                                case "$_proto" in tcp|udp|tcp_udp) ;; *) printf 'Redirect rule %s requires TCP, UDP or TCP+UDP.\n' "$_rule" >&2; return 1 ;; esac
                                if [ -n "$_to_port" ]; then
                                        ss_fw_valid_single_port "$_to_port" || { printf 'Invalid redirect target port in %s.\n' "$_rule" >&2; return 1; }
                                        printf '  %s counter redirect to :%s\n' "$SS_FW_MATCH" "$_to_port"
                                else
                                        printf '  %s counter redirect\n' "$SS_FW_MATCH"
                                fi
                                ;;
                esac
        done
}

ss_fw_render_masquerade() {
        if [ -n "${1:-}" ]; then _ordered_rules=$1; else _ordered_rules=$(ss_fw_ordered_sections masquerade_rule postrouting) || return 1; fi
        for _rule in $_ordered_rules; do
                [ "$(ss_fw_get "$_rule" enabled 0)" = 1 ] || continue
                ss_fw_valid_id "$_rule" || { printf 'Invalid masquerade-rule identifier: %s\n' "$_rule" >&2; return 1; }
                _oif=$(ss_fw_get "$_rule" oifname '')
                _oif_group=$(ss_fw_get "$_rule" oif_group '')
                _iif=$(ss_fw_get "$_rule" iifname '')
                _iif_group=$(ss_fw_get "$_rule" iif_group '')
                [ -n "$_oif" ] || [ -n "$_oif_group" ] || { printf 'Missing output interface/group in masquerade rule %s.\n' "$_rule" >&2; return 1; }
                [ -z "$_oif" ] || [ -z "$_oif_group" ] || { printf 'Masquerade rule %s selects both an output device and output group.\n' "$_rule" >&2; return 1; }
                [ -z "$_iif" ] || [ -z "$_iif_group" ] || { printf 'Masquerade rule %s selects both an input device and input group.\n' "$_rule" >&2; return 1; }
                _family=$(ss_fw_get "$_rule" family ipv4)
                case "$_family" in
                        ipv4) _nfproto=ipv4; _addr_proto=ip ;;
                        ipv6) _nfproto=ipv6; _addr_proto=ip6 ;;
                        *) printf 'Unsupported masquerade address family in %s.\n' "$_rule" >&2; return 1 ;;
                esac
                if [ -n "$_oif" ]; then ss_fw_valid_ifname "$_oif" || { printf 'Invalid output interface in masquerade rule %s.\n' "$_rule" >&2; return 1; }; _match="meta nfproto $_nfproto oifname \"$_oif\""; else ss_fw_find_interface_group "$_oif_group" || { printf 'Invalid output group in masquerade rule %s.\n' "$_rule" >&2; return 1; }; _match="meta nfproto $_nfproto oifname @ss_if_$_oif_group"; fi
                if [ -n "$_iif" ]; then ss_fw_valid_ifname "$_iif" || { printf 'Invalid input interface in masquerade rule %s.\n' "$_rule" >&2; return 1; }; _match="iifname \"$_iif\" $_match"; elif [ -n "$_iif_group" ]; then ss_fw_find_interface_group "$_iif_group" || { printf 'Invalid input group in masquerade rule %s.\n' "$_rule" >&2; return 1; }; _match="iifname @ss_if_$_iif_group $_match"; fi
                _src=$(ss_fw_get "$_rule" src_addr '')
                _src_list=$(ss_fw_get "$_rule" src_list '')
                if [ -n "$_src" ]; then
                        case "$_family" in
                                ipv4) ss_fw_valid_ipv4_cidr "$_src" || { printf 'Invalid source IPv4 address in masquerade rule %s.\n' "$_rule" >&2; return 1; } ;;
                                ipv6) ss_fw_valid_ipv6_cidr "$_src" || { printf 'Invalid source IPv6 address in masquerade rule %s.\n' "$_rule" >&2; return 1; } ;;
                        esac
                        _match="$_addr_proto saddr $_src $_match"
                fi
                if [ -n "$_src_list" ]; then ss_fw_find_list "$_src_list" "$_family" || { printf 'Unknown, disabled or wrong-family source list in masquerade rule %s.\n' "$_rule" >&2; return 1; }; _match="$_addr_proto saddr @ss_${_src_list} $_match"; fi
                printf '  %s counter masquerade\n' "$_match"
        done
}

ss_fw_render_nat_postrouting() {
        _ordered_entries=$(ss_fw_ordered_sections nat_postrouting postrouting) || return 1
        for _entry in $_ordered_entries; do
                _entry_type=${_entry%%:*}
                _entry_section=${_entry#*:}
                case "$_entry_type" in
                        nat_rule) ss_fw_render_nat_rules_for_chain postrouting "$_entry_section" || return 1 ;;
                        masquerade_rule) ss_fw_render_masquerade "$_entry_section" || return 1 ;;
                        *) printf 'Invalid ordered postrouting NAT entry: %s\n' "$_entry" >&2; return 1 ;;
                esac
        done
}

# Optional WAN-local-input guard. This is deliberately additive: it writes
# only to the suite-owned inet table and never rewrites fw4 zone UCI. A group
# must identify the actual WAN Linux devices, and groups across active guards
# may not overlap. User-defined input accept rules are rendered before this
# final guard so explicit service exceptions can be made in the same table.
ss_fw_validate_wan_input_policies() {
        _seen_file="$SS_FW_TMP/wan-input-members.$$"
        : > "$_seen_file" || return 1
        for _policy in $(ss_fw_sections wan_input_policy); do
                [ "$(ss_fw_get "$_policy" enabled 0)" = 1 ] || continue
                ss_fw_valid_id "$_policy" || { printf 'Invalid WAN input policy identifier: %s\n' "$_policy" >&2; rm -f "$_seen_file"; return 1; }
                _group=$(ss_fw_get "$_policy" iif_group '')
                [ -n "$_group" ] && ss_fw_find_interface_group "$_group" || {
                        printf 'WAN input policy %s needs an enabled, non-empty interface group.\n' "$_policy" >&2
                        rm -f "$_seen_file"
                        return 1
                }
                _members=$(ss_fw_resolved_group_members "$_group") || { printf 'Invalid or unresolved interface group %s in WAN input policy %s.\n' "$_group" "$_policy" >&2; rm -f "$_seen_file"; return 1; }
                for _member in $_members; do
                        if grep -F -x -- "$_member" "$_seen_file" >/dev/null 2>&1; then
                                printf 'WAN input policies overlap on interface %s; use one policy per WAN device.\n' "$_member" >&2
                                rm -f "$_seen_file"
                                return 1
                        fi
                        printf '%s\n' "$_member" >> "$_seen_file" || { rm -f "$_seen_file"; return 1; }
                done
                for _flag in allow_dhcp4 allow_dhcp6 allow_ping4 allow_ping6 log; do
                        _value=$(ss_fw_get "$_policy" "$_flag" "$(case "$_flag" in allow_dhcp4|allow_dhcp6) printf 1 ;; *) printf 0 ;; esac)")
                        case "$_value" in 0|1) ;; *) printf 'Invalid %s flag in WAN input policy %s.\n' "$_flag" "$_policy" >&2; rm -f "$_seen_file"; return 1 ;; esac
                done
                _action=$(ss_fw_get "$_policy" action drop)
                case "$_action" in drop|reject) ;; *) printf 'WAN input policy %s action must be drop or reject.\n' "$_policy" >&2; rm -f "$_seen_file"; return 1 ;; esac
                if [ "$(ss_fw_get "$_policy" log 0)" = 1 ]; then
                        _rate=$(ss_fw_get "$_policy" log_rate 5)
                        _burst=$(ss_fw_get "$_policy" log_burst 10)
                        case "$_rate" in ''|*[!0-9]*) rm -f "$_seen_file"; return 1 ;; esac
                        case "$_burst" in ''|*[!0-9]*) rm -f "$_seen_file"; return 1 ;; esac
                        [ "$_rate" -ge 1 ] && [ "$_rate" -le 1000 ] && [ "$_burst" -ge 1 ] && [ "$_burst" -le 1000 ] || {
                                printf 'Invalid log rate/burst in WAN input policy %s.\n' "$_policy" >&2
                                rm -f "$_seen_file"
                                return 1
                        }
                fi
        done
        rm -f "$_seen_file"
}

# Narrow router-local service exception for captive-portal listeners. This
# emits only input-chain accepts for an explicitly selected client interface
# group and transport port; it does not alter fw4, forwarding or OpenNDS.
ss_fw_validate_portal_input_exceptions() {
        for _exception in $(ss_fw_sections portal_input_exception); do
                [ "$(ss_fw_get "$_exception" enabled 0)" = 1 ] || continue
                ss_fw_valid_id "$_exception" || {
                        printf 'Invalid captive-portal exception identifier: %s\n' "$_exception" >&2
                        return 1
                }
                _group=$(ss_fw_get "$_exception" iif_group '')
                [ -n "$_group" ] && ss_fw_find_interface_group "$_group" || {
                        printf 'Captive-portal exception %s requires an enabled, non-empty interface group.\n' "$_exception" >&2
                        return 1
                }
                _family=$(ss_fw_get "$_exception" family any)
                case "$_family" in any|ipv4|ipv6) ;; *)
                        printf 'Invalid address family in captive-portal exception %s.\n' "$_exception" >&2
                        return 1 ;;
                esac
                _protocol=$(ss_fw_get "$_exception" protocol tcp)
                case "$_protocol" in tcp|udp|tcp_udp) ;; *)
                        printf 'Captive-portal exception %s requires TCP, UDP or TCP+UDP.\n' "$_exception" >&2
                        return 1 ;;
                esac
                _port=$(ss_fw_get "$_exception" dport '')
                ss_fw_valid_port "$_port" || {
                        printf 'Captive-portal exception %s requires a valid destination port or range.\n' "$_exception" >&2
                        return 1
                }
        done
}

ss_fw_render_portal_input_exceptions() {
        ss_fw_validate_portal_input_exceptions || return 1
        for _exception in $(ss_fw_sections portal_input_exception); do
                [ "$(ss_fw_get "$_exception" enabled 0)" = 1 ] || continue
                _group=$(ss_fw_get "$_exception" iif_group '')
                _family=$(ss_fw_get "$_exception" family any)
                _protocol=$(ss_fw_get "$_exception" protocol tcp)
                _port=$(ss_fw_get "$_exception" dport '')
                _match="iifname @ss_if_$_group"
                case "$_family" in
                        ipv4) _match="meta nfproto ipv4 $_match" ;;
                        ipv6) _match="meta nfproto ipv6 $_match" ;;
                esac
                case "$_protocol" in
                        tcp) _match="$_match meta l4proto tcp tcp dport $_port" ;;
                        udp) _match="$_match meta l4proto udp udp dport $_port" ;;
                        tcp_udp) _match="$_match meta l4proto { tcp, udp } th dport $_port" ;;
                esac
                printf '  %s counter accept\n' "$_match"
        done
}

ss_fw_render_wan_input_policies() {
        ss_fw_validate_wan_input_policies || return 1
        for _policy in $(ss_fw_sections wan_input_policy); do
                [ "$(ss_fw_get "$_policy" enabled 0)" = 1 ] || continue
                _group=$(ss_fw_get "$_policy" iif_group '')
                _prefix="iifname @ss_if_$_group"
                # Stateful replies, essential ICMP errors, IPv6 NDP/router
                # discovery and MLD control messages are always preserved.
                printf '  %s ct state established,related counter accept\n' "$_prefix"
                if [ "$(ss_fw_get "$_policy" allow_dhcp4 1)" = 1 ]; then
                        printf '  %s meta nfproto ipv4 udp sport 67 udp dport 68 counter accept\n' "$_prefix"
                fi
                if [ "$(ss_fw_get "$_policy" allow_dhcp6 1)" = 1 ]; then
                        printf '  %s meta nfproto ipv6 udp sport 547 udp dport 546 counter accept\n' "$_prefix"
                fi
                printf '  %s meta nfproto ipv4 icmp type { 3, 11, 12 } counter accept\n' "$_prefix"
                printf '  %s meta nfproto ipv6 icmpv6 type { 1, 2, 3, 4, 130, 131, 132, 133, 134, 135, 136, 143 } counter accept\n' "$_prefix"
                if [ "$(ss_fw_get "$_policy" allow_ping4 0)" = 1 ]; then
                        printf '  %s meta nfproto ipv4 icmp type 8 counter accept\n' "$_prefix"
                fi
                if [ "$(ss_fw_get "$_policy" allow_ping6 0)" = 1 ]; then
                        printf '  %s meta nfproto ipv6 icmpv6 type 128 counter accept\n' "$_prefix"
                fi
                if [ "$(ss_fw_get "$_policy" log 0)" = 1 ]; then
                        _rate=$(ss_fw_get "$_policy" log_rate 5)
                        _burst=$(ss_fw_get "$_policy" log_burst 10)
                        printf '  %s limit rate %s/second burst %s packets log prefix "StealthSuite WAN input: " level info\n' "$_prefix" "$_rate" "$_burst"
                fi
                _action=$(ss_fw_get "$_policy" action drop)
                printf '  %s counter %s\n' "$_prefix" "$_action"
        done
}

# Forward-path guard rules are ineffective for already offloaded sessions.
# Refuse to claim enforcement while fw4 flow offload is configured or an
# active inet flowtable exists; the Suite does not alter external fw4 settings.
ss_fw_validate_no_flow_offload() {
        # Read the owning firewall config first. An option genuinely absent
        # from a readable defaults section uses OpenWrt's default (off); a
        # missing/unreadable config or a failed read of a listed option is unknown.
        _ssvfo_config=$("$SS_UCI_BIN" -q show firewall 2>/dev/null) || {
                printf 'Could not read firewall UCI configuration; refusing to claim forward-path guard enforcement.\n' >&2
                return 1
        }
        if ! printf '%s\n' "$_ssvfo_config" | grep -F 'firewall.@defaults[0]=defaults' >/dev/null; then
                printf 'Cannot find firewall defaults section; refusing to claim forward-path guard enforcement.\n' >&2
                return 1
        fi
        for _ssvfo_option in 'firewall.@defaults[0].flow_offloading' 'firewall.@defaults[0].flow_offloading_hw'; do
                _ssvfo_value=$("$SS_UCI_BIN" -q get "$_ssvfo_option" 2>/dev/null)
                _ssvfo_status=$?
                if [ "$_ssvfo_status" -ne 0 ]; then
                        if printf '%s\n' "$_ssvfo_config" | grep -F "$_ssvfo_option=" >/dev/null; then
                                printf 'Cannot retrieve configured %s; refusing to claim forward-path guard enforcement.\n' "$_ssvfo_option" >&2
                                return 1
                        fi
                        _ssvfo_value=0
                fi
                case "$_ssvfo_value" in
                        0) ;;
                        1)
                                printf 'Forward-path guard cannot be enforced while %s is enabled; disable software and hardware flow offloading in the owning firewall configuration, reload fw4, and retry.\n' "$_ssvfo_option" >&2
                                return 1
                                ;;
                        *)
                                printf 'Cannot determine %s; refusing to claim forward-path guard enforcement.\n' "$_ssvfo_option" >&2
                                return 1
                                ;;
                esac
        done
        _ssvfo_flowtables=$("$SS_NFT_BIN" list flowtables 2>/dev/null) || {
                printf 'Could not inspect active nftables flowtables; refusing to claim forward-path guard enforcement.\n' >&2
                return 1
        }
        if printf '%s\n' "$_ssvfo_flowtables" | awk '$1 == "flowtable" { found=1 } END { exit !found }'; then
                printf 'Forward-path guard cannot be certified while an active nftables flowtable exists; disable flow offloading in its owning firewall manager, reload it, and retry.\n' >&2
                return 1
        fi
        return 0
}

# Optional client-side encrypted-DNS standard-port guard. This is a
# port/protocol filter for routed traffic only, not DNS payload inspection.
# It owns no resources outside the suite's inet table and is disabled by default.
ss_fw_validate_encrypted_dns_guard() {
        _enabled=$(ss_fw_get firewall encrypted_dns_enabled 0)
        case "$_enabled" in 0) return 0 ;; 1) ;; *) printf 'DNS port guard enabled flag must be 0 or 1.\n' >&2; return 1 ;; esac
        _dot=$(ss_fw_get firewall encrypted_dns_block_dot 0)
        _doq=$(ss_fw_get firewall encrypted_dns_block_doq 0)
        _ss_dns_tcp53=$(ss_fw_get firewall encrypted_dns_block_tcp53 0)
        _ss_dns_udp53=$(ss_fw_get firewall encrypted_dns_block_udp53 0)
        case "$_dot" in 0|1) ;; *) printf 'Encrypted-DNS TCP/853 flag must be 0 or 1.\n' >&2; return 1 ;; esac
        case "$_doq" in 0|1) ;; *) printf 'Encrypted-DNS UDP/853 flag must be 0 or 1.\n' >&2; return 1 ;; esac
        case "$_ss_dns_tcp53" in 0|1) ;; *) printf 'Standard-DNS TCP/53 flag must be 0 or 1.\n' >&2; return 1 ;; esac
        case "$_ss_dns_udp53" in 0|1) ;; *) printf 'Standard-DNS UDP/53 flag must be 0 or 1.\n' >&2; return 1 ;; esac
        _ss_dns_quic=$(ss_fw_get firewall encrypted_dns_block_quic 0)
        case "$_ss_dns_quic" in 0|1) ;; *) printf 'QUIC UDP/443 flag must be 0 or 1.\n' >&2; return 1 ;; esac
        [ "$_dot" = 1 ] || [ "$_doq" = 1 ] || [ "$_ss_dns_tcp53" = 1 ] || [ "$_ss_dns_udp53" = 1 ] || [ "$_ss_dns_quic" = 1 ] || {
                printf 'DNS port guard must enable at least one of TCP/53, UDP/53, TCP/853, UDP/853 or QUIC UDP/443.\n' >&2
                return 1
        }
        _group=$(ss_fw_get firewall encrypted_dns_group '')
        [ -n "$_group" ] && ss_fw_find_interface_group "$_group" || {
                printf 'DNS port guard requires an enabled, non-empty client interface group.\n' >&2
                return 1
        }
        _members=$(ss_fw_resolved_group_members "$_group") || {
                printf 'Could not resolve DNS client interface group %s.\n' "$_group" >&2
                return 1
        }
        [ -n "$_members" ] || {
                printf 'DNS client interface group %s currently has no resolved devices.\n' "$_group" >&2
                return 1
        }
        _action=$(ss_fw_get firewall encrypted_dns_action reject)
        case "$_action" in drop|reject) ;; *) printf 'DNS port guard action must be drop or reject.\n' >&2; return 1 ;; esac
        ss_fw_validate_no_flow_offload
}
ss_fw_render_encrypted_dns_guard() {
        ss_fw_validate_encrypted_dns_guard || return 1
        [ "$(ss_fw_get firewall encrypted_dns_enabled 0)" = 1 ] || return 0
        _group=$(ss_fw_get firewall encrypted_dns_group '')
        _prefix="iifname @ss_if_$_group"
        _action=$(ss_fw_get firewall encrypted_dns_action reject)
        if [ "$(ss_fw_get firewall encrypted_dns_block_tcp53 0)" = 1 ]; then
                printf '  %s tcp dport 53 counter %s\n' "$_prefix" "$_action"
        fi
        if [ "$(ss_fw_get firewall encrypted_dns_block_udp53 0)" = 1 ]; then
                printf '  %s udp dport 53 counter %s\n' "$_prefix" "$_action"
        fi
        if [ "$(ss_fw_get firewall encrypted_dns_block_quic 0)" = 1 ]; then
                printf '  %s udp dport 443 counter %s\n' "$_prefix" "$_action"
        fi
        if [ "$(ss_fw_get firewall encrypted_dns_block_dot 0)" = 1 ]; then
                printf '  %s tcp dport 853 counter %s\n' "$_prefix" "$_action"
        fi
        if [ "$(ss_fw_get firewall encrypted_dns_block_doq 0)" = 1 ]; then
                printf '  %s udp dport 853 counter %s\n' "$_prefix" "$_action"
        fi
}
# Optional routed client -> router-owned tunnel/overlay egress block.
# It does not block router-originated tunnel control traffic, VPN apps running
# on the client itself, HTTPS proxies over physical WAN, or bridged traffic.
ss_fw_validate_vpn_tunnel_egress_guard() {
        _ssvpg_enabled=$(ss_fw_get firewall vpn_tunnel_egress_enabled 0)
        case "$_ssvpg_enabled" in
                0) return 0 ;;
                1) ;;
                *) printf 'Tunnel egress guard enabled flag must be 0 or 1.\n' >&2; return 1 ;;
        esac
        _ssvpg_client_group=$(ss_fw_get firewall vpn_tunnel_egress_client_group '')
        _ssvpg_tunnel_group=$(ss_fw_get firewall vpn_tunnel_egress_tunnel_group '')
        [ -n "$_ssvpg_client_group" ] && [ -n "$_ssvpg_tunnel_group" ] || {
                printf 'Tunnel egress guard requires both a client ingress group and a tunnel egress group.\n' >&2
                return 1
        }
        [ "$_ssvpg_client_group" != "$_ssvpg_tunnel_group" ] || {
                printf 'Tunnel egress guard client and tunnel groups must be different.\n' >&2
                return 1
        }
        ss_fw_find_interface_group "$_ssvpg_client_group" || {
                printf 'Tunnel egress guard requires an enabled, non-empty client interface group.\n' >&2
                return 1
        }
        _ssvpg_client_members=$(ss_fw_resolved_group_members "$_ssvpg_client_group") || {
                printf 'Could not resolve client interface group %s for tunnel egress guard.\n' "$_ssvpg_client_group" >&2
                return 1
        }
        [ -n "$_ssvpg_client_members" ] || {
                printf 'Client interface group %s has no currently resolved devices.\n' "$_ssvpg_client_group" >&2
                return 1
        }
        ss_fw_find_interface_group "$_ssvpg_tunnel_group" || {
                printf 'Tunnel egress guard requires an enabled, non-empty tunnel interface group.\n' >&2
                return 1
        }
        _ssvpg_tunnel_members=$(ss_fw_resolved_group_members "$_ssvpg_tunnel_group") || {
                printf 'Could not resolve tunnel interface group %s.\n' "$_ssvpg_tunnel_group" >&2
                return 1
        }
        [ -n "$_ssvpg_tunnel_members" ] || {
                printf 'Tunnel interface group %s has no currently resolved devices.\n' "$_ssvpg_tunnel_group" >&2
                return 1
        }
        _ssvpg_client_padded=" $(printf '%s\n' "$_ssvpg_client_members" | tr '\n' ' ') "
        for _ssvpg_device in $_ssvpg_tunnel_members; do
                case "$_ssvpg_client_padded" in
                        *" $_ssvpg_device "*)
                                printf 'Tunnel egress guard groups overlap at interface %s; use disjoint ingress and egress groups.\n' "$_ssvpg_device" >&2
                                return 1
                                ;;
                esac
        done
        _ssvpg_action=$(ss_fw_get firewall vpn_tunnel_egress_action drop)
        case "$_ssvpg_action" in drop|reject) ;; *)
                printf 'Tunnel egress guard action must be drop or reject.\n' >&2
                return 1 ;;
        esac
        ss_fw_validate_no_flow_offload
}

ss_fw_render_vpn_tunnel_egress_guard() {
        ss_fw_validate_vpn_tunnel_egress_guard || return 1
        [ "$(ss_fw_get firewall vpn_tunnel_egress_enabled 0)" = 1 ] || return 0
        _ssvpg_client_group=$(ss_fw_get firewall vpn_tunnel_egress_client_group '')
        _ssvpg_tunnel_group=$(ss_fw_get firewall vpn_tunnel_egress_tunnel_group '')
        _ssvpg_action=$(ss_fw_get firewall vpn_tunnel_egress_action drop)
        printf '  iifname @ss_if_%s oifname @ss_if_%s counter %s\n' \
                "$_ssvpg_client_group" "$_ssvpg_tunnel_group" "$_ssvpg_action"
}

# Optional client -> physical-WAN egress block. A complete WAN group is
# required for a tunnel-only client kill switch; router-originated tunnel
# encapsulation remains in the output path and is not matched here.
ss_fw_validate_vpn_wan_egress_guard() {
        _ssvwe_enabled=$(ss_fw_get firewall vpn_wan_egress_enabled 0)
        case "$_ssvwe_enabled" in
                0) return 0 ;;
                1) ;;
                *) printf 'Physical-WAN egress guard enabled flag must be 0 or 1.\n' >&2; return 1 ;;
        esac
        _ssvwe_client_group=$(ss_fw_get firewall vpn_wan_egress_client_group '')
        _ssvwe_wan_group=$(ss_fw_get firewall vpn_wan_egress_wan_group '')
        [ -n "$_ssvwe_client_group" ] && [ -n "$_ssvwe_wan_group" ] || {
                printf 'Physical-WAN egress guard requires both a client ingress group and a physical-WAN egress group.\n' >&2
                return 1
        }
        [ "$_ssvwe_client_group" != "$_ssvwe_wan_group" ] || {
                printf 'Physical-WAN egress guard client and WAN groups must be different.\n' >&2
                return 1
        }
        ss_fw_find_interface_group "$_ssvwe_client_group" || {
                printf 'Physical-WAN egress guard requires an enabled, non-empty client interface group.\n' >&2
                return 1
        }
        _ssvwe_client_members=$(ss_fw_resolved_group_members "$_ssvwe_client_group") || {
                printf 'Could not resolve client interface group %s for physical-WAN egress guard.\n' "$_ssvwe_client_group" >&2
                return 1
        }
        [ -n "$_ssvwe_client_members" ] || {
                printf 'Client interface group %s has no currently resolved devices.\n' "$_ssvwe_client_group" >&2
                return 1
        }
        ss_fw_find_interface_group "$_ssvwe_wan_group" || {
                printf 'Physical-WAN egress guard requires an enabled, non-empty WAN interface group.\n' >&2
                return 1
        }
        _ssvwe_wan_members=$(ss_fw_resolved_group_members "$_ssvwe_wan_group") || {
                printf 'Could not resolve physical-WAN interface group %s.\n' "$_ssvwe_wan_group" >&2
                return 1
        }
        [ -n "$_ssvwe_wan_members" ] || {
                printf 'Physical-WAN interface group %s has no currently resolved devices.\n' "$_ssvwe_wan_group" >&2
                return 1
        }
        # Do not silently cancel every client path by combining this WAN
        # kill switch with the separate rule that blocks the same clients'
        # router-owned tunnel egress.
        if [ "$(ss_fw_get firewall vpn_tunnel_egress_enabled 0)" = 1 ]; then
                _ssvwe_tunnel_client_group=$(ss_fw_get firewall vpn_tunnel_egress_client_group '')
                [ -n "$_ssvwe_tunnel_client_group" ] || {
                        printf 'Physical-WAN egress guard cannot coexist with a tunnel-egress block whose client group is missing.\n' >&2
                        return 1
                }
                _ssvwe_tunnel_client_members=$(ss_fw_resolved_group_members "$_ssvwe_tunnel_client_group") || {
                        printf 'Could not resolve tunnel-egress client group %s while validating physical-WAN egress.\n' "$_ssvwe_tunnel_client_group" >&2
                        return 1
                }
                _ssvwe_tunnel_client_padded=" $(printf '%s\n' "$_ssvwe_tunnel_client_members" | tr '\n' ' ') "
                for _ssvwe_device in $_ssvwe_client_members; do
                        case "$_ssvwe_tunnel_client_padded" in
                                *" $_ssvwe_device "*)
                                        printf 'Physical-WAN and tunnel-egress guards both block client interface %s; disable one guard or use disjoint client groups.\n' "$_ssvwe_device" >&2
                                        return 1
                                        ;;
                        esac
                done
                _ssvwe_tunnel_group=$(ss_fw_get firewall vpn_tunnel_egress_tunnel_group '')
                [ -n "$_ssvwe_tunnel_group" ] && ss_fw_find_interface_group "$_ssvwe_tunnel_group" || {
                        printf 'Physical-WAN egress guard requires the enabled tunnel egress group to be valid when the tunnel-egress guard is enabled.\n' >&2
                        return 1
                }
                _ssvwe_tunnel_members=$(ss_fw_resolved_group_members "$_ssvwe_tunnel_group") || {
                        printf 'Could not resolve tunnel egress group %s while validating physical-WAN egress.\n' "$_ssvwe_tunnel_group" >&2
                        return 1
                }
                [ -n "$_ssvwe_tunnel_members" ] || {
                        printf 'Tunnel egress group %s has no currently resolved devices.\n' "$_ssvwe_tunnel_group" >&2
                        return 1
                }
                _ssvwe_tunnel_padded=" $(printf '%s\n' "$_ssvwe_tunnel_members" | tr '\n' ' ') "
                for _ssvwe_device in $_ssvwe_wan_members; do
                        case "$_ssvwe_tunnel_padded" in
                                *" $_ssvwe_device "*)
                                        printf 'Physical-WAN egress group overlaps the router-owned tunnel egress group at interface %s; keep physical uplinks and tunnel devices in separate groups.\n' "$_ssvwe_device" >&2
                                        return 1
                                        ;;
                        esac
                done
        fi

        _ssvwe_client_padded=" $(printf '%s\n' "$_ssvwe_client_members" | tr '\n' ' ') "
        for _ssvwe_device in $_ssvwe_wan_members; do
                case "$_ssvwe_client_padded" in
                        *" $_ssvwe_device "*)
                                printf 'Physical-WAN egress guard groups overlap at interface %s; use disjoint ingress and egress groups.\n' "$_ssvwe_device" >&2
                                return 1
                                ;;
                esac
        done
        _ssvwe_action=$(ss_fw_get firewall vpn_wan_egress_action drop)
        case "$_ssvwe_action" in drop|reject) ;; *)
                printf 'Physical-WAN egress guard action must be drop or reject.\n' >&2
                return 1 ;;
        esac
        ss_fw_validate_no_flow_offload
}

ss_fw_render_vpn_wan_egress_guard() {
        ss_fw_validate_vpn_wan_egress_guard || return 1
        [ "$(ss_fw_get firewall vpn_wan_egress_enabled 0)" = 1 ] || return 0
        _ssvwe_client_group=$(ss_fw_get firewall vpn_wan_egress_client_group '')
        _ssvwe_wan_group=$(ss_fw_get firewall vpn_wan_egress_wan_group '')
        _ssvwe_action=$(ss_fw_get firewall vpn_wan_egress_action drop)
        printf '  iifname @ss_if_%s oifname @ss_if_%s counter %s\n' \
                "$_ssvwe_client_group" "$_ssvwe_wan_group" "$_ssvwe_action"
}


# Routed per-host byte policers. Each enabled section matches one exact host
# and owns one independent nftables token bucket. This is packet-drop policing,
# not tc shaping, and it does not see same-bridge traffic.
ss_fw_rate_limit_fields() {
        _ssrl_rule=$1
        ss_fw_valid_id "$_ssrl_rule" || {
                printf 'Invalid routed host policer identifier: %s\n' "$_ssrl_rule" >&2
                return 1
        }
        _ssrl_family=$(ss_fw_get "$_ssrl_rule" family ipv4)
        case "$_ssrl_family" in ipv4|ipv6) ;; *)
                printf 'Invalid address family in routed host policer %s.\n' "$_ssrl_rule" >&2
                return 1 ;;
        esac
        _ssrl_direction=$(ss_fw_get "$_ssrl_rule" direction upload)
        case "$_ssrl_direction" in upload|download) ;; *)
                printf 'Routed host policer %s direction must be upload or download.\n' "$_ssrl_rule" >&2
                return 1 ;;
        esac
        _ssrl_group=$(ss_fw_get "$_ssrl_rule" interface_group '')
        [ -n "$_ssrl_group" ] && ss_fw_find_interface_group "$_ssrl_group" || {
                printf 'Routed host policer %s requires an enabled, non-empty interface group.\n' "$_ssrl_rule" >&2
                return 1
        }
        _ssrl_members=$(ss_fw_resolved_group_members "$_ssrl_group") || {
                printf 'Could not resolve interface group %s in routed host policer %s.\n' "$_ssrl_group" "$_ssrl_rule" >&2
                return 1
        }
        [ -n "$_ssrl_members" ] || {
                printf 'Interface group %s has no currently resolved devices for routed host policer %s.\n' "$_ssrl_group" "$_ssrl_rule" >&2
                return 1
        }
        _ssrl_raw_address=$(ss_fw_get "$_ssrl_rule" address '')
        _ssrl_address=$(ss_fw_rate_limit_host "$_ssrl_family" "$_ssrl_raw_address") || {
                printf 'Routed host policer %s requires one exact, valid %s host address (/32 or /128 at most).\n' "$_ssrl_rule" "$_ssrl_family" >&2
                return 1
        }
        _ssrl_mac=$(ss_fw_get "$_ssrl_rule" client_mac '')
        _ssrl_mac_group=$(ss_fw_get "$_ssrl_rule" client_mac_group '')
        _ssrl_mac_match=
        if [ -n "$_ssrl_mac" ] || [ -n "$_ssrl_mac_group" ]; then
                [ "$_ssrl_direction" = upload ] || {
                        printf 'Client MAC selectors are available only for upload policers; download has no reliable client Ethernet destination at the inet forward hook.\n' >&2
                        return 1
                }
                [ -z "$_ssrl_mac" ] || [ -z "$_ssrl_mac_group" ] || {
                        printf 'Routed host policer %s cannot select both a client MAC and a MAC group.\n' "$_ssrl_rule" >&2
                        return 1
                }
                if [ -n "$_ssrl_mac" ]; then
                        ss_fw_valid_mac "$_ssrl_mac" || {
                                printf 'Invalid client MAC in routed host policer %s.\n' "$_ssrl_rule" >&2
                                return 1
                        }
                        _ssrl_mac=$(printf '%s' "$_ssrl_mac" | tr 'A-F' 'a-f')
                        _ssrl_mac_match="ether saddr $_ssrl_mac"
                fi
                if [ -n "$_ssrl_mac_group" ]; then
                        ss_fw_find_mac_group "$_ssrl_mac_group" || {
                                printf 'Routed host policer %s requires an enabled, non-empty MAC group.\n' "$_ssrl_rule" >&2
                                return 1
                        }
                        _ssrl_mac_members=$(ss_fw_mac_group_members "$_ssrl_mac_group") || return 1
                        [ -n "$_ssrl_mac_members" ] || return 1
                        _ssrl_mac_match="ether saddr @ss_mac_$_ssrl_mac_group"
                fi
        fi
        _ssrl_rate_kbit=$(ss_fw_get "$_ssrl_rule" rate_kbit 10000)
        ss_fw_valid_rate_limit_rate "$_ssrl_rate_kbit" || {
                printf 'Invalid rate in routed host policer %s (expected 1-1000000 kbit/s).\n' "$_ssrl_rule" >&2
                return 1
        }
        _ssrl_burst_kbyte=$(ss_fw_get "$_ssrl_rule" burst_kbyte 256)
        ss_fw_valid_rate_limit_burst "$_ssrl_burst_kbyte" || {
                printf 'Invalid burst in routed host policer %s (expected 4-65536 kbytes).\n' "$_ssrl_rule" >&2
                return 1
        }
}

ss_fw_validate_rate_limit_rules() {
        _ssrl_seen=$(mktemp "$SS_FW_TMP/rate-limit-targets.XXXXXX") || {
                printf 'Could not create routed host policer validation scratch file.\n' >&2
                return 1
        }
        for _ssrl_rule in $(ss_fw_sections rate_limit_rule); do
                _ssrl_enabled=$(ss_fw_get "$_ssrl_rule" enabled 0)
                case "$_ssrl_enabled" in 0|1) ;; *)
                        printf 'Invalid enabled flag in routed host policer %s (expected 0 or 1).\n' "$_ssrl_rule" >&2
                        rm -f "$_ssrl_seen"
                        return 1 ;;
                esac
                [ "$_ssrl_enabled" = 1 ] || continue
                ss_fw_rate_limit_fields "$_ssrl_rule" || { rm -f "$_ssrl_seen"; return 1; }
                _ssrl_key="$_ssrl_family|$_ssrl_direction|$_ssrl_address"
                if grep -F -x -- "$_ssrl_key" "$_ssrl_seen" >/dev/null 2>&1; then
                        printf 'More than one routed host policer targets %s %s in the same direction; combine interfaces into one group.\n' "$_ssrl_family" "$_ssrl_address" >&2
                        rm -f "$_ssrl_seen"
                        return 1
                fi
                printf '%s\n' "$_ssrl_key" >> "$_ssrl_seen" || { rm -f "$_ssrl_seen"; return 1; }
        done
        rm -f "$_ssrl_seen"
}

ss_fw_render_rate_limit_rules() {
        ss_fw_validate_rate_limit_rules || return 1
        _ssrl_ordered=$(ss_fw_ordered_sections rate_limit_rule forward) || return 1
        for _ssrl_rule in $_ssrl_ordered; do
                ss_fw_rate_limit_fields "$_ssrl_rule" || return 1
                _ssrl_rate_bytes=$((_ssrl_rate_kbit * 125))
                _ssrl_burst_bytes=$((_ssrl_burst_kbyte * 1000))
                if [ "$_ssrl_direction" = upload ]; then
                        _ssrl_interface_match="iifname @ss_if_$_ssrl_group"
                        _ssrl_address_match=saddr
                else
                        _ssrl_interface_match="oifname @ss_if_$_ssrl_group"
                        _ssrl_address_match=daddr
                fi
                [ -z "$_ssrl_mac_match" ] || _ssrl_interface_match="$_ssrl_interface_match $_ssrl_mac_match"
                case "$_ssrl_family" in ipv4) _ssrl_l3=ip ;; ipv6) _ssrl_l3=ip6 ;; esac
                printf '  meta nfproto %s %s %s %s %s limit rate over %s bytes/second burst %s bytes counter drop comment "stealth-suite-rate-%s"\n' \
                        "$_ssrl_family" "$_ssrl_interface_match" "$_ssrl_l3" "$_ssrl_address_match" \
                        "$_ssrl_address" "$_ssrl_rate_bytes" "$_ssrl_burst_bytes" "$_ssrl_rule"
        done
}

ss_fw_render_file() {
        _output=$1
        ss_fw_prepare_dirs || return 1
        ss_fw_require_managed_or_absent || return 1
        {
                [ "$SS_FW_CURRENT_STATE" = managed ] && printf 'delete table inet stealth_suite\n'
                printf 'table inet stealth_suite {\n'
                printf ' comment "stealth-suite-owned"\n'
                ss_fw_validate_address_entries || return 1
                ss_fw_render_sets || return 1
                printf ' chain raw_prerouting { type filter hook prerouting priority raw; policy accept;\n'
                ss_fw_render_raw_rules_for_chain prerouting || return 1
                printf ' }\n'
                printf ' chain raw_input { type filter hook input priority raw; policy accept;\n'
                ss_fw_render_raw_rules_for_chain input || return 1
                printf ' }\n'
                printf ' chain raw_forward { type filter hook forward priority raw; policy accept;\n'
                ss_fw_render_raw_rules_for_chain forward || return 1
                printf ' }\n'
                printf ' chain raw_output { type filter hook output priority raw; policy accept;\n'
                ss_fw_render_raw_rules_for_chain output || return 1
                printf ' }\n'
                printf ' chain raw_postrouting { type filter hook postrouting priority raw; policy accept;\n'
                ss_fw_render_raw_rules_for_chain postrouting || return 1
                printf ' }\n'
                printf ' chain mangle_prerouting { type filter hook prerouting priority mangle; policy accept;\n'
                ss_fw_render_ttl_rules_for_chain prerouting || return 1
                printf ' }\n'
                printf ' chain mangle_input { type filter hook input priority mangle; policy accept;\n'
                ss_fw_render_ttl_rules_for_chain input || return 1
                printf ' }\n'
                printf ' chain mangle_forward { type filter hook forward priority mangle; policy accept;\n'
                ss_fw_render_ttl_rules_for_chain forward || return 1
                printf ' }\n'
                printf ' chain mangle_output { type filter hook output priority mangle; policy accept;\n'
                ss_fw_render_ttl_rules_for_chain output || return 1
                printf ' }\n'
                printf ' chain mangle_postrouting { type filter hook postrouting priority mangle; policy accept;\n'
                ss_fw_render_ttl_rules_for_chain postrouting || return 1
                printf ' }\n'
                # DSCP and MSS adjustments run one priority step after TTL/Hop
                # Limit updates, preserving their independent per-hook ordering.
                printf ' chain action_mangle_prerouting { type filter hook prerouting priority -149; policy accept;\n'
                ss_fw_render_mangle_rules_for_chain prerouting || return 1
                printf ' }\n'
                printf ' chain action_mangle_input { type filter hook input priority -149; policy accept;\n'
                ss_fw_render_mangle_rules_for_chain input || return 1
                printf ' }\n'
                printf ' chain action_mangle_forward { type filter hook forward priority -149; policy accept;\n'
                ss_fw_render_mangle_rules_for_chain forward || return 1
                printf ' }\n'
                printf ' chain action_mangle_output { type filter hook output priority -149; policy accept;\n'
                ss_fw_render_mangle_rules_for_chain output || return 1
                printf ' }\n'
                printf ' chain action_mangle_postrouting { type filter hook postrouting priority -149; policy accept;\n'
                ss_fw_render_mangle_rules_for_chain postrouting || return 1
                printf ' }\n'
                printf ' chain prerouting { type nat hook prerouting priority dstnat; policy accept;\n'
                ss_fw_render_nat_rules_for_chain prerouting || return 1
                printf ' }\n'
                printf ' chain filter_prerouting { type filter hook prerouting priority -5; policy accept;\n'
                ss_fw_render_rules_for_chain prerouting || return 1
                printf ' }\n'
                printf ' chain input { type filter hook input priority -5; policy accept;\n'
                ss_fw_render_rules_for_chain input || return 1
                ss_fw_render_portal_input_exceptions || return 1
                ss_fw_render_wan_input_policies || return 1
                printf ' }\n'
                printf ' chain forward { type filter hook forward priority -5; policy accept;\n'
                # The guard precedes generic Suite filter rules so an explicit
                # accept rule cannot bypass this opt-in port policy.
                ss_fw_render_vpn_tunnel_egress_guard || return 1
                ss_fw_render_vpn_wan_egress_guard || return 1
                ss_fw_render_encrypted_dns_guard || return 1
                # Drop over-rate routed host traffic before generic filters;
                # later Suite accept rules cannot bypass this policer.
                ss_fw_render_rate_limit_rules || return 1
                ss_fw_render_rules_for_chain forward || return 1
                printf ' }\n'
                printf ' chain output { type filter hook output priority -5; policy accept;\n'
                ss_fw_render_rules_for_chain output || return 1
                printf ' }\n'
                printf ' chain filter_postrouting { type filter hook postrouting priority -5; policy accept;\n'
                ss_fw_render_rules_for_chain postrouting || return 1
                printf ' }\n'
                printf ' chain postrouting { type nat hook postrouting priority srcnat; policy accept;\n'
                ss_fw_render_nat_postrouting || return 1
                printf ' }\n'
                printf '}\n'
        } > "$_output" || return 1
}

# Optional per-interface TTL/Hop Limit rewriting lives at nftables mangle
# priority (-150), after conntrack attaches state and before DNAT/filter.
# It uses the same typed match validation, owned table, and timed transaction
# as the rest of the firewall policy engine.
ss_fw_render_ttl_rules_for_chain() {
        _wanted_chain=$1
        _ordered_rules=$(ss_fw_ordered_sections ttl_rule "$_wanted_chain") || return 1
        for _rule in $_ordered_rules; do
                [ "$(ss_fw_get "$_rule" enabled 0)" = 1 ] || continue
                ss_fw_valid_id "$_rule" || { printf 'Invalid TTL/Hop Limit rule identifier: %s\n' "$_rule" >&2; return 1; }
                _chain=$(ss_fw_get "$_rule" chain '')
                case "$_chain" in prerouting|input|forward|output|postrouting) ;; *) printf 'Unsupported TTL/Hop Limit hook in %s.\n' "$_rule" >&2; return 1 ;; esac
                [ "$_chain" = "$_wanted_chain" ] || continue
                _iif=$(ss_fw_get "$_rule" iifname '')
                _oif=$(ss_fw_get "$_rule" oifname '')
                _iif_group=$(ss_fw_get "$_rule" iif_group '')
                _oif_group=$(ss_fw_get "$_rule" oif_group '')
                if [ -z "$_iif" ] && [ -z "$_iif_group" ] && [ -z "$_oif" ] && [ -z "$_oif_group" ]; then
                        printf 'TTL/Hop Limit rule %s must select at least one interface or interface group.\n' "$_rule" >&2
                        return 1
                fi
                case "$_wanted_chain" in
                        prerouting|input)
                                [ -z "$_oif" ] && [ -z "$_oif_group" ] || { printf 'Output device/group is unavailable in mangle %s rule %s.\n' "$_wanted_chain" "$_rule" >&2; return 1; }
                                ;;
                        output)
                                [ -z "$_iif" ] && [ -z "$_iif_group" ] || { printf 'Input device/group is unavailable in mangle output rule %s.\n' "$_rule" >&2; return 1; }
                                ;;
                esac
                ss_fw_rule_match "$_rule" || return 1
                _value=$(ss_fw_get "$_rule" value '')
                ss_fw_valid_ttl_value "$_value" || { printf 'Invalid TTL/Hop Limit value in %s (expected an integer from 1 to 255).\n' "$_rule" >&2; return 1; }
                case "$_family" in
                        ipv4) _ttl_expr='ip ttl' ;;
                        ipv6) _ttl_expr='ip6 hoplimit' ;;
                        *) printf 'Unsupported family in TTL/Hop Limit rule %s.\n' "$_rule" >&2; return 1 ;;
                esac
                printf '  %s counter %s set %s\n' "$SS_FW_MATCH" "$_ttl_expr" "$_value"
        done
}

# Optional per-interface DSCP rewrite and TCP SYN MSS adjustment. These are
# separate from the TTL/Hop Limit family and run at mangle + 1 (-149).
ss_fw_render_mangle_rules_for_chain() {
        _wanted_chain=$1
        _ordered_rules=$(ss_fw_ordered_sections mangle_rule "$_wanted_chain") || return 1
        for _rule in $_ordered_rules; do
                [ "$(ss_fw_get "$_rule" enabled 0)" = 1 ] || continue
                ss_fw_valid_id "$_rule" || { printf 'Invalid mangle-rule identifier: %s\n' "$_rule" >&2; return 1; }
                _chain=$(ss_fw_get "$_rule" chain '')
                case "$_chain" in prerouting|input|forward|output|postrouting) ;; *) printf 'Unsupported mangle hook in rule %s.\n' "$_rule" >&2; return 1 ;; esac
                [ "$_chain" = "$_wanted_chain" ] || continue
                _action=$(ss_fw_get "$_rule" action '')
                # Reject an unsupported MSS hook before interface-direction
                # validation, so callers receive the action-specific reason
                # even when both input and output selectors were supplied.
                if [ "$_action" = clamp_mss ]; then
                        case "$_wanted_chain" in
                                forward|output|postrouting) ;;
                                *) printf 'TCP MSS clamp rule %s must use forward, output or postrouting.\n' "$_rule" >&2; return 1 ;;
                        esac
                fi
                _iif=$(ss_fw_get "$_rule" iifname '')
                _oif=$(ss_fw_get "$_rule" oifname '')
                _iif_group=$(ss_fw_get "$_rule" iif_group '')
                _oif_group=$(ss_fw_get "$_rule" oif_group '')
                if [ -z "$_iif" ] && [ -z "$_iif_group" ] && [ -z "$_oif" ] && [ -z "$_oif_group" ]; then
                        printf 'Mangle rule %s must select at least one interface or interface group.\n' "$_rule" >&2
                        return 1
                fi
                case "$_wanted_chain" in
                        prerouting|input)
                                [ -z "$_oif" ] && [ -z "$_oif_group" ] || { printf 'Output device/group is unavailable in mangle %s rule %s.\n' "$_wanted_chain" "$_rule" >&2; return 1; }
                                ;;
                        output)
                                [ -z "$_iif" ] && [ -z "$_iif_group" ] || { printf 'Input device/group is unavailable in mangle output rule %s.\n' "$_rule" >&2; return 1; }
                                ;;
                esac
                _action=$(ss_fw_get "$_rule" action '')
                _protocol=$(ss_fw_get "$_rule" protocol all)
                ss_fw_rule_match "$_rule" || return 1
                _src_mac=$(ss_fw_get "$_rule" src_mac '')
                _src_mac_group=$(ss_fw_get "$_rule" src_mac_group '')
                if [ -n "$_src_mac" ] || [ -n "$_src_mac_group" ]; then
                        [ "$_wanted_chain" = forward ] || {
                                printf 'Source-MAC selectors are supported only in forward mangle rules (%s).\n' "$_rule" >&2
                                return 1
                        }
                        [ "$_action" = set_dscp ] || {
                                printf 'Source-MAC selectors are supported only for DSCP marking (%s).\n' "$_rule" >&2
                                return 1
                        }
                        [ -n "$_iif" ] || [ -n "$_iif_group" ] || {
                                printf 'Source-MAC DSCP rule %s requires an input device or interface group.\n' "$_rule" >&2
                                return 1
                        }
                        if [ -n "$_src_mac" ] && [ -n "$_src_mac_group" ]; then
                                printf 'Mangle rule %s cannot select both an explicit source MAC and a MAC group.\n' "$_rule" >&2
                                return 1
                        fi
                        if [ -n "$_src_mac" ]; then
                                _src_mac=$(printf '%s' "$_src_mac" | tr 'A-F' 'a-f')
                                ss_fw_valid_mac "$_src_mac" || { printf 'Invalid source MAC address in mangle rule %s.\n' "$_rule" >&2; return 1; }
                                SS_FW_MATCH="$SS_FW_MATCH ether saddr $_src_mac"
                        fi
                        if [ -n "$_src_mac_group" ]; then
                                ss_fw_find_mac_group "$_src_mac_group" || { printf 'Unknown, disabled or invalid MAC group in mangle rule %s.\n' "$_rule" >&2; return 1; }
                                SS_FW_MATCH="$SS_FW_MATCH ether saddr @ss_mac_$_src_mac_group"
                        fi
                fi
                _value=$(ss_fw_get "$_rule" value '')
                case "$_action" in
                        set_dscp)
                                ss_fw_valid_dscp_value "$_value" || { printf 'Invalid DSCP value in %s (expected an integer from 0 to 63).\n' "$_rule" >&2; return 1; }
                                case "$_family" in
                                        ipv4) _dscp_expr='ip dscp' ;;
                                        ipv6) _dscp_expr='ip6 dscp' ;;
                                        *) printf 'Unsupported address family in DSCP rule %s.\n' "$_rule" >&2; return 1 ;;
                                esac
                                printf '  %s counter %s set %s\n' "$SS_FW_MATCH" "$_dscp_expr" "$_value"
                                ;;
                        clamp_mss)
                                [ "$_protocol" = tcp ] || { printf 'TCP MSS clamp rule %s must select protocol tcp.\n' "$_rule" >&2; return 1; }
                                case "$_wanted_chain" in
                                        forward|output|postrouting) ;;
                                        *) printf 'TCP MSS clamp rule %s must use forward, output or postrouting.\n' "$_rule" >&2; return 1 ;;
                                esac
                                ss_fw_valid_mss_value "$_value" || { printf 'Invalid TCP MSS value in %s (expected an integer from 536 to 65535).\n' "$_rule" >&2; return 1; }
                                printf '  %s tcp flags syn tcp option maxseg size > %s counter tcp option maxseg size set %s\n' "$SS_FW_MATCH" "$_value" "$_value"
                                ;;
                        *) printf 'Unsupported mangle action in %s (use set_dscp or clamp_mss).\n' "$_rule" >&2; return 1 ;;
                esac
        done
}

ss_fw_render_raw_rules_for_chain() {
        _wanted_chain=$1
        _ordered_rules=$(ss_fw_ordered_sections raw_rule "$_wanted_chain") || return 1
        for _rule in $_ordered_rules; do
                [ "$(ss_fw_get "$_rule" enabled 0)" = 1 ] || continue
                ss_fw_valid_id "$_rule" || { printf 'Invalid raw-rule identifier: %s\n' "$_rule" >&2; return 1; }
                _chain=$(ss_fw_get "$_rule" chain '')
                case "$_chain" in prerouting|input|forward|output|postrouting) ;; *) printf 'Unsupported raw hook in rule %s; use prerouting, input, forward, output or postrouting.\n' "$_rule" >&2; return 1 ;; esac
                [ "$_chain" = "$_wanted_chain" ] || continue
                _states=$(ss_fw_get "$_rule" ct_state '')
                [ -z "$_states" ] || { printf 'Conntrack-state matching is not supported by Raw rules (%s).\n' "$_rule" >&2; return 1; }
                _iif=$(ss_fw_get "$_rule" iifname '')
                _oif=$(ss_fw_get "$_rule" oifname '')
                _iif_group=$(ss_fw_get "$_rule" iif_group '')
                _oif_group=$(ss_fw_get "$_rule" oif_group '')
                case "$_wanted_chain" in
                        prerouting)
                                [ -z "$_oif" ] && [ -z "$_oif_group" ] || { printf 'Output device/group is unavailable in raw prerouting rule %s.\n' "$_rule" >&2; return 1; }
                                ;;
                        input)
                                [ -z "$_oif" ] && [ -z "$_oif_group" ] || { printf 'Output device/group is unavailable in raw input rule %s.\n' "$_rule" >&2; return 1; }
                                ;;
                        output)
                                [ -z "$_iif" ] && [ -z "$_iif_group" ] || { printf 'Input device/group is unavailable in raw output rule %s.\n' "$_rule" >&2; return 1; }
                                ;;
                esac
                ss_fw_rule_match "$_rule" || return 1
                _src_mac=$(ss_fw_get "$_rule" src_mac '')
                _src_mac_group=$(ss_fw_get "$_rule" src_mac_group '')
                [ -z "$_src_mac" ] && [ -z "$_src_mac_group" ] || {
                        printf 'Source-MAC selectors are not supported by Raw rules (%s).\n' "$_rule" >&2
                        return 1
                }
                _action=$(ss_fw_get "$_rule" action '')
                case "$_action" in accept|drop) ;; *) printf 'Raw rule %s supports only accept or drop.\n' "$_rule" >&2; return 1 ;; esac
                _log=$(ss_fw_get "$_rule" log 0)
                case "$_log" in 0|1) ;; *) printf 'Invalid raw-rule log flag in %s.\n' "$_rule" >&2; return 1 ;; esac
                if [ "$_log" = 1 ]; then
                        _rate=$(ss_fw_get "$_rule" log_rate 5)
                        _burst=$(ss_fw_get "$_rule" log_burst 10)
                        case "$_rate" in ''|*[!0-9]*) return 1 ;; esac
                        case "$_burst" in ''|*[!0-9]*) return 1 ;; esac
                        [ "$_rate" -ge 1 ] && [ "$_rate" -le 1000 ] && [ "$_burst" -ge 1 ] && [ "$_burst" -le 1000 ] || { printf 'Invalid raw-rule rate limit in %s.\n' "$_rule" >&2; return 1; }
                        printf '  %s limit rate %s/second burst %s packets log prefix "StealthSuite raw: " level info\n' "$SS_FW_MATCH" "$_rate" "$_burst"
                fi
                printf '  %s counter %s\n' "$SS_FW_MATCH" "$_action"
        done
}

ss_fw_render_rules_for_chain() {
        _wanted_chain=$1
        _ordered_rules=$(ss_fw_ordered_sections filter_rule "$_wanted_chain") || return 1
        for _rule in $_ordered_rules; do
                [ "$(ss_fw_get "$_rule" enabled 0)" = 1 ] || continue
                ss_fw_valid_id "$_rule" || { printf 'Invalid filter-rule identifier: %s\n' "$_rule" >&2; return 1; }
                _chain=$(ss_fw_get "$_rule" chain '')
                case "$_chain" in input|forward|output|prerouting|postrouting) ;; *) printf 'Unsupported hook/chain in rule %s; use prerouting, input, forward, output or postrouting.\n' "$_rule" >&2; return 1 ;; esac
                [ "$_chain" = "$_wanted_chain" ] || continue
                _iif=$(ss_fw_get "$_rule" iifname '')
                _oif=$(ss_fw_get "$_rule" oifname '')
                _iif_group=$(ss_fw_get "$_rule" iif_group '')
                _oif_group=$(ss_fw_get "$_rule" oif_group '')
                case "$_wanted_chain" in
                        input) [ -z "$_oif" ] && [ -z "$_oif_group" ] || { printf 'Output device/group is unavailable in input filter rule %s.\n' "$_rule" >&2; return 1; } ;;
                        output) [ -z "$_iif" ] && [ -z "$_iif_group" ] || { printf 'Input device/group is unavailable in output filter rule %s.\n' "$_rule" >&2; return 1; } ;;
                        prerouting) [ -z "$_oif" ] && [ -z "$_oif_group" ] || { printf 'Output device/group is unavailable before routing in filter prerouting rule %s.\n' "$_rule" >&2; return 1; } ;;
                esac
                ss_fw_rule_match "$_rule" || return 1
                _src_mac=$(ss_fw_get "$_rule" src_mac '')
                _src_mac_group=$(ss_fw_get "$_rule" src_mac_group '')
                if [ -n "$_src_mac" ] || [ -n "$_src_mac_group" ]; then
                        [ "$_wanted_chain" = forward ] || {
                                printf 'Source-MAC selectors are supported only in forward filter rules (%s).\\n' "$_rule" >&2
                                return 1
                        }
                fi
                if [ -n "$_src_mac" ] && [ -n "$_src_mac_group" ]; then
                        printf 'Filter rule %s cannot select both an explicit source MAC and a MAC group.\\n' "$_rule" >&2
                        return 1
                fi
                if [ -n "$_src_mac" ]; then
                        _src_mac=$(printf '%s' "$_src_mac" | tr 'A-F' 'a-f')
                        ss_fw_valid_mac "$_src_mac" || { printf 'Invalid source MAC address in filter rule %s.\\n' "$_rule" >&2; return 1; }
                        SS_FW_MATCH="$SS_FW_MATCH ether saddr $_src_mac"
                fi
                if [ -n "$_src_mac_group" ]; then
                        ss_fw_find_mac_group "$_src_mac_group" || { printf 'Unknown, disabled or invalid MAC group in filter rule %s.\\n' "$_rule" >&2; return 1; }
                        SS_FW_MATCH="$SS_FW_MATCH ether saddr @ss_mac_$_src_mac_group"
                fi
                _action=$(ss_fw_get "$_rule" action '')
                case "$_action" in accept|drop|reject) ;; *) printf 'Invalid action in rule %s.\n' "$_rule" >&2; return 1 ;; esac
                if [ "$_wanted_chain" = postrouting ] && [ "$_action" = reject ]; then
                        printf 'Reject is unavailable in filter postrouting rule %s; use accept or drop.\n' "$_rule" >&2
                        return 1
                fi
                _log=$(ss_fw_get "$_rule" log 0)
                case "$_log" in 0|1) ;; *) printf 'Invalid log flag in %s.\n' "$_rule" >&2; return 1 ;; esac
                if [ "$_log" = 1 ]; then
                        _rate=$(ss_fw_get "$_rule" log_rate 5)
                        _burst=$(ss_fw_get "$_rule" log_burst 10)
                        case "$_rate" in ''|*[!0-9]*) return 1 ;; esac
                        case "$_burst" in ''|*[!0-9]*) return 1 ;; esac
                        [ "$_rate" -ge 1 ] && [ "$_rate" -le 1000 ] && [ "$_burst" -ge 1 ] && [ "$_burst" -le 1000 ] || { printf 'Invalid rate-limit in %s.\n' "$_rule" >&2; return 1; }
                        printf '  %s limit rate %s/second burst %s packets log prefix "StealthSuite: " level info\n' "$SS_FW_MATCH" "$_rate" "$_burst"
                fi
                printf '  %s counter %s\n' "$SS_FW_MATCH" "$_action"
        done
}

ss_fw_validate() {
        ss_fw_prepare_dirs || return 1
        [ "$(ss_fw_get firewall enabled 0)" = 1 ] || { printf 'Firewall module is disabled in UCI.\n' >&2; return 1; }
        ss_fw_render_file "$SS_FW_TMP/validate.nft" || return 1
        "$SS_NFT_BIN" -c -f "$SS_FW_TMP/validate.nft" || {
                printf 'nftables syntax/capability validation failed; no firewall changes were made.\n' >&2
                return 1
        }
        printf 'Firewall policy validated by nftables. No rules were changed.\n'
}

ss_fw_token() {
        _token=$(od -An -N8 -tx1 /dev/urandom 2>/dev/null | tr -d ' \n')
        case "$_token" in *[!a-f0-9]*|'') _token="$(date +%s)$$" ;; esac
        printf '%s\n' "$_token"
}

ss_fw_checksum() {
        # nft lists live counter values, which change naturally as traffic
        # passes.  Exclude only those volatile numbers so ownership checks
        # still detect rule/set edits without treating packet activity as drift.
        sed 's/counter packets [0-9][0-9]* bytes [0-9][0-9]*/counter/g' "$1" | cksum | awk '{print $1 ":" $2}'
}

ss_fw_monotonic_seconds() {
        if [ -r /proc/uptime ]; then
                awk '{ printf "%d\n", $1 }' /proc/uptime
        else
                date +%s
        fi
}

ss_fw_verify_confirmed_table() {
        _table_file=$1
        _manifest=$SS_FW_STATE_DIR/active.nft
        [ -r "$_manifest" ] || {
                printf 'Owned table exists without a confirmed policy manifest; refusing to overwrite it.\n' >&2
                return 1
        }
        _expected_checksum=$(sed -n 's/^# STEALTH-SUITE-CONFIRMED-CHECKSUM=//p' "$_manifest" | sed -n '1p')
        _actual_checksum=$(ss_fw_checksum "$_table_file") || return 1
        [ -n "$_expected_checksum" ] && [ "$_actual_checksum" = "$_expected_checksum" ] || {
                printf 'Owned firewall table has drifted since confirmation; refusing to replace or remove administrator changes.\n' >&2
                return 1
        }
}

ss_fw_config_checksum() {
        _config_output=$1
        "$SS_UCI_BIN" -q export stealth-suite > "$_config_output.raw" || {
                rm -f "$_config_output.raw" "$_config_output"
                return 1
        }
        chmod 600 "$_config_output.raw" || {
                rm -f "$_config_output.raw" "$_config_output"
                return 1
        }
        sed '/^[[:space:]]*option auto_reconcile[[:space:]]/d' "$_config_output.raw" > "$_config_output" || {
                rm -f "$_config_output.raw" "$_config_output"
                return 1
        }
        chmod 600 "$_config_output" || {
                rm -f "$_config_output.raw" "$_config_output"
                return 1
        }
        rm -f "$_config_output.raw" || {
                rm -f "$_config_output"
                return 1
        }
        cksum "$_config_output" | awk '{ print $1 ":" $2 }'
}

ss_fw_cleanup_pending() {
        _cleanup_token=$1
        # Retire the pending record atomically before removing its snapshots.
        # The detached watchdog checks this exact file/token after sleeping; an
        # unlink error must never be silently reported as a completed confirm.
        if [ -e "$SS_FW_PENDING" ]; then
                IFS='|' read -r _cleanup_pending_token _cleanup_rest < "$SS_FW_PENDING" || return 1
                [ "$_cleanup_pending_token" = "$_cleanup_token" ] || {
                        printf 'Refusing to retire a different pending firewall transaction.\n' >&2
                        return 1
                }
                _cleanup_done="$SS_FW_STATE_DIR/completed-$_cleanup_token"
                rm -f "$_cleanup_done" || return 1
                mv "$SS_FW_PENDING" "$_cleanup_done" || return 1
                rm -f "$_cleanup_done" 2>/dev/null || :
        fi
        rm -f "$SS_FW_PENDING.tmp" "$SS_FW_PENDING_CONFIG" "$SS_FW_PENDING_CONFIG.tmp" "$SS_FW_STATE_DIR/snapshot-$_cleanup_token.nft" "$SS_FW_STATE_DIR/applied-$_cleanup_token.nft" 2>/dev/null || :
        return 0
}

ss_fw_auto_reconcile_guard() {
        [ "$(ss_fw_get firewall auto_reconcile 0)" = 1 ] || {
                printf 'Automatic interface refresh is no longer enabled.\n' >&2
                return 1
        }
        [ "$(ss_fw_get firewall enabled 0)" = 1 ] || {
                printf 'Firewall module is no longer enabled.\n' >&2
                return 1
        }
        _hotplug_changes=$("$SS_UCI_BIN" -q changes stealth-suite 2>/dev/null) || {
                printf 'Could not inspect staged Stealth Suite UCI changes; refusing automatic refresh.\n' >&2
                return 1
        }
        [ -z "$_hotplug_changes" ] || {
                printf 'Automatic interface refresh skipped because Stealth Suite has uncommitted UCI changes.\n' >&2
                return 2
        }
        _expected_config_checksum=$(sed -n 's/^# STEALTH-SUITE-CONFIRMED-CONFIG-CHECKSUM=//p' "$SS_FW_STATE_DIR/active.nft" 2>/dev/null | sed -n '1p')
        [ -n "$_expected_config_checksum" ] || {
                printf 'No confirmed UCI configuration baseline exists; perform a normal firewall apply and confirm before enabling automatic refresh.\n' >&2
                return 1
        }
        _current_config_checksum=$(ss_fw_config_checksum "$SS_FW_TMP/auto-config.normalized") || {
                printf 'Could not export the current Stealth Suite configuration; refusing automatic refresh.\n' >&2
                return 1
        }
        [ "$_current_config_checksum" = "$_expected_config_checksum" ] || {
                printf 'Committed Stealth Suite configuration differs from the last confirmed firewall policy; apply and confirm it manually before automatic refresh.\n' >&2
                return 1
        }
        return 0
}

ss_fw_hotplug_candidate_checksum() {
        _hotplug_input=$1
        _hotplug_output=$2
        sed '/^delete table inet stealth_suite$/d' "$_hotplug_input" > "$_hotplug_output" || return 1
        ss_fw_checksum "$_hotplug_output"
}

ss_fw_apply() {
        _apply_mode=${1:-manual}
        _expected_hotplug_checksum=${2:-}
        case "$_apply_mode" in
                manual) ;;
                hotplug)
                        case "$_expected_hotplug_checksum" in
                                ''|*[!0-9:]*|*:*:*) printf 'Invalid automatic-refresh candidate checksum.\n' >&2; return 1 ;;
                        esac
                        ;;
                *) printf 'Unknown firewall apply mode.\n' >&2; return 2 ;;
        esac
        ss_fw_prepare_dirs || return 1
        ss_fw_lock || return 1
        _rc=1
        if [ "$_apply_mode" = hotplug ]; then
                ss_fw_auto_reconcile_guard || { printf 'Automatic firewall refresh guard failed.\n' >&2; ss_fw_unlock; return 1; }
        fi
        if [ -e "$SS_FW_PENDING" ]; then
                printf 'A firewall change is already awaiting confirmation or rollback.\n' >&2
                ss_fw_unlock
                return 1
        fi
        [ "$(ss_fw_get firewall enabled 0)" = 1 ] || { printf 'Firewall module is disabled in UCI.\n' >&2; ss_fw_unlock; return 1; }
        _timeout=$(ss_fw_get firewall confirm_timeout 90)
        case "$_timeout" in ''|*[!0-9]*) printf 'Invalid confirmation timeout.\n' >&2; ss_fw_unlock; return 1 ;; esac
        [ "$_timeout" -ge 30 ] && [ "$_timeout" -le 600 ] || { printf 'Confirmation timeout must be 30-600 seconds.\n' >&2; ss_fw_unlock; return 1; }
        if ! ss_fw_render_file "$SS_FW_TMP/apply.nft"; then ss_fw_unlock; return 1; fi
        if [ "$_apply_mode" = hotplug ]; then
                ss_fw_auto_reconcile_guard || { printf 'Automatic firewall refresh was cancelled by a configuration change.\n' >&2; ss_fw_unlock; return 1; }
                _candidate_checksum=$(ss_fw_hotplug_candidate_checksum "$SS_FW_TMP/apply.nft" "$SS_FW_TMP/apply-candidate.nft") || { ss_fw_unlock; return 1; }
                [ "$_candidate_checksum" = "$_expected_hotplug_checksum" ] || {
                        printf 'Automatic firewall refresh candidate changed after preflight; leaving the active policy untouched.\n' >&2
                        ss_fw_unlock
                        return 1
                }
        fi
        if [ "$SS_FW_CURRENT_STATE" = managed ]; then
                ss_fw_verify_confirmed_table "$SS_FW_TMP/current.nft" || { ss_fw_unlock; return 1; }
        fi
        if ! "$SS_NFT_BIN" -c -f "$SS_FW_TMP/apply.nft"; then
                printf 'nftables validation failed; no firewall changes were made.\n' >&2
                ss_fw_unlock
                return 1
        fi
        if [ "$_apply_mode" = hotplug ]; then
                ss_fw_auto_reconcile_guard || { printf 'Automatic firewall refresh was cancelled before apply.\n' >&2; ss_fw_unlock; return 1; }
                ss_fw_require_managed_or_absent || { ss_fw_unlock; return 1; }
                [ "$SS_FW_CURRENT_STATE" = managed ] || { printf 'Owned firewall table disappeared before automatic refresh.\n' >&2; ss_fw_unlock; return 1; }
                ss_fw_verify_confirmed_table "$SS_FW_TMP/current.nft" || { ss_fw_unlock; return 1; }
                if ! ss_fw_render_file "$SS_FW_TMP/hotplug-recheck.nft"; then ss_fw_unlock; return 1; fi
                ss_fw_auto_reconcile_guard || { printf 'Automatic firewall refresh was cancelled during final validation.\n' >&2; ss_fw_unlock; return 1; }
                _recheck_checksum=$(ss_fw_hotplug_candidate_checksum "$SS_FW_TMP/hotplug-recheck.nft" "$SS_FW_TMP/hotplug-recheck-candidate.nft") || { ss_fw_unlock; return 1; }
                [ "$_recheck_checksum" = "$_expected_hotplug_checksum" ] || {
                        printf 'Automatic firewall refresh candidate changed during validation; no policy was applied.\n' >&2
                        ss_fw_unlock
                        return 1
                }
        fi
        _token=$(ss_fw_token)
        _applied_at=$(ss_fw_monotonic_seconds)
        case "$_applied_at" in ''|*[!0-9]*) printf 'Could not read a monotonic transaction start time.\n' >&2; ss_fw_unlock; return 1 ;; esac
        _had=0
        _old_checksum=none
        if [ "$SS_FW_CURRENT_STATE" = managed ]; then
                _had=1
                cp "$SS_FW_TMP/current.nft" "$SS_FW_STATE_DIR/snapshot-$_token.nft" || { ss_fw_unlock; return 1; }
                chmod 600 "$SS_FW_STATE_DIR/snapshot-$_token.nft"
                _old_checksum=$(ss_fw_checksum "$SS_FW_STATE_DIR/snapshot-$_token.nft") || { ss_fw_unlock; return 1; }
        fi
        _config_checksum=$(ss_fw_config_checksum "$SS_FW_TMP/apply-config.normalized") || {
                printf 'Could not snapshot the Stealth Suite configuration for this firewall transaction.\n' >&2
                rm -f "$SS_FW_STATE_DIR/snapshot-$_token.nft"
                ss_fw_unlock
                return 1
        }
        printf '%s\n' "$_config_checksum" > "$SS_FW_PENDING_CONFIG.tmp" || {
                rm -f "$SS_FW_STATE_DIR/snapshot-$_token.nft"
                ss_fw_unlock
                return 1
        }
        chmod 600 "$SS_FW_PENDING_CONFIG.tmp" || {
                rm -f "$SS_FW_PENDING_CONFIG.tmp" "$SS_FW_STATE_DIR/snapshot-$_token.nft"
                ss_fw_unlock
                return 1
        }
        printf '%s|%s|%s|applying|%s|%s\n' "$_token" "$_had" "$_old_checksum" "$_timeout" "$_applied_at" > "$SS_FW_PENDING.tmp" || {
                rm -f "$SS_FW_PENDING_CONFIG.tmp" "$SS_FW_STATE_DIR/snapshot-$_token.nft"
                ss_fw_unlock
                return 1
        }
        chmod 600 "$SS_FW_PENDING.tmp" || {
                rm -f "$SS_FW_PENDING.tmp" "$SS_FW_PENDING_CONFIG.tmp" "$SS_FW_STATE_DIR/snapshot-$_token.nft"
                ss_fw_unlock
                return 1
        }
        mv "$SS_FW_PENDING.tmp" "$SS_FW_PENDING" || {
                rm -f "$SS_FW_PENDING_CONFIG.tmp" "$SS_FW_STATE_DIR/snapshot-$_token.nft"
                ss_fw_unlock
                return 1
        }
        if ! mv "$SS_FW_PENDING_CONFIG.tmp" "$SS_FW_PENDING_CONFIG"; then
                rm -f "$SS_FW_PENDING" "$SS_FW_PENDING_CONFIG.tmp"
                rm -f "$SS_FW_STATE_DIR/snapshot-$_token.nft"
                printf 'Could not persist the pending configuration checksum; firewall rules were not changed.\n' >&2
                ss_fw_unlock
                return 1
        fi
        if ! "$SS_NFT_BIN" -f "$SS_FW_TMP/apply.nft"; then
                # nft netlink batches are atomic: a rejected batch leaves the old table intact.
                ss_fw_cleanup_pending "$_token"
                printf 'nftables rejected the transaction; the previous table remains active.\n' >&2
                ss_fw_unlock
                return 1
        fi
        _state=$(ss_fw_table_state "$SS_FW_STATE_DIR/applied-$_token.nft") || _state=error
        if [ "$_state" != managed ]; then
                printf 'Post-apply ownership verification failed; attempting rollback.\n' >&2
                ss_fw_rollback_locked "$_token" || :
                ss_fw_unlock
                return 1
        fi
        _applied_checksum=$(ss_fw_checksum "$SS_FW_STATE_DIR/applied-$_token.nft") || {
                ss_fw_rollback_locked "$_token" || :; ss_fw_unlock; return 1;
        }
        if ! printf '%s|%s|%s|%s|%s|%s\n' "$_token" "$_had" "$_old_checksum" "$_applied_checksum" "$_timeout" "$_applied_at" > "$SS_FW_PENDING.tmp" ||
                ! chmod 600 "$SS_FW_PENDING.tmp" || ! mv "$SS_FW_PENDING.tmp" "$SS_FW_PENDING"; then
                rm -f "$SS_FW_PENDING.tmp"
                printf 'Could not persist the applied transaction record; attempting rollback.\n' >&2
                ss_fw_rollback_locked "$_token" "$_applied_checksum" || :
                ss_fw_unlock
                return 1
        fi
        if [ "${STEALTH_SUITE_FW_DISABLE_WATCHDOG:-0}" != 1 ]; then
                _watchdog_ready="$SS_FW_TMP/watchdog-$_token.ready"
                rm -f "$_watchdog_ready"
                nohup "${STEALTH_SUITE_FW_WATCHDOG:-/usr/lib/stealth-suite/firewall-watchdog.sh}" "$_token" "$_timeout" "$_watchdog_ready" >/dev/null 2>&1 </dev/null &
                # A ready-file handshake detects exec/path/validation failures;
                # kill -0 alone can succeed for a dead-but-unreaped child.
                sleep 1
                if ! grep -Fx "$_token" "$_watchdog_ready" >/dev/null 2>&1; then
                        rm -f "$_watchdog_ready"
                        printf 'Could not start confirmation watchdog. Rolling back immediately.\n' >&2
                        ss_fw_rollback_locked "$_token" || :
                        ss_fw_unlock
                        return 1
                fi
                rm -f "$_watchdog_ready"
        fi
        _rc=0
        printf 'Firewall policy applied only to inet stealth_suite. Confirmation required within %s seconds.\n' "$_timeout"
        printf 'Run: stealth-suite firewall confirm\n'
        ss_fw_unlock
        return "$_rc"
}

ss_fw_rollback_locked() {
        _expected=$1
        _applied_override=${2:-}
        [ -r "$SS_FW_PENDING" ] || { printf 'No pending firewall transaction.\n' >&2; return 1; }
        IFS='|' read -r _token _had _old_checksum _applied_checksum _timeout _applied_at < "$SS_FW_PENDING"
        [ -n "$_token" ] || return 1
        [ -z "$_expected" ] || [ "$_expected" = "$_token" ] || { printf 'Pending transaction token mismatch.\n' >&2; return 1; }
        [ -z "$_applied_override" ] || _applied_checksum=$_applied_override
        _state=$(ss_fw_table_state "$SS_FW_TMP/rollback-current.nft") || return 1
        if [ "$_state" = foreign ]; then
                printf 'Current table is no longer Stealth Suite-owned; refusing rollback over a foreign table.\n' >&2
                return 1
        fi

        # If the transaction record still says "applying", a crash may have
        # happened between nft apply and checksum persistence. Only an exact
        # old-table match proves that the kernel still has the pre-change
        # state. A different live table cannot safely be assumed to be ours.
        _already_restored=0
        if [ "$_had" = 1 ] && [ "$_state" = managed ]; then
                _current_checksum=$(ss_fw_checksum "$SS_FW_TMP/rollback-current.nft") || return 1
                if [ "$_applied_checksum" = applying ] || [ "$_applied_checksum" = pending ]; then
                        if [ "$_current_checksum" = "$_old_checksum" ]; then
                                _already_restored=1
                        else
                                printf 'Pending firewall apply has no durable applied checksum; refusing to overwrite an unverified live table.\n' >&2
                                return 1
                        fi
                elif [ "$_current_checksum" != "$_applied_checksum" ]; then
                        printf 'Stealth Suite table changed after apply; refusing to overwrite later administrator changes.\n' >&2
                        return 1
                fi
        elif [ "$_had" = 0 ] && [ "$_state" = absent ]; then
                _already_restored=1
        elif [ "$_state" = managed ] && { [ "$_applied_checksum" = applying ] || [ "$_applied_checksum" = pending ]; }; then
                printf 'Pending firewall apply has no durable applied checksum; refusing to remove an unverified live table.\n' >&2
                return 1
        elif [ "$_state" = managed ]; then
                _current_checksum=$(ss_fw_checksum "$SS_FW_TMP/rollback-current.nft") || return 1
                [ "$_current_checksum" = "$_applied_checksum" ] || {
                        printf 'Stealth Suite table changed after apply; refusing to overwrite later administrator changes.\n' >&2
                        return 1
                }
        fi

        if [ "$_already_restored" != 1 ]; then
                if [ "$_had" = 1 ]; then
                        [ -r "$SS_FW_STATE_DIR/snapshot-$_token.nft" ] || { printf 'Previous firewall snapshot is missing.\n' >&2; return 1; }
                        {
                                [ "$_state" = managed ] && printf 'delete table inet stealth_suite\n'
                                cat "$SS_FW_STATE_DIR/snapshot-$_token.nft"
                        } > "$SS_FW_TMP/rollback.nft" || return 1
                else
                        if [ "$_state" = managed ]; then printf 'delete table inet stealth_suite\n' > "$SS_FW_TMP/rollback.nft"; else : > "$SS_FW_TMP/rollback.nft"; fi
                fi
                if [ -s "$SS_FW_TMP/rollback.nft" ]; then
                        "$SS_NFT_BIN" -c -f "$SS_FW_TMP/rollback.nft" || { printf 'Rollback validation failed; pending snapshot retained.\n' >&2; return 1; }
                        "$SS_NFT_BIN" -f "$SS_FW_TMP/rollback.nft" || { printf 'Rollback apply failed; pending snapshot retained.\n' >&2; return 1; }
                fi
        fi
        if [ "$_had" = 1 ]; then
                _restored=$(ss_fw_table_state "$SS_FW_TMP/restored.nft") || _restored=error
                [ "$_restored" = managed ] || { printf 'Rollback verification failed; pending snapshot retained.\n' >&2; return 1; }
                _restored_checksum=$(ss_fw_checksum "$SS_FW_TMP/restored.nft") || return 1
                [ "$_restored_checksum" = "$_old_checksum" ] || { printf 'Restored table checksum mismatch; pending snapshot retained.\n' >&2; return 1; }
        else
                _restored=$(ss_fw_table_state "$SS_FW_TMP/restored.nft") || _restored=error
                [ "$_restored" = absent ] || { printf 'New Stealth Suite table remains after rollback.\n' >&2; return 1; }
        fi
        ss_fw_cleanup_pending "$_token" || { printf 'Firewall state was restored, but the pending record could not be retired.\n' >&2; return 1; }
        printf 'Firewall transaction rolled back to its exact previous owned-table state.\n'
}

ss_fw_rollback() {
        ss_fw_prepare_dirs || return 1
        ss_fw_lock || return 1
        ss_fw_rollback_locked "${1:-}"
        _rc=$?
        ss_fw_unlock
        return "$_rc"
}

ss_fw_confirm() {
        ss_fw_prepare_dirs || return 1
        ss_fw_lock || return 1
        if [ ! -r "$SS_FW_PENDING" ]; then
                printf 'No firewall transaction is awaiting confirmation.\n' >&2
                ss_fw_unlock
                return 1
        fi
        [ "$(ss_fw_get firewall enabled 0)" = 1 ] || {
                printf 'Firewall module is disabled; refusing to confirm a policy while disabled.\n' >&2
                ss_fw_unlock
                return 1
        }
        IFS='|' read -r _token _had _old_checksum _applied_checksum _timeout _applied_at < "$SS_FW_PENDING"
        case "$_applied_at" in ''|*[!0-9]*) printf 'Pending transaction has an invalid monotonic timestamp.\n' >&2; ss_fw_unlock; return 1 ;; esac
        _now=$(ss_fw_monotonic_seconds)
        case "$_now" in ''|*[!0-9]*) printf 'Could not read monotonic time while confirming.\n' >&2; ss_fw_unlock; return 1 ;; esac
        if [ "$_now" -gt "$((_applied_at + _timeout))" ]; then
                printf 'Confirmation deadline has expired; rolling back instead of accepting a late confirmation.\n' >&2
                ss_fw_rollback_locked "$_token" || { ss_fw_unlock; return 1; }
                ss_fw_unlock
                return 1
        fi
        _state=$(ss_fw_table_state "$SS_FW_TMP/confirm.nft") || _state=error
        if [ "$_state" != managed ]; then
                printf 'The pending Stealth Suite table is missing or no longer owned; refusing to confirm.\n' >&2
                ss_fw_unlock
                return 1
        fi
        _current_checksum=$(ss_fw_checksum "$SS_FW_TMP/confirm.nft") || { ss_fw_unlock; return 1; }
        [ "$_current_checksum" = "$_applied_checksum" ] || {
                printf 'Table changed after apply; refusing to confirm an unreviewed state.\n' >&2
                ss_fw_unlock
                return 1
        }
        [ -r "$SS_FW_PENDING_CONFIG" ] || {
                printf 'Pending transaction has no configuration checksum; refusing confirmation. Roll back and apply again.\n' >&2
                ss_fw_unlock
                return 1
        }
        _applied_config_checksum=$(cat "$SS_FW_PENDING_CONFIG") || { ss_fw_unlock; return 1; }
        case "$_applied_config_checksum" in ''|*[!0-9:]*) printf 'Pending configuration checksum is invalid.\n' >&2; ss_fw_unlock; return 1 ;; esac
        _current_config_checksum=$(ss_fw_config_checksum "$SS_FW_TMP/confirm-config.normalized") || {
                printf 'Could not export the current Stealth Suite configuration; refusing confirmation.\n' >&2
                ss_fw_unlock
                return 1
        }
        [ "$_current_config_checksum" = "$_applied_config_checksum" ] || {
                printf 'Stealth Suite UCI configuration changed after apply; refusing to confirm. Revert the change or roll back, then apply again.\n' >&2
                ss_fw_unlock
                return 1
        }
        sed '/^delete table inet stealth_suite$/d' "$SS_FW_TMP/apply.nft" > "$SS_FW_STATE_DIR/active.nft.tmp" || { ss_fw_unlock; return 1; }
        # Check the manifest in the same table-replacement context used by
        # boot.  Checking a bare `table add` while the live table exists would
        # fail on real nft even though the policy is valid.
        {
                printf 'delete table inet stealth_suite\n'
                sed '/^# STEALTH-SUITE-CONFIRMED-CHECKSUM=/d' "$SS_FW_STATE_DIR/active.nft.tmp"
        } > "$SS_FW_TMP/confirm-manifest.nft" || { rm -f "$SS_FW_STATE_DIR/active.nft.tmp"; ss_fw_unlock; return 1; }
        "$SS_NFT_BIN" -c -f "$SS_FW_TMP/confirm-manifest.nft" || { rm -f "$SS_FW_STATE_DIR/active.nft.tmp" "$SS_FW_TMP/confirm-manifest.nft"; ss_fw_unlock; return 1; }
        rm -f "$SS_FW_TMP/confirm-manifest.nft"
        _confirmed_checksum=$(ss_fw_checksum "$SS_FW_TMP/confirm.nft") || { ss_fw_unlock; return 1; }
        printf '# STEALTH-SUITE-CONFIRMED-CHECKSUM=%s\n' "$_confirmed_checksum" >> "$SS_FW_STATE_DIR/active.nft.tmp" || { ss_fw_unlock; return 1; }
        printf '# STEALTH-SUITE-CONFIRMED-CONFIG-CHECKSUM=%s\n' "$_applied_config_checksum" >> "$SS_FW_STATE_DIR/active.nft.tmp" || { ss_fw_unlock; return 1; }
        chmod 600 "$SS_FW_STATE_DIR/active.nft.tmp"
        _active_backup="$SS_FW_TMP/active-before-confirm-$_token.nft"
        _had_active=0
        if [ -r "$SS_FW_STATE_DIR/active.nft" ]; then
                cp "$SS_FW_STATE_DIR/active.nft" "$_active_backup" || { ss_fw_unlock; return 1; }
                _had_active=1
        fi
        # The active rules and their integrity marker are one atomic manifest.
        # If pending-token retirement fails, restore the prior manifest while
        # leaving the watchdog armed to restore the prior live table.
        mv "$SS_FW_STATE_DIR/active.nft.tmp" "$SS_FW_STATE_DIR/active.nft" || { rm -f "$_active_backup"; ss_fw_unlock; return 1; }
        if ! ss_fw_cleanup_pending "$_token"; then
                if [ "$_had_active" = 1 ]; then
                        cp "$_active_backup" "$SS_FW_STATE_DIR/active.restore.tmp" && mv "$SS_FW_STATE_DIR/active.restore.tmp" "$SS_FW_STATE_DIR/active.nft" || {
                                printf 'Pending record could not be retired and the previous manifest could not be restored; manual recovery is required.\n' >&2
                                rm -f "$_active_backup"
                                ss_fw_unlock
                                return 1
                        }
                else
                        rm -f "$SS_FW_STATE_DIR/active.nft" || :
                fi
                rm -f "$_active_backup"
                printf 'Could not retire pending transaction; confirmation was not accepted and the rollback watchdog remains armed.\n' >&2
                ss_fw_unlock
                return 1
        fi
        rm -f "$_active_backup"
        rm -f "$SS_FW_STATE_DIR/confirmed.checksum" "$SS_FW_STATE_DIR/confirmed.checksum.tmp" 2>/dev/null || :
        printf 'Firewall transaction confirmed. The rollback watchdog will no longer restore the previous table.\n'
        ss_fw_unlock
}

ss_fw_boot_apply() {
        ss_fw_prepare_dirs || return 1
        ss_fw_lock || return 1
        if ! ss_fw_require_managed_or_absent; then ss_fw_unlock; return 1; fi
        if [ "$(ss_fw_get firewall enabled 0)" != 1 ]; then
                if [ "$SS_FW_CURRENT_STATE" = managed ]; then
                        ss_fw_verify_confirmed_table "$SS_FW_TMP/current.nft" || { ss_fw_unlock; return 1; }
                        printf 'delete table inet stealth_suite\n' > "$SS_FW_TMP/disabled.nft" || { ss_fw_unlock; return 1; }
                        "$SS_NFT_BIN" -c -f "$SS_FW_TMP/disabled.nft" && "$SS_NFT_BIN" -f "$SS_FW_TMP/disabled.nft" || {
                                printf 'Could not remove the owned firewall table while the module is disabled.\n' >&2
                                ss_fw_unlock
                                return 1
                        }
                fi
                printf 'Firewall module is disabled; no Stealth Suite firewall table is active.\n'
                ss_fw_unlock
                return 0
        fi
        [ -r "$SS_FW_STATE_DIR/active.nft" ] || { printf 'No confirmed firewall policy is stored.\n'; ss_fw_unlock; return 0; }
        if [ "$SS_FW_CURRENT_STATE" = managed ]; then
                ss_fw_verify_confirmed_table "$SS_FW_TMP/current.nft" || { ss_fw_unlock; return 1; }
                { printf 'delete table inet stealth_suite\n'; cat "$SS_FW_STATE_DIR/active.nft"; } > "$SS_FW_TMP/boot.nft" || { ss_fw_unlock; return 1; }
        else
                cp "$SS_FW_STATE_DIR/active.nft" "$SS_FW_TMP/boot.nft" || { ss_fw_unlock; return 1; }
        fi
        if ! "$SS_NFT_BIN" -c -f "$SS_FW_TMP/boot.nft"; then
                printf 'Confirmed firewall policy failed boot-time validation; no table was changed.\n' >&2
                ss_fw_unlock
                return 1
        fi
        if ! "$SS_NFT_BIN" -f "$SS_FW_TMP/boot.nft"; then
                printf 'Confirmed firewall policy failed to load; nftables rejected the atomic batch.\n' >&2
                ss_fw_unlock
                return 1
        fi
        _state=$(ss_fw_table_state "$SS_FW_TMP/boot-verify.nft") || _state=error
        [ "$_state" = managed ] || { printf 'Boot-time firewall ownership verification failed.\n' >&2; ss_fw_unlock; return 1; }
        ss_fw_verify_confirmed_table "$SS_FW_TMP/boot-verify.nft" || { ss_fw_unlock; return 1; }
        printf 'Confirmed Stealth Suite firewall policy loaded.\n'
        ss_fw_unlock
}

ss_fw_disable() {
        ss_fw_prepare_dirs || return 1
        ss_fw_lock || return 1
        if [ -r "$SS_FW_PENDING" ]; then
                IFS='|' read -r _token _had _old_checksum _applied_checksum _timeout _applied_at < "$SS_FW_PENDING"
                ss_fw_rollback_locked "$_token" || { ss_fw_unlock; return 1; }
        fi
        if ! ss_fw_require_managed_or_absent; then ss_fw_unlock; return 1; fi
        if [ "$SS_FW_CURRENT_STATE" = managed ]; then
                ss_fw_verify_confirmed_table "$SS_FW_TMP/current.nft" || { ss_fw_unlock; return 1; }
        fi
        # Persist the master switch before removing the live table so a reboot
        # cannot silently reload the saved policy after an explicit disable.
        if ! ss_fw_set_enabled 0; then
                printf 'Could not persist firewall.enabled=0; the active table was left unchanged.\n' >&2
                ss_fw_unlock
                return 1
        fi
        if [ "$SS_FW_CURRENT_STATE" = managed ]; then
                printf 'delete table inet stealth_suite\n' > "$SS_FW_TMP/disable.nft" || { ss_fw_unlock; return 1; }
                if ! "$SS_NFT_BIN" -c -f "$SS_FW_TMP/disable.nft" || ! "$SS_NFT_BIN" -f "$SS_FW_TMP/disable.nft"; then
                        printf 'Firewall module is disabled in UCI, but the owned table could not be removed immediately. Boot recovery will retry.\n' >&2
                        ss_fw_unlock
                        return 1
                fi
        fi
        _state=$(ss_fw_table_state "$SS_FW_TMP/disable-verify.nft") || _state=error
        [ "$_state" = absent ] || { printf 'Firewall disable verification failed; active table state is %s.\n' "$_state" >&2; ss_fw_unlock; return 1; }
        # Keep active.nft as the administrator's saved policy.  Re-enabling
        # the module and rebooting can restore it; disable never edits fw4.
        printf 'Stealth Suite firewall module disabled; only inet stealth_suite was removed. Saved confirmed policy retained for explicit re-enable.\n'
        ss_fw_unlock
}

ss_fw_hotplug_matches_network() {
        _wanted_network=$1
        for _hotplug_group in $(ss_fw_sections interface_group); do
                [ "$(ss_fw_get "$_hotplug_group" enabled 0)" = 1 ] || continue
                _hotplug_networks=$(ss_fw_group_networks "$_hotplug_group") || return 2
                for _candidate_network in $_hotplug_networks; do
                        [ "$_candidate_network" = "$_wanted_network" ] && return 0
                done
        done
        return 1
}

ss_fw_hotplug_reconcile() {
        _hotplug_event_network=${1:-}
        case "$_hotplug_event_network" in ''|*[!A-Za-z0-9_-]*) printf 'Invalid logical network name for interface refresh.\n' >&2; return 2 ;; esac
        [ "${#_hotplug_event_network}" -le 64 ] || { printf 'Logical network name is too long.\n' >&2; return 2; }
        [ "$(ss_fw_get firewall auto_reconcile 0)" = 1 ] || {
                printf 'Automatic interface refresh is disabled; no firewall changes were made.\n'
                return 0
        }
        [ "$(ss_fw_get firewall enabled 0)" = 1 ] || {
                printf 'Firewall module is disabled; no automatic refresh was attempted.\n'
                return 0
        }
        [ -r "$SS_FW_STATE_DIR/active.nft" ] || {
                printf 'No confirmed firewall policy exists; automatic refresh was skipped.\n'
                return 0
        }
        _match_rc=0
        ss_fw_hotplug_matches_network "$_hotplug_event_network" || _match_rc=$?
        case "$_match_rc" in
                0) ;;
                1) printf 'No enabled logical interface group references %s; no refresh was needed.\n' "$_hotplug_event_network"; return 0 ;;
                *) printf 'Could not validate configured logical interface groups; automatic refresh was refused.\n' >&2; return 1 ;;
        esac
        ss_fw_prepare_dirs || return 1
        ss_fw_lock || return 1
        if [ -e "$SS_FW_PENDING" ]; then
                printf 'A firewall transaction is pending; interface refresh was skipped.\n'
                ss_fw_unlock
                return 0
        fi
        if ! ss_fw_require_managed_or_absent; then ss_fw_unlock; return 1; fi
        if [ "$SS_FW_CURRENT_STATE" = absent ]; then
                printf 'The confirmed policy is not currently loaded; automatic refresh was skipped.\n'
                ss_fw_unlock
                return 0
        fi
        ss_fw_verify_confirmed_table "$SS_FW_TMP/current.nft" || { ss_fw_unlock; return 1; }
        _guard_rc=0
        ss_fw_auto_reconcile_guard || _guard_rc=$?
        if [ "$_guard_rc" -ne 0 ]; then
                ss_fw_unlock
                [ "$_guard_rc" -eq 2 ] && { printf 'Interface refresh skipped; review and commit the staged UCI edits first.\n'; return 0; }
                return 1
        fi
        if ! ss_fw_render_file "$SS_FW_TMP/hotplug.nft"; then ss_fw_unlock; return 1; fi
        _candidate_checksum=$(ss_fw_hotplug_candidate_checksum "$SS_FW_TMP/hotplug.nft" "$SS_FW_TMP/hotplug-candidate.nft") || { ss_fw_unlock; return 1; }
        sed '/^# STEALTH-SUITE-CONFIRMED-.*CHECKSUM=/d' "$SS_FW_STATE_DIR/active.nft" > "$SS_FW_TMP/active-rules.nft" || { ss_fw_unlock; return 1; }
        _active_checksum=$(ss_fw_checksum "$SS_FW_TMP/active-rules.nft") || { ss_fw_unlock; return 1; }
        if [ "$_candidate_checksum" = "$_active_checksum" ]; then
                printf 'Logical interface %s changed, but the resolved firewall policy is unchanged.\n' "$_hotplug_event_network"
                ss_fw_unlock
                return 0
        fi
        ss_fw_unlock
        ss_fw_apply hotplug "$_candidate_checksum" || return 1
        if ss_fw_confirm; then
                printf 'Confirmed firewall interface-group membership refreshed after %s event.\n' "$_hotplug_event_network"
                return 0
        fi
        printf 'Automatic firewall refresh could not be confirmed; attempting timed rollback.\n' >&2
        ss_fw_rollback || :
        return 1
}

ss_fw_group_status() {
        for _group in $(ss_fw_sections interface_group); do
                _enabled=$(ss_fw_get "$_group" enabled 0)
                _members=$(ss_fw_group_members "$_group" 2>/dev/null) || {
                        printf '  %s: invalid members/configuration\n' "$_group"
                        continue
                }
                if [ -z "$_members" ]; then
                        printf '  %s: %s; no members configured\n' "$_group" "$( [ "$_enabled" = 1 ] && printf enabled || printf disabled )"
                        continue
                fi
                case "$_enabled" in 1) _group_state=enabled ;; *) _group_state=disabled ;; esac
                printf '  %s: %s\n' "$_group" "$_group_state"
                for _member in $_members; do
                        if [ -d "/sys/class/net/$_member" ]; then
                                printf '    %s: present\n' "$_member"
                        else
                                printf '    %s: not currently present (pending)\n' "$_member"
                        fi
                done
        done
}

ss_fw_counters() {
        if ! ss_has "$SS_NFT_BIN"; then
                printf 'Live firewall counters unavailable: nftables command is not installed.\n'
                return 0
        fi
        _ss_counter_dump=$("$SS_NFT_BIN" -a list table inet stealth_suite 2>/dev/null) || {
                printf 'No live counters available: owned table inet stealth_suite is not present.\n'
                return 0
        }
        printf 'Live nftables rule counters (inet stealth_suite)\n'
        printf '%s\n' "$_ss_counter_dump" | awk '
                /counter packets [0-9][0-9]* bytes [0-9][0-9]*/ {
                        line = $0
                        sub(/^[[:space:]]*/, "", line)
                        count++
                        if (shown < 128) {
                                printf "  %s\n", substr(line, 1, 512)
                                shown++
                        }
                }
                END {
                        printf "Counter-bearing rules observed: %d", count + 0
                        if (count > 128) printf " (first 128 shown)"
                        printf "\n"
                        if (count == 0) print "No packet/byte counters are present in the owned table."
                }
        '
        printf 'Counters are aggregate per-rule packet/byte totals, not per-flow or rate measurements.\n'
}

ss_fw_status() {
        ss_fw_prepare_dirs || return 1
        _state=$(ss_fw_table_state "$SS_FW_TMP/status.nft") || _state=error
        printf 'Stealth Suite firewall table: %s\n' "$_state"
        printf 'Owned table: inet stealth_suite\n'
        if [ -r "$SS_FW_PENDING" ]; then
                IFS='|' read -r _token _had _old_checksum _applied_checksum _timeout _applied_at < "$SS_FW_PENDING"
                printf 'Pending confirmation: yes\n'
                printf 'Confirmation window: %s seconds\n' "$_timeout"
                printf 'Transaction start (monotonic seconds): %s\n' "$_applied_at"
        else
                printf 'Pending confirmation: no\n'
        fi
        if [ "$(ss_fw_get firewall auto_reconcile 0)" = 1 ]; then
                printf 'Logical-interface hotplug refresh: enabled (ifup/ifdown/ifupdate)\n'
        else
                printf 'Logical-interface hotplug refresh: disabled\n'
        fi
        printf 'Configured interface groups (Linux device names):\n'
        ss_fw_group_status
}

ss_fw_dispatch() {
        _subcommand=${1:-status}; shift 2>/dev/null || :
        case "$_subcommand" in
                status) ss_fw_status ;;
                counters) ss_fw_counters ;;
                render)
                        ss_fw_prepare_dirs || return 1
                        ss_fw_render_file "$SS_FW_TMP/render.nft" || return 1
                        cat "$SS_FW_TMP/render.nft"
                        ;;
                validate) ss_fw_validate ;;
                apply) ss_fw_apply ;;
                confirm) ss_fw_confirm ;;
                rollback) ss_fw_rollback "${1:-}" ;;
                boot) ss_fw_boot_apply ;;
                hotplug) ss_fw_hotplug_reconcile "${1:-}" ;;
                disable) ss_fw_disable ;;
                *) printf 'firewall requires status, render, counters, validate, apply, confirm, rollback, disable, boot or hotplug\n' >&2; return 2 ;;
        esac
}
