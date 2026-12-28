# Stealth Suite 0.3.0-rc1 — Release candidate

## Current verified work-branch checkpoint — 2026-12-28

The fully verified router-package baseline is work-branch commit `6b10bc8d1e715ebf40c83fd68bd6daf698c03d21`.

- Host run [52217792008](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52217792008) passed native nftables syntax and generated-rule parsing, the full POSIX/Lua/feed suite, the optional Chromium companion, real SmartDNS startup/query checks, real Unbound parsing, BusyBox ash/awk and offline Git-bundle verification. No missing-nft-binary skip occurred.
- SDK run [52217792023](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52217792023) built and checksum-verified all four router packages for OpenWrt 25.12.7 MT7620 APK and OpenWrt 24.10.8 MT7620 IPK.
- Verified router package set: DNS `0.1.0-r19`, core `0.3.0-r82`, LuCI `0.1.0-r70`, meta `0.3.0-r12`.
- SDK artifacts: APK `18019696138` (ZIP SHA-256 `9758fa8d35aa86bf38a47717dd05423580e70f1e3dd860deb337f0e806f0d467`); IPK `18017449856` (ZIP SHA-256 `fe0abd7cca01c96b399b0737aa095e6701da656febffeaeb1ccf9d076c7dd4a7`).
- Exact-head source bundle: `18018659825` (ZIP SHA-256 `88cf803f9aa4da07d1562ce005ea3fc1ee610c0a747d6cc12277921bbde1d4a6`). Its embedded checksums, browser ZIP hierarchy and Git bundle were independently verified; the bundle points to branch `work/resolve-outstanding-20261225` at `6b10bc8`.
- This remains an OpenWrt MT7620 host/SDK checkpoint, not X-WRT/MIR3 hardware certification, complete SafeShield/RouterOS/pfSense parity or a production release. No tag or GitHub Release exists.

## Current r71 source candidate — exact-commit CI pending

LuCI package release `0.1.0-r71` adds bounded CAKE advanced options through upstream SQM `iqdisc_opts` and `eqdisc_opts`: host-isolation mode, NAT awareness, DiffServ preset, wash, ACK filtering, GSO splitting, and ingress-only autorate when download shaping is active. The controls appear only when CAKE advanced options are enabled. The validator rejects unrecognised tokens, conflicting modes, arbitrary shell/TC syntax and CAKE `fwmark` selectors; existing out-of-band settings remain untouched when the advanced editor is disabled. External `sqm-scripts` remains the qdisc/service owner. This candidate requires its own full host, APK and IPK CI before r71 artifacts can be installed.

## Isolated work-branch candidate — 2026-12-25 (not release verified)

Candidate package versions: DNS `0.1.0-r7`, core `0.3.0-r46`, LuCI `0.1.0-r43`, optional meta `0.3.0-r12`.

The work branch adds separately opt-in client-ingress and router-output guards for standard DoT/DoQ ports, configuration-only encrypted-DNS coverage reporting, read-only CrowdSec bouncer topology diagnostics, Unbound RPZ counters, optional dnsmasq requester-IP observations, and an independent bridge-family filter table with rollback. The firewall editor supports typed IPv4/IPv6 DNAT/SNAT address ranges and target-port ranges where nftables accepts them, plus explicitly scoped IPv4/IPv6 DNAT hairpin SNAT. IPv6 address-pool hairpin uses one translated target port; target-port ranges on IPv6 address pools are rejected. It also hardens transient upstream fetch retries without changing pinned SDK source revisions or blob checks.

**Verification status:** this candidate still requires host tests and both OpenWrt MT7620 SDK builds to pass on the same final branch HEAD. The “Verified package set” and artifact hashes below refer only to the earlier recovery-branch checkpoint; they do not include these candidate changes. Do not install candidate package files until the final branch checks pass.

The candidate does not provide comprehensive HTTPS DoH, arbitrary alternate-port, VPN or bridged DNS bypass enforcement; durable/stable-identity DNS attribution; full EasyList/uBlock procedural browser filtering; general fw4 zone/forwarding/NAT CRUD beyond the Suite's typed owned-object operations; Suite-managed CrowdSec LAPI/decision streaming; or integrated QoS classifier/hierarchical shaping. Advanced NAT maps, automatic port-forward lifecycle, live target-kernel NAT/hairpin return-path acceptance and broader DNS bypass diagnostics remain explicit follow-up requirements.

Stealth Suite is a modular OpenWrt DNS protection and network-policy suite. This is a **release candidate**, not a production certification or a claim of full SafeShield/RouterOS/pfSense parity.

## Verified package set

- `stealth-adblock` — `0.1.0-r4`
- `stealth-suite-core` — `0.3.0-r40`
- `luci-app-stealth-suite` — `0.1.0-r39`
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
