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
| `stealth-adblock` | `0.1.0-r7` | DNS feeds, local rules and resolver adapters |
| `stealth-suite-core` | `0.3.0-r46` | Shared diagnostics, coordinated recovery, live routing-resource inventory, firewall/NAT, ownership inventory and tunables |
| `luci-app-stealth-suite` | `0.1.0-r43` | Unified LuCI management interface |
| `stealth-suite` | `0.3.0-r12` | Optional convenience meta-package |

The four packages are **architecture-independent (`Architecture: all`)** in their package metadata. They ship shell, Lua, UCI and data files, not target-compiled application binaries. This removes a CPU-specific binary from these packages; it does **not** remove the need to match the OpenWrt release, package manager, dependencies, LuCI ABI, resolver integration and firmware family. Build validation for one SDK target is not proof of every device/firmware combination.

## Current work-branch candidate

The isolated branch `work/resolve-outstanding-20261225` advances the candidate package versions to DNS `r7`, core `r44`, and LuCI `r41`. Changes include router-originated standard-port DoT/DoQ blocking (independently opt-in and egress-group scoped), accurate encrypted-DNS coverage reporting, CrowdSec bouncer configuration/topology inspection, Unbound RPZ action counters, and optional dnsmasq requester-IP query observations. The core also adds disabled-by-default bridge-family input/forward filtering in a separate owned table, with sysfs-verified bridge-port selectors and timed rollback. The candidate is not release-verified until host and both OpenWrt SDK jobs pass on the same branch HEAD. It does not claim comprehensive DoH/VPN bypass enforcement or active CrowdSec management.

## Build and verification status

| Firmware / build | Package format | Status |
|---|---|---|
| OpenWrt 25.12.7, `ramips/mt7620` | APK | Four packages built and checksum-verified on `c2c7301`; Actions artifact [`17817027546`](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51705172680), ZIP SHA-256 `25edb5ad2afb483b127ce267b89db2f996def7fde7db3c5f82b974efa1d5a4c9` |
| OpenWrt 24.10.8, `ramips/mt7620` | IPK | Four packages built, all control records verified as `Architecture: all`, and checksums verified on `c2c7301`; Actions artifact [`17816799192`](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51705172680), ZIP SHA-256 `c26fbee9cadc410dc5fa217907729cce44f4ae7817276c834a9964903b45fdb0` |
| OpenWrt 24.10.x | IPK | Only the pinned 24.10.8 MT7620 SDK is in the CI matrix; other releases/targets remain unverified |
| X-WRT | Depends on the exact X-WRT branch/build | Not certified by the official OpenWrt SDK build |
| Other OpenWrt targets / CPU families | APK/IPK package metadata is `all` | No per-target SDK or live-router certification is claimed until separately built and tested |

The latest fully CI-verified code checkpoint is `c2c73011430ab62c3ce2e704eab3ca0ad1888d41` (`c2c7301`) on `recovered/stealth-suite-20261221`. Host run [51705172631](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51705172631) passed native nftables syntax/capability, POSIX shell/Lua/feed, pinned SmartDNS build plus live UDP/TCP query matrix, real Unbound configuration, BusyBox ash/awk and offline Git-bundle verification. SDK run [51705172680](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51705172680) passed all four-package builds for OpenWrt 24.10.8 MT7620 IPK and OpenWrt 25.12.7 MT7620 APK. The offline source bundle artifact [`17815549914`](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51705172631) contains the complete history and all expected refs; ZIP SHA-256 `25e486f802fadccea0c6de78f530e85125923c12dc4fa436bd32f9d48c735a36` (inner Git bundle SHA-256 `f09ca805248f1602e611b13655d12106d7d23db78480597bd97fdcc29d9966db`). IPK artifact [`17816799192`](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51705172680) has ZIP SHA-256 `c26fbee9cadc410dc5fa217907729cce44f4ae7817276c834a9964903b45fdb0`; APK artifact [`17817027546`](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51705172680) has ZIP SHA-256 `25edb5ad2afb483b127ce267b89db2f996def7fde7db3c5f82b974efa1d5a4c9`. Verified package versions are DNS `r4`, core `r40`, LuCI `r39`, and meta `r12`; all four IPK control records declare `Architecture: all`. No tag-triggered GitHub Release has been published. See [Current status](docs/current-status.md).

**Candidate source/package set:** DNS `r7`, core `r44` and LuCI `r41` include read-only encrypted-DNS coverage reporting, optional router-output DoT/DoQ port guarding and CrowdSec coexistence inspection. Their host and dual-SDK builds are pending; these candidate packages are not verified or recommended for installation yet. Existing downloadable artifacts still contain the previous verified package set (DNS `r4`, core `r40`, LuCI `r39`, meta `r12`).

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
- Read-only capability, interface, route/rule, firewall, conntrack and PBR/multi-WAN diagnostics, including structured live IPv4/IPv6 ip-rule priorities, effective fwmark selectors, non-main route-table references, `rt_tables` name mappings, explicit nftables/iptables mark masks and per-interface `tc` qdiscs. Raw nft/legacy expressions remain bounded samples where full semantic parsing is unsafe. Discovery never allocates/reserves marks or infers free bits and never mutates network/routing configuration.
- Device inventory joins DHCP leases, IPv4/IPv6 neighbors, Wi-Fi associations and administrator MAC labels. The inventory itself is observational; separate static MAC groups can be used as forwarded-client firewall selectors.
- The read-only DNS handoff audit reports configured Stealth Suite port-53 redirects, family, TCP/UDP coverage, input scope and target port. This is configuration evidence only; the audit explicitly does not infer nftables runtime or resolver-listener state.
- The read-only DNS handoff audit reports both forwarded-client and router-output standard-port guard configuration, including client/egress groups, TCP/853, UDP/853 and action. It marks runtime enforcement unverified and explicitly identifies HTTPS DoH, alternate ports, VPN tunnels and bridged traffic as uncovered; this is configuration evidence, not packet-level acceptance.
- A separate suite-owned `inet stealth_suite` nftables table. It does not edit `inet fw4`.
- Optional bridge-family filtering in a separately owned `bridge stealth_suite_bridge` table: explicit physical bridge-port ingress/egress, source/destination MAC, EtherType or VLAN ID selectors, with input-to-router and inter-port forward hooks. Backend validation verifies each selected device is a current Linux bridge port through sysfs. It is disabled by default, uses a permissive base-chain policy plus explicit accept/drop rules, and has its own timed validation/confirmation/rollback and boot recovery. It never changes `inet fw4` or `inet stealth_suite`.
- Optional captive-portal router-service input exceptions: disabled by default, limited to a chosen client interface group, address family, transport and listener port/range. Explicit Suite input filters run first; the exception follows; the Suite WAN-input guard runs afterward. Later fw4 base chains may still reject traffic.
- Dual-stack Raw and stateful Filter rules across the five standard inet hooks, reusable IPv4/IPv6 address lists, ICMPv4/ICMPv6 numeric type/code selectors and static named Linux-device interface groups.
- Optional netifd interface-group hotplug refresh on `ifup`/`ifdown`/`ifupdate` (default off): re-resolves logical network members against current `l3_device`, checks the last-confirmed UCI policy checksum and suite-table ownership, and uses timed apply/confirm/rollback without reloading fw4 or external WAN managers.
- IPv4/IPv6 masquerade, static SNAT, DNAT and TCP, UDP or combined TCP+UDP redirect, subject to the target kernel's nftables NAT support. SNAT also supports typed IPv4/IPv6 address ranges and optional TCP/UDP source-port ranges; the existing nftables syntax check validates the generated expression before apply. The combined match supports both UDP/53 and TCP/53 in one scoped DNS redirect. Encrypted DNS transports are not intercepted. IPv6 NAT is optional and is not needed for ordinary routed IPv6.
- Optional per-interface IPv4 TTL / IPv6 Hop Limit rewrite, DSCP marking and TCP SYN MSS ceiling rules. These are disabled unless explicitly configured and applied.
- Optional, disabled-by-default encrypted-DNS standard-port guard: reject/drop TCP/853 (DoT default port per [RFC 7858](https://www.rfc-editor.org/rfc/rfc7858)) and/or UDP/853 (DoQ default port per [RFC 9250](https://www.rfc-editor.org/rfc/rfc9250)) for forwarded clients entering one selected interface group, plus an independently enabled router-output guard scoped to a selected egress interface group. Both are dual-stack in the owned `inet stealth_suite` table and use the normal timed-apply/rollback flow. They are port matches only (and can match non-DNS applications on those ports); they do not block HTTPS-based DoH, alternate ports, VPN tunnels or traffic bridged without routing.
- Forward-only source-MAC matching and static MAC device groups in the suite-owned Filter policy. This is a network selector, not authentication; MAC randomization/spoofing and same-bridge switching are outside its guarantee.
- Firewall validation before mutation, owned-table checks, timed confirmation, watchdog rollback and drift protection.
- Read-only `stealth-suite firewall stats` summarizes inline packet/byte counters for the Suite-owned `inet stealth_suite` rules, separating drop/reject from accept actions. It refuses same-named tables without the Suite ownership marker and never resets counters. These are rule-level firewall counters, not DNS-query totals or reliable per-device attribution.
- Unbound statistics use `unbound-control stats_noreset`. When the installed Unbound exposes all RPZ action counters, the adapter reports per-action counts and a blocked-query total equal only to RPZ `NXDOMAIN` + `NODATA` + `DROP`; ordinary NXDOMAIN responses are not misclassified as blocks. Per-device DNS attribution remains unavailable.
- dnsmasq per-client observations are available only when the administrator has already enabled OpenWrt `logqueries=1` (`--log-queries=extra`). The read-only stats command aggregates query records by requester IP from the current syslog ring buffer, emits only IP/count pairs, and never outputs or stores query domain names. It is not durable history, stable device identity or a complete lifetime counter; log-buffer truncation and IP changes affect coverage. Logging is not enabled or changed by Stealth Suite ([dnsmasq logging reference](https://thekelleys.org.uk/dnsmasq/docs/dnsmasq-man.html), [OpenWrt UCI mapping](https://git.openwrt.org/openwrt/staging/hauke/tree/?path=package%2Fnetwork%2Fservices%2Fdnsmasq%2Ffiles%2Fdnsmasq.init)).
- Separate optional fw4 zone-default input transaction for one existing zone (`DROP`/`REJECT` only), with `fw4 check`, staged-UCI refusal, timed rollback, boot recovery, confirmed restore and drift protection; it does not manage general zones, forwarding or NAT.
- On-demand presence anchors with `any`/`all`, Wi-Fi/observed confidence, grace, local-time windows, manual overrides and 128-event volatile history, bounded to 32 groups and 64 members/group; informational only, without background polling or firewall enforcement.
- Ten explicit global sysctl controls (including four optional conntrack limits/timeouts) plus nine per-interface IPv4/IPv6 controls (seven IPv4 and two IPv6 selectors). All are opt-in, range-checked and ownership-tracked; interface values retry on netifd `ifup`/`ifupdate` without a polling daemon. Other discovered tunables remain read-only.
- Conditional native PBR, mwan3 and mwan4 UCI editors. The editors write only their respective external UCI files; each external service owns runtime marks, routes, queues and service lifecycle. A separate SQM editor writes only `/etc/config/sqm` and validates installed scripts/devices without invoking the SQM service.
- ISP-Split coexistence safeguards for the nftables `mwan3-nft` backend: exact `render_config_ipsets` renderer-marker detection, a minimum-version gate requiring mwan3 3.6.0+, an explicit `inet mwan3` runtime-table gate matching the linked `kiddin9/openwrt-isp-split` CLI/preflight, PBR/mwan3 mask overlap reporting, and protection of `isp_split=1` tagged first-match rules from the generic Suite mwan3 editor. Same-named `ip`/`ip6` tables are inventory-only and do not satisfy that fork's requirement. The adapter does not manage ISP-Split or `inet mwan3`.
- The tunables catalogue also discovers CPUFreq policy/governor data on demand when the kernel exposes it. CPU frequencies/governors remain read-only observations, not writable Suite controls.
- Administrator-declared resource ownership ledger for PBR, mwan3/mwan4, SQM, firewall, netifd and custom backends. It records fwmark masks, routing-table IDs, ip-rule priorities, Linux interfaces and qdiscs; declared mark masks are compared with detected manager masks. Declarations are inventory only, never kernel reservations or runtime ownership proof.

## Important limitations

The following are **not implemented or not target-verified**. They must not be interpreted as working controls merely because the UI has diagnostics or a related configuration field:

- Stealth Suite packet/connection mark allocation and runtime collision-safe mark ownership. The manual ledger records declarations and configured-mask overlap only; it does not reserve resources, prove handwritten-rule coverage or control external services.
- A standalone Stealth Suite-owned PCC/weighted-balancing dataplane and mark allocator are not implemented. The native mwan4 editor exposes weighted routes, sticky source-affinity rules, health-check settings and failover strategies; the installed upstream mwan4 service owns runtime marks, routing, probes and failover. The ownership ledger is administrator-maintained documentation, not automatic collision prevention.
- mwan3 UCI configuration editing is implemented for interfaces, weighted members, policies and traffic rules. Runtime health probes, mark ownership, firewall changes and service reload remain with upstream mwan3 and are not managed by Stealth Suite.
- Exact-version live coexistence tests for PBR + mwan4 and other WAN managers.
- Integrated QoS classifiers, PCC-to-SQM coupling, rate policing and traffic counters. A guarded SQM configuration editor is present, but upstream sqm-scripts owns qdisc creation and live queue behavior.
- DNAT target pools, automated hairpin/loopback SNAT, general WAN-zone policy management, full VLAN/port-isolation workflows, STP/IGMP/MLD controls, bridge Raw ingress and flow-offload management. Explicit bridge-family input/forward MAC/EtherType/VLAN rules are implemented, but they do not provide automatic switch/VLAN isolation. Target-kernel acceptance is still required.
- General conntrack tuple management and per-connection controls. Four bounded conntrack sysctl controls are implemented; they do not expose or enumerate connection tuples.
- Additional per-interface keys outside the nine-key allowlist, arbitrary `/proc/sys` writes, driver/module parameters and boot-parameter management are not implemented. Writable controls remain limited to the ten global and nine per-interface validated allowlists.
- Presence anchors are advisory only and do not authenticate devices or enforce access policy. Same-bridge/VLAN and port isolation remain unimplemented; static MAC-group matching is limited to routed forward firewall rules.
- Per-network/per-device DNS profiles, HTTPS-based DoH and general encrypted-DNS bypass enforcement. The optional guards cover only standard TCP/853 and UDP/853 on selected forwarded-client ingress groups and router-output egress groups; they are not payload inspection or comprehensive bypass controls.
- Durable per-device DNS history, dnsmasq/SmartDNS blocked-query classification, browser URL/cosmetic filtering and HTTPS interception. dnsmasq can provide current-log-buffer requester-IP observations only when `logqueries=1` is already enabled; this is not long-term device identity or a blocked-query counter. Unbound RPZ policy-action counters are available when exposed by its control interface. dnsmasq and SmartDNS still do not inspect recursively followed CNAME targets; only the constrained Unbound RPZ adapter currently provides that behavior.
- CrowdSec decision synchronization remains owned by the installed CrowdSec firewall bouncer. The Suite's read-only `stealth-suite crowdsec inspect` parses only non-secret backend/family/table/chain/set settings from the bouncer YAML and `.local` override, then checks the configured nftables table, chain, set and chain-to-set reference. It never reads API credentials or changes CrowdSec config, decisions, sets or tables; process and config presence do not prove a live API pull or active blocking.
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
  /tmp/stealth-suite-core-0.3.0-r40.apk \
  /tmp/luci-app-stealth-suite-0.1.0-r39.apk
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
  /tmp/stealth-suite-core_0.3.0-r40_all.ipk \
  /tmp/luci-app-stealth-suite_0.1.0-r39_all.ipk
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
