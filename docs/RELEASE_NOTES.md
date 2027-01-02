## Current verified implementation checkpoint — 2027-01-02

The implementation candidate is `b102382db9e066f03acb2b637d3765691321962a` on `work/resolve-outstanding-20261225`. Package versions: DNS `0.1.0-r25`, core `0.3.0-r139`, LuCI `0.1.0-r84`, meta `0.3.0-r12`.

- Host workflow [53175969081](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53175969081) passed native nftables, POSIX/Lua/feed, Chromium companion, real SmartDNS configuration/startup, real Unbound parser, BusyBox ash/awk and offline Git-bundle verification.
- Imou HX21 / LC-HX3001 ImmortalWrt 24.10.6 Filogic AArch64 IPK: workflow [53175969100](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53175969100), artifact `18415603334`, ZIP SHA-256 `5db892f27e805ad2faffba738fdd072a2b419e63657e698b443e9950e99fc5af`.
- OpenWrt 24.10.8 MT7620 IPK and OpenWrt 25.12.7 MT7620 APK: workflow [53175969131](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53175969131), artifacts `18415949925` (SHA-256 `7082aff14827d71481876b761256eea7aa871f2f4904f38099726a1fbba0df52`) and `18416602172` (SHA-256 `03bed76896fb97e905666e9b64d653ca81b950890e3313a9ab73264f5b68d146`).
- Native Xiaomi Mi Router 3 / X-WRT 6.18.55 MIPS/APK: workflow [53175969180](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53175969180), artifact `18417929049`, ZIP SHA-256 `172a5a0f63e69b6ada3e7b3dce1414212a73a95745813ef5bf7898b211d47784`. The package build used pinned X-WRT source `d4ebb18563a339494615984509e9a149fb320090`, pinned package/LuCI feeds, the `xiaomi_miwifi-r3` profile and kernel 6.18.55. It built the four Suite APKs plus `ip-bridge-7.3.0-r1.apk`; `ip-bridge` depends on `libnl-tiny1-2025.12.02~40493a65-r1.apk`. The original downloadable Suite artifact did not include these two dependency APKs; keep the matching pinned X-WRT feed enabled or install the matching dependency packages already supplied by the firmware.
- The four package archives and included manifests were downloaded and verified. The two IPK bundles' control records declare `Architecture: all`. The native X-WRT bundle records exact source/feed/target information in `SOURCE.txt`.
- A follow-up X-WRT packaging workflow is rebuilding the MIR3 archive with `ip-bridge` and `libnl-tiny1` included as an offline dependency closure; until it passes checksum and artifact verification, use the feed/dependency guidance above.

This is host and package-build evidence only. Neither physical router has been installed, modified or tested for DHCP/RA delivery, resolver lifecycle, packet paths, VLAN apply/read-back, rollback or resource consumption. No production tag or GitHub Release was published. Generic OpenWrt MT7620 packages are not substitutes for the native X-WRT MIR3 build.

---
## Current verified implementation checkpoint — 2026-12-29

The verified implementation commit is `8305d59a65627d34e68f1ed15fba453226e3ee97` on `work/resolve-outstanding-20261225`.

- Host run [52430924415](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52430924415) passed native nftables, full POSIX/Lua/feed, 14 Chromium tests, real dnsmasq/Unbound parsers, real SmartDNS startup/query, BusyBox ash/awk including bridge postrouting tests, and exact-head Git-bundle verification.
- SDK run [52430924401](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52430924401) built/checksummed all four packages for OpenWrt 24.10.8 MT7620 IPK and 25.12.7 MT7620 APK.
- Verified package set: DNS `0.1.0-r25`, core `0.3.0-r100`, LuCI `0.1.0-r78`, meta `0.3.0-r12`.
- IPK artifact `18107066986` (SHA-256 `9852a3acc7bd1b9ca1870ea5c11723a6d16c4620e33c0a7b2f12c373bbdb2cc5`); APK artifact `18106288755` (SHA-256 `5db0b88e7583a9e7567fc67ed46e0171ab2d3d280a44143a5a37bd296a65a79d`); exact-head source bundle `18107248768` (SHA-256 `9adb1043917788db22fed12dbf2bb37b0c6e3423ca55378a35e30f9eb0178220`). All inner package/source manifests pass; a fresh clone resolves to the exact branch head.
- Core r100 / LuCI r78 add bridge-family `postrouting` filtering at priority `-200`. The postrouting hook requires a sysfs-verified egress bridge port and rejects ingress selectors. Early `prerouting` remains at `-300`; `input`/`forward` remain at `-200`. The bridge `output` hook is deliberately not exposed because the physical egress port is not yet selected.
- This is an OpenWrt host/SDK checkpoint, not X-WRT/MIR3 hardware certification, complete SafeShield/RouterOS/pfSense parity or a production release. No tag or GitHub Release exists. No router or OpenLink state was changed.

## CAKE SQM advanced controls — r71 verified

LuCI package release `0.1.0-r71` introduced bounded CAKE ingress/egress options through upstream SQM `iqdisc_opts` and `eqdisc_opts`: host isolation, NAT awareness, DiffServ preset, wash, ACK filtering, GSO splitting and ingress-only autorate when download shaping is active. The controls require both the CAKE qdisc and advanced-options switch. Host regressions cover valid combinations, conflicts, unsupported/shell-like tokens, fwmark rejection, direction/rate restrictions, non-CAKE qdisc rejection and preservation of out-of-band values when the editor is disabled. Upstream `sqm-scripts` remains the qdisc/service owner; Stealth Suite does not restart or manage the SQM service. The exact host and both SDK workflows passed; see `docs/sqm-integration.md`.

## Historical work-branch candidate snapshot — 2026-12-25 (superseded by the verified checkpoint above)

Candidate package versions: DNS `0.1.0-r7`, core `0.3.0-r46`, LuCI `0.1.0-r43`, optional meta `0.3.0-r12`.

The work branch adds separately opt-in client-ingress and router-output guards for standard DoT/DoQ ports, configuration-only encrypted-DNS coverage reporting, read-only CrowdSec bouncer topology diagnostics, Unbound RPZ counters, optional dnsmasq requester-IP observations, and an independent bridge-family filter table with rollback. The firewall editor supports typed IPv4/IPv6 DNAT/SNAT address ranges and target-port ranges where nftables accepts them, plus explicitly scoped IPv4/IPv6 DNAT hairpin SNAT. IPv6 address-pool hairpin uses one translated target port; target-port ranges on IPv6 address pools are rejected. It also hardens transient upstream fetch retries without changing pinned SDK source revisions or blob checks.

**Historical status:** this text records the pre-verification candidate before the later DNS r24/core r92/LuCI r73 implementation and exact-head checks listed above. It is superseded for current package versions and artifacts; the limitations that follow remain relevant where they describe features not implemented or target acceptance still outstanding.

The candidate does not provide comprehensive HTTPS DoH, arbitrary alternate-port, VPN or bridged DNS bypass enforcement; durable/stable-identity DNS attribution; full EasyList/uBlock procedural browser filtering; general fw4 zone/forwarding/NAT CRUD beyond the Suite's typed owned-object operations; Suite-managed CrowdSec LAPI/decision streaming; or integrated QoS classifier/hierarchical shaping. Advanced NAT maps, automatic port-forward lifecycle, live target-kernel NAT/hairpin return-path acceptance and broader DNS bypass diagnostics remain explicit follow-up requirements.

Stealth Suite is a modular OpenWrt DNS protection and network-policy suite. This is a **release candidate**, not a production certification or a claim of full SafeShield/RouterOS/pfSense parity.

## Verified package set

- `stealth-adblock` — `0.1.0-r25`
- `stealth-suite-core` — `0.3.0-r100`
- `luci-app-stealth-suite` — `0.1.0-r78`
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
- Unrestricted generic fw4 options/CRUD and advanced NAT maps remain unsupported. Typed zones, forwardings, redirects, SNAT/masquerade, restricted filter rules and narrowly scoped flow-offload defaults are implemented with timed rollback. Automatic VLAN isolation, STP/IGMP/MLD management, advanced NAT pools/hairpin automation, hierarchical QoS and a full conntrack flow manager remain outstanding.
- Presence anchors are advisory observations; they do not authenticate devices or enforce access policy. Same-bridge/VLAN isolation and stable device identity remain outstanding.
- The encrypted-DNS guard is a standard-port rule for selected forwarded clients, not payload inspection: HTTPS-based DoH, alternate ports, VPN tunnels, bridged traffic and router-originated DNS remain outside its scope.
- dnsmasq and SmartDNS do not inspect recursively followed CNAME targets; current CNAME-target filtering is available only through the constrained UCI-managed Unbound RPZ adapter.
- Per-device DNS attribution, dedicated blocked-query counters, browser URL/cosmetic filtering, HTTPS interception and CrowdSec firewall-bouncer integration are not implemented.
- Additional per-interface sysctl keys outside the explicit allowlist, arbitrary driver/module parameters and boot-parameter management remain read-only.
- X-WRT-specific package ABI and all physical-router acceptance remain open. No live MIR3/X-WRT install, performance benchmark, flash-write test or hardware rollback test has been performed. Do not install these OpenWrt SDK artifacts on the MIR3 as if they were X-WRT packages.

See [Installation and upgrade](INSTALLATION.md), [Current status](current-status.md), [Requirements traceability](requirements-traceability.md), [SafeShield parity](safeshield-parity.md), [native mwan3 / ISP-Split compatibility](mwan3-integration.md), and the [modemfeed source audit](modemfeed-source-audit.md).

No Git tag or GitHub Release has been created; this remains a development/release-candidate branch.
