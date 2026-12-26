#!/bin/sh
# Shared POSIX-shell functions for Stealth AdBlock.

SA_DATA_DIR=${STEALTH_ADBLOCK_DATA_DIR:-/etc/stealth-adblock}
SA_CACHE_DIR=${STEALTH_ADBLOCK_CACHE_DIR:-$SA_DATA_DIR/cache}
SA_UCI_CONFIG=${STEALTH_ADBLOCK_UCI_CONFIG:-/etc/config/stealth-adblock}
SA_BACKUP_DIR=${STEALTH_ADBLOCK_BACKUP_DIR:-/tmp/stealth-adblock-backups}
SA_BACKUP_UPLOAD_DIR=${STEALTH_ADBLOCK_BACKUP_UPLOAD_DIR:-/tmp/stealth-adblock-restore}
SA_BACKUP_MAX_BYTES=${STEALTH_ADBLOCK_BACKUP_MAX_BYTES:-16777216}
SA_RUNTIME_DIR=${STEALTH_ADBLOCK_RUNTIME_DIR:-/tmp/stealth-adblock}
SA_LIB_DIR=${STEALTH_ADBLOCK_LIB_DIR:-/usr/lib/stealth-adblock}
SA_LOCAL_ALLOW=${STEALTH_ADBLOCK_LOCAL_ALLOW:-$SA_DATA_DIR/local.allow}
SA_LOCAL_BLOCK=${STEALTH_ADBLOCK_LOCAL_BLOCK:-$SA_DATA_DIR/local.block}
SA_TEMP_ALLOW=${STEALTH_ADBLOCK_TEMP_ALLOW:-$SA_DATA_DIR/temporary.allow}
SA_CRONTAB=${STEALTH_ADBLOCK_CRONTAB:-/etc/crontabs/root}
SA_DHCP_CONFIG=${STEALTH_ADBLOCK_DHCP_CONFIG:-/etc/config/dhcp}
SA_DNSMASQ_BIN=${STEALTH_ADBLOCK_DNSMASQ_BIN:-dnsmasq}
SA_DNSMASQ_INIT=${STEALTH_ADBLOCK_DNSMASQ_INIT:-/etc/init.d/dnsmasq}
SA_UNBOUND_INIT=${STEALTH_ADBLOCK_UNBOUND_INIT:-/etc/init.d/unbound}
SA_UNBOUND_ETC=${STEALTH_ADBLOCK_UNBOUND_ETC:-/etc/unbound}
SA_UNBOUND_EXT=${STEALTH_ADBLOCK_UNBOUND_EXT:-$SA_UNBOUND_ETC/unbound_ext.conf}
SA_UNBOUND_RPZ=${STEALTH_ADBLOCK_UNBOUND_RPZ:-$SA_UNBOUND_ETC/stealth-adblock.rpz.conf}
SA_UNBOUND_RPZ_NAME='stealth-adblock.rpz.'
SA_UNBOUND_RPZ_FILE='stealth-adblock.rpz.conf'
SA_UNBOUND_VARDIR=${STEALTH_ADBLOCK_UNBOUND_VARDIR:-/var/lib/unbound}
SA_UNBOUND_ACTIVE_CONF=${STEALTH_ADBLOCK_UNBOUND_ACTIVE_CONF:-$SA_UNBOUND_VARDIR/unbound.conf}
SA_UNBOUND_ACTIVE_EXT=${STEALTH_ADBLOCK_UNBOUND_ACTIVE_EXT:-$SA_UNBOUND_VARDIR/unbound_ext.conf}
SA_UNBOUND_ACTIVE_RPZ=${STEALTH_ADBLOCK_UNBOUND_ACTIVE_RPZ:-$SA_UNBOUND_VARDIR/$SA_UNBOUND_RPZ_FILE}
SA_UNBOUND_CHECKCONF=${STEALTH_ADBLOCK_UNBOUND_CHECKCONF:-unbound-checkconf}
SA_UNBOUND_CONTROL=${STEALTH_ADBLOCK_UNBOUND_CONTROL:-unbound-control}
SA_UNBOUND_DEFAULTS=${STEALTH_ADBLOCK_UNBOUND_DEFAULTS:-/usr/lib/unbound/defaults.sh}
SA_UNBOUND_GENERATOR=${STEALTH_ADBLOCK_UNBOUND_GENERATOR:-/usr/lib/unbound/unbound.sh}
SA_UNBOUND_BEGIN='# BEGIN STEALTH-ADBLOCK MANAGED'
SA_UNBOUND_END='# END STEALTH-ADBLOCK MANAGED'
SA_UNBOUND_RPZ_MARKER='; managed by Stealth AdBlock; do not edit'
SA_SMARTDNS_BIN=${STEALTH_ADBLOCK_SMARTDNS_BIN:-smartdns}
SA_SMARTDNS_INIT=${STEALTH_ADBLOCK_SMARTDNS_INIT:-/etc/init.d/smartdns}
SA_SMARTDNS_ETC=${STEALTH_ADBLOCK_SMARTDNS_ETC:-/etc/smartdns}
SA_SMARTDNS_CUSTOM=${STEALTH_ADBLOCK_SMARTDNS_CUSTOM:-$SA_SMARTDNS_ETC/custom.conf}
SA_SMARTDNS_ACTIVE_CONF=${STEALTH_ADBLOCK_SMARTDNS_ACTIVE_CONF:-/var/etc/smartdns/smartdns.conf}
SA_SMARTDNS_BEGIN='# BEGIN STEALTH-ADBLOCK MANAGED'
SA_SMARTDNS_END='# END STEALTH-ADBLOCK MANAGED'
SA_UCI_FUNCTIONS=${STEALTH_ADBLOCK_UCI_FUNCTIONS:-/lib/functions.sh}
SA_MANAGED_NAME=stealth-adblock-managed.conf
SA_MARKER='# managed by Stealth AdBlock; do not edit'

sa_log() { logger -t stealth-adblock -- "$*" 2>/dev/null || printf '%s\n' "$*" >&2; }
sa_err() { printf 'ERROR: %s\n' "$*" >&2; sa_log "ERROR: $*"; }
sa_info() { printf '%s\n' "$*"; }
sa_mkdirs() {
        mkdir -p "$SA_DATA_DIR" "$SA_CACHE_DIR" "$SA_RUNTIME_DIR" || return 1
        chmod 700 "$SA_DATA_DIR" "$SA_CACHE_DIR" "$SA_RUNTIME_DIR" 2>/dev/null || :
        [ -f "$SA_LOCAL_ALLOW" ] || : > "$SA_LOCAL_ALLOW" 2>/dev/null || :
        [ -f "$SA_LOCAL_BLOCK" ] || : > "$SA_LOCAL_BLOCK" 2>/dev/null || :
        [ -f "$SA_TEMP_ALLOW" ] || : > "$SA_TEMP_ALLOW" 2>/dev/null || :
}
sa_cfg() { uci -q get "stealth-adblock.main.$1" 2>/dev/null; }

sa_dnsmasq_query_logging_enabled() {
        command -v uci >/dev/null 2>&1 || return 1
        _sdql_show=$(uci -q show dhcp 2>/dev/null) || return 1
        printf '%s\n' "$_sdql_show" | awk -F= '
                $1 ~ /^dhcp\.[A-Za-z0-9_-]+\.logqueries$/ {
                        value=$2
                        gsub(/\047/, "", value)
                        if (value == "1") enabled=1
                }
                END { exit !enabled }
        '
}
sa_uint() {
        case "$1" in ''|*[!0-9]*) return 1;; esac
        [ "$1" -ge 0 ] 2>/dev/null
}
sa_bounded_uint() {
        value="$1"; minimum="$2"; maximum="$3"; fallback="$4"
        if ! sa_uint "$value" || [ "$value" -lt "$minimum" ] || [ "$value" -gt "$maximum" ]; then
                value="$fallback"
        fi
        printf '%s\n' "$value"
}
sa_refresh_lock_acquire() {
        lock="$SA_RUNTIME_DIR/refresh.lock"
        if mkdir "$lock" 2>/dev/null; then
                printf '%s\n' "$$" > "$lock/pid" || { rmdir "$lock" 2>/dev/null; return 1; }
                SA_REFRESH_LOCK_HELD=1
                return 0
        fi
        owner=''
        [ -r "$lock/pid" ] && owner=$(cat "$lock/pid" 2>/dev/null)
        # A creator can be between mkdir and writing pid; give it a moment
        # before considering an empty owner file stale.
        [ -n "$owner" ] || { sleep 1; [ -r "$lock/pid" ] && owner=$(cat "$lock/pid" 2>/dev/null); }
        case "$owner" in
                ''|*[!0-9]*) ;;
                *)
                        if kill -0 "$owner" 2>/dev/null; then
                                sa_err "A feed refresh is already running (PID $owner)"
                                return 1
                        fi
                        ;;
        esac
        rm -f "$lock/pid" 2>/dev/null
        rmdir "$lock" 2>/dev/null || { sa_err 'Could not recover stale refresh lock'; return 1; }
        mkdir "$lock" 2>/dev/null || { sa_err 'Another feed refresh started concurrently'; return 1; }
        printf '%s\n' "$$" > "$lock/pid" || { rm -f "$lock/pid"; rmdir "$lock" 2>/dev/null; return 1; }
        SA_REFRESH_LOCK_HELD=1
        return 0
}
sa_refresh_lock_release() {
        [ "${SA_REFRESH_LOCK_HELD:-0}" = 1 ] || return 0
        lock="$SA_RUNTIME_DIR/refresh.lock"
        owner=''
        [ -r "$lock/pid" ] && owner=$(cat "$lock/pid" 2>/dev/null)
        if [ "$owner" = "$$" ]; then
                rm -f "$lock/pid"
                rmdir "$lock" 2>/dev/null || :
        fi
        SA_REFRESH_LOCK_HELD=0
}

# Statistics snapshots have their own lock: they read resolver counters and
# write a separate history file, so a scheduled refresh must not cause them
# to be skipped when both jobs fire at the same cron minute.
sa_stats_lock_acquire() {
        lock="$SA_RUNTIME_DIR/statistics.lock"
        if mkdir "$lock" 2>/dev/null; then
                printf '%s\n' "$$" > "$lock/pid" || { rmdir "$lock" 2>/dev/null; return 1; }
                SA_STATS_LOCK_HELD=1
                return 0
        fi
        owner=''
        [ -r "$lock/pid" ] && owner=$(cat "$lock/pid" 2>/dev/null)
        [ -n "$owner" ] || { sleep 1; [ -r "$lock/pid" ] && owner=$(cat "$lock/pid" 2>/dev/null); }
        case "$owner" in
                ''|*[!0-9]*) ;;
                *)
                        if kill -0 "$owner" 2>/dev/null; then
                                sa_err "A statistics snapshot is already running (PID $owner)"
                                return 1
                        fi
                        ;;
        esac
        rm -f "$lock/pid" 2>/dev/null
        rmdir "$lock" 2>/dev/null || { sa_err 'Could not recover stale statistics lock'; return 1; }
        mkdir "$lock" 2>/dev/null || { sa_err 'Another statistics snapshot started concurrently'; return 1; }
        printf '%s\n' "$$" > "$lock/pid" || { rm -f "$lock/pid"; rmdir "$lock" 2>/dev/null; return 1; }
        SA_STATS_LOCK_HELD=1
}
sa_stats_lock_release() {
        [ "${SA_STATS_LOCK_HELD:-0}" = 1 ] || return 0
        lock="$SA_RUNTIME_DIR/statistics.lock"
        owner=''
        [ -r "$lock/pid" ] && owner=$(cat "$lock/pid" 2>/dev/null)
        if [ "$owner" = "$$" ]; then
                rm -f "$lock/pid"
                rmdir "$lock" 2>/dev/null || :
        fi
        SA_STATS_LOCK_HELD=0
}
sa_valid_id() { case "$1" in ''|*[!A-Za-z0-9_-]*) return 1;; esac; [ ${#1} -le 48 ]; }
sa_hash_file() {
        if command -v sha256sum >/dev/null 2>&1; then
                sha256sum "$1" | awk '{print tolower($1)}'
        elif busybox sha256sum "$1" >/dev/null 2>&1; then
                busybox sha256sum "$1" | awk '{print tolower($1)}'
        elif command -v openssl >/dev/null 2>&1; then
                openssl dgst -sha256 "$1" | awk '{print tolower($NF)}'
        else
                return 1
        fi
}
sa_file_bytes() { wc -c < "$1" | tr -d ' '; }
sa_file_lines() { wc -l < "$1" | tr -d ' '; }
sa_normalize_file() {
        action="$1"; input="$2"; output="$3"
        awk -v default_action="$action" -f "$SA_LIB_DIR/normalize.awk" "$input" > "$output"
}
sa_all_dnsmasq_sections() {
        [ -r "$SA_DHCP_CONFIG" ] || return 1
        uci -q show dhcp 2>/dev/null | sed -n 's/^dhcp\.\([^.=]*\)=dnsmasq$/\1/p'
}
sa_dnsmasq_section() {
        all_sections=$(sa_all_dnsmasq_sections) || return 1
        configured=$(sa_cfg dnsmasq_section)
        if [ -n "$configured" ]; then
                case "$configured" in *[!A-Za-z0-9_]* )
                        sa_err 'Configured dnsmasq section name contains unsupported characters'
                        return 1
                        ;;
                esac
                if printf '%s\n' "$all_sections" | grep -Fqx "$configured"; then
                        printf '%s\n' "$configured"
                        return 0
                fi
                sa_err "Configured dnsmasq section '$configured' does not exist or is not a dnsmasq section"
                return 1
        fi
        printf '%s\n' "$all_sections" | sed -n '1,2p'
}
sa_dnsmasq_confdir_for() {
        section="$1"
        dir=$(uci -q get "dhcp.$section.confdir" 2>/dev/null)
        [ -n "$dir" ] || dir="/tmp/dnsmasq.$section.d"
        case "$dir" in /*) :;; *) return 1;; esac
        # OpenWrt accepts comma-separated confdirs. The first one is sufficient
        # for our uniquely named fragment; do not rewrite the UCI option.
        dir=${dir%%,*}
        [ -n "$dir" ] || return 1
        printf '%s\n' "$dir"
}
sa_unbound_respip_enabled() {
        [ -r "$SA_UNBOUND_ACTIVE_CONF" ] || return 1
        modules=$(sed -n 's/^[[:space:]]*module-config:[[:space:]]*"\{0,1\}\([^"]*\).*/\1/p' "$SA_UNBOUND_ACTIVE_CONF" | sed -n '1p')
        [ -n "$modules" ] || return 1
        printf '%s\n' "$modules" | grep -Eq '(^|[[:space:]])respip([[:space:]]|$)'
}

sa_unbound_rpz_owned() {
        [ -f "$1" ] || return 1
        first=''
        IFS= read -r first < "$1" || :
        [ "$first" = "$SA_UNBOUND_RPZ_MARKER" ]
}

sa_unbound_rpz_configured() {
        file="$1"
        [ -f "$file" ] || return 1
        grep -Fqx "  name: \"$SA_UNBOUND_RPZ_NAME\"" "$file" &&
        grep -Fqx "  zonefile: \"$SA_UNBOUND_RPZ_FILE\"" "$file"
}

sa_unbound_adapter_available() {
        [ -x "$SA_UNBOUND_INIT" ] || return 1
        command -v "$SA_UNBOUND_CHECKCONF" >/dev/null 2>&1 || return 1
        [ -r "$SA_UNBOUND_DEFAULTS" ] && [ -r "$SA_UNBOUND_GENERATOR" ] || return 1
        # Only integrate with the OpenWrt UCI generator whose documented
        # unbound_ext.conf include is copied into /var/lib/unbound.
        grep -q 'UB_EXT_CONF=.*unbound_ext.conf' "$SA_UNBOUND_DEFAULTS" || return 1
        grep -q 'include:.*UB_EXT_CONF' "$SA_UNBOUND_GENERATOR" || return 1
        return 0
}

sa_unbound_state() {
        sa_unbound_adapter_available || { sa_err 'Unbound adapter requires the OpenWrt UCI integration with unbound_ext.conf support and unbound-checkconf'; return 1; }
        "$SA_UNBOUND_INIT" enabled >/dev/null 2>&1 || { sa_err 'Unbound service is not enabled'; return 1; }
        command -v pidof >/dev/null 2>&1 && pidof unbound >/dev/null 2>&1 || { sa_err 'Unbound is not running'; return 1; }
        manual=$(uci -q get unbound.@unbound[0].manual_conf 2>/dev/null)
        [ "$manual" != 1 ] || { sa_err 'Unbound manual_conf mode is not supported by this adapter'; return 1; }
        port=$(uci -q get unbound.@unbound[0].listen_port 2>/dev/null); [ -n "$port" ] || port=53
        [ "$port" = 53 ] || { sa_err "Unbound listens on port $port; direct client-facing filtering requires port 53"; return 1; }
        [ -d "$SA_UNBOUND_ETC" ] && [ -d "$SA_UNBOUND_VARDIR" ] || { sa_err 'Unbound configuration directories are missing'; return 1; }
        [ ! -L "$SA_UNBOUND_EXT" ] || { sa_err 'Refusing to manage a symlinked unbound_ext.conf'; return 1; }
        [ ! -e "$SA_UNBOUND_EXT" ] || [ -f "$SA_UNBOUND_EXT" ] || { sa_err 'unbound_ext.conf exists but is not a regular file'; return 1; }
        [ ! -L "$SA_UNBOUND_RPZ" ] || { sa_err 'Refusing to manage a symlinked Unbound RPZ file'; return 1; }
        [ ! -e "$SA_UNBOUND_RPZ" ] || [ -f "$SA_UNBOUND_RPZ" ] || { sa_err 'Unbound RPZ path exists but is not a regular file'; return 1; }
        [ ! -L "$SA_UNBOUND_ACTIVE_RPZ" ] || { sa_err 'Refusing to manage a symlinked runtime RPZ file'; return 1; }
        [ ! -e "$SA_UNBOUND_ACTIVE_RPZ" ] || [ -f "$SA_UNBOUND_ACTIVE_RPZ" ] || { sa_err 'Runtime RPZ path exists but is not a regular file'; return 1; }
        "$SA_UNBOUND_CHECKCONF" "$SA_UNBOUND_ACTIVE_CONF" >/dev/null 2>&1 || { sa_err 'The active Unbound configuration does not pass unbound-checkconf'; return 1; }
        SA_RESOLVER_KIND=unbound
        SA_RESOLVER_TARGET=$SA_UNBOUND_EXT
        SA_RESOLVER_PORT=$port
        return 0
}

sa_reload_unbound() {
        "$SA_UNBOUND_INIT" restart >/dev/null 2>&1 || return 1
        command -v pidof >/dev/null 2>&1 && pidof unbound >/dev/null 2>&1 || return 1
        [ -f "$SA_UNBOUND_EXT" ] && [ -f "$SA_UNBOUND_ACTIVE_EXT" ] || return 1
        cmp -s "$SA_UNBOUND_EXT" "$SA_UNBOUND_ACTIVE_EXT" || return 1
        grep -Fqx "include: $SA_UNBOUND_ACTIVE_EXT" "$SA_UNBOUND_ACTIVE_CONF" || return 1
        if sa_unbound_rpz_configured "$SA_UNBOUND_EXT"; then
                sa_unbound_rpz_owned "$SA_UNBOUND_RPZ" || return 1
                sa_unbound_rpz_owned "$SA_UNBOUND_ACTIVE_RPZ" || return 1
                cmp -s "$SA_UNBOUND_RPZ" "$SA_UNBOUND_ACTIVE_RPZ" || return 1
                sa_unbound_respip_enabled || return 1
        elif [ -e "$SA_UNBOUND_ACTIVE_RPZ" ] || [ -L "$SA_UNBOUND_ACTIVE_RPZ" ]; then
                sa_unbound_rpz_owned "$SA_UNBOUND_ACTIVE_RPZ" || return 1
                rm -f "$SA_UNBOUND_ACTIVE_RPZ" || return 1
        fi
        "$SA_UNBOUND_CHECKCONF" "$SA_UNBOUND_ACTIVE_CONF" >/dev/null 2>&1 || return 1
        return 0
}

sa_smartdns_process_running() {
        process_name=${SA_SMARTDNS_BIN##*/}
        command -v pidof >/dev/null 2>&1 && pidof "$process_name" >/dev/null 2>&1
}

sa_smartdns_adapter_available() {
        [ -x "$SA_SMARTDNS_INIT" ] || return 1
        command -v "$SA_SMARTDNS_BIN" >/dev/null 2>&1 || return 1
        # Restrict support to the OpenWrt package integration that always
        # includes /etc/smartdns/custom.conf in its generated active config.
        grep -Fq 'SMARTDNS_CONF_DIR="/etc/smartdns"' "$SA_SMARTDNS_INIT" || return 1
        grep -Fq 'SMARTDNS_VAR_CONF_DIR="/var/etc/smartdns"' "$SA_SMARTDNS_INIT" || return 1
        grep -Fq 'CUSTOM_CONF="$SMARTDNS_CONF_DIR/custom.conf"' "$SA_SMARTDNS_INIT" || return 1
        grep -Fq 'echo "conf-file $CUSTOM_CONF"' "$SA_SMARTDNS_INIT" || return 1
        return 0
}

sa_smartdns_state() {
        sa_smartdns_adapter_available || { sa_err 'SmartDNS adapter requires the OpenWrt SmartDNS init integration with the custom.conf include'; return 1; }
        sections=$(uci -q show smartdns 2>/dev/null | sed -n 's/^smartdns\.\([^.=]*\)=smartdns$/\1/p')
        section_count=$(printf '%s\n' "$sections" | sed '/^$/d' | wc -l | tr -d ' ')
        [ "${section_count:-0}" -eq 1 ] || { sa_err "SmartDNS adapter requires one unambiguous UCI smartdns instance; found ${section_count:-0}"; return 1; }
        section=$(printf '%s\n' "$sections" | head -n1)
        enabled=$(uci -q get "smartdns.$section.enabled" 2>/dev/null)
        [ "$enabled" = 1 ] || { sa_err 'SmartDNS service is not enabled in UCI'; return 1; }
        port=$(uci -q get "smartdns.$section.port" 2>/dev/null); [ -n "$port" ] || port=53
        [ "$port" = 53 ] || { sa_err "SmartDNS listens on port $port; direct client-facing filtering requires port 53"; return 1; }
        auto_dns=$(uci -q get "smartdns.$section.auto_set_dnsmasq" 2>/dev/null); [ -n "$auto_dns" ] || auto_dns=1
        [ "$auto_dns" = 1 ] || { sa_err 'SmartDNS auto_set_dnsmasq is disabled; the adapter cannot verify network-wide client DNS delivery'; return 1; }
        # The upstream OpenWrt SmartDNS init integration redirects the primary
        # dnsmasq DNS service and advertises the router LAN address through
        # the default lan DHCP section. Verify that exact managed state rather
        # than assuming a SmartDNS process automatically protects LAN clients.
        dhcp_sections=$(sa_all_dnsmasq_sections 2>/dev/null)
        dhcp_section_count=$(printf '%s\n' "$dhcp_sections" | sed '/^$/d' | wc -l | tr -d ' ')
        [ "${dhcp_section_count:-0}" -eq 1 ] || { sa_err 'SmartDNS network-wide mode requires one unambiguous OpenWrt dnsmasq DHCP frontend'; return 1; }
        dhcp_section=$(printf '%s\n' "$dhcp_sections" | head -n1)
        dhcp_dns_port=$(uci -q get "dhcp.$dhcp_section.port" 2>/dev/null); [ -n "$dhcp_dns_port" ] || dhcp_dns_port=53
        [ "$dhcp_dns_port" = 0 ] || { sa_err 'SmartDNS is not confirmed as the client-facing DNS resolver: the managed dnsmasq DNS port is not disabled'; return 1; }
        lan_ip=$(uci -q get network.lan.ipaddr 2>/dev/null | sed 's|/.*||')
        [ -n "$lan_ip" ] || { sa_err 'The standard SmartDNS integration requires a configured IPv4 network.lan address for DHCP DNS advertisement'; return 1; }
        dhcp_options=$(uci -q get dhcp.lan.dhcp_option 2>/dev/null)
        printf '%s\n' "$dhcp_options" | tr ' ' '\n' | grep -Fqx "6,$lan_ip" || { sa_err 'DHCP lan does not advertise the router DNS address configured by the SmartDNS integration'; return 1; }
        # odhcpd advertises its local interface address as DNS by default.
        # Refuse custom DNS lists because they may point IPv6 clients around
        # SmartDNS, and verify that SmartDNS actually listens on IPv6 whenever
        # the LAN advertises DNS through RA or DHCPv6.
        ipv6_dns_list=$(uci -q get dhcp.lan.dns 2>/dev/null)
        [ -z "$ipv6_dns_list" ] || { sa_err 'Custom DHCPv6/RA DNS servers are configured on lan; cannot verify that IPv6 clients use SmartDNS'; return 1; }
        dns_service=$(uci -q get dhcp.lan.dns_service 2>/dev/null); [ -n "$dns_service" ] || dns_service=1
        ra_mode=$(uci -q get dhcp.lan.ra 2>/dev/null); [ -n "$ra_mode" ] || ra_mode=disabled
        ra_dns=$(uci -q get dhcp.lan.ra_dns 2>/dev/null); [ -n "$ra_dns" ] || ra_dns=1
        dhcpv6_mode=$(uci -q get dhcp.lan.dhcpv6 2>/dev/null); [ -n "$dhcpv6_mode" ] || dhcpv6_mode=disabled
        case "$ra_mode:$dhcpv6_mode" in
                relay:*|hybrid:*|*:relay|*:hybrid)
                        sa_err 'odhcpd relay/hybrid mode can advertise upstream IPv6 DNS; SmartDNS IPv6 delivery cannot be verified safely'
                        return 1
                        ;;
        esac
        SA_SMARTDNS_IPV6_HANDOFF=not-advertised
        if { [ "$ra_mode" = server ] && [ "$ra_dns" != 0 ]; } || [ "$dhcpv6_mode" = server ]; then
                [ "$dns_service" != 0 ] || { sa_err 'odhcpd DNS service is disabled while IPv6 DNS advertisement is enabled'; return 1; }
                ipv6_server=$(uci -q get "smartdns.$section.ipv6_server" 2>/dev/null); [ -n "$ipv6_server" ] || ipv6_server=1
                [ "$ipv6_server" = 1 ] || { sa_err 'IPv6 DNS is advertised on lan but SmartDNS IPv6 listening is disabled'; return 1; }
                SA_SMARTDNS_IPV6_HANDOFF=verified
        fi
        "$SA_SMARTDNS_INIT" enabled >/dev/null 2>&1 || { sa_err 'SmartDNS service is not enabled'; return 1; }
        sa_smartdns_process_running || { sa_err 'SmartDNS is not running'; return 1; }
        [ -r "$SA_SMARTDNS_ACTIVE_CONF" ] || { sa_err 'SmartDNS generated active configuration is missing'; return 1; }
        grep -Fqx "conf-file $SA_SMARTDNS_CUSTOM" "$SA_SMARTDNS_ACTIVE_CONF" || { sa_err 'SmartDNS active configuration does not include the supported custom.conf path'; return 1; }
        [ ! -L "$SA_SMARTDNS_CUSTOM" ] || { sa_err 'Refusing to manage a symlinked SmartDNS custom.conf'; return 1; }
        [ ! -e "$SA_SMARTDNS_CUSTOM" ] || [ -f "$SA_SMARTDNS_CUSTOM" ] || { sa_err 'SmartDNS custom.conf exists but is not a regular file'; return 1; }
        SA_SMARTDNS_SECTION=$section
        SA_RESOLVER_KIND=smartdns
        SA_RESOLVER_TARGET=$SA_SMARTDNS_CUSTOM
        SA_RESOLVER_PORT=53
        return 0
}

sa_reload_smartdns() {
        "$SA_SMARTDNS_INIT" restart >/dev/null 2>&1 || return 1
        attempt=0
        while [ "$attempt" -lt 5 ]; do
                if sa_smartdns_process_running \
                        && [ -r "$SA_SMARTDNS_ACTIVE_CONF" ] \
                        && grep -Fqx "conf-file $SA_SMARTDNS_CUSTOM" "$SA_SMARTDNS_ACTIVE_CONF"; then
                        return 0
                fi
                attempt=$((attempt + 1))
                sleep 1
        done
        return 1
}

sa_smartdns_markers_valid() {
        [ -f "$1" ] || return 0
        awk -v begin="$SA_SMARTDNS_BEGIN" -v end="$SA_SMARTDNS_END" '
          $0 == begin { if (inside || seen) bad=1; inside=1; seen=1; next }
          $0 == end { if (!inside || ended) bad=1; inside=0; ended=1; next }
          END { if (inside || bad) exit 1 }
        ' "$1"
}

sa_smartdns_strip_managed() {
        input="$1"; output="$2"
        if [ -f "$input" ]; then
                awk -v begin="$SA_SMARTDNS_BEGIN" -v end="$SA_SMARTDNS_END" '
                  $0 == begin { skip=1; next }
                  $0 == end { skip=0; next }
                  !skip { print }
                ' "$input" > "$output"
        else
                : > "$output"
        fi
}

sa_detect_dnsmasq() {
        resolver=$(sa_cfg resolver); [ -n "$resolver" ] || resolver=auto
        printf 'resolver_requested=%s\n' "$resolver"
        if command -v "$SA_DNSMASQ_BIN" >/dev/null 2>&1; then
                printf 'dnsmasq_adapter=available\n'
                "$SA_DNSMASQ_BIN" --version 2>&1 | sed -n '1,2p'
                "$SA_DNSMASQ_BIN" --version 2>&1 | grep -q 'IPv6' && printf 'dnsmasq_ipv6=1\n' || printf 'dnsmasq_ipv6=0\n'
                "$SA_DNSMASQ_BIN" --test --conf-file=/dev/null >/dev/null 2>&1 && printf 'dnsmasq_config_test=1\n' || printf 'dnsmasq_config_test=0\n'
        else
                printf 'dnsmasq_adapter=unavailable\n'
        fi
        if sa_unbound_adapter_available; then
                printf 'unbound_adapter=available\n'
                manual=$(uci -q get unbound.@unbound[0].manual_conf 2>/dev/null)
                port=$(uci -q get unbound.@unbound[0].listen_port 2>/dev/null); [ -n "$port" ] || port=53
                printf 'unbound_manual_conf=%s\nunbound_port=%s\n' "${manual:-0}" "$port"
                if "$SA_UNBOUND_INIT" enabled >/dev/null 2>&1 && pidof unbound >/dev/null 2>&1; then
                        printf 'unbound_runtime=running\n'
                else
                        printf 'unbound_runtime=not-running-or-disabled\n'
                fi
        else
                printf 'unbound_adapter=unavailable\n'
        fi
        if sa_smartdns_adapter_available; then
                printf 'smartdns_adapter=available\n'
                sections=$(uci -q show smartdns 2>/dev/null | sed -n 's/^smartdns\.\([^.=]*\)=smartdns$/\1/p')
                section_count=$(printf '%s\n' "$sections" | sed '/^$/d' | wc -l | tr -d ' ')
                printf 'smartdns_instances=%s\n' "${section_count:-0}"
                if [ "${section_count:-0}" -eq 1 ]; then
                        section=$(printf '%s\n' "$sections" | head -n1)
                        port=$(uci -q get "smartdns.$section.port" 2>/dev/null); [ -n "$port" ] || port=53
                        auto_dns=$(uci -q get "smartdns.$section.auto_set_dnsmasq" 2>/dev/null); [ -n "$auto_dns" ] || auto_dns=1
                        printf 'smartdns_port=%s\nsmartdns_auto_set_dnsmasq=%s\n' "$port" "$auto_dns"
                fi
                if "$SA_SMARTDNS_INIT" enabled >/dev/null 2>&1 && sa_smartdns_process_running; then
                        printf 'smartdns_runtime=running\n'
                else
                        printf 'smartdns_runtime=not-running-or-disabled\n'
                fi
                if sa_smartdns_state >/dev/null 2>&1; then
                        printf 'smartdns_ipv6_handoff=%s\n' "$SA_SMARTDNS_IPV6_HANDOFF"
                else
                        printf 'smartdns_ipv6_handoff=unverified\n'
                fi
        elif command -v "$SA_SMARTDNS_BIN" >/dev/null 2>&1; then
                printf 'smartdns_adapter=unsupported-init-integration\n'
        else
                printf 'smartdns_adapter=unavailable\n'
        fi
        all_sections=$(sa_all_dnsmasq_sections 2>/dev/null)
        configured_n=$(printf '%s\n' "$all_sections" | sed '/^$/d' | wc -l | tr -d ' ')
        sections=$(sa_dnsmasq_section 2>/dev/null)
        selected_n=$(printf '%s\n' "$sections" | sed '/^$/d' | wc -l | tr -d ' ')
        printf 'uci_dnsmasq_sections=%s\n' "${configured_n:-0}"
        if [ -n "$(sa_cfg dnsmasq_section)" ]; then printf 'dnsmasq_selection=explicit\n'; else printf 'dnsmasq_selection=automatic\n'; fi
        if [ "${selected_n:-0}" -eq 1 ]; then
                section=$(printf '%s\n' "$sections" | head -n1)
                dns_port=$(uci -q get "dhcp.$section.port" 2>/dev/null); [ -n "$dns_port" ] || dns_port=53
                printf 'dnsmasq_section=%s\ndnsmasq_port=%s\n' "$section" "$dns_port"
                if [ "$dns_port" = 53 ]; then printf 'dnsmasq_client_dns_port=standard\n'; else printf 'dnsmasq_client_dns_port=nonstandard\n'; fi
                printf 'dnsmasq_confdir=%s\n' "$(sa_dnsmasq_confdir_for "$section" 2>/dev/null)"
        else
                printf 'dnsmasq_selected_instances=%s\n' "${selected_n:-0}"
        fi
        if command -v uclient-fetch >/dev/null 2>&1; then printf 'downloader=uclient-fetch\n'
        elif command -v wget >/dev/null 2>&1; then printf 'downloader=wget\n'
        elif command -v curl >/dev/null 2>&1; then printf 'downloader=curl\n'
        else printf 'downloader=none\n'; fi
        if [ -s /etc/ssl/certs/ca-certificates.crt ] || [ -s /etc/ssl/cert.pem ] || [ -s /etc/ssl/certs/ca-bundle.crt ]; then
                printf 'tls_ca_bundle=present\n'
        else
                printf 'tls_ca_bundle=not-detected\n'
        fi
        if sa_hash_file /dev/null >/dev/null 2>&1; then printf 'sha256=1\n'; else printf 'sha256=0\n'; fi
}

sa_wan_ready() {
        require=$(sa_cfg require_wan)
        [ "$require" = 1 ] || return 0
        interface=$(sa_cfg wan_interface)
        [ -n "$interface" ] || interface=wan
        sa_valid_id "$interface" || { sa_err 'Configured WAN interface name is invalid'; return 1; }
        command -v ifstatus >/dev/null 2>&1 || { sa_err 'WAN requirement is enabled, but ifstatus is unavailable'; return 1; }
        state=$(ifstatus "$interface" 2>/dev/null) || { sa_err "Cannot read network status for interface $interface"; return 1; }
        printf '%s\n' "$state" | grep -Eq '"up"[[:space:]]*:[[:space:]]*true' || { sa_err "WAN interface $interface is not up; refresh skipped"; return 1; }
        return 0
}

sa_download() {
        url="$1"; output="$2"; timeout="$3"; max_bytes="$4"
        case "$url" in https://*|http://*) :;; *) sa_err 'Only http:// and https:// feed URLs are accepted'; return 1;; esac
        case "$url" in *[[:space:]]*) sa_err 'Feed URL must not contain whitespace'; return 1;; esac
        # Enforce a process file-size ceiling when the shell supports ulimit.
        limit_blocks=$(( (max_bytes + 511) / 512 ))
        (
                ulimit -f "$limit_blocks" 2>/dev/null || :
                if command -v curl >/dev/null 2>&1; then
                        curl -fsSL --connect-timeout "$timeout" --max-time "$timeout" --max-filesize "$max_bytes" -o "$output" "$url"
                elif command -v uclient-fetch >/dev/null 2>&1; then
                        uclient-fetch -T "$timeout" -O "$output" "$url"
                elif command -v wget >/dev/null 2>&1; then
                        wget -T "$timeout" -O "$output" "$url"
                else
                        exit 127
                fi
        ) || return 1
        bytes=$(sa_file_bytes "$output")
        sa_uint "$bytes" || return 1
        [ "$bytes" -le "$max_bytes" ] || { sa_err "Feed exceeds maximum size ($bytes > $max_bytes bytes)"; return 1; }
        [ "$bytes" -gt 0 ] || { sa_err 'Downloaded feed is empty'; return 1; }
        return 0
}
sa_reload_dnsmasq() {
        if [ ! -x "$SA_DNSMASQ_INIT" ]; then return 1; fi
        "$SA_DNSMASQ_INIT" reload >/dev/null 2>&1 || "$SA_DNSMASQ_INIT" restart >/dev/null 2>&1 || return 1
        if command -v pidof >/dev/null 2>&1 && [ "$SA_DNSMASQ_BIN" = dnsmasq ]; then
                pidof dnsmasq >/dev/null 2>&1 || "$SA_DNSMASQ_INIT" restart >/dev/null 2>&1 || return 1
                pidof dnsmasq >/dev/null 2>&1
                return $?
        fi
        return 0
}
sa_atomic_replace() {
        source_file="$1"; destination="$2"; mode="${3:-600}"
        temp="$destination.tmp.$$"
        ( umask 077; set -C; cat "$source_file" > "$temp" ) || { rm -f "$temp"; return 1; }
        chmod "$mode" "$temp" 2>/dev/null || { rm -f "$temp"; return 1; }
        mv -f "$temp" "$destination" || { rm -f "$temp"; return 1; }
}

sa_owned_file() {
        [ -f "$1" ] && IFS= read -r first < "$1" && [ "$first" = "$SA_MARKER" ]
}

sa_crontab_markers_valid() {
        awk '
          /^# BEGIN STEALTH-ADBLOCK MANAGED$/ {
                if (inside || seen) bad=1
                inside=1; seen=1; next
          }
          /^# END STEALTH-ADBLOCK MANAGED$/ {
                if (!inside || ended) bad=1
                inside=0; ended=1; next
          }
          END { if (inside || bad) exit 1 }
        ' "$1"
}

sa_scheduler_notify() {
        # BusyBox crond reloads named crontabs listed in its cron.update queue.
        # Append one short line instead of replacing the queue: unrelated
        # packages may add their own usernames concurrently.
        cron_dir=$(dirname "$SA_CRONTAB")
        update_file="$cron_dir/cron.update"
        [ ! -L "$update_file" ] || { sa_err 'Refusing to write through a symlinked cron.update queue'; return 1; }
        if [ -f "$update_file" ] && grep -Fxq root "$update_file"; then
                return 0
        fi
        ( umask 077; printf 'root\n' >> "$update_file" ) || { sa_err 'Could not queue root crontab reload'; return 1; }
}

sa_schedule_update() {
	[ "$(sa_cfg enabled)" = 1 ] || { sa_schedule_remove || return 1; return 0; }
	refresh_expr=''
	if [ "$(sa_cfg paused)" != 1 ]; then
		interval=$(sa_cfg refresh_interval); sa_uint "$interval" || interval=28800
		if [ "$interval" -lt 60 ] || [ $((interval % 60)) -ne 0 ]; then
			sa_err 'Refresh interval must be at least 60 seconds and divisible by 60'; return 1
		fi
		minutes=$((interval / 60))
		if [ "$minutes" -lt 60 ]; then
			if [ $((60 % minutes)) -ne 0 ]; then
				sa_err 'Sub-hour refresh intervals must divide evenly into 60 minutes for cron scheduling'
				return 1
			fi
			refresh_expr="*/$minutes * * * *"
		elif [ "$minutes" -le 1380 ] && [ $((minutes % 60)) -eq 0 ]; then
			hours=$((minutes / 60))
			if [ $((24 % hours)) -ne 0 ]; then
				sa_err 'Whole-hour refresh intervals must divide evenly into 24 hours for cron scheduling'
				return 1
			fi
			refresh_expr="0 */$hours * * *"
		elif [ "$minutes" -eq 1440 ]; then
			refresh_expr='0 0 * * *'
		else
			sa_err 'This cron implementation cannot represent the configured interval; automatic refresh not installed'
			return 1
		fi
	fi
	stats_expr=''
        _stats_resolver=$(cat "$SA_DATA_DIR/active-resolver" 2>/dev/null) || _stats_resolver=
        _stats_supported=0
        if [ "$_stats_resolver" = unbound ]; then
                _stats_supported=1
        elif [ "$_stats_resolver" = dnsmasq ] && sa_dnsmasq_query_logging_enabled; then
                _stats_supported=1
        fi
	if [ "$(sa_cfg statistics_enabled)" = 1 ] && [ "$_stats_supported" = 1 ]; then
		stats_minutes=$(sa_cfg statistics_interval_minutes); sa_uint "$stats_minutes" || stats_minutes=60
		if [ "$stats_minutes" -lt 60 ] || [ "$stats_minutes" -gt 1440 ] || [ $((stats_minutes % 60)) -ne 0 ]; then
			sa_err 'Statistics interval must be a whole number of hours from 1 to 24'; return 1
		fi
		stats_hours=$((stats_minutes / 60))
		if [ $((24 % stats_hours)) -ne 0 ]; then
			sa_err 'Statistics intervals must divide evenly into 24 hours for cron scheduling'; return 1
		fi
		if [ "$stats_hours" -eq 24 ]; then stats_expr='0 0 * * *'
		elif [ "$stats_hours" -eq 1 ]; then stats_expr='0 * * * *'
		else stats_expr="0 */$stats_hours * * *"; fi
	fi
	[ -n "$refresh_expr" ] || [ -n "$stats_expr" ] || { sa_schedule_remove || return 1; return 0; }
        mkdir -p "$(dirname "$SA_CRONTAB")" || return 1
        tmp="$SA_CRONTAB.stealth-adblock.$$"
        if [ -f "$SA_CRONTAB" ]; then
                if ! sa_crontab_markers_valid "$SA_CRONTAB"; then
                        sa_err 'Existing crontab has malformed or duplicate Stealth Suite markers; refusing to rewrite it'
                        return 1
                fi
                awk '
                  /^# BEGIN STEALTH-ADBLOCK MANAGED$/ { skip=1; next }
                  /^# END STEALTH-ADBLOCK MANAGED$/ { skip=0; next }
                  !skip { print }
                ' "$SA_CRONTAB" > "$tmp" || return 1
        else
                : > "$tmp"
        fi
        {
                cat "$tmp"
                [ ! -s "$tmp" ] || printf '\n'
                printf '%s\n' '# BEGIN STEALTH-ADBLOCK MANAGED'
			[ -z "$refresh_expr" ] || printf '%s\n' "$refresh_expr /usr/sbin/stealth-adblock refresh >/dev/null 2>&1"
			[ -z "$stats_expr" ] || printf '%s\n' "$stats_expr /usr/sbin/stealth-adblock stats snapshot >/dev/null 2>&1"
                printf '%s\n' '# END STEALTH-ADBLOCK MANAGED'
        } > "$tmp.new" || { rm -f "$tmp" "$tmp.new"; return 1; }
        chmod 600 "$tmp.new" 2>/dev/null || :
        mv -f "$tmp.new" "$SA_CRONTAB" || { rm -f "$tmp" "$tmp.new"; return 1; }
        rm -f "$tmp"
        sa_scheduler_notify || { sa_err 'Updated crontab but could not queue an immediate BusyBox crond reload'; return 1; }
}

sa_schedule_remove() {
        [ -f "$SA_CRONTAB" ] || { sa_scheduler_notify; return $?; }
        if ! sa_crontab_markers_valid "$SA_CRONTAB"; then
                sa_err 'Existing crontab has malformed or duplicate Stealth Suite markers; refusing to rewrite it'
                return 1
        fi
        tmp="$SA_CRONTAB.stealth-adblock-remove.$$"
        awk '
          /^# BEGIN STEALTH-ADBLOCK MANAGED$/ { skip=1; next }
          /^# END STEALTH-ADBLOCK MANAGED$/ { skip=0; next }
          !skip { print }
        ' "$SA_CRONTAB" > "$tmp" || return 1
        if [ -s "$tmp" ]; then
                chmod 600 "$tmp" 2>/dev/null || :
                mv -f "$tmp" "$SA_CRONTAB" || { rm -f "$tmp"; return 1; }
        else
                rm -f "$SA_CRONTAB" "$tmp"
        fi
        sa_scheduler_notify || { sa_err 'Removed managed crontab entries but could not queue an immediate BusyBox crond reload'; return 1; }
}
