# Stealth Suite 0.3.0-rc1 — Release candidate

Stealth Suite is a modular OpenWrt DNS protection and network-policy suite. This is a **release candidate**, not a production certification or a claim of full SafeShield/RouterOS/pfSense parity.

## Current source package set (current-head build verification pending)

- `stealth-adblock` — `0.1.0-r4`
- `stealth-suite-core` — `0.3.0-r73`
- `luci-app-stealth-suite` — `0.1.0-r66`
- `stealth-suite` — `0.3.0-r12` (optional meta-package)

All four packages are architecture-independent (`all`). The package contents still depend on the target firmware's package manager, LuCI/ucode ABI, libraries, resolver layout and trusted dependency feeds.

## Included

- Feed-based DNS filtering with local allow/block rules, temporary exceptions, source attribution, bounded downloads, atomic activation and rollback.
- dnsmasq integration, constrained UCI-managed Unbound integration with RPZ QNAME/CNAME-target blocking and exact passthrough exceptions, and constrained SmartDNS `custom.conf` integration. Host CI checks real dnsmasq/Unbound parsers and a pinned SmartDNS binary with live loopback UDP/TCP A/AAAA tests, block/allow semantics and upstream-bypass checks. Target DHCP/RA client delivery and resource acceptance remain open.
- Separate DNS and core configuration backup/restore with checksums, no-write validation, a durable pre-restore checkpoint and a recovery journal. Active firewall/tunables runtime and external manager configuration are deliberately excluded from the cross-device restore bundle.
- Suite-owned `inet stealth_suite` firewall policy with dual-stack Raw/Filter, IPv4/IPv6 NAT, address/interface groups, TTL/Hop Limit rewriting, DSCP and TCP MSS ceiling rules, WAN-input guard and timed apply/confirm/rollback. Selected-client DNS, tunnel-egress and physical-WAN egress guards refuse to render when firewall UCI/defaults cannot be read, a listed offload option cannot be retrieved, fw4 software/hardware flow offload is enabled, any nftables flowtable exists, or flowtable inspection fails; overlapping tunnel/WAN group members are rejected.
- Optional captive-portal router-service input exceptions are scoped to explicit client interface groups, address families, transports and listener ports; they remain additive to fw4 and do not manage OpenNDS.
- Fourteen bounded global tunables and twelve explicit per-interface IPv4/IPv6 tunables, including TCP FIN/keepalive timing and per-interface ARP controls. New entries are disabled by default and share the ownership-aware apply/restore path. Conntrack adds an optional read-only flow sample limited to 100 original-direction records; default diagnostics continue to hide endpoints.
- Read-only network/device/WAN discovery includes bridge-port forwarding state and STP path priority/cost using `bridge -d link show` with a standard bridge-link fallback. PBR/mwan3/mwan4 UCI editors and a guarded SQM editor expose validated CAKE ingress/egress diffserv and host-isolation options. Forward-only per-client DSCP rules can select an explicit MAC or enabled MAC group. The Firewall page and CLI expose bounded read-only nftables per-rule packet/byte counters; no polling or counter reset is performed.
- ISP-Split/mwan3 safeguards detect both supported nftables mwan3 package names, require the renderer marker and manager version 3.6.0+, and enforce the linked `kiddin9/openwrt-isp-split` v0.2.1 runtime contract: `inet mwan3` must exist. Same-named `ip`/`ip6` tables are inventory-only and fail that fork's compatibility gate. Tagged rules and PBR/mwan mask overlap are reported; `isp_split=1` rules remain protected from generic Suite edits. The adapter does not configure or manage ISP-Split or the external mwan3 runtime.
- TTL/Hop Limit remains implemented in the Suite-owned nftables table. The legacy modemfeed TTL helper is intentionally not imported because it deletes shared legacy mangle/NAT tables.
- Host regression coverage for POSIX shell, Lua, native nftables check, real dnsmasq/Unbound parsers, real SmartDNS parser and loopback UDP/TCP query matrix, BusyBox ash/awk, firewall ownership/rollback, routing compatibility and offline Git bundle verification.

## Historical build evidence (these artifacts do not contain current r73/r66 source)

The historical checkpoint below documents an earlier green build only. Current recovery-branch source is core `0.3.0-r73` and LuCI `0.1.0-r66`; current-head host and both SDK jobs must complete before these revisions are treated as build-verified.

- Host run [52592169284](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52592169284) passed native nftables syntax/capability, POSIX shell/Lua/feed, pinned SmartDNS UDP/TCP query tests, real Unbound configuration, BusyBox ash/awk and offline Git-bundle verification.
- SDK run [52592169238](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52592169238) passed all four-package builds and artifact verification for OpenWrt 25.12.7 `ramips/mt7620` APK and OpenWrt 24.10.8 `ramips/mt7620` IPK.
- OpenWrt 25.12.7 APK artifact [18175153087](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52592169238), ZIP SHA-256 `234c9ac64257c23fb77a6eb2801450f80601d049b5569fc5533630ae0498eb8e`.
- OpenWrt 24.10.8 IPK artifact [18173209797](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52592169238), ZIP SHA-256 `2ccfd7560f0208d13cf7bdaa61e567cc5d91f09e1a20716353afa22a56d89ec1`.
- Offline source bundle artifact [18175041941](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52592169284), ZIP SHA-256 `e8c1193a5d834479f3ef1041d4c390f6f0848147817e8d496ee0b72e65df2071`.

The historical artifacts listed above contain DNS `0.1.0-r4`, core `0.3.0-r45`, LuCI `0.1.0-r45`, and meta `0.3.0-r12`; they do not contain the current r73/r66 source; these are historical packages and are not deployable as the current source. Those earlier four-package SDK artifacts were verified and their IPK control records declare `Architecture: all`. No tag-triggered release or router installation was performed.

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
