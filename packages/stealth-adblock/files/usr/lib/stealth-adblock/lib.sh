#!/bin/sh
# Shared POSIX-shell functions for Stealth AdBlock.

SA_DATA_DIR=${STEALTH_ADBLOCK_DATA_DIR:-/etc/stealth-adblock}
SA_CACHE_DIR=${STEALTH_ADBLOCK_CACHE_DIR:-$SA_DATA_DIR/cache}
SA_RUNTIME_DIR=${STEALTH_ADBLOCK_RUNTIME_DIR:-/tmp/stealth-adblock}
SA_LIB_DIR=${STEALTH_ADBLOCK_LIB_DIR:-/usr/lib/stealth-adblock}
SA_LOCAL_ALLOW=${STEALTH_ADBLOCK_LOCAL_ALLOW:-$SA_DATA_DIR/local.allow}
SA_LOCAL_BLOCK=${STEALTH_ADBLOCK_LOCAL_BLOCK:-$SA_DATA_DIR/local.block}
SA_TEMP_ALLOW=${STEALTH_ADBLOCK_TEMP_ALLOW:-$SA_DATA_DIR/temporary.allow}
SA_CRONTAB=${STEALTH_ADBLOCK_CRONTAB:-/etc/crontabs/root}
SA_DHCP_CONFIG=${STEALTH_ADBLOCK_DHCP_CONFIG:-/etc/config/dhcp}
SA_DNSMASQ_BIN=${STEALTH_ADBLOCK_DNSMASQ_BIN:-dnsmasq}
SA_DNSMASQ_INIT=${STEALTH_ADBLOCK_DNSMASQ_INIT:-/etc/init.d/dnsmasq}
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
sa_detect_dnsmasq() {
        if command -v "$SA_DNSMASQ_BIN" >/dev/null 2>&1; then
                printf 'resolver_candidate=dnsmasq\ndnsmasq_adapter=available\n'
        elif command -v unbound-checkconf >/dev/null 2>&1 || command -v unbound >/dev/null 2>&1; then
                printf 'resolver_candidate=unbound\ndnsmasq_adapter=unavailable\nunbound_adapter=not-implemented\n'
        elif command -v smartdns >/dev/null 2>&1; then
                printf 'resolver_candidate=smartdns\ndnsmasq_adapter=unavailable\nsmartdns_adapter=not-implemented\n'
        else
                printf 'resolver_candidate=unknown\ndnsmasq_adapter=unavailable\n'
        fi
        if command -v "$SA_DNSMASQ_BIN" >/dev/null 2>&1; then
                "$SA_DNSMASQ_BIN" --version 2>&1 | sed -n '1,2p'
                "$SA_DNSMASQ_BIN" --version 2>&1 | grep -q 'IPv6' && printf 'ipv6=1\n' || printf 'ipv6=0\n'
                "$SA_DNSMASQ_BIN" --test --conf-file=/dev/null >/dev/null 2>&1 && printf 'config_test=1\n' || printf 'config_test=0\n'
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
                printf 'dnsmasq_section=%s\n' "$section"
                printf 'dnsmasq_port=%s\n' "$dns_port"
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

sa_schedule_update() {
        [ "$(sa_cfg enabled)" = 1 ] && [ "$(sa_cfg paused)" != 1 ] || { sa_schedule_remove; return 0; }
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
                expr="*/$minutes * * * *"
        elif [ $((minutes % 60)) -eq 0 ] && [ "$((minutes / 60))" -le 23 ]; then
                hours=$((minutes / 60))
                if [ "$hours" -eq 24 ]; then expr='0 0 * * *'; else expr="0 */$hours * * *"; fi
        elif [ "$minutes" -eq 1440 ]; then
                expr='0 0 * * *'
        else
                sa_err 'This cron implementation cannot represent the configured interval; automatic refresh not installed'
                return 1
        fi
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
                printf '%s\n' "$expr /usr/sbin/stealth-adblock refresh >/dev/null 2>&1"
                printf '%s\n' '# END STEALTH-ADBLOCK MANAGED'
        } > "$tmp.new" || { rm -f "$tmp" "$tmp.new"; return 1; }
        chmod 600 "$tmp.new" 2>/dev/null || :
        mv -f "$tmp.new" "$SA_CRONTAB" || { rm -f "$tmp" "$tmp.new"; return 1; }
        rm -f "$tmp"
}

sa_schedule_remove() {
        [ -f "$SA_CRONTAB" ] || return 0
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
}
