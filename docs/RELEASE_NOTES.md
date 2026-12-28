## Current verified implementation checkpoint — 2026-12-28

The verified implementation commit is `76e263f397c604c0390d94b9bff4a7b7ae439bb3` on `work/resolve-outstanding-20261225`.

- Host run [52286807986](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52286807986) passed native nftables, full POSIX/Lua/feed, 14 Chromium tests, real SmartDNS startup/query, real Unbound, BusyBox ash/awk and exact-head Git-bundle verification.
- SDK run [52286807931](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52286807931) built/checksummed all four packages for OpenWrt 24.10.8 MT7620 IPK and OpenWrt 25.12.7 MT7620 APK.
- Verified package set: DNS `0.1.0-r24`, core `0.3.0-r92`, LuCI `0.1.0-r73`, meta `0.3.0-r12`.
- IPK artifact `18047380744` (ZIP SHA-256 `226cd5c59c01dffbc6bf1fcab201e72437cd686c4c431501eb540a5f03a287cb`); APK artifact `18047076004` (ZIP SHA-256 `fd6fcf96e53443bbc9b6f0c77425d37154f2712861e8d0e11a8aca7e96844b95`); exact-head source bundle `18047347476` (ZIP SHA-256 `7981c0850587efe262178308d0d671c6b2aac0c51639e1646248ae55d9287955`). The bundle contains the Git bundle, checksums, source metadata and nested browser ZIP; Git bundle verification passed.
- The latest DNS package adds an opt-in DoH endpoint feed source; endpoint data is not payload inspection. Core network discovery handles anonymous netifd interface sections/default-route candidates and adds strictly read-only fw4 flow-offload inspection. It reports configuration/runtime evidence only; it does not enable/disable offload or prove hardware acceleration.
- This remains an OpenWrt host/SDK checkpoint, not X-WRT/MIR3 hardware certification, complete SafeShield/RouterOS/pfSense parity or a production release. No tag or GitHub Release exists. No router or OpenLink state was changed.

## CAKE SQM advanced controls — r71 verified

LuCI package release `0.1.0-r71` adds bounded CAKE ingress/egress options through upstream SQM `iqdisc_opts` and `eqdisc_opts`: host isolation, NAT awareness, DiffServ preset, wash, ACK filtering, GSO splitting and ingress-only autorate when download shaping is active. The controls require both the CAKE qdisc and advanced-options switch. Host regressions cover valid combinations, conflicts, unsupported/shell-like tokens, fwmark rejection, direction/rate restrictions, non-CAKE qdisc rejection and preservation of out-of-band values when the editor is disabled. Upstream `sqm-scripts` remains the qdisc/service owner; Stealth Suite does not restart or manage the SQM service. The exact host and both SDK workflows passed; see `docs/sqm-integration.md`.

## Historical work-branch candidate snapshot — 2026-12-25 (superseded by the verified checkpoint above)

Candidate package versions: DNS `0.1.0-r7`, core `0.3.0-r46`, LuCI `0.1.0-r43`, optional meta `0.3.0-r12`.

The work branch adds separately opt-in client-ingress and router-output guards for standard DoT/DoQ ports, configuration-only encrypted-DNS coverage reporting, read-only CrowdSec bouncer topology diagnostics, Unbound RPZ counters, optional dnsmasq requester-IP observations, and an independent bridge-family filter table with rollback. The firewall editor supports typed IPv4/IPv6 DNAT/SNAT address ranges and target-port ranges where nftables accepts them, plus explicitly scoped IPv4/IPv6 DNAT hairpin SNAT. IPv6 address-pool hairpin uses one translated target port; target-port ranges on IPv6 address pools are rejected. It also hardens transient upstream fetch retries without changing pinned SDK source revisions or blob checks.

**Historical status:** this text records the pre-verification candidate before the later DNS r24/core r92/LuCI r73 implementation and exact-head checks listed above. It is superseded for current package versions and artifacts; the limitations that follow remain relevant where they describe features not implemented or target acceptance still outstanding.

The candidate does not provide comprehensive HTTPS DoH, arbitrary alternate-port, VPN or bridged DNS bypass enforcement; durable/stable-identity DNS attribution; full EasyList/uBlock procedural browser filtering; general fw4 zone/forwarding/NAT CRUD beyond the Suite's typed owned-object operations; Suite-managed CrowdSec LAPI/decision streaming; or integrated QoS classifier/hierarchical shaping. Advanced NAT maps, automatic port-forward lifecycle, live target-kernel NAT/hairpin return-path acceptance and broader DNS bypass diagnostics remain explicit follow-up requirements.

Stealth Suite is a modular OpenWrt DNS protection and network-policy suite. This is a **release candidate**, not a production certification or a claim of full SafeShield/RouterOS/pfSense parity.

## Verified package set

- `stealth-adblock` — `0.1.0-r24`
- `stealth-suite-core` — `0.3.0-r92`
- `luci-app-stealth-suite` — `0.1.0-r73`
- `stealth-suite` — `0.3.0-r12` (optional meta-package)

All four packages are architecture-independent (`all`). The package contents still depend on the target firmware's package manager, LuCI/ucode ABI, libraries, resolver layout and trusted dependency feeds.

## Included

- Feed-based DNS filtering with local allow/block rules, temporary exceptions, source attribution, bounded downloads, atomic activation and rollback.
- dnsmasq integration, constrained UCI-managed Unbound integration with RPZ QNAME/CNAME-target blocking and exact passthrough exceptions, and constrained SmartDNS `custom.conf` integration. Host CI checks real dnsmasq/Unbound parsers and a pinned SmartDNS binary with live loopback UDP/TCP A/AAAA tests, block/allow semantics and upstream-bypass checks. Target DHCP/RA client delivery and resource acceptance remain open.
- Separate DNS and core configuration backup/restore with checksums, no-write validation, a durable pre-restore checkpoint and a recovery journal. Active firewall/tunables runtime and external manager configuration are deliberately excluded from the cross-device restore bundle.
- Suite-owned `inet stealth_suite` firewall policy with dual-stack Raw/Filter, IPv4/IPv6 NAT, address/interface groups, TTL/Hop Limit rewriting, DSCP and TCP MSS ceiling rules, WAN-input guard and timed apply/confirm/rollback.
- Optional captive-portal router-service input exceptions are scoped to explicit client interface groups, address families, transports and listener ports; they remain additive to fw4 and do not manage OpenNDS.
- Ten bounded global tunables and nine explicit per-interface IPv4/IPv6 tunables. Interface rows default disabled, share ownership-aware restore, preserve administrator changes, and retry on netifd `ifup`/`ifupdate` events without a polling daemon.
- Read-only network/device/WAN discovery, PBR/mwan3/mwan4 UCI editors, SQM configuration editor, routing-resource diagnostics and administrator-declared ownership ledger.
- ISP-Split/mwan3 safeguards detect both supported nftables mwan3 package names, require the renderer marker and manager version 3.6.0+, and enforce the linked `kiddin9/openwrt-isp-split` v0.2.1 runtime contract: `inet mwan3` must exist. Same-named `ip`/`ip6` tables are inventory-only and fail that fork's compatibility gate. Tagged rules and PBR/mwan mask overlap are reported; `isp_split=1` rules remain protected from generic Suite edits. The adapter does not configure or manage ISP-Split or the external mwan3 runtime.
- TTL/Hop Limit remains implemented in the Suite-owned nftables table. The legacy modemfeed TTL helper is intentionally not imported because it deletes shared legacy mangle/NAT tables.
- Host regression coverage for POSIX shell, Lua, native nftables check, real dnsmasq/Unbound parsers, real SmartDNS parser and loopback UDP/TCP query matrix, BusyBox ash/awk, firewall ownership/rollback, routing compatibility and offline Git bundle verification.

## Build evidence

The latest fully CI-verified code checkpoint is `c2c73011430ab62c3ce2e704eab3ca0ad1888d41` (`c2c7301`) on `recovered/stealth-suite-20261221`.

- Host run [51705172631](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51705172631) passed native nftables syntax/capability, POSIX shell/Lua/feed, pinned SmartDNS build and live UDP/TCP query tests, real Unbound configuration, BusyBox ash/awk and offline Git-bundle verification.
- SDK run [51705172680](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51705172680) passed all four-package builds for OpenWrt 25.12.7 `ramips/mt7620` APK and OpenWrt 24.10.8 `ramips/mt7620` IPK.
- OpenWrt 25.12.7 APK artifact [17817027546](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51705172680), ZIP SHA-256 `25edb5ad2afb483b127ce267b89db2f996def7fde7db3c5f82b974efa1d5a4c9`.
- OpenWrt 24.10.8 IPK artifact [17816799192](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51705172680), ZIP SHA-256 `c26fbee9cadc410dc5fa217907729cce44f4ae7817276c834a9964903b45fdb0`.
- Offline source bundle artifact [17815549914](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51705172631), ZIP SHA-256 `25e486f802fadccea0c6de78f530e85125923c12dc4fa436bd32f9d48c735a36`; inner Git bundle SHA-256 `f09ca805248f1602e611b13655d12106d7d23db78480597bd97fdcc29d9966db`. A fresh empty repository verified the complete bundle and checked out the recovery branch at `c2c73011430ab62c3ce2e704eab3ca0ad1888d41`.

The verified package set remains DNS `0.1.0-r4`, core `0.3.0-r40`, LuCI `0.1.0-r39`, and meta `0.3.0-r12`. All four IPK control records declare `Architecture: all`. No tag-triggered release or router installation was performed.

OpenWrt 24.10 reached end of life in September 2026; the 24.10.8 IPK build is retained as a compatibility matrix, not a recommended deployment target. OpenWrt 25.12.7 is the current recommended stable release. See the [OpenWrt security-support policy](https://lists.openwrt.org/pipermail/openwrt-announce/2026-December/000091.html) and [current downloads](https://downloads.openwrt.org/).

## Known limitations and acceptance gates

- There is no Stealth Suite-owned mark allocator or standalone PCC/weighted-balancing dataplane. PBR, mwan3 and mwan4 retain ownership of marks, routing tables, probes, queues and service lifecycle. Configuration editors and read-only inventories are not proof of runtime coexistence or traffic distribution.
- General fw4 zone/forwarding/NAT CRUD, bridge-family filtering, STP/IGMP/MLD management, advanced NAT pools/hairpin automation, integrated QoS classifiers, rate policing and a full conntrack flow manager are not implemented.
- Presence anchors are advisory observations; they do not authenticate devices or enforce access policy. Same-bridge/VLAN isolation and stable device identity remain outstanding.
- The encrypted-DNS guard is a standard-port rule for selected forwarded clients, not payload inspection: HTTPS-based DoH, alternate ports, VPN tunnels, bridged traffic and router-originated DNS remain outside its scope.
- dnsmasq and SmartDNS do not inspect recursively followed CNAME targets; current CNAME-target filtering is available only through the constrained UCI-managed Unbound RPZ adapter.
- Per-device DNS attribution, dedicated blocked-query counters, browser URL/cosmetic filtering, HTTPS interception and CrowdSec firewall-bouncer integration are not implemented.
- Additional per-interface sysctl keys outside the explicit allowlist, arbitrary driver/module parameters and boot-parameter management remain read-only.
- X-WRT-specific package ABI and all physical-router acceptance remain open. No live MIR3/X-WRT install, performance benchmark, flash-write test or hardware rollback test has been performed. Do not install these OpenWrt SDK artifacts on the MIR3 as if they were X-WRT packages.

See [Installation and upgrade](INSTALLATION.md), [Current status](current-status.md), [Requirements traceability](requirements-traceability.md), [SafeShield parity](safeshield-parity.md), [native mwan3 / ISP-Split compatibility](mwan3-integration.md), and the [modemfeed source audit](modemfeed-source-audit.md).

No Git tag or GitHub Release has been created; this remains a development/release-candidate branch.
