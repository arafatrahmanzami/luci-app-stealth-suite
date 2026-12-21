#!/bin/sh

ss_interfaces() {
        if ss_has ubus; then
                data=$(ubus call network.interface dump 2>/dev/null) || data=
                if [ -n "$data" ]; then
                        printf '%s\n' "$data"
                        return 0
                fi
        fi
        if ss_has ip; then
                printf '%s\n' '[interface fallback: iproute2 output]'
                ip -o link show 2>&1 || :
                printf '\nIPv4 addresses\n'
                ip -o -4 addr show 2>&1 || :
                printf '\nIPv6 addresses\n'
                ip -o -6 addr show 2>&1 || :
                return 0
        fi
        printf 'Interface inventory unavailable: neither ubus network dump nor iproute2 is present.\n'
        return 1
}

ss_firewall_inspect() {
        printf 'Firewall backend\n'
        if ss_has fw4; then
                printf 'fw4: present\n'
                fw4 -V 2>&1 | sed -n '1,2p' || :
        else
                printf 'fw4: absent\n'
        fi
        if ss_has nft; then
                printf 'nftables: present\n'
                nft --version 2>&1 | sed -n '1p' || :
                printf '\nExisting nftables tables (read-only)\n'
                nft list tables 2>&1 || :
        else
                printf 'nftables: absent\n'
        fi
        if ss_has uci; then
                printf '\nFlow offload configuration\n'
                printf 'software: %s\n' "$(uci -q get firewall.@defaults[0].flow_offloading 2>/dev/null || printf 'unset')"
                printf 'hardware: %s\n' "$(uci -q get firewall.@defaults[0].flow_offloading_hw 2>/dev/null || printf 'unset')"
        fi
        printf '\nManaged policy state\n'
        ss_fw_status 2>&1 || printf 'Stealth Suite firewall transaction status unavailable.\n'
}

ss_presence_inspect() {
        printf 'Presence inputs (read-only)\n'
        if ss_has iw; then
                printf '\nWireless devices\n'
                iw dev 2>&1 || :
                printf '\nAssociated stations (driver support varies)\n'
                iw dev 2>&1 | awk '/Interface / {print $2}' | while IFS= read -r dev; do
                        [ -n "$dev" ] && iw dev "$dev" station dump 2>&1 || :
                done
        elif ss_has iwinfo; then
                printf 'iwinfo is present; use the Wireless status page for per-radio associations.\n'
        else
                printf 'Wireless association telemetry unavailable (iw/iwinfo absent).\n'
        fi
        if ss_has ip; then
                printf '\nNeighbor cache (ARP/NDP observations; not authentication)\n'
                ip neigh show 2>&1 || :
        else
                printf 'Neighbor inventory unavailable (iproute2 absent).\n'
        fi
        printf '\nPresence policy enforcement: not active in this core release.\n'
        printf 'MAC/IP/ping observations are not identity proof.\n'
}

# Join read-only DHCP, neighbor and Wi-Fi observations by MAC address. Labels
# are administrator-owned metadata in this package's own UCI config.
ss_devices() (
        ssdi_ip_bin=${STEALTH_SUITE_IP_BIN:-ip}
        ssdi_iw_bin=${STEALTH_SUITE_IW_BIN:-iw}
        ssdi_uci_bin=${STEALTH_SUITE_UCI_BIN:-uci}
        ssdi_lease_file=${STEALTH_SUITE_DHCP_LEASES:-/tmp/dhcp.leases}
        ssdi_arp_file=${STEALTH_SUITE_ARP_TABLE:-/proc/net/arp}
        ssdi_tmp=$(mktemp -d "${TMPDIR:-/tmp}/stealth-suite-devices.XXXXXX") || {
                printf 'Device inventory unavailable: cannot create private scratch directory.\n' >&2
                return 1
        }
        chmod 700 "$ssdi_tmp" 2>/dev/null || :
        trap 'rm -rf "$ssdi_tmp"' 0 HUP INT TERM
        ssdi_observations="$ssdi_tmp/observations.tsv"
        : > "$ssdi_observations" || return 1

        ssdi_now=$(date +%s 2>/dev/null) || ssdi_now=0
        case "$ssdi_now" in ''|*[!0-9]*) ssdi_now=0;; esac
        if [ -r "$ssdi_lease_file" ]; then
                awk -v now="$ssdi_now" '
                  function macok(m, a, n, i) {
                    n=split(m,a,":"); if (n != 6) return 0
                    for (i=1; i<=6; i++) if (length(a[i]) != 2 || a[i] !~ /^[[:xdigit:]][[:xdigit:]]$/) return 0
                    return 1
                  }
                  NF >= 3 && $1 ~ /^[0-9]+$/ {
                    if (now > 0 && $1 != 0 && $1 <= now) next
                    mac=tolower($2); if (!macok(mac)) next
                    host=(NF >= 4 && $4 != "*") ? $4 : "-"
                    printf "O\t%s\t%s\t%s\tdhcp-lease\t-\tLEASE\n", mac, $3, host
                  }
                ' "$ssdi_lease_file" >> "$ssdi_observations" || return 1
        fi

        # iproute2 prints IPv4 and IPv6 neighbor entries in one table. A
        # failed/unsupported 'ip neigh show' is not fatal; /proc/net/arp below
        # supplies a read-only IPv4 fallback on older BusyBox images.
        if ss_has "$ssdi_ip_bin" && "$ssdi_ip_bin" neigh show > "$ssdi_tmp/neigh" 2>/dev/null; then
                awk '
                  function macok(m, a, n, i) {
                    n=split(m,a,":"); if (n != 6) return 0
                    for (i=1; i<=6; i++) if (length(a[i]) != 2 || a[i] !~ /^[[:xdigit:]][[:xdigit:]]$/) return 0
                    return 1
                  }
                  NF >= 1 {
                    ip=$1; mac=""; dev="-"; state=$NF
                    for (i=2; i<NF; i++) {
                      if ($i == "dev") dev=$(i+1)
                      if ($i == "lladdr") mac=tolower($(i+1))
                    }
                    if (macok(mac)) printf "O\t%s\t%s\t-\tneighbor-cache\t%s\t%s\n", mac, ip, dev, state
                  }
                ' "$ssdi_tmp/neigh" >> "$ssdi_observations" || return 1
        else
                printf 'Neighbor source: ip neigh unavailable; checking /proc/net/arp fallback.\n' >&2
        fi

        if [ -r "$ssdi_arp_file" ]; then
                awk '
                  function macok(m, a, n, i) {
                    n=split(m,a,":"); if (n != 6) return 0
                    for (i=1; i<=6; i++) if (length(a[i]) != 2 || a[i] !~ /^[[:xdigit:]][[:xdigit:]]$/) return 0
                    return 1
                  }
                  NR > 1 && NF >= 6 {
                    mac=tolower($4)
                    if (macok(mac) && $3 != "0x0")
                      printf "O\t%s\t%s\t-\tarp-cache\t%s\tARP\n", mac, $1, $6
                  }
                ' "$ssdi_arp_file" >> "$ssdi_observations" || return 1
        fi

        if ss_has "$ssdi_iw_bin" && "$ssdi_iw_bin" dev > "$ssdi_tmp/iw-dev" 2>/dev/null; then
                awk '/^[[:space:]]*Interface[[:space:]]+/ { print $2 }' "$ssdi_tmp/iw-dev" > "$ssdi_tmp/wifi-ifaces"
                while IFS= read -r ssdi_iface; do
                        case "$ssdi_iface" in ''|*[!A-Za-z0-9_.:-]*) continue;; esac
                        if "$ssdi_iw_bin" dev "$ssdi_iface" station dump > "$ssdi_tmp/stations" 2>/dev/null; then
                                awk -v iface="$ssdi_iface" '
                                  function macok(m, a, n, i) {
                                    n=split(m,a,":"); if (n != 6) return 0
                                    for (i=1; i<=6; i++) if (length(a[i]) != 2 || a[i] !~ /^[[:xdigit:]][[:xdigit:]]$/) return 0
                                    return 1
                                  }
                                  /^Station[[:space:]]+/ {
                                    mac=tolower($2)
                                    if (macok(mac)) printf "O\t%s\t-\t-\twifi-associated\t%s\tASSOCIATED\n", mac, iface
                                  }
                                ' "$ssdi_tmp/stations" >> "$ssdi_observations" || return 1
                        fi
                done < "$ssdi_tmp/wifi-ifaces"
        fi

        # Labels are read from UCI only. Invalid/corrupt labels are skipped in
        # the inventory output; the backup/import validator rejects them.
        if ss_has "$ssdi_uci_bin" && [ -r "$SS_CONFIG" ]; then
                "$ssdi_uci_bin" -q show stealth-suite > "$ssdi_tmp/uci-show" 2>/dev/null || :
                awk -F= '$1 ~ /^stealth-suite\.[A-Za-z0-9_-]+$/ && $2 == "device_label" { s=$1; sub(/^stealth-suite\./,"",s); print s }' \
                        "$ssdi_tmp/uci-show" > "$ssdi_tmp/label-sections"
                while IFS= read -r ssdi_section; do
                        [ -n "$ssdi_section" ] || continue
                        ssdi_mac=$("$ssdi_uci_bin" -q get "stealth-suite.$ssdi_section.mac" 2>/dev/null) || ssdi_mac=
                        ssdi_label=$("$ssdi_uci_bin" -q get "stealth-suite.$ssdi_section.label" 2>/dev/null) || ssdi_label=
                        ssdi_mac=$(printf '%s' "$ssdi_mac" | tr 'A-F' 'a-f')
                        printf '%s' "$ssdi_mac" | awk -F: 'NF != 6 { exit 1 } { for (i=1; i<=6; i++) if (length($i) != 2 || $i !~ /^[[:xdigit:]][[:xdigit:]]$/) exit 1 }' || continue
                        [ -n "$ssdi_label" ] && [ "${#ssdi_label}" -le 64 ] || continue
                        printf '%s' "$ssdi_label" | awk 'index($0, sprintf("%c",9)) || index($0, sprintf("%c",10)) || index($0, sprintf("%c",13)) { exit 1 }' || continue
                        printf 'L\t%s\t%s\n' "$ssdi_mac" "$ssdi_label" >> "$ssdi_observations" || return 1
                done < "$ssdi_tmp/label-sections"
        fi

        printf 'Device inventory (read-only; observations are not identity proof)\n'
        printf 'DHCP lease source: %s\n' "$ssdi_lease_file"
        [ "$ssdi_now" -gt 0 ] && printf 'DHCP lease expiry filtering: enabled\n' || printf 'DHCP lease expiry filtering: unavailable (system time not readable)\n'
        awk -F '\t' '
          function append(field, key, value, sep) {
            if (value == "" || value == "-") return
            k=key SUBSEP value
            if (!seen[k]++) {
              if (field == "ip") ips[key]=(ips[key] == "" ? value : ips[key] "," value)
              else if (field == "host") hosts[key]=(hosts[key] == "" ? value : hosts[key] "," value)
              else if (field == "source") sources[key]=(sources[key] == "" ? value : sources[key] "," value)
              else if (field == "iface") ifaces[key]=(ifaces[key] == "" ? value : ifaces[key] "," value)
              else if (field == "state") states[key]=(states[key] == "" ? value : states[key] "," value)
            }
          }
          $1 == "L" {
            mac=tolower($2)
            if (!(mac in observed)) {
              if (count >= 1024) { truncated=1; next }
              order[++count]=mac
            }
            labels[mac]=$3
            observed[mac]=1
            next
          }
          function macok(m, a, n, i) {
            n=split(m,a,":"); if (n != 6) return 0
            for (i=1; i<=6; i++) if (length(a[i]) != 2 || a[i] !~ /^[[:xdigit:]][[:xdigit:]]$/) return 0
            return 1
          }
          $1 == "O" {
            mac=tolower($2); if (!macok(mac)) next
            if (!(mac in observed)) {
              if (count >= 1024) { truncated=1; next }
              order[++count]=mac
            }
            observed[mac]=1
            append("ip",mac,$3); append("host",mac,$4); append("source",mac,$5)
            append("iface",mac,$6); append("state",mac,$7)
            if ($5 == "wifi-associated") wifi[mac]=1
            next
          }
          END {
            print "MAC\tIP addresses\tHostnames\tAdministrator label\tInterfaces\tObserved via\tPresence confidence\tNeighbor states"
            if (count == 0) { print "No device observations or saved labels found."; exit }
            for (i=1; i<=count; i++) {
              mac=order[i]
              confidence=wifi[mac] ? "associated (Wi-Fi)" : (sources[mac] == "" ? "label only" : "observed; online state unconfirmed")
              print mac, (ips[mac] == "" ? "-" : ips[mac]), (hosts[mac] == "" ? "-" : hosts[mac]), (labels[mac] == "" ? "-" : labels[mac]), (ifaces[mac] == "" ? "-" : ifaces[mac]), (sources[mac] == "" ? "label-only" : sources[mac]), confidence, (states[mac] == "" ? "-" : states[mac])
            }
            if (truncated) print "Inventory capped at 1024 unique MAC addresses; narrow the network scope for a complete view."
          }
        ' "$ssdi_observations"
        rm -rf "$ssdi_tmp"
        trap - 0 HUP INT TERM
        printf '\nDHCP leases and neighbor-cache entries may be stale. Wi-Fi association is stronger presence evidence but does not authenticate a device. No UCI settings or network policies are changed.\n'
)
