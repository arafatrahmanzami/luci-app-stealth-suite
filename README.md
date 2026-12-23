# Stealth Suite for OpenWrt

[![Host tests](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/workflows/tests.yml/badge.svg?branch=recovered/stealth-suite-20261221)](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/workflows/tests.yml)
[![OpenWrt SDK and release](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/workflows/openwrt-sdk.yml/badge.svg?branch=recovered/stealth-suite-20261221)](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/workflows/openwrt-sdk.yml)

**A modular, low-overhead DNS protection and network-policy suite with a native LuCI interface.**

Stealth Suite combines a router-wide DNS domain-filtering engine with a shared OpenWrt core for firewall policy, network inventory, routing diagnostics, tunables and device telemetry. It is an independent project: it does not depend on OpenLink, OpenNDS, SmartSafeHub, a vendor cloud account, or a client agent.

> [!IMPORTANT]
> **Development / release-candidate status.** This repository contains a substantial, host-tested implementation and a verified OpenWrt SDK build, but it is not a claim of complete SafeShield, RouterOS or pfSense parity. Several advanced modules and all target-router acceptance gates remain open. Do not install the current OpenWrt SDK artifact on an X-WRT or production router unless that exact firmware/package ABI has been validated.

## Package set

| Package | Current version | Purpose |
|---|---:|---|
| `stealth-adblock` | `0.1.0-r3` | DNS feeds, local rules and resolver adapters |
| `stealth-suite-core` | `0.3.0-r27` | Shared diagnostics, firewall/NAT, ownership inventory, tunables and backup |
| `luci-app-stealth-suite` | `0.1.0-r33` | Unified LuCI management interface |
| `stealth-suite` | `0.3.0-r12` | Optional convenience meta-package |

The four packages are **architecture-independent (`Architecture: all`)** in their package metadata. They ship shell, Lua, UCI and data files, not target-compiled application binaries. This removes a CPU-specific binary from these packages; it does **not** remove the need to match the OpenWrt release, package manager, dependencies, LuCI ABI, resolver integration and firmware family. Build validation for one SDK target is not proof of every device/firmware combination.

## Build and verification status

| Firmware / build | Package format | Status |
|---|---|---|
| OpenWrt 25.12.7, `ramips/mt7620` | APK | Four packages built and checksum-verified on `9e079a1`; Actions artifact `17665655157`, ZIP SHA-256 `eeabce4dbd458c2387f31d5f7e1a6e7ca7095c1cded550c26737c8f1dac21b08` |
| OpenWrt 24.10.8, `ramips/mt7620` | IPK | Four packages built, each control record verified as `Architecture: all`, and checksums verified on `9e079a1`; Actions artifact `17664798085`, ZIP SHA-256 `9ae99a2d8dead61a142b114aedfe9f2c61d184e6444a4de69cedf76ea0226c34` |
| OpenWrt 24.10.x | IPK | Only the pinned 24.10.8 MT7620 SDK is in the CI matrix; other releases/targets remain unverified |
| X-WRT | Depends on the exact X-WRT branch/build | Not certified by the official OpenWrt SDK build |
| Other OpenWrt targets / CPU families | APK/IPK package metadata is `all` | No per-target SDK or live-router certification is claimed until separately built and tested |

The latest validated source/package checkpoint is `9e079a176721a48f85262a50203315874f77b7ad` (`9e079a1`) on `recovered/stealth-suite-20261221`. Host run [51336954090](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51336954090) passed native nftables syntax/capability, the full POSIX/Lua/feed suite, real Unbound parser/RPZ CNAME checks, BusyBox ash/awk, and offline Git bundle verification. SDK run [51336953991](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51336953991) built and checksum-verified all four packages for OpenWrt 24.10.8 MT7620 IPK and OpenWrt 25.12.7 MT7620 APK. The recovery-branch source bundle is artifact `17664946644` (ZIP SHA-256 `d0ff3d78b6f8ce1163d2fe538e5e5dc30277cdf52321bdba9c743a80cf4ae8f6`; inner bundle SHA-256 `b1049b7105bfd2aae3fca57afb86fb8893b6f2a00f91d480005697230945d055`) and clones cleanly to this exact commit/ref. IPK artifact `17664798085` (ZIP SHA-256 `9ae99a2d8dead61a142b114aedfe9f2c61d184e6444a4de69cedf76ea0226c34`); APK artifact `17665655157` (ZIP SHA-256 `eeabce4dbd458c2387f31d5f7e1a6e7ca7095c1cded550c26737c8f1dac21b08`). Verified versions are DNS `r3`, core `r27`, LuCI `r33`, and meta `r12`; all four IPK control records declare `Architecture: all`. No tag-triggered GitHub Release has been published. See [Current status](docs/current-status.md).

**Verified source/package set:** DNS `r3`, core `r27`, LuCI `r33`, and meta `r12` are all included in the verified IPK/APK artifacts above. The install commands below use these tested versions.

## Implemented functionality

### DNS protection

- Multiple configurable feeds with block/allow actions, categories, bounded downloads, optional SHA-256 verification and local cache.
- Hosts, domain-list and supported basic AdBlock syntax normalization.
- Local allow/block rules, temporary exceptions, source attribution and on-demand effective-rule explanation.
- More-specific domain rules can override parent rules where the selected resolver supports the same semantics.
- dnsmasq integration using standard directives and a uniquely owned include fragment.
- A constrained OpenWrt UCI-managed Unbound extension adapter with real `unbound-checkconf` tests and Response Policy Zone (RPZ) QNAME policies using Unbound's `respip` module. Live integration tests verify blocked CNAME targets and exact `rpz-passthru` exceptions; this capability is Unbound-only.
- A constrained OpenWrt SmartDNS `custom.conf` adapter; real SmartDNS parser/query/handoff acceptance is still required.
- Atomic fragment updates, last-known-good state, rollback, scheduler preservation and a one-shot boot apply path.
- Separate DNS backup/restore with archive validation and rollback.

### Network and firewall core

- On-demand read-only discovery across physical/logical netdevs, DSA/switch ports, bridges/bridge ports, 802.1Q and bridge VLANs, macvlan/ipvlan, PPP/bonds/veth/tun/tap, Wi-Fi AP/client/mesh, batman-adv, USB modem QMI/MBIM/NCM/RNDIS, current default routes and logical WAN protocol candidates.
- Read-only capability, interface, route/rule, firewall, conntrack and PBR/multi-WAN diagnostics, including a bounded display of raw nftables and legacy mark-expression lines (owner is not inferred; free mark bits are not allocated). Discovery does not apply a candidate or mutate network/routing configuration.
- Device inventory joins DHCP leases, IPv4/IPv6 neighbors, Wi-Fi associations and administrator MAC labels. The inventory itself is observational; separate static MAC groups can be used as forwarded-client firewall selectors.
- The read-only DNS handoff audit reports configured Stealth Suite port-53 redirects, family, TCP/UDP coverage, input scope and target port. This is configuration evidence only; the audit explicitly does not infer nftables runtime or resolver-listener state.
- A separate suite-owned `inet stealth_suite` nftables table. It does not edit `inet fw4`.
- Dual-stack Raw and stateful Filter rules across the five standard inet hooks, reusable IPv4/IPv6 address lists, ICMPv4/ICMPv6 numeric type/code selectors and static named Linux-device interface groups.
- IPv4/IPv6 masquerade, static SNAT, DNAT and TCP, UDP or combined TCP+UDP redirect, subject to the target kernel's nftables NAT support. The combined match supports both UDP/53 and TCP/53 in one scoped DNS redirect. Encrypted DNS transports are not intercepted. IPv6 NAT is optional and is not needed for ordinary routed IPv6.
- Optional per-interface IPv4 TTL / IPv6 Hop Limit rewrite, DSCP marking and TCP SYN MSS ceiling rules. These are disabled unless explicitly configured and applied.
- Forward-only source-MAC matching and static MAC device groups in the suite-owned Filter policy. This is a network selector, not authentication; MAC randomization/spoofing and same-bridge switching are outside its guarantee.
- Firewall validation before mutation, owned-table checks, timed confirmation, watchdog rollback and drift protection.
- Ten explicit ownership-managed sysctl controls, including four optional conntrack limits/timeouts; all writable settings are opt-in and bounded. Other discovered tunables remain read-only.
- Conditional native PBR, mwan3 and mwan4 UCI editors. The editors write only their respective external UCI files; each external service owns runtime marks, routes, queues and service lifecycle. A separate SQM editor writes only `/etc/config/sqm` and validates installed scripts/devices without invoking the SQM service.
- Administrator-declared resource ownership ledger for PBR, mwan3/mwan4, SQM, firewall, netifd and custom backends. It records fwmark masks, routing-table IDs, ip-rule priorities, Linux interfaces and qdiscs; declared mark masks are compared with detected manager masks. Declarations are inventory only, never kernel reservations or runtime ownership proof.

## Important limitations

The following are **not implemented or not target-verified**. They must not be interpreted as working controls merely because the UI has diagnostics or a related configuration field:

- Stealth Suite packet/connection mark allocation and runtime collision-safe mark ownership. The manual ledger records declarations and configured-mask overlap only; it does not reserve resources, prove handwritten-rule coverage or control external services.
- A standalone Stealth Suite-owned PCC/weighted-balancing dataplane and mark allocator are not implemented. The native mwan4 editor exposes weighted routes, sticky source-affinity rules, health-check settings and failover strategies; the installed upstream mwan4 service owns runtime marks, routing, probes and failover. The ownership ledger is administrator-maintained documentation, not automatic collision prevention.
- mwan3 UCI configuration editing is implemented for interfaces, weighted members, policies and traffic rules. Runtime health probes, mark ownership, firewall changes and service reload remain with upstream mwan3 and are not managed by Stealth Suite.
- Exact-version live coexistence tests for PBR + mwan4 and other WAN managers.
- Integrated QoS classifiers, PCC-to-SQM coupling, rate policing and traffic counters. A guarded SQM configuration editor is present, but upstream sqm-scripts owns qdisc creation and live queue behavior.
- Advanced NAT pools/hairpin behavior, WAN-zone policy management, bridge/VLAN management, bridge-family rules and Raw bridge ingress. Basic family-aware IPv6 NAT is implemented, but target-kernel acceptance is still required.
- General conntrack tuple management and per-connection controls. Four bounded conntrack sysctl controls are implemented; they do not expose or enumerate connection tuples.
- Per-interface/driver/module writable tunables and boot-parameter management; only the ten explicitly validated sysctl keys can be written.
- Presence confidence groups, any/all anchor expressions, schedules, grace/override policy, history and full isolation. Static MAC-group matching is available only on routed forward firewall rules and does not authenticate devices.
- Per-network/per-device DNS profiles and encrypted DNS (DoH/DoT/DoQ) enforcement.
- Per-device query attribution, dedicated blocked-query counters, browser URL/cosmetic filtering and HTTPS interception. dnsmasq and SmartDNS still do not inspect recursively followed CNAME targets; only the constrained Unbound RPZ adapter currently provides that behavior.
- CrowdSec firewall-bouncer integration.
- Unified cross-module runtime-state recovery. DNS and core configuration backups are separate.
- Live resolver, firewall, resource, flash-write and rollback acceptance on the Xiaomi Mi Router 3 or other physical devices.

See [Current status](docs/current-status.md), [Requirements traceability](docs/requirements-traceability.md) and [SafeShield parity](docs/safeshield-parity.md) for the detailed status and acceptance gates.

## Installation

Choose the method by the firmware's package manager, not by the router CPU alone. Do not mix APK and IPK files, and do not install a package built for another OpenWrt release or derivative.

### OpenWrt 25.12.x and later — APK

OpenWrt 25.12 uses `apk`. The current pipeline builds the architecture-independent package set against the official OpenWrt 25.12.7 `ramips/mt7620` SDK. The resulting packages are unsigned CI artifacts; install a locally downloaded release bundle over SSH, not through the LuCI upload widget.

1. Back up the DNS and core configuration separately. Keep a recovery path and avoid doing this over the only management connection.
2. Download the APK release bundle from the GitHub Release assets (or the matching Actions artifact while this is still a release candidate). Verify the included `SHA256SUMS` before copying the packages.
3. Copy the four APK files to the router, for example with `scp`.
4. Install the packages from the local files:

```sh
apk add --allow-untrusted \
  /tmp/stealth-adblock-0.1.0-r3.apk \
  /tmp/stealth-suite-core-0.3.0-r27.apk \
  /tmp/luci-app-stealth-suite-0.1.0-r33.apk
```

The `stealth-suite` meta-package is optional. Install it too only when you want the convenience package:

```sh
apk add --allow-untrusted /tmp/stealth-suite-0.3.0-r12.apk
```

The `--allow-untrusted` flag is required for unsigned local APKs. Do not add an untrusted third-party repository to make this command work. Dependencies must be available from the router's configured, trusted OpenWrt feeds.

### OpenWrt 24.10.x and earlier OPKG releases — IPK

These releases use `opkg`, not `apk`. The OpenWrt 24.10.8 `ramips/mt7620` IPK set compiled, passed `Architecture: all` control-metadata checks and passed its SHA-256 manifest. Other OPKG releases/targets still require their own matching SDK build. Always use the **exact same OpenWrt release and target SDK** as the router.

After confirming dependencies are available from the correct 24.10 feed:

```sh
opkg update
opkg install \
  /tmp/stealth-adblock_0.1.0-r3_all.ipk \
  /tmp/stealth-suite-core_0.3.0-r27_all.ipk \
  /tmp/luci-app-stealth-suite_0.1.0-r33_all.ipk
```

The `stealth-suite` IPK is optional. To install the convenience meta-package too:

```sh
opkg install /tmp/stealth-suite_0.3.0-r12_all.ipk
```

Do not try to install the 25.12 APK files with `opkg`, or IPK files with `apk`.

### Build from source / X-WRT

Copy the four directories under `packages/` into a matching OpenWrt/X-WRT source tree or feed. Select the packages in `make menuconfig` and compile with that tree's own toolchain. The current GitHub SDK workflow is an OpenWrt build, not an X-WRT build. X-WRT package format, package ABI, LuCI/ucode versions, kernel build and resolver integration must be checked against the exact firmware. Do not use the official OpenWrt 25.12.7 artifact as proof of X-WRT compatibility.

For source builds, from the buildroot:

```sh
make package/stealth-adblock/compile V=s
make package/stealth-suite-core/compile V=s
make package/luci-app-stealth-suite/compile V=s
make package/stealth-suite/compile V=s
```

### First start

After installation, sign in to LuCI and open **Services → Stealth Suite** (menu placement may vary by LuCI build). Start with Status and capability diagnostics. Review DNS resolver selection and the core policy pages before enabling anything. Firewall, DNS protection and writable tunables are not globally activated just by installing the packages. Create and download both backup archives before changing configuration.

## Development and tests

Run the host and compatibility suites from the repository root:

```sh
sh tests/run.sh
sh tests/run-busybox.sh
```

CI additionally runs native nftables check-only parsing, Lua/shell syntax checks, a real Unbound configuration parser and an OpenWrt SDK package build. Host fixtures and parsers do not prove live kernel packet behavior or target firmware compatibility.

## Repository layout

```text
packages/
  stealth-adblock/          DNS engine and resolver adapters
  stealth-suite-core/       shared diagnostics, firewall, tunables and backup
  luci-app-stealth-suite/    LuCI interface
  stealth-suite/             optional meta-package
docs/                       architecture, compatibility and feature status
tests/                      POSIX, BusyBox, Lua, firewall and resolver tests
.github/workflows/           host, SDK and release automation
```

## License and feed attribution

The repository's application code is MIT-licensed. External feed contents retain their own upstream licenses and attribution; feed data is fetched at runtime and is not bundled in the package. Review each feed's terms before redistributing its data.

## Security and recovery

Do not post router backups, feed URLs containing credentials, client identifiers, voucher-like secrets, logs with private network details, or other credentials in public issues. See the configuration ownership and rollback details in the documentation before applying firewall or routing changes.
