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
| `stealth-adblock` | `0.1.0-r4` | DNS feeds, local rules and resolver adapters |
| `stealth-suite-core` | `0.3.0-r59` | Shared diagnostics, coordinated recovery, live routing-resource inventory, firewall/NAT, ownership inventory and tunables |
| `luci-app-stealth-suite` | `0.1.0-r60` | Unified LuCI management interface |
| `stealth-suite` | `0.3.0-r12` | Optional convenience meta-package |

The four packages are **architecture-independent (`Architecture: all`)** in their package metadata. They ship shell, Lua, UCI and data files, not target-compiled application binaries. This removes a CPU-specific binary from these packages; it does **not** remove the need to match the OpenWrt release, package manager, dependencies, LuCI ABI, resolver integration and firmware family. Build validation for one SDK target is not proof of every device/firmware combination.

## Build and verification status

| Firmware / build | Package format | Status |
|---|---|---|
| OpenWrt 25.12.7, `ramips/mt7620` | APK | Last fully green predecessor `9915e13` passed. Tunnel-egress code on `3211442` has its APK job green; current r59 source verification is running in [SDK run](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52699580243). |
| OpenWrt 24.10.8, `ramips/mt7620` | IPK | Last fully green predecessor `9915e13` passed. Tunnel-egress code and current r59 source are rebuilding; see [latest SDK run](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52699580243). |
| OpenWrt 24.10.x | IPK | Only the pinned 24.10.8 MT7620 SDK is in the CI matrix; other releases/targets remain unverified |
| X-WRT | Depends on the exact X-WRT branch/build | Not certified by the official OpenWrt SDK build |
| Other OpenWrt targets / CPU families | APK/IPK package metadata is `all` | No per-target SDK or live-router certification is claimed until separately built and tested |

The current source head is `dd10c761be862cb77fb2c81894145dd0b79f6d58` (`dd10c76`) on `recovered/stealth-suite-20261221`, with core `0.3.0-r59` and LuCI `0.1.0-r60`. The last fully green checkpoint is `9915e13`: host run [52696948019](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52696948019) and SDK run [52696948020](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52696948020) both passed, including the bounded bridge discovery and standard DNS port guard. The subsequent tunnel-egress code is at `e12f22c` with tests at `3211442`; host run [52698809243](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52698809243) is active, while its 25.12 APK step passed and its 24.10 IPK step was still running in SDK run [52698809242](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52698809242). Current r59 diagnostic head host run [52699580227](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52699580227) and SDK run [52699580243](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52699580243) are the authoritative current-source gates. Do not install an older artifact as though it contained the r59/r60 source.

**Last fully CI-verified source/package set:** DNS `r4`, core `r57`, LuCI `r58`, and meta `r12` passed host tests and both MT7620 SDK package formats at checkpoint `9915e13`. The new tunnel-egress code and r59 diagnostic are not marked released until their current-head tests/builds complete.

## Implemented functionality

### DNS protection

- Multiple configurable feeds with block/allow actions, categories, bounded downloads, optional SHA-256 verification and local cache.
- Hosts, domain-list and supported basic AdBlock syntax normalization.
- Local allow/block rules, temporary exceptions, source attribution and on-demand effective-rule explanation.
- More-specific domain rules can override parent rules where the selected resolver supports the same semantics.
- dnsmasq integration using standard directives and a uniquely owned include fragment.
- A constrained OpenWrt UCI-managed Unbound extension adapter with real `unbound-checkconf` tests and Response Policy Zone (RPZ) QNAME policies using Unbound's `respip` module. Live integration tests verify blocked CNAME targets and exact `rpz-passthru` exceptions; this capability is Unbound-only.
- A constrained OpenWrt SmartDNS `custom.conf` adapter; the real pinned parser and loopback UDP/TCP query matrix now pass host CI. The pinned SmartDNS binary is exercised against a deterministic loopback-only upstream (no public DNS traffic): full-family `#` blocking is asserted as NXDOMAIN with SOA, family-specific `#4`/`#6` as NOERROR with SOA, `-` allow/pass-through is checked for A/AAAA, blocked names must not reach the upstream, and TCP behavior is checked. Target DHCP/RA delivery, firmware service lifecycle and router resource acceptance remain open.
- Atomic fragment updates, last-known-good state, rollback, scheduler preservation and a one-shot boot apply path.
- Separate DNS backup/restore with archive validation and rollback.

### Network and firewall core

- On-demand read-only discovery across physical/logical netdevs, DSA/switch ports, bridges/bridge ports, 802.1Q and bridge VLANs, macvlan/ipvlan, PPP/bonds/veth/tun/tap, Wi-Fi AP/client/mesh, batman-adv, USB modem QMI/MBIM/NCM/RNDIS, current default routes and logical WAN protocol candidates.
- Read-only encrypted-DNS/VPN bypass diagnostics inventory recognized proxy packages/processes, local 53/853/443 listeners, tunnel/overlay interfaces and nftables port-expression counts. This is local evidence only; it does not identify arbitrary remote DoH endpoints or traffic carried inside VPN tunnels.
- Read-only capability, interface, route/rule, firewall, conntrack and PBR/multi-WAN diagnostics, including structured live IPv4/IPv6 ip-rule priorities, effective fwmark selectors, non-main route-table references, `rt_tables` name mappings, explicit nftables/iptables mark masks and per-interface `tc` qdiscs. Raw nft/legacy expressions remain bounded samples where full semantic parsing is unsafe. Discovery never allocates/reserves marks or infers free bits and never mutates network/routing configuration.
- Read-only bridge L2 inspection: existing bridge VLAN filtering/default PVID, STP, multicast snooping/querier, exposed per-port isolation/hairpin/flood controls, bridge-netfilter sysctls and bridge-family nftables base-chain hooks/priorities/policies/ingress devices. This reports current state only and does not configure switch trunk/access ports or prove hardware-offloaded traffic reaches CPU/host filtering.
- Device inventory joins DHCP leases, IPv4/IPv6 neighbors, Wi-Fi associations and administrator MAC labels. The inventory itself is observational; separate static MAC groups can be used as forwarded-client firewall selectors.
- The read-only DNS handoff audit reports configured Stealth Suite port-53 redirects, family, TCP/UDP coverage, input scope and target port. This is configuration evidence only; the audit explicitly does not infer nftables runtime or resolver-listener state.
- A separate suite-owned `inet stealth_suite` nftables table. It does not edit `inet fw4`.
- Optional captive-portal router-service input exceptions: disabled by default, limited to a chosen client interface group, address family, transport and listener port/range. Explicit Suite input filters run first; the exception follows; the Suite WAN-input guard runs afterward. Later fw4 base chains may still reject traffic.
- Dual-stack Raw and stateful Filter rules across the five standard inet hooks, reusable IPv4/IPv6 address lists, ICMPv4/ICMPv6 numeric type/code selectors and static named Linux-device interface groups.
- Optional netifd interface-group hotplug refresh on `ifup`/`ifdown`/`ifupdate` (default off): re-resolves logical network members against current `l3_device`, checks the last-confirmed UCI policy checksum and suite-table ownership, and uses timed apply/confirm/rollback without reloading fw4 or external WAN managers.
- IPv4/IPv6 masquerade, static SNAT, DNAT and TCP, UDP or combined TCP+UDP redirect, subject to the target kernel's nftables NAT support. The combined match supports both UDP/53 and TCP/53 in one scoped DNS redirect. Encrypted DNS transports are not intercepted. IPv6 NAT is optional and is not needed for ordinary routed IPv6.
- Optional per-interface IPv4 TTL / IPv6 Hop Limit rewriting, DSCP marking and TCP SYN MSS ceiling rules. Forward-only DSCP rules can additionally select a routed client by explicit source MAC or enabled MAC group.
- Optional routed per-host byte-rate policers, disabled by default. Each rule uses one exact IPv4 /32 or IPv6 /128 address, an upload/download direction and one client-facing interface group. Excess forwarded packets are dropped after a byte burst; the UCI rule ID is included in the nftables comment and appears with its counters. This is a packet policer, not smooth shaping, fair sharing or a guaranteed bandwidth allocation; it does not cover same-bridge traffic or follow IP changes.
- Optional, disabled-by-default client DNS egress guard: reject/drop TCP/UDP destination port 53 and TCP/UDP 853 (DoT/DoQ default ports) for routed clients entering one selected interface group. An additional selector can block UDP/443 (all QUIC/HTTP/3, including DoH over HTTP/3) for the same group; it can affect non-DNS QUIC applications and does not stop DoH over TCP/443. DNS addressed to this router is not blocked because it traverses the input path; router-originated DNS is also out of scope. All controls are port-based, not payload inspection, and do not cover arbitrary alternate ports, VPN-carried DNS or same-bridge traffic.
- Optional, disabled-by-default router tunnel-egress guard: blocks only forwarded packets entering a selected client interface group when the selected router-owned tunnel/overlay interface group is the egress path. It validates that both groups are enabled, non-empty and disjoint, and runs before generic forward filters. It does not block VPN applications running on client devices, HTTPS proxies over physical WAN, router-originated tunnel control traffic or bridged traffic. This is not a complete VPN kill switch.
- Optional, disabled-by-default client physical-WAN egress guard: blocks forwarded traffic from a selected client group to devices in an explicitly selected WAN/WWAN egress group. With all physical and failover uplinks listed, clients routed through a router-owned tunnel can use the tunnel while direct VPN endpoints, HTTPS proxies and DoH over TCP/443 routed to physical WAN are blocked. An omitted uplink is not protected; same-bridge and router-originated traffic are outside the rule. This is a policy-level tunnel-only kill switch, not automatic route or VPN detection.
- Forward-only source-MAC matching and static MAC device groups in the suite-owned Filter policy. This is a network selector, not authentication; MAC randomization/spoofing and same-bridge switching are outside its guarantee.
- Firewall validation before mutation, owned-table checks, timed confirmation, watchdog rollback and drift protection.
- Separate optional fw4 zone-default input transaction for one existing zone (`DROP`/`REJECT` only), with `fw4 check`, staged-UCI refusal, timed rollback, boot recovery, confirmed restore and drift protection; it does not manage general zones, forwarding or NAT.
- On-demand presence anchors with `any`/`all`, Wi-Fi/observed confidence, grace, local-time windows, manual overrides and 128-event volatile history, bounded to 32 groups and 64 members/group; informational only, without background polling or firewall enforcement.
- Ten explicit global sysctl controls (including four optional conntrack limits/timeouts) plus nine per-interface IPv4/IPv6 controls (seven IPv4 and two IPv6 selectors). All are opt-in, range-checked and ownership-tracked; interface values retry on netifd `ifup`/`ifupdate` without a polling daemon. Other discovered tunables remain read-only.
- Conditional native PBR, mwan3 and mwan4 UCI editors. The SQM editor exposes an allowlisted subset of native CAKE ingress/egress diffserv and host-isolation options; upstream sqm-scripts still owns qdisc creation/runtime. The Firewall page/CLI expose read-only aggregate packet/byte counters per rule in the owned nftables table (no polling or reset).
- ISP-Split coexistence safeguards for the nftables `mwan3-nft` backend: exact `render_config_ipsets` renderer-marker detection, a minimum-version gate requiring mwan3 3.6.0+, an explicit `inet mwan3` runtime-table gate matching the linked `kiddin9/openwrt-isp-split` CLI/preflight, PBR/mwan3 mask overlap reporting, and protection of `isp_split=1` tagged first-match rules from the generic Suite mwan3 editor. Same-named `ip`/`ip6` tables are inventory-only and do not satisfy that fork's requirement. The adapter does not manage ISP-Split or `inet mwan3`.
- The tunables catalogue also discovers CPUFreq policy/governor data on demand when the kernel exposes it. CPU frequencies/governors remain read-only observations, not writable Suite controls.
- Administrator-declared resource ownership ledger for PBR, mwan3/mwan4, SQM, firewall, netifd and custom backends. It records fwmark masks, routing-table IDs, ip-rule priorities, Linux interfaces and qdiscs; declared mark masks are compared with detected manager masks. Declarations are inventory only, never kernel reservations or runtime ownership proof.

## Important limitations

The following are **not implemented or not target-verified**. They must not be interpreted as working controls merely because the UI has diagnostics or a related configuration field:

- Stealth Suite packet/connection mark allocation and runtime collision-safe mark ownership. The manual ledger records declarations and configured-mask overlap only; it does not reserve resources, prove handwritten-rule coverage or control external services.
- A standalone Stealth Suite-owned PCC/weighted-balancing dataplane and mark allocator are not implemented. The native mwan4 editor exposes weighted routes, sticky source-affinity rules, health-check settings and failover strategies; the installed upstream mwan4 service owns runtime marks, routing, probes and failover. The ownership ledger is administrator-maintained documentation, not automatic collision prevention.
- mwan3 UCI configuration editing is implemented for interfaces, weighted members, policies and traffic rules. Runtime health probes, mark ownership, firewall changes and service reload remain with upstream mwan3 and are not managed by Stealth Suite.
- Exact-version live coexistence tests for PBR + mwan4 and other WAN managers.
- Full hierarchical per-device bandwidth guarantees, smooth per-device shaping and PCC-to-SQM orchestration. Partial QoS exists: forward-only MAC/MAC-group DSCP tagging, allowlisted CAKE diffserv/host-isolation options, the routed exact-host byte-drop policer above, and read-only packet/byte counters per rule. Upstream sqm-scripts still owns qdisc creation/runtime; counters are not historical or per-flow telemetry.
- Advanced NAT pools/hairpin behavior, WAN-zone policy management, bridge-family policy enforcement, VLAN/port isolation and Raw bridge ingress. Read-only bridge settings/base-chain inventory is implemented, but switch trunk/access controls and same-bridge enforcement remain unimplemented. Basic family-aware IPv6 NAT is implemented, but target-kernel acceptance is still required.
- General conntrack tuple management and per-connection controls. Four bounded conntrack sysctl controls are implemented; they do not expose or enumerate connection tuples.
- Additional per-interface keys outside the nine-key allowlist, arbitrary `/proc/sys` writes, driver/module parameters and boot-parameter management are not implemented. Writable controls remain limited to the ten global and nine per-interface validated allowlists.
- Presence anchors are advisory only and do not authenticate devices or enforce access policy. Same-bridge/VLAN and port isolation remain unimplemented; static MAC-group matching is limited to routed forward firewall rules.
- Per-network/per-device DNS profiles, resolver-specific egress enforcement, comprehensive HTTPS DoH/DoQ classification and same-bridge enforcement. The optional port guard is limited to TCP/UDP 53 and TCP/UDP 853; optional UDP/443 blocks all QUIC rather than identifying DNS. The router-tunnel and physical-WAN egress guards are explicit interface-group policies; they require complete admin-maintained route/uplink membership and do not inspect TLS payloads or cover traffic that bypasses the routed forward path.
- Per-device query attribution, dedicated blocked-query counters, browser URL/cosmetic filtering and HTTPS interception. dnsmasq and SmartDNS still do not inspect recursively followed CNAME targets; only the constrained Unbound RPZ adapter currently provides that behavior.
- CrowdSec firewall-bouncer integration.
- Coordinated DNS/core configuration recovery: validates both component archives before writes, creates a durable pre-restore checkpoint and phase journal, restores DNS then core, and supports rollback after a partial failure. It restores configuration only; the currently active firewall table, tunables runtime, resolver fragments and external package configuration are deliberately preserved rather than imported.
- Live resolver, firewall, resource, flash-write and rollback acceptance on the Xiaomi Mi Router 3 or other physical devices.

See [Current status](docs/current-status.md), [Requirements traceability](docs/requirements-traceability.md), [SafeShield parity](docs/safeshield-parity.md), [native mwan3 / ISP-Split compatibility](docs/mwan3-integration.md), and the [modemfeed source review](docs/modemfeed-source-audit.md) for detailed status and acceptance gates.

## Installation

Choose the method by the firmware's package manager, not by the router CPU alone. Do not mix APK and IPK files, and do not install a package built for another OpenWrt release or derivative.

### OpenWrt 25.12.x and later — APK

OpenWrt 25.12 uses `apk`. The current pipeline builds the architecture-independent package set against the official OpenWrt 25.12.7 `ramips/mt7620` SDK. The resulting packages are unsigned CI artifacts; install a locally downloaded release bundle over SSH, not through the LuCI upload widget.

1. Back up the DNS and core configuration separately. Keep a recovery path and avoid doing this over the only management connection.
2. Download all four APKs and `SHA256SUMS` from Actions artifact `17792485591` for commit `a1464c8`; no GitHub Release has been published yet. Verify `SHA256SUMS` before copying the packages.
3. Copy the four APK files to the router, for example with `scp`.
4. Install the packages from the local files:

```sh
apk add --allow-untrusted \
  /tmp/stealth-adblock-0.1.0-r4.apk \
  /tmp/stealth-suite-core-0.3.0-r45.apk \
  /tmp/luci-app-stealth-suite-0.1.0-r45.apk
```

The `stealth-suite` meta-package is optional. Install it too only when you want the convenience package:

```sh
apk add --allow-untrusted /tmp/stealth-suite-0.3.0-r12.apk
```

The `--allow-untrusted` flag is required for unsigned local APKs. Do not add an untrusted third-party repository to make this command work. Dependencies must be available from the router's configured, trusted OpenWrt feeds.

### OpenWrt 24.10.x and earlier OPKG releases — IPK

These releases use `opkg`, not `apk`. The OpenWrt 24.10.8 `ramips/mt7620` IPK set for commit `a1464c8` compiled, passed `Architecture: all` control-metadata checks and passed its SHA-256 manifest; download artifact `17791348507`. Other OPKG releases/targets still require their own matching SDK build. OpenWrt 24.10 reached end of life in September 2026 and no longer receives security fixes; this IPK build is retained as a compatibility matrix, not a recommendation for new deployments. OpenWrt 25.12.7 is the current recommended stable release. Always use the **exact same OpenWrt release and target SDK** as the router.

After confirming dependencies are available from the correct 24.10 feed:

```sh
opkg update
opkg install \
  /tmp/stealth-adblock_0.1.0-r4_all.ipk \
  /tmp/stealth-suite-core_0.3.0-r45_all.ipk \
  /tmp/luci-app-stealth-suite_0.1.0-r45_all.ipk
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

After installation, sign in to LuCI and open **Services → Stealth Suite** (menu placement may vary by LuCI build). Start with Status and capability diagnostics. Review DNS resolver selection and the core policy pages before enabling anything. Firewall, DNS protection and writable tunables are not globally activated just by installing the packages. Before changing configuration, create a coordinated recovery bundle with `stealth-suite recovery create`, validate it with `stealth-suite recovery validate ARCHIVE`, and store it off-router. Use `stealth-suite recovery status` and `stealth-suite recovery rollback` to inspect/recover an interrupted DNS/core configuration restore. This bundle does not snapshot or replay the active firewall table, tunables runtime, active resolver fragments or external service configuration.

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
