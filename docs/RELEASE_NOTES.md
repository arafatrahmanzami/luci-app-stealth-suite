# Stealth Suite 0.3.0-rc1 — Release candidate

Stealth Suite is a modular OpenWrt DNS protection and network-policy suite. This is a **release candidate**, not a production certification or a claim of full SafeShield/RouterOS/pfSense parity.

## Verified package set

- `stealth-adblock` — `0.1.0-r4`
- `stealth-suite-core` — `0.3.0-r40`
- `luci-app-stealth-suite` — `0.1.0-r39`
- `stealth-suite` — `0.3.0-r12` (optional meta-package)

All four packages are architecture-independent (`all`). The package contents still depend on the target firmware's package manager, LuCI/ucode ABI, libraries, resolver layout and trusted dependency feeds.

## Included

- Feed-based DNS filtering with local allow/block rules, temporary exceptions, source attribution, bounded downloads, atomic activation and rollback.
- dnsmasq integration, constrained UCI-managed Unbound integration with RPZ QNAME/CNAME-target blocking and exact passthrough exceptions, and constrained SmartDNS `custom.conf` integration. Host CI checks real dnsmasq/Unbound parser behavior and a real SmartDNS parser/startup path; SmartDNS live client queries and DHCP/RA delivery remain target acceptance gates.
- Separate DNS and core configuration backup/restore with checksums, no-write validation, a durable pre-restore checkpoint and a recovery journal. Active firewall/tunables runtime and external manager configuration are deliberately excluded from the cross-device restore bundle.
- Suite-owned `inet stealth_suite` firewall policy with dual-stack Raw/Filter, IPv4/IPv6 NAT, address/interface groups, TTL/Hop Limit rewriting, DSCP and TCP MSS ceiling rules, WAN-input guard and timed apply/confirm/rollback.
- Optional captive-portal router-service input exceptions are scoped to explicit client interface groups, address families, transports and listener ports; they remain additive to fw4 and do not manage OpenNDS.
- Ten bounded global tunables and nine explicit per-interface IPv4/IPv6 tunables. Interface rows default disabled, share ownership-aware restore, preserve administrator changes, and retry on netifd `ifup`/`ifupdate` events without a polling daemon.
- Read-only network/device/WAN discovery, PBR/mwan3/mwan4 UCI editors, SQM configuration editor, routing-resource diagnostics and administrator-declared ownership ledger.
- ISP-Split/mwan3 safeguards detect both supported nftables mwan3 package names, require the renderer marker and manager version 3.6.0+, and enforce the linked `kiddin9/openwrt-isp-split` v0.2.1 runtime contract: `inet mwan3` must exist. Same-named `ip`/`ip6` tables are inventory-only and fail that fork's compatibility gate. Tagged rules and PBR/mwan mask overlap are reported; `isp_split=1` rules remain protected from generic Suite edits. The adapter does not configure or manage ISP-Split or the external mwan3 runtime.
- TTL/Hop Limit remains implemented in the Suite-owned nftables table. The legacy modemfeed TTL helper is intentionally not imported because it deletes shared legacy mangle/NAT tables.
- Host regression coverage for POSIX shell, Lua, native nftables check, real dnsmasq/Unbound parsers, real SmartDNS parser/startup, BusyBox ash/awk, firewall ownership/rollback, routing compatibility and offline Git bundle verification.

## Build evidence

The recovery-branch code checkpoint `a1464c89e694414d9c196270dc1b5467c4bb3367` (`a1464c8`) passed host run [51643901338](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51643901338) and dual-SDK run [51643901323](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51643901323).

- OpenWrt 25.12.7 `ramips/mt7620` APK artifact: [17792485591](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51643901323), ZIP SHA-256 `de67e29d51fff3884fe834aeab2638224311bf5f0431996360b03d8e1b585375`.
- OpenWrt 24.10.8 `ramips/mt7620` IPK artifact: [17791348507](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51643901323), ZIP SHA-256 `01fcbaba31e67c9057f75e4e52f26419e78d2a94f14a2fe3a51475e1cf40f8b5`.
- Offline source bundle artifact: [17792297878](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51643901338), ZIP SHA-256 `9b0b41db913358502395436f3b60bc938fbf84c8da3fd138dea85d10f9a3c725`; inner Git bundle SHA-256 `f7a8ed252880ff1078364f0126830635032d2e16dee282c72b06fefe8023b03f`.

These artifact IDs and checksums refer to the `a1464c8` code checkpoint and include core `0.3.0-r40` and LuCI `0.1.0-r39`. All IPK control records declare `Architecture: all`. No tag-triggered release or router installation was performed.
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
