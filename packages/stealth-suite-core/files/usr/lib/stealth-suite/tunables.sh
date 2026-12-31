#!/bin/sh

# Linux tunables explicitly carried forward from the project handoff. They are
# discovered and displayed here; no value is changed by the catalogue command.
ss_tunables_list() {
        printf '%-47s %-18s %-14s\n' 'Parameter' 'Runtime value' 'State'
        printf '%-47s %-18s %-14s\n' '-----------------------------------------------' '------------------' '--------------'
        for name in \
                net.ipv4.tcp_syncookies \
                net.ipv4.tcp_fin_timeout \
                net.ipv4.tcp_keepalive_time \
                net.ipv4.tcp_keepalive_intvl \
                net.ipv4.tcp_keepalive_probes \
                net.ipv4.conf.all.accept_redirects \
                net.ipv6.conf.all.accept_redirects \
                net.ipv4.icmp_ratelimit \
                net.core.rmem_max \
                net.core.wmem_max \
                net.netfilter.nf_conntrack_max \
                net.netfilter.nf_conntrack_tcp_timeout_established \
                net.netfilter.nf_conntrack_udp_timeout \
                net.netfilter.nf_conntrack_udp_timeout_stream; do
                if value=$(ss_sysctl_value "$name"); then
                        state=readable
                else
                        value='unavailable'
                        state=unsupported
                fi
                printf '%-47s %-18s %-14s\n' "$name" "$value" "$state"
        done
        printf '\n'
        printf 'Catalogue status: baseline parameters are detected, not automatically tuned.\n'
        printf 'The original handoff values and optional conntrack values are proposed defaults, not universal recommendations.\n'
        printf "%s\n" "The global fourteen-key and per-interface twelve-key IPv4/IPv6 allowlists require explicit opt-in; additional kernel and device parameters remain read-only."
}

SS_TUNABLE_PROC_ROOT=${STEALTH_SUITE_PROC_ROOT:-/proc}
SS_TUNABLE_SYS_ROOT=${STEALTH_SUITE_SYS_ROOT:-/sys}

# Dynamic discovery is informational only. The write path below uses a global fourteen-key allowlist and a
# separate per-interface twelve-key IPv4/IPv6 allowlist; discovered module/NIC/boot settings are
# never automatically promoted to editable controls.
ss_tunables_catalog() {
        prefix=${1:-all}
        limit=${2:-500}
        case "$prefix" in
                all|kernel|vm|fs|net|cpu|kernel.*|vm.*|fs.*|net.*|cpu.*) ;;
                *) printf 'Invalid catalogue prefix. Use all, kernel, vm, fs, net or cpu (optionally followed by a dotted subcategory).\n' >&2; return 2 ;;
        esac
        case "$limit" in ''|*[!0-9]*) printf 'Catalogue limit must be an integer from 20 to 2000.\n' >&2; return 2 ;; esac
        [ "${#limit}" -le 4 ] && [ "$limit" -ge 20 ] && [ "$limit" -le 2000 ] || {
                printf 'Catalogue limit must be an integer from 20 to 2000.\n' >&2
                return 2
        }

        tmp=$(mktemp "${TMPDIR:-/tmp}/stealth-suite-catalog.XXXXXX") || {
                printf 'Could not create temporary catalogue index.\n' >&2
                return 1
        }
        trap 'rm -f "$tmp"' 0
        trap 'rm -f "$tmp"; exit 1' HUP INT TERM
        : > "$tmp"
        sys_root="$SS_TUNABLE_PROC_ROOT/sys"
        module_root="$SS_TUNABLE_SYS_ROOT/module"
        net_root="$SS_TUNABLE_SYS_ROOT/class/net"
        cpu_root="$SS_TUNABLE_SYS_ROOT/devices/system/cpu"

        if [ -d "$sys_root" ]; then
                find "$sys_root" -type f -print 2>/dev/null | while IFS= read -r path; do
                        printf 'sysctl|%s\n' "$path"
                done >> "$tmp"
        fi
        if [ "$prefix" = all ] && [ -d "$module_root" ]; then
                find "$module_root" -type f -path '*/parameters/*' -print 2>/dev/null | while IFS= read -r path; do
                        printf 'module|%s\n' "$path"
                done >> "$tmp"
        fi
        if [ "$prefix" = all ] && [ -d "$net_root" ]; then
                find "$net_root" -type f \( -name rps_cpus -o -name rps_flow_cnt -o -name xps_cpus -o -name tx_maxrate -o -name tx_timeout \) -print 2>/dev/null | while IFS= read -r path; do
                        printf 'queue|%s\n' "$path"
                done >> "$tmp"
        fi
        case "$prefix" in
                all|cpu|cpu.*)
                        if [ -d "$cpu_root" ]; then
                                find "$cpu_root" -type f -path '*/cpufreq/*' \( \
                                        -name scaling_cur_freq -o -name cpuinfo_cur_freq -o \
                                        -name scaling_min_freq -o -name scaling_max_freq -o \
                                        -name cpuinfo_min_freq -o -name cpuinfo_max_freq -o \
                                        -name scaling_available_frequencies -o -name scaling_available_governors -o \
                                        -name scaling_governor -o -name up_threshold -o \
                                        -name down_threshold -o -name ignore_nice_load -o \
                                        -name sampling_down_factor -o -name freq_step \
                                \) -print 2>/dev/null | while IFS= read -r path; do
                                        printf 'cpu|%s\n' "$path"
                                done >> "$tmp"
                        fi
                        ;;
        esac

        if [ "$prefix" = all ] && [ -r "$SS_TUNABLE_PROC_ROOT/cmdline" ]; then
                printf 'boot|%s\n' "$SS_TUNABLE_PROC_ROOT/cmdline" >> "$tmp"
        fi

        printf '%-58s %-14s %-12s %-8s %s\n' 'Parameter' 'Category' 'Scope' 'Writable' 'Current value (truncated to 96 chars)'
        printf '%-58s %-14s %-12s %-8s %s\n' '----------------------------------------------------------' '--------------' '------------' '--------' '-----------------------------------------------'
        count=0
        sort -u "$tmp" | while IFS='|' read -r kind path; do
                [ "$count" -lt "$limit" ] || break
                [ -r "$path" ] || continue
                case "$kind" in
                        sysctl)
                                rel=${path#"$sys_root"/}
                                name=$(printf '%s' "$rel" | tr '/' '.')
                                case "$name" in
                                        "$prefix"|"$prefix".*) ;;
                                        *) [ "$prefix" = all ] || continue ;;
                                esac
                                case "$name" in
                                        kernel.*) category=kernel ;;
                                        vm.*) category=memory ;;
                                        fs.*) category=filesystem ;;
                                        net.core.*) category=net-core ;;
                                        net.ipv4.*) category=ipv4 ;;
                                        net.ipv6.*) category=ipv6 ;;
                                        net.netfilter.*) category=netfilter ;;
                                        net.bridge.*) category=bridge ;;
                                        net.*) category=network ;;
                                        *) category=other ;;
                                esac
                                case "$name" in
                                        net.*.conf.*|net.ipv4.neigh.*|net.ipv6.neigh.*) scope=interface-or-neighbor ;;
                                        *) scope=global ;;
                                esac
                                ;;
                        module)
                                name="module.${path#"$module_root"/}"
                                name=$(printf '%s' "$name" | tr '/' '.')
                                category=module
                                scope=module-parameter
                                ;;
                        queue)
                                name="netdev.${path#"$net_root"/}"
                                name=$(printf '%s' "$name" | tr '/' '.')
                                category=network-queue
                                scope=interface-queue
                                ;;
                        cpu)
                                name="cpu.${path#"$cpu_root"/}"
                                name=$(printf '%s' "$name" | tr '/' '.')
                                case "$name" in
                                        cpu.cpufreq.*) category=cpu-governor ; scope=governor-policy ;;
                                        *) category=cpu-frequency ; scope=cpu-policy ;;
                                esac
                                ;;
                        boot)
                                name=kernel.command_line
                                category=boot
                                scope=boot-only
                                ;;
                        *) continue ;;
                esac
                if [ -w "$path" ] && [ "$kind" != boot ]; then writable=yes; else writable=no; fi
                value=$(head -n 1 "$path" 2>/dev/null | tr '\t\r' '  ' | cut -c 1-96)
                [ -n "$value" ] || value='(empty or unreadable)'
                printf '%-58s %-14s %-12s %-8s %s\n' "$name" "$category" "$scope" "$writable" "$value"
                count=$((count + 1))
        done
        printf '\nDiscovery only: no values were written. Writable is a filesystem hint, not proof that the kernel accepts a change.\n'
        printf 'CPUFreq policies, governors and driver values are observation-only; no CPU frequency or governor setting is written.\n'
        printf 'The global fourteen-key and per-interface twelve-key IPv4/IPv6 allowlists require explicit opt-in; additional discovered parameters remain read-only.\n'
}

SS_TUNABLE_STATE=${STEALTH_SUITE_TUNABLE_STATE:-/etc/stealth-suite/tunables.state}
SS_TUNABLE_CONF=${STEALTH_SUITE_TUNABLE_CONF:-/etc/sysctl.d/99-stealth-suite-managed.conf}
SS_TUNABLE_TMP=${STEALTH_SUITE_TUNABLE_TMP:-/tmp}
SS_TUNABLE_LOCK=${STEALTH_SUITE_TUNABLE_LOCK:-/tmp/stealth-suite-tunables.lock}

ss_tunables_cleanup() {
        [ -n "${state_tmp:-}" ] && rm -f "$state_tmp" 2>/dev/null || :
        [ -n "${conf_tmp:-}" ] && rm -f "$conf_tmp" 2>/dev/null || :
        [ -n "${workdir:-}" ] && rm -rf "$workdir" 2>/dev/null || :
        rm -f "$SS_TUNABLE_LOCK/pid" 2>/dev/null || :
        rmdir "$SS_TUNABLE_LOCK" 2>/dev/null || :
}

ss_tunable_section() {
        case "$1" in
                net.ipv4.tcp_syncookies) printf 'tcp_syncookies' ;;
                net.ipv4.tcp_fin_timeout) printf 'tcp_fin_timeout' ;;
                net.ipv4.tcp_keepalive_time) printf 'tcp_keepalive_time' ;;
                net.ipv4.tcp_keepalive_intvl) printf 'tcp_keepalive_intvl' ;;
                net.ipv4.tcp_keepalive_probes) printf 'tcp_keepalive_probes' ;;
                net.ipv4.conf.all.accept_redirects) printf 'ipv4_redirects' ;;
                net.ipv6.conf.all.accept_redirects) printf 'ipv6_redirects' ;;
                net.ipv4.icmp_ratelimit) printf 'icmp_ratelimit' ;;
                net.core.rmem_max) printf 'rmem_max' ;;
                net.core.wmem_max) printf 'wmem_max' ;;
                net.netfilter.nf_conntrack_max) printf 'conntrack_max' ;;
                net.netfilter.nf_conntrack_tcp_timeout_established) printf 'conntrack_tcp_established' ;;
                net.netfilter.nf_conntrack_udp_timeout) printf 'conntrack_udp_timeout' ;;
                net.netfilter.nf_conntrack_udp_timeout_stream) printf 'conntrack_udp_stream' ;;
                *) return 1 ;;
        esac
}

# Per-interface sysctls use slash-separated keys so VLAN names with dots
# remain unambiguous. Only explicitly mapped knobs may be selected.
ss_tunable_interface_key() {
        iface=$1; family=$2; parameter=$3
        case "$iface" in ''|.|..|*[!A-Za-z0-9_.-]*) return 1 ;; esac
        [ "${#iface}" -le 15 ] || return 1
        case "$family:$parameter" in
                ipv4:rp_filter|ipv4:accept_redirects|ipv4:send_redirects|ipv4:log_martians|ipv4:arp_filter|ipv4:arp_announce|ipv4:arp_ignore|ipv4:arp_notify|ipv4:proxy_arp|ipv4:drop_gratuitous_arp)
                        printf 'net/ipv4/conf/%s/%s\n' "$iface" "$parameter" ;;
                ipv6:accept_ra|ipv6:accept_redirects)
                        printf 'net/ipv6/conf/%s/%s\n' "$iface" "$parameter" ;;
                *) return 1 ;;
        esac
}

ss_tunable_interface_key_valid() {
        case "$1" in
                net/ipv4/conf/*/*)
                        rest=${1#net/ipv4/conf/}; iface=${rest%%/*}; parameter=${rest#*/}; family=ipv4 ;;
                net/ipv6/conf/*/*)
                        rest=${1#net/ipv6/conf/}; iface=${rest%%/*}; parameter=${rest#*/}; family=ipv6 ;;
                *) return 1 ;;
        esac
        case "$parameter" in */*|'') return 1 ;; esac
        expected=$(ss_tunable_interface_key "$iface" "$family" "$parameter") || return 1
        [ "$expected" = "$1" ]
}

ss_tunable_current_value() {
        case "$1" in
                net/ipv4/conf/*/*|net/ipv6/conf/*/*)
                        ss_tunable_interface_key_valid "$1" || return 1
                        rest=${1#net/}; rest=${rest#*/conf/}; iface=${rest%%/*}
                        [ -d "$SS_TUNABLE_SYS_ROOT/class/net/$iface" ] || return 1
                        path="$SS_TUNABLE_PROC_ROOT/sys/$1"
                        [ ! -L "$path" ] && [ -f "$path" ] && [ -r "$path" ] || return 1
                        cat "$path" 2>/dev/null
                        ;;
                *) ss_sysctl_value "$1" ;;
        esac
}

ss_tunable_write_value() {
        name=$1; value=$2
        case "$name" in
                net/ipv4/conf/*/*|net/ipv6/conf/*/*)
                        ss_tunable_interface_key_valid "$name" || return 1
                        rest=${name#net/}; rest=${rest#*/conf/}; iface=${rest%%/*}
                        [ -d "$SS_TUNABLE_SYS_ROOT/class/net/$iface" ] || return 1
                        path="$SS_TUNABLE_PROC_ROOT/sys/$name"
                        [ ! -L "$path" ] && [ -f "$path" ] && [ -w "$path" ] || return 1
                        printf '%s\n' "$value" > "$path"
                        ;;
                *) "$SS_SYSCTL_BIN" -w "$name=$value" >/dev/null 2>&1 ;;
        esac
}

ss_tunable_validate() {
        name=$1; value=$2
        case "$value" in ''|*[!0-9]*) return 1 ;; esac
        case "$name" in
                net/ipv4/conf/*/*|net/ipv6/conf/*/*)
                        ss_tunable_interface_key_valid "$name" || return 1
                        parameter=${name##*/}
                        case "$parameter" in
                                rp_filter|arp_announce|accept_ra)
                                        [ "${#value}" -le 1 ] && [ "$value" -le 2 ] ;;
                                accept_redirects|send_redirects|log_martians|arp_filter|arp_notify|proxy_arp|drop_gratuitous_arp)
                                        [ "$value" = 0 ] || [ "$value" = 1 ] ;;
                                arp_ignore)
                                        [ "${#value}" -le 1 ] && [ "$value" -le 8 ] ;;
                                *) return 1 ;;
                        esac
                        ;;
                net.ipv4.tcp_syncookies|net.ipv4.conf.all.accept_redirects|net.ipv6.conf.all.accept_redirects)
                        [ "$value" = 0 ] || [ "$value" = 1 ] ;;
                net.ipv4.tcp_fin_timeout)
                        [ "${#value}" -le 3 ] && [ "$value" -ge 10 ] && [ "$value" -le 120 ] ;;
                net.ipv4.tcp_keepalive_time)
                        [ "${#value}" -le 5 ] && [ "$value" -ge 60 ] && [ "$value" -le 86400 ] ;;
                net.ipv4.tcp_keepalive_intvl)
                        [ "${#value}" -le 3 ] && [ "$value" -ge 10 ] && [ "$value" -le 300 ] ;;
                net.ipv4.tcp_keepalive_probes)
                        [ "${#value}" -le 2 ] && [ "$value" -ge 1 ] && [ "$value" -le 15 ] ;;
                net.ipv4.icmp_ratelimit)
                        [ "${#value}" -le 5 ] && [ "$value" -le 60000 ] ;;
                net.core.rmem_max|net.core.wmem_max)
                        [ "${#value}" -le 8 ] && [ "$value" -ge 4096 ] && [ "$value" -le 16777216 ] ;;
                net.netfilter.nf_conntrack_max)
                        [ "${#value}" -le 5 ] && [ "$value" -ge 1024 ] && [ "$value" -le 32768 ] ;;
                net.netfilter.nf_conntrack_tcp_timeout_established)
                        [ "${#value}" -le 6 ] && [ "$value" -ge 60 ] && [ "$value" -le 604800 ] ;;
                net.netfilter.nf_conntrack_udp_timeout)
                        [ "${#value}" -le 3 ] && [ "$value" -ge 10 ] && [ "$value" -le 600 ] ;;
                net.netfilter.nf_conntrack_udp_timeout_stream)
                        [ "${#value}" -le 4 ] && [ "$value" -ge 10 ] && [ "$value" -le 3600 ] ;;
                *) return 1 ;;
        esac
}
ss_tunable_old_state() {
        name=$1
        [ -f "$SS_TUNABLE_STATE" ] || return 1
        [ ! -L "$SS_TUNABLE_STATE" ] || return 1
        result=$(awk -F '|' -v key="$name" '$1 == key { print $2 "|" $3; found=1; exit } END { if (!found) exit 1 }' "$SS_TUNABLE_STATE") || return 1
        original=${result%%|*}
        applied=${result#*|}
        ss_tunable_validate "$name" "$original" || return 1
        ss_tunable_validate "$name" "$applied" || return 1
        printf '%s|%s\n' "$original" "$applied"
}

ss_tunables_apply() {
        mode=${1:-manual}
        [ "$mode" = manual ] || [ "$mode" = boot ] || { printf 'Invalid tunables apply mode.\n' >&2; return 2; }
        ss_has uci || { printf 'UCI is required for managed tunables.\n' >&2; return 1; }
        ss_has "$SS_SYSCTL_BIN" || { printf 'sysctl is unavailable.\n' >&2; return 1; }
        mkdir -p "${SS_TUNABLE_LOCK%/*}" "$SS_TUNABLE_TMP" || return 1
        [ ! -L "$SS_TUNABLE_LOCK" ] || { printf 'Refusing a symbolic-link tunables lock path.\n' >&2; return 1; }
        if ! mkdir "$SS_TUNABLE_LOCK" 2>/dev/null; then
                lockpid=$(cat "$SS_TUNABLE_LOCK/pid" 2>/dev/null || printf '')
                case "$lockpid" in ''|*[!0-9]*) printf 'Tunables transaction is locked; inspect %s.\n' "$SS_TUNABLE_LOCK" >&2; return 1 ;; esac
                if kill -0 "$lockpid" 2>/dev/null; then
                        printf 'Tunables transaction is already running (PID %s).\n' "$lockpid" >&2
                        return 1
                fi
                rm -f "$SS_TUNABLE_LOCK/pid" 2>/dev/null || return 1
                rmdir "$SS_TUNABLE_LOCK" 2>/dev/null || return 1
                mkdir "$SS_TUNABLE_LOCK" 2>/dev/null || { printf 'Could not acquire tunables lock.\n' >&2; return 1; }
        fi
        printf '%s\n' "$$" > "$SS_TUNABLE_LOCK/pid"
        trap 'ss_tunables_cleanup' 0
        trap 'exit 1' HUP INT TERM
        if [ -e "$SS_TUNABLE_CONF" ] && { [ -L "$SS_TUNABLE_CONF" ] || ! grep -q '^# Managed by Stealth Suite; do not edit this file directly\.$' "$SS_TUNABLE_CONF" 2>/dev/null; }; then
                printf 'Refusing to overwrite a pre-existing sysctl file not owned by Stealth Suite: %s\n' "$SS_TUNABLE_CONF" >&2
                return 1
        fi
        if [ -e "$SS_TUNABLE_STATE" ] && { [ -L "$SS_TUNABLE_STATE" ] || [ ! -f "$SS_TUNABLE_STATE" ]; }; then
                printf 'Refusing a non-regular tunables state path.\n' >&2
                return 1
        fi
        umask 077
        mkdir -p "${SS_TUNABLE_STATE%/*}" "${SS_TUNABLE_CONF%/*}" || return 1
        workdir=$(mktemp -d "$SS_TUNABLE_TMP/stealth-suite-tunables.XXXXXX") || { printf 'Could not create a private tunables work directory.\n' >&2; return 1; }
        work="$workdir/transaction"
        new_state="$work.state"
        new_conf="$work.conf"
        changes="$work.changes"
        : > "$new_state"; : > "$new_conf"; : > "$changes"
        printf '# Managed by Stealth Suite; do not edit this file directly.\n' > "$new_conf"
        printf '# Runtime values are restored only when ownership can be verified.\n' >> "$new_conf"
        changed_any=0
        failed=0
        module_enabled=$(ss_uci_get stealth-suite.tunables.enabled 0)

        for name in \
                net.ipv4.tcp_syncookies \
                net.ipv4.tcp_fin_timeout \
                net.ipv4.tcp_keepalive_time \
                net.ipv4.tcp_keepalive_intvl \
                net.ipv4.tcp_keepalive_probes \
                net.ipv4.conf.all.accept_redirects \
                net.ipv6.conf.all.accept_redirects \
                net.ipv4.icmp_ratelimit \
                net.core.rmem_max \
                net.core.wmem_max \
                net.netfilter.nf_conntrack_max \
                net.netfilter.nf_conntrack_tcp_timeout_established \
                net.netfilter.nf_conntrack_udp_timeout \
                net.netfilter.nf_conntrack_udp_timeout_stream; do
                section=$(ss_tunable_section "$name") || { failed=1; break; }
                enabled=$(ss_uci_get "stealth-suite.$section.enabled" 0)
                value=$(ss_uci_get "stealth-suite.$section.value" '')
                [ "$module_enabled" = 1 ] || enabled=0
                old=$(ss_tunable_old_state "$name" 2>/dev/null) || old=
                old_original=${old%%|*}
                old_applied=${old#*|}
                [ "$old" != "$old_applied" ] || old=
                current=$(ss_tunable_current_value "$name") || {
                        if [ "$enabled" != 1 ] && [ -z "$old" ]; then continue; fi
                        printf 'Unsupported tunable: %s\n' "$name" >&2; failed=1; break
                }

                if [ "$enabled" = 1 ]; then
                        ss_tunable_validate "$name" "$value" || { printf 'Invalid value for %s: %s\n' "$name" "$value" >&2; failed=1; break; }
                        if [ -n "$old" ]; then
                                if [ "$current" != "$old_applied" ] && { [ "$mode" = manual ] || [ "$current" != "$old_original" ]; }; then
                                        printf 'Ownership conflict for %s: runtime=%s, original=%s, last Stealth Suite value=%s; refusing to overwrite.\n' "$name" "$current" "$old_original" "$old_applied" >&2
                                        failed=1; break
                                fi
                                original=$old_original
                        else
                                original=$current
                        fi
                        printf '%s|%s|%s\n' "$name" "$original" "$value" >> "$new_state"
                        printf '%s=%s\n' "$name" "$value" >> "$new_conf"
                        if [ "$current" != "$value" ]; then
                                printf '%s|%s|%s\n' "$name" "$current" "$value" >> "$changes"
                        fi
                elif [ -n "$old" ]; then
                        if [ "$current" = "$old_applied" ]; then
                                if [ "$current" != "$old_original" ]; then
                                        printf '%s|%s|%s\n' "$name" "$current" "$old_original" >> "$changes"
                                fi
                        else
                                printf 'Preserving administrator change for %s (runtime=%s, Stealth Suite last applied=%s).\n' "$name" "$current" "$old_applied" >&2
                        fi
                fi
        done

        # Add typed interface-scoped rows to the same ownership transaction.
        interface_sections="$work.interface-sections"
        interface_processed="$work.interface-processed"
        : > "$interface_processed"
        if ! uci -q show stealth-suite > "$work.uci-show" 2>/dev/null; then
                printf 'Could not enumerate interface tunable UCI sections.\n' >&2
                failed=1
        else
                sed -n 's/^stealth-suite\.\([^.=]*\)=interface_tunable$/\1/p' "$work.uci-show" > "$interface_sections"
        fi
        if [ "$failed" != 1 ]; then
                while IFS= read -r section; do
                        [ -n "$section" ] || continue
                        enabled=$(ss_uci_get "stealth-suite.$section.enabled" 0)
                        [ "$module_enabled" = 1 ] || enabled=0
                        # Empty or disabled rows are inert. Any previously applied
                        # key is restored by the saved-state retirement pass below.
                        [ "$enabled" = 1 ] || continue
                        iface=$(ss_uci_get "stealth-suite.$section.interface" '')
                        family=$(ss_uci_get "stealth-suite.$section.family" '')
                        parameter=$(ss_uci_get "stealth-suite.$section.parameter" '')
                        name=$(ss_tunable_interface_key "$iface" "$family" "$parameter") || {
                                printf 'Invalid interface tunable selector in section %s.\n' "$section" >&2
                                failed=1
                                break
                        }
                        if grep -Fqx "$name" "$interface_processed"; then
                                printf 'Duplicate interface tunable selector: %s.\n' "$name" >&2
                                failed=1
                                break
                        fi
                        printf '%s\n' "$name" >> "$interface_processed"
                        value=$(ss_uci_get "stealth-suite.$section.value" '')
                        ss_tunable_validate "$name" "$value" || {
                                printf 'Invalid value for interface tunable %s: %s\n' "$name" "$value" >&2
                                failed=1
                                break
                        }
                        old=$(ss_tunable_old_state "$name" 2>/dev/null) || old=
                        old_original=${old%%|*}
                        old_applied=${old#*|}
                        [ "$old" != "$old_applied" ] || old=
                        # A hotplugged interface may not exist yet. Do not
                        # block other tunables or lose a previously owned value;
                        # the ifup/ifupdate hook will retry when it returns.
                        if [ ! -d "$SS_TUNABLE_SYS_ROOT/class/net/$iface" ]; then
                                if [ -n "$old" ]; then
                                        printf '%s|%s|%s\n' "$name" "$old_original" "$old_applied" >> "$new_state"
                                fi
                                continue
                        fi
                        current=$(ss_tunable_current_value "$name") || {
                                printf 'Kernel tunable is unavailable on interface %s: %s\n' "$iface" "$name" >&2
                                failed=1
                                break
                        }
                        if [ -n "$old" ]; then
                                if [ "$current" != "$old_applied" ] && { [ "$mode" = manual ] || [ "$current" != "$old_original" ]; }; then
                                        printf 'Ownership conflict for %s: runtime=%s, original=%s, last Stealth Suite value=%s; refusing to overwrite.\n' "$name" "$current" "$old_original" "$old_applied" >&2
                                        failed=1
                                        break
                                fi
                                original=$old_original
                        else
                                original=$current
                        fi
                        printf '%s|%s|%s\n' "$name" "$original" "$value" >> "$new_state"
                        printf '%s = %s\n' "$name" "$value" >> "$new_conf"
                        if [ "$current" != "$value" ]; then
                                printf '%s|%s|%s\n' "$name" "$current" "$value" >> "$changes"
                        fi
                done < "$interface_sections"
        fi

        # Rows removed from UCI are restored while the original interface exists.
        if [ "$failed" != 1 ] && [ -f "$SS_TUNABLE_STATE" ]; then
                while IFS='|' read -r old_name old_original old_applied; do
                        case "$old_name" in net/ipv4/conf/*/*|net/ipv6/conf/*/*) ;; *) continue ;; esac
                        grep -Fqx "$old_name" "$interface_processed" && continue
                        ss_tunable_validate "$old_name" "$old_original" &&
                                ss_tunable_validate "$old_name" "$old_applied" || {
                                printf 'Invalid saved interface tunable state for %s.\n' "$old_name" >&2
                                failed=1
                                break
                        }
                        current=$(ss_tunable_current_value "$old_name") || {
                                case "$old_name" in
                                        net/ipv4/conf/*/*) rest=${old_name#net/ipv4/conf/} ;;
                                        net/ipv6/conf/*/*) rest=${old_name#net/ipv6/conf/} ;;
                                        *) rest= ;;
                                esac
                                old_iface=${rest%%/*}
                                if [ -n "$old_iface" ] && [ ! -d "$SS_TUNABLE_SYS_ROOT/class/net/$old_iface" ]; then
                                        printf '%s|%s|%s\n' "$old_name" "$old_original" "$old_applied" >> "$new_state"
                                        continue
                                fi
                                printf 'Kernel tunable is unavailable while retiring %s.\n' "$old_name" >&2
                                failed=1
                                break
                        }
                        if [ "$current" = "$old_applied" ]; then
                                if [ "$current" != "$old_original" ]; then
                                        printf '%s|%s|%s\n' "$old_name" "$current" "$old_original" >> "$changes"
                                fi
                        else
                                printf 'Preserving administrator change for removed interface tunable %s (runtime=%s, Suite last applied=%s).\n' "$old_name" "$current" "$old_applied" >&2
                        fi
                done < "$SS_TUNABLE_STATE"
        fi

        if [ "$failed" = 1 ]; then
                rm -f "$new_state" "$new_conf" "$changes"
                return 1
        fi

        # Apply each validated runtime change. If one fails, reverse the changes
        # already applied in this transaction before returning an error.
        applied="$work.applied"
        : > "$applied"
        state_tmp=$(mktemp "$SS_TUNABLE_STATE.XXXXXX") || { printf 'Could not create a private state staging file.\n' >&2; return 1; }
        conf_tmp=$(mktemp "$SS_TUNABLE_CONF.XXXXXX") || { printf 'Could not create a private sysctl staging file.\n' >&2; return 1; }
        old_conf="$work.oldconf"
        conf_existed=0
        if [ -f "$SS_TUNABLE_CONF" ]; then
                cp "$SS_TUNABLE_CONF" "$old_conf" || { printf 'Could not checkpoint the managed sysctl file.\n' >&2; return 1; }
                conf_existed=1
        fi
        while IFS='|' read -r name before after; do
                [ -n "$name" ] || continue
                if ! ss_tunable_write_value "$name" "$after"; then
                        printf 'sysctl rejected %s=%s; rolling back this tunables transaction.\n' "$name" "$after" >&2
                        while IFS='|' read -r rname rbefore rafter; do
                                [ -n "$rname" ] && ss_tunable_write_value "$rname" "$rbefore" || :
                        done < "$applied"
                        return 1
                fi
                printf '%s|%s|%s\n' "$name" "$before" "$after" >> "$applied"
                changed_any=1
        done < "$changes"

        cp "$new_state" "$state_tmp" || failed=1
        cp "$new_conf" "$conf_tmp" || failed=1
        if [ "$failed" = 1 ] || ! mv -f "$conf_tmp" "$SS_TUNABLE_CONF"; then
                while IFS='|' read -r rname rbefore rafter; do
                        [ -n "$rname" ] && ss_tunable_write_value "$rname" "$rbefore" || :
                done < "$applied"
                printf 'Could not stage the tunables configuration; runtime values were rolled back where possible.\n' >&2
                return 1
        fi
        if ! mv -f "$state_tmp" "$SS_TUNABLE_STATE"; then
                if [ "$conf_existed" = 1 ]; then
                        mv -f "$old_conf" "$SS_TUNABLE_CONF" 2>/dev/null || :
                else
                        rm -f "$SS_TUNABLE_CONF"
                fi
                while IFS='|' read -r rname rbefore rafter; do
                        [ -n "$rname" ] && ss_tunable_write_value "$rname" "$rbefore" || :
                done < "$applied"
                printf 'Could not persist tunables ownership state; configuration and runtime changes were rolled back where possible.\n' >&2
                return 1
        fi
        chmod 0600 "$SS_TUNABLE_STATE" "$SS_TUNABLE_CONF" 2>/dev/null || :
        printf 'Tunables transaction complete; %s runtime value(s) changed. Persistent file: %s\n' "$changed_any" "$SS_TUNABLE_CONF"
        return 0
}

ss_tunables_restore() {
        ss_has uci || { printf 'UCI is required to restore managed tunables.\n' >&2; return 1; }
        staged=$(uci -q changes stealth-suite 2>/dev/null) || {
                printf 'Could not inspect staged tunables configuration changes.\n' >&2
                return 1
        }
        [ -z "$staged" ] || {
                printf 'Refusing to restore tunables while staged stealth-suite UCI changes exist. Commit or revert them first.\n' >&2
                return 1
        }
        sections=$(uci -q show stealth-suite 2>/dev/null) || {
                printf 'Could not enumerate managed tunables sections for restore.\n' >&2
                return 1
        }
        interface_sections=$(printf '%s\n' "$sections" | sed -n 's/^stealth-suite\.\([^.=]*\)=interface_tunable$/\1/p')
        failed=0
        while IFS= read -r section; do
                [ -n "$section" ] || continue
                uci -q set "stealth-suite.$section.enabled=0" || { failed=1; break; }
        done <<EOF
$interface_sections
EOF
        if [ "$failed" = 1 ]; then
                uci -q revert stealth-suite >/dev/null 2>&1 || :
                printf 'Could not disable all per-interface tunable rows; no restore was started.\n' >&2
                return 1
        fi
        for section in tcp_syncookies tcp_fin_timeout tcp_keepalive_time tcp_keepalive_intvl tcp_keepalive_probes ipv4_redirects ipv6_redirects icmp_ratelimit rmem_max wmem_max conntrack_max conntrack_tcp_established conntrack_udp_timeout conntrack_udp_stream; do
                uci -q set "stealth-suite.$section.enabled=0" || {
                        uci -q revert stealth-suite >/dev/null 2>&1 || :
                        return 1
                }
        done
        uci -q set stealth-suite.tunables.enabled=0 || {
                uci -q revert stealth-suite >/dev/null 2>&1 || :
                return 1
        }
        uci -q commit stealth-suite || {
                uci -q revert stealth-suite >/dev/null 2>&1 || :
                return 1
        }
        ss_tunables_apply manual
}
