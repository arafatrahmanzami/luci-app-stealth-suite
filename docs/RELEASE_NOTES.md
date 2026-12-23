# Stealth Suite 0.3.0-rc1 — Release candidate

Stealth Suite is a modular OpenWrt DNS protection and network-policy suite. This is a **release candidate**, not a production certification or a claim of full SafeShield/RouterOS/pfSense parity.

## Package set

- `stealth-adblock` — `0.1.0-r1`
- `stealth-suite-core` — `0.3.0-r17`
- `luci-app-stealth-suite` — `0.1.0-r22`
- `stealth-suite` — `0.3.0-r9` (optional meta-package)

All four packages are declared architecture-independent (`all`). The published build artifacts still need to match the firmware's package-manager generation and supported dependency APIs.

## Included

- Feed-based DNS domain filtering with dnsmasq, constrained Unbound and constrained SmartDNS adapters; Unbound uses `respip`/RPZ QNAME policy to block recursively followed CNAME targets and supports exact `rpz-passthru` allow exceptions.
- Separate DNS and core configuration backup/restore.
- Joined device inventory with static forward-only MAC group selectors; IPv4/IPv6 Raw/Filter and family-aware NAT, TTL/Hop Limit, DSCP and TCP MSS ceiling policies in the suite-owned table.
- Timed firewall confirmation and rollback, ownership checks and foreign-table protection; opt-in WAN-local-input guards with stateful replies, essential ICMPv4/v6 and NDP, optional DHCP/ping, per-device-group scoping and drop/reject; ten bounded ownership-managed sysctl controls, including optional conntrack timeouts/table maximum.
- Guarded PBR, mwan3 and mwan4 UCI editors plus an SQM configuration editor; external routing and SQM services retain runtime ownership.
- POSIX, Lua, Unbound, native nftables parser and BusyBox regression coverage.

## Installation formats

- OpenWrt 25.12+ uses APK. The four-package 25.12.7 `ramips/mt7620` set passed the SDK build and artifact checks. Unsigned local APK assets require `apk add --allow-untrusted` over SSH after verifying `SHA256SUMS`.
- OpenWrt 24.10 and earlier use OPKG/IPK. The dedicated 24.10.8 `ramips/mt7620` four-package IPK set also passed compilation, control metadata and checksum verification.
- X-WRT is not covered by the official OpenWrt SDK build. Use a matching X-WRT source/SDK and test independently.

See [Installation and upgrade](INSTALLATION.md) for the complete package-manager-specific procedure.

## Known limitations

The release does not implement Stealth Suite mark allocation, runtime collision-safe mark reservation, PCC, weighted multi-WAN, health tracking/failover, integrated queue/classifier QoS or live SQM runtime control, bridge/VLAN management, full presence schedules/anchor groups, fw4 WAN-zone mutation/restore, per-network DNS profiles, DoH/DoT/DoQ enforcement, dnsmasq/SmartDNS CNAME-target inspection, URL/cosmetic filtering, per-device DNS counters or CrowdSec bouncer integration. Unbound RPZ CNAME-target blocking is implemented and host-tested only for the constrained UCI-managed Unbound adapter. Basic IPv6 NAT, limited global conntrack sysctl controls, static forward-only MAC group matching, mwan3 UCI editing and SQM configuration editing are included but remain subject to target-runtime testing.

Host tests and a representative SDK build do not prove target kernel packet behavior. Live resolver, firewall, resource, flash-write, upgrade and rollback tests on the Xiaomi Mi Router 3/X-WRT remain outstanding. Do not install this candidate on the MIR3 based only on the OpenWrt SDK artifact.

## Verification

The verified current recovery-branch checkpoint is `91cc17bf15fa492bd2842dafa94b338f066d47c3`. Host run [51238195007](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51238195007) passed native nftables, POSIX/Lua, live Unbound RPZ/CNAME, BusyBox and offline Git bundle validation. SDK run [51238194991](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51238194991) built and checksum-verified both four-package sets. Artifacts: source bundle `17622638072`, 24.10.8 IPK `17622897427`, 25.12.7 APK `17623531641`. The release workflow is tag-triggered; no tag-triggered GitHub Release has been created yet.
