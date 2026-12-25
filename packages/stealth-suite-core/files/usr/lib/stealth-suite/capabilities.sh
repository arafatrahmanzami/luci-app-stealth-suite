#!/bin/sh

ss_capabilities() {
        # Presence of a binary is not proof that a kernel feature is usable.
        has_fw4=0; has_nft=0; has_ip=0; has_ubus=0; has_uci=0
        has_dnsmasq=0; has_unbound=0; has_smartdns=0; has_pbr=0; has_luci_pbr=0
        has_mwan3=0; has_mwan4=0; has_crowdsec=0; has_iwinfo=0; has_iw=0
        has_tc=0; has_sysctl=0
        ss_has fw4 && has_fw4=1
        ss_has nft && has_nft=1
        ss_has ip && has_ip=1
        ss_has ubus && has_ubus=1
        ss_has uci && has_uci=1
        if ss_package_installed dnsmasq || ss_package_installed dnsmasq-full || ss_has dnsmasq; then has_dnsmasq=1; fi
        ss_package_installed unbound && has_unbound=1
        ss_package_installed smartdns && has_smartdns=1
        ss_package_installed pbr && has_pbr=1
        ss_package_installed luci-app-pbr && has_luci_pbr=1
        ss_package_installed mwan3 && has_mwan3=1
        ss_package_installed mwan4 && has_mwan4=1
        if ss_package_installed crowdsec-firewall-bouncer-nftables || ss_package_installed crowdsec-firewall-bouncer; then has_crowdsec=1; fi
        ss_has iwinfo && has_iwinfo=1
        ss_has iw && has_iw=1
        ss_has tc && has_tc=1
        ss_has "$SS_SYSCTL_BIN" && has_sysctl=1

        if [ "${1:-text}" = "json" ]; then
                printf '{'
                printf '"fw4":%s,' "$(ss_bool "$has_fw4")"
                printf '"nft":%s,' "$(ss_bool "$has_nft")"
                printf '"ip":%s,' "$(ss_bool "$has_ip")"
                printf '"ubus":%s,' "$(ss_bool "$has_ubus")"
                printf '"uci":%s,' "$(ss_bool "$has_uci")"
                printf '"dnsmasq":%s,' "$(ss_bool "$has_dnsmasq")"
                printf '"unbound":%s,' "$(ss_bool "$has_unbound")"
                printf '"smartdns":%s,' "$(ss_bool "$has_smartdns")"
                printf '"pbr":%s,' "$(ss_bool "$has_pbr")"
                printf '"luci_app_pbr":%s,' "$(ss_bool "$has_luci_pbr")"
                printf '"mwan3":%s,' "$(ss_bool "$has_mwan3")"
                printf '"mwan4":%s,' "$(ss_bool "$has_mwan4")"
                printf '"crowdsec":%s,' "$(ss_bool "$has_crowdsec")"
                printf '"iwinfo":%s,' "$(ss_bool "$has_iwinfo")"
                printf '"iw":%s,' "$(ss_bool "$has_iw")"
                printf '"tc":%s,' "$(ss_bool "$has_tc")"
                printf '"sysctl":%s' "$(ss_bool "$has_sysctl")"
                printf '}\n'
                return 0
        fi

        printf '%-18s %-12s\n' 'Capability' 'Detected'
        printf '%-18s %-12s\n' '------------------' '------------'
        for pair in \
                "firewall4:$has_fw4" "nftables:$has_nft" "iproute2:$has_ip" \
                "ubus:$has_ubus" "uci:$has_uci" "dnsmasq:$has_dnsmasq" \
                "unbound:$has_unbound" "smartdns:$has_smartdns" "pbr:$has_pbr" "luci_app_pbr:$has_luci_pbr" \
                "mwan3:$has_mwan3" "mwan4:$has_mwan4" "crowdsec:$has_crowdsec" \
                "iwinfo:$has_iwinfo" "iw:$has_iw" "tc_qos:$has_tc" "sysctl:$has_sysctl"; do
                name=${pair%%:*}; value=${pair#*:}
                [ "$value" = "1" ] && state=yes || state=no
                printf '%-18s %-12s\n' "$name" "$state"
        done
        if [ "$has_mwan3" = 1 ] && [ "$has_mwan4" = 1 ]; then
                printf '\nCONFLICT: both mwan3 and mwan4 packages are installed. Do not operate both as WAN managers.\n'
        fi
}


# Read-only CrowdSec coexistence inventory. The bouncer owns its configuration,
# API credentials, sets and nftables tables; Stealth Suite never changes them.
ss_crowdsec_process_state() {
        _scp_name=$1
        if ss_has pidof; then
                pidof "$_scp_name" >/dev/null 2>&1 && { printf 'running\\n'; return 0; }
                printf 'not_running\\n'
                return 0
        fi
        if ss_has pgrep; then
                pgrep -x "$_scp_name" >/dev/null 2>&1 && { printf 'running\\n'; return 0; }
                printf 'not_running\\n'
                return 0
        fi
        printf 'unknown\\n'
}

ss_crowdsec_default_table_state() {
        _scd_family=$1
        _scd_table=$2
        if ! ss_has nft; then
                printf 'unknown\\n'
        elif nft list table "$_scd_family" "$_scd_table" >/dev/null 2>&1; then
                printf 'present\\n'
        else
                printf 'absent\\n'
        fi
}

ss_crowdsec_inspect() {
        _sci_agent=absent
        _sci_bouncer=absent
        ss_package_installed crowdsec && _sci_agent=installed
        if ss_package_installed crowdsec-firewall-bouncer-nftables ||
           ss_package_installed crowdsec-firewall-bouncer; then
                _sci_bouncer=installed
        fi
        _sci_agent_process=$(ss_crowdsec_process_state crowdsec)
        _sci_bouncer_process=$(ss_crowdsec_process_state crowdsec-firewall-bouncer)
        _sci_ipv4_table=$(ss_crowdsec_default_table_state ip crowdsec)
        _sci_ipv6_table=$(ss_crowdsec_default_table_state ip6 crowdsec6)

        printf 'inspection=read-only\\n'
        printf 'crowdsec_agent_package=%s\\n' "$_sci_agent"
        printf 'crowdsec_bouncer_package=%s\\n' "$_sci_bouncer"
        printf 'crowdsec_agent_process=%s\\n' "$_sci_agent_process"
        printf 'crowdsec_bouncer_process=%s\\n' "$_sci_bouncer_process"
        printf 'crowdsec_default_ipv4_table=%s\\n' "$_sci_ipv4_table"
        printf 'crowdsec_default_ipv6_table=%s\\n' "$_sci_ipv6_table"
        printf 'crowdsec_custom_table_names=not_inspected\\n'
        printf 'crowdsec_managed_vs_set_only_mode=not_inspected\\n'
        printf 'crowdsec_policy_activity=not_verified\\n'
        printf 'api_credentials_read=0\\n'
        printf 'crowdsec_config_modified=0\\n'
        printf 'firewall_modified=0\\n'
        printf 'ownership_note=CrowdSec retains ownership of its configuration, credentials, sets and nftables tables.\\n'
}
