# Stealth Suite 0.3.0-rc1 — Release candidate

Stealth Suite is a modular OpenWrt DNS protection and network-policy suite. This is a **release candidate**, not a production certification or a claim of full SafeShield/RouterOS/pfSense parity.

## Package set

- `stealth-adblock` — `0.1.0-r1`
- `stealth-suite-core` — `0.3.0-r13`
- `luci-app-stealth-suite` — `0.1.0-r20`
- `stealth-suite` — `0.3.0-r9` (optional meta-package)

All four packages are declared architecture-independent (`all`). The published build artifacts still need to match the firmware's package-manager generation and supported dependency APIs.

## Included

- Feed-based DNS domain filtering with dnsmasq, constrained Unbound and constrained SmartDNS adapters.
- Separate DNS and core configuration backup/restore.
- Joined device inventory with static forward-only MAC group selectors; IPv4/IPv6 Raw/Filter and family-aware NAT, TTL/Hop Limit, DSCP and TCP MSS ceiling policies in the suite-owned table.
- Timed firewall confirmation and rollback, ownership checks and foreign-table protection; ten bounded ownership-managed sysctl controls, including optional conntrack timeouts/table maximum.
- Guarded PBR, mwan3 and mwan4 UCI editors plus an SQM configuration editor; external routing and SQM services retain runtime ownership.
- POSIX, Lua, Unbound, native nftables parser and BusyBox regression coverage.

## Installation formats

- OpenWrt 25.12+ uses APK. Unsigned local APK assets require `apk add --allow-untrusted` over SSH after verifying `SHA256SUMS`.
- OpenWrt 24.10 and earlier use OPKG/IPK. The first dedicated 24.10.8 MT7620 IPK build is running in CI; do not install an IPK artifact until it completes and its checksum manifest is verified.
- X-WRT is not covered by the official OpenWrt SDK build. Use a matching X-WRT source/SDK and test independently.

See [Installation and upgrade](INSTALLATION.md) for the complete package-manager-specific procedure.

## Known limitations

The release does not implement Stealth Suite mark allocation, runtime collision-safe mark reservation, PCC, weighted multi-WAN, health tracking/failover, integrated queue/classifier QoS or live SQM runtime control, bridge/VLAN management, full presence schedules/anchor groups, per-network DNS profiles, DoH/DoT/DoQ enforcement, CNAME-target filtering, URL/cosmetic filtering, per-device DNS counters or CrowdSec bouncer integration. Basic IPv6 NAT, limited global conntrack sysctl controls, static forward-only MAC group matching, mwan3 UCI editing and SQM configuration editing are included but remain subject to target-runtime testing.

Host tests and a representative SDK build do not prove target kernel packet behavior. Live resolver, firewall, resource, flash-write, upgrade and rollback tests on the Xiaomi Mi Router 3/X-WRT remain outstanding. Do not install this candidate on the MIR3 based only on the OpenWrt SDK artifact.

## Verification

The release workflow is tag-triggered and requires both the OpenWrt 25.12.7 APK build and 24.10.8 IPK build, plus tagged host validation. It verifies each four-package checksum manifest and attaches APKs, IPKs and separate checksum files. No tag-triggered GitHub Release has been created yet.
