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
