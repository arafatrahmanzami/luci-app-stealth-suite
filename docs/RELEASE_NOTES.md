# Stealth Suite 0.3.0-rc1 — Release candidate

Stealth Suite is a modular OpenWrt DNS protection and network-policy suite. This is a **release candidate**, not a production certification or a claim of full SafeShield/RouterOS/pfSense parity.

## Verified package set

- `stealth-adblock` — `0.1.0-r4`
- `stealth-suite-core` — `0.3.0-r45`
- `luci-app-stealth-suite` — `0.1.0-r45`
- `stealth-suite` — `0.3.0-r12` (optional meta-package)

All four packages are architecture-independent (`all`). The package contents still depend on the target firmware's package manager, LuCI/ucode ABI, libraries, resolver layout and trusted dependency feeds.

## Included

- Feed-based DNS filtering with local allow/block rules, temporary exceptions, source attribution, bounded downloads, atomic activation and rollback.
- dnsmasq integration, constrained UCI-managed Unbound integration with RPZ QNAME/CNAME-target blocking and exact passthrough exceptions, and constrained SmartDNS `custom.conf` integration. Host CI checks real dnsmasq/Unbound parsers and a pinned SmartDNS binary with live loopback UDP/TCP A/AAAA tests, block/allow semantics and upstream-bypass checks. Target DHCP/RA client delivery and resource acceptance remain open.
- Separate DNS and core configuration backup/restore with checksums, no-write validation, a durable pre-restore checkpoint and a recovery journal. Active firewall/tunables runtime and external manager configuration are deliberately excluded from the cross-device restore bundle.
- Suite-owned `inet stealth_suite` firewall policy with dual-stack Raw/Filter, IPv4/IPv6 NAT, address/interface groups, TTL/Hop Limit rewriting, DSCP and TCP MSS ceiling rules, WAN-input guard and timed apply/confirm/rollback.
- Optional captive-portal router-service input exceptions are scoped to explicit client interface groups, address families, transports and listener ports; they remain additive to fw4 and do not manage OpenNDS.
- Ten bounded global tunables and nine explicit per-interface IPv4/IPv6 tunables. Interface rows default disabled, share ownership-aware restore, preserve administrator changes, and retry on netifd `ifup`/`ifupdate` events without a polling daemon.
- Read-only network/device/WAN discovery, PBR/mwan3/mwan4 UCI editors, and a guarded SQM editor with validated CAKE ingress/egress diffserv and host-isolation options. Forward-only per-client DSCP rules can select an explicit MAC or enabled MAC group. The Firewall page and CLI expose bounded read-only nftables per-rule packet/byte counters; no polling or counter reset is performed.
- ISP-Split/mwan3 safeguards detect both supported nftables mwan3 package names, require the renderer marker and manager version 3.6.0+, and enforce the linked `kiddin9/openwrt-isp-split` v0.2.1 runtime contract: `inet mwan3` must exist. Same-named `ip`/`ip6` tables are inventory-only and fail that fork's compatibility gate. Tagged rules and PBR/mwan mask overlap are reported; `isp_split=1` rules remain protected from generic Suite edits. The adapter does not configure or manage ISP-Split or the external mwan3 runtime.
- TTL/Hop Limit remains implemented in the Suite-owned nftables table. The legacy modemfeed TTL helper is intentionally not imported because it deletes shared legacy mangle/NAT tables.
- Host regression coverage for POSIX shell, Lua, native nftables check, real dnsmasq/Unbound parsers, real SmartDNS parser and loopback UDP/TCP query matrix, BusyBox ash/awk, firewall ownership/rollback, routing compatibility and offline Git bundle verification.

## Build evidence

The current source head is `de8b5ea4ccbcd7a6114f64d0e32b714eb51a1824` (`de8b5ea`) on `recovered/stealth-suite-20261221`.

- Host run [52592169284](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52592169284) passed native nftables syntax/capability, POSIX shell/Lua/feed, pinned SmartDNS UDP/TCP query tests, real Unbound configuration, BusyBox ash/awk and offline Git-bundle verification.
- SDK run [52592169238](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52592169238) passed all four package builds and artifact verification for OpenWrt 25.12.7 `ramips/mt7620` APK (artifact [18175153087](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52592169238)); the same-head OpenWrt 24.10.8 IPK build is still in progress.
- OpenWrt 25.12.7 APK artifact [17817027546](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51705172680), ZIP SHA-256 `25edb5ad2afb483b127ce267b89db2f996def7fde7db3c5f82b974efa1d5a4c9`.
- OpenWrt 24.10.8 IPK artifact [17816799192](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51705172680), ZIP SHA-256 `c26fbee9cadc410dc5fa217907729cce44f4ae7817276c834a9964903b45fdb0`.
- Offline source bundle artifact [17815549914](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51705172631), ZIP SHA-256 `25e486f802fadccea0c6de78f530e85125923c12dc4fa436bd32f9d48c735a36`; inner Git bundle SHA-256 `f09ca805248f1602e611b13655d12106d7d23db78480597bd97fdcc29d9966db`. A fresh empty repository verified the complete bundle and checked out the recovery branch at `c2c73011430ab62c3ce2e704eab3ca0ad1888d41`.

Current package versions are DNS `0.1.0-r4`, core `0.3.0-r45`, LuCI `0.1.0-r45`, and meta `0.3.0-r12`. The 25.12.7 APK set is verified; the current-head 24.10.8 IPK set is not yet available. No tag-triggered release or router installation was performed.

OpenWrt 24.10 reached end of life in September 2026; the 24.10.8 IPK build is retained as a compatibility matrix, not a recommended deployment target. OpenWrt 25.12.7 is the current recommended stable release. See the [OpenWrt security-support policy](https://lists.openwrt.org/pipermail/openwrt-announce/2026-December/000091.html) and [current downloads](https://downloads.openwrt.org/).

## Known limitations and acceptance gates

- There is no Stealth Suite-owned mark allocator or standalone PCC/weighted-balancing dataplane. PBR, mwan3 and mwan4 retain ownership of marks, routing tables, probes, queues and service lifecycle. Configuration editors and read-only inventories are not proof of runtime coexistence or traffic distribution.
- General fw4 zone/forwarding/NAT CRUD, bridge-family filtering, STP/IGMP/MLD management, advanced NAT pools/hairpin automation, hierarchical per-device bandwidth guarantees/rate policing, full PCC-to-SQM orchestration and a full conntrack flow manager are not implemented. QoS classification is partial: MAC/MAC-group DSCP tagging feeds native CAKE diffserv/host-isolation options; it does not impose fixed per-device rates.
- Presence anchors are advisory observations; they do not authenticate devices or enforce access policy. Same-bridge/VLAN isolation and stable device identity remain outstanding.
- The encrypted-DNS guard is a standard-port rule for selected forwarded clients, not payload inspection: HTTPS-based DoH, alternate ports, VPN tunnels, bridged traffic and router-originated DNS remain outside its scope.
- dnsmasq and SmartDNS do not inspect recursively followed CNAME targets; current CNAME-target filtering is available only through the constrained UCI-managed Unbound RPZ adapter.
- Per-device DNS attribution, dedicated blocked-query counters, browser URL/cosmetic filtering, HTTPS interception and CrowdSec firewall-bouncer integration are not implemented.
- Additional per-interface sysctl keys outside the explicit allowlist, arbitrary driver/module parameters and boot-parameter management remain read-only.
- X-WRT-specific package ABI and all physical-router acceptance remain open. No live MIR3/X-WRT install, performance benchmark, flash-write test or hardware rollback test has been performed. Do not install these OpenWrt SDK artifacts on the MIR3 as if they were X-WRT packages.

See [Installation and upgrade](INSTALLATION.md), [Current status](current-status.md), [Requirements traceability](requirements-traceability.md), [SafeShield parity](safeshield-parity.md), [native mwan3 / ISP-Split compatibility](mwan3-integration.md), and the [modemfeed source audit](modemfeed-source-audit.md).

No Git tag or GitHub Release has been created; this remains a development/release-candidate branch.
