# Stealth Suite 0.3.0-rc1 — Release candidate

Stealth Suite is a modular OpenWrt DNS protection and network-policy suite. This is a **release candidate**, not a production certification or a claim of full SafeShield/RouterOS/pfSense parity.

## Package set

- `stealth-adblock` — `0.1.0-r1`
- `stealth-suite-core` — `0.3.0-r10`
- `luci-app-stealth-suite` — `0.1.0-r15`
- `stealth-suite` — `0.3.0-r9` (optional meta-package)

All four packages are declared architecture-independent (`all`). The published build artifacts still need to match the firmware's package-manager generation and supported dependency APIs.

## Included

- Feed-based DNS domain filtering with dnsmasq, constrained Unbound and constrained SmartDNS adapters.
- Separate DNS and core configuration backup/restore.
- Read-only network, device, firewall, route, conntrack, PBR/multi-WAN and tunables diagnostics.
- Suite-owned dual-stack Raw/Filter firewall policy engine, IPv4 NAT, optional TTL/Hop Limit, DSCP and TCP SYN MSS ceiling rules.
- Timed firewall confirmation and rollback, ownership checks and foreign-table protection.
- Guarded PBR and mwan4 UCI editors that preserve external service ownership.
- POSIX, Lua, Unbound, native nftables parser and BusyBox regression coverage.

## Installation formats

- OpenWrt 25.12+ uses APK. Unsigned local APK assets require `apk add --allow-untrusted` over SSH after verifying `SHA256SUMS`.
- OpenWrt 24.10 and earlier use OPKG/IPK. This release candidate does not include a verified IPK bundle; build IPKs from the exact firmware SDK before installing.
- X-WRT is not covered by the official OpenWrt SDK build. Use a matching X-WRT source/SDK and test independently.

See [Installation and upgrade](INSTALLATION.md) for the complete package-manager-specific procedure.

## Known limitations

The release does not implement Stealth Suite mark allocation, runtime collision-safe mark reservation, PCC, weighted multi-WAN, health tracking/failover, QoS/SQM, mwan3 configuration editing, IPv6 NAT/NAT66, bridge/VLAN management, conntrack tuning, presence enforcement, per-network DNS profiles, DoH/DoT/DoQ enforcement, CNAME-target filtering, URL/cosmetic filtering, per-device DNS counters or CrowdSec bouncer integration.

Host tests and a representative SDK build do not prove target kernel packet behavior. Live resolver, firewall, resource, flash-write, upgrade and rollback tests on the Xiaomi Mi Router 3/X-WRT remain outstanding. Do not install this candidate on the MIR3 based only on the OpenWrt SDK artifact.

## Verification

The release workflow is tag-triggered. The build job compiles and verifies all four APK package artifacts and includes `SHA256SUMS` in the Actions artifact. A separate tagged-release validation job reruns native nftables, POSIX/Lua, Unbound and BusyBox tests. The GitHub Release job depends on both checks, verifies the checksum manifest and attaches the packages plus `SHA256SUMS`. A GitHub Release is only created when the version tag is pushed and both jobs succeed.
