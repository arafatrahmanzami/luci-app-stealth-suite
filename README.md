# Stealth Suite for OpenWrt

[![Host tests](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/workflows/tests.yml/badge.svg?branch=work%2Fresolve-outstanding-20261225)](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/workflows/tests.yml)
[![OpenWrt SDK and release](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/workflows/openwrt-sdk.yml/badge.svg?branch=work%2Fresolve-outstanding-20261225)](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/workflows/openwrt-sdk.yml)

**A modular, low-overhead DNS protection and network-policy suite with a native LuCI interface.**

Stealth Suite combines a router-wide DNS domain-filtering engine with a shared OpenWrt core for firewall policy, network inventory, routing diagnostics, tunables and device telemetry. It is independent of OpenLink and OpenNDS.

> [!IMPORTANT]
> **Development / release-candidate status.** Exact branch head `e7d39551fe0a8b34697c777f324990553bfa7966` passed host run [52213342355](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52213342355) and SDK run [52213342349](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52213342349) on 2026-12-28. The host run passed native nftables, POSIX shell/Lua/feed tests, the optional Chromium companion, real SmartDNS startup/query tests, real Unbound parsing, BusyBox ash/awk and offline Git-bundle verification. Both SDK jobs built and checksum-verified all four router packages for OpenWrt 24.10.8 MT7620 IPK and 25.12.7 MT7620 APK. The browser companion is separately packaged from the router packages. A follow-up on this same branch fixes the ZIP directory layout and adds PBR-version-gated mwan4 strategy validation; that follow-up requires its own exact-commit CI. These tests are not complete SafeShield/RouterOS/pfSense parity or live-router acceptance. No production tag or GitHub Release exists. Do not install official OpenWrt artifacts on X-WRT/MIR3 until the exact firmware/package ABI is matched.
> **Current r70 candidate:** the preceding `1204d7f` host run passed its initial native nftables gate but caught a Lua syntax typo in the new PBR page. The exact typo is corrected in the current source. This follow-up also makes the firewall test discover `/usr/sbin/nft` itself, explicitly passes the binary to the full test workflow, tests installed PBR version extraction and full-length strategy names, and increments LuCI to `r70`. Fresh host, APK and IPK checks are required before `r70` can be installed. The `5cc2602` host run also found two test-script mode bits lost in a tree update; the next commit restores executable mode for both scripts.


## Package set on the work branch

| Package | Version | Purpose |
|---|---:|---|
| `stealth-adblock` | `0.1.0-r19` | DNS feeds, local rules, resolver adapters, privacy-preserving dnsmasq statistics and network DNS audit |
| `stealth-suite-core` | `0.3.0-r82` | Shared diagnostics, recovery, network discovery, firewall/NAT, PCC, ownership inventory and tunables |
| `luci-app-stealth-suite` | `0.1.0-r70` (candidate) | Unified LuCI management interface; PBR/mwan4 strategy validation |
| `stealth-suite` | `0.3.0-r12` | Optional convenience meta-package |

The package metadata declares `Architecture: all`. These packages ship shell, Lua, UCI and data files, not CPU-specific application binaries. This does **not** remove the need to match the OpenWrt release, package manager, dependencies, LuCI ABI, resolver integration and firmware family.

## Optional browser companion

The separate `clients/stealth-suite-browser` Manifest V3 companion adds local browser URL-path and cosmetic CSS filtering. It is **not** part of the four router packages and does not run on the router. It targets Chromium 121+, starts disabled, imports a bounded local JSON policy, uses the browser declarative network rules engine, and requests site access only for cosmetic-filter domains. It does not collect browsing history, expose matched-request counters, download feeds, intercept HTTPS contents or synchronize policies automatically with the router. See [Browser Companion documentation](clients/stealth-suite-browser/README.md).

## Branch layout and what the default branch contains

The repository default branch is **`dev/initial-core`**. There is no branch named `main`.

- Default branch HEAD: `f97f8f9ddbfd786c561e6dad616ceffcc7ddddcf`.
- Its merge commit has `9240e85ba9f6691feb3c40bbf1164e9d0b42fa77` as its second parent.
- Both commits had the same tree, `ed0a1ccc94653e5e5350b7c5f40fa449a0b33e32`. The default branch therefore contains the substantive 162-file Stealth Suite implementation, not an empty starter.
- The default branch package set is DNS `r7`, core `r46`, LuCI `r43`, and meta `r12`.
- All active follow-up work is consolidated on the single existing branch `work/resolve-outstanding-20261225`. Older recovery/feature branches are historical checkpoints, not parallel work streams; do not copy the same implementation into them or create another branch for the remaining work. The default branch, OpenLink project and live router remain separate and untouched.

## Current work-branch candidate

The existing work branch contains standard DoT/DoQ guards plus extra administrator-selected TCP/UDP destination-port guards scoped to routed-client ingress and router-output groups. These are broad port matches: TCP/443 blocks ordinary HTTPS and UDP/443 blocks all QUIC/HTTP/3, not just DNS. It also contains encrypted-DNS coverage reporting, read-only CrowdSec bouncer topology and counters, Unbound RPZ action counters, bridge-family filtering and DNS counter audits, read-only tunnel/overlay interface inventory, typed NAT address/port pools including validated IPv4/IPv6 DNAT address ranges and matching optional hairpin SNAT, and standalone weighted PCC. PCC supports opt-in IPv6 classification, family-separated routing and rollback, independent IPv4/IPv6 ICMP health checks, and a default-off procd health monitor. Per-device PCC policies add source-MAC pinning for new IPv4/IPv6 forwarded flows to one configured WAN; if that WAN has no healthy route for a family, the pin is omitted and traffic uses the remaining weighted lanes. MAC pinning is not authenticated identity or per-device fairness.

DNS `r19` includes the privacy-preserving dnsmasq requester history, Network DNS Audit bridge-counter join and read-only tunnel/overlay interface inventory: configured bridge-forward TCP/UDP drop rules are matched to exact Suite-owned runtime markers, action, instrumentation state and per-rule packet/byte counters. Missing instrumentation is reported as unknown/not-instrumented, not zero. IPv4 DHCP-lease and IPv6 neighbour `lladdr` correlation remains opt-in and best-effort; queried domain names are not retained. Counters are per-rule cumulative and may overlap; they do not detect HTTPS DoH payloads, VPN tunnels or unlisted ports.

## Build and verification status

Exact work-branch head `e7d39551fe0a8b34697c777f324990553bfa7966` passed host run `52213342355` and SDK run `52213342349` on 2026-12-28. Host steps passed native nftables, POSIX shell/Lua/feed tests, browser companion tests, real SmartDNS parser/startup and live loopback query checks, real Unbound configuration, BusyBox ash/awk and offline-bundle verification. Both SDK jobs built and checksum-verified all four router packages for OpenWrt 24.10.8 IPK and 25.12.7 APK. Package artifacts: APK `18016313723` (SHA-256 `8b3f188c66bb595144c83cffd4195c29fc219e58486c5c394fb75d0f11289cf8`) and IPK `18018305483` (SHA-256 `3b32f3e75cbd1fd40666d93b99ba8c12228ccd461e2eb39f188ce1d919a185e9`). The browser's exact e7 CI passed, but the ZIP path is being corrected on this same branch; use the next host artifact for its installable archive. Manual PCC weights remain default, with IPv6, health-monitor and rate-derived weighting opt-in. These builds do not certify X-WRT/MIR3 ABI or live routing behavior.

The current source candidate package set is DNS `0.1.0-r19`, core `0.3.0-r82`, LuCI `0.1.0-r70`, and meta `0.3.0-r12`. The last fully verified package set used LuCI `r69` at commit `e7d3955`; `r70` contains the PBR/mwan4 strategy validator and must pass the new exact-commit host and SDK checks before it is installable. The separately versioned browser companion is `0.1.0`; it is not an OpenWrt package and adds no router runtime.

| Firmware / build | Package format | Current acceptance |
|---|---|---|
| OpenWrt 25.12.7, `ramips/mt7620` | APK | Passed on exact branch head `e7d3955` in SDK run `52213342349`; artifact `18016313723`. |
| OpenWrt 24.10.8, `ramips/mt7620` | IPK | Passed on exact branch head `e7d3955` in SDK run `52213342349`; artifact `18018305483`. |
| X-WRT / MIR3 | X-WRT package format | Not certified; no router has been modified. |
| Other releases / targets | APK/IPK | Not certified unless included in the exact SDK matrix and accepted on target hardware. |

No tag-triggered GitHub Release has been published. Do not install older artifacts as if they contained the current PCC implementation.
 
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
- The read-only DNS handoff audit reports forwarded-client and router-output standard-port guard configuration and, when the core CLI is installed, checks the corresponding live rules in the Suite-owned table. It reports per-transport rule presence and packet/byte counters without resetting or changing the table. HTTPS DoH payloads, VPN tunnels and unlisted alternate ports remain uncovered. Explicit bridge-forward TCP/UDP port rules can cover selected Linux bridge ports; the Network DNS Audit joins those configured rules to exact Suite-owned per-rule runtime state/action/counters. This remains port-level evidence, not universal bypass detection.
- A separate suite-owned `inet stealth_suite` nftables table. It does not edit `inet fw4`.
- Optional bridge-family filtering in a separately owned `bridge stealth_suite_bridge` table: explicit physical bridge-port ingress/egress, source/destination MAC, EtherType, VLAN ID and TCP/UDP/TCP+UDP destination-port/range selectors, with input-to-router and inter-port forward hooks. Backend validation verifies each selected device is a current Linux bridge port through sysfs. It is disabled by default, uses a permissive base-chain policy plus explicit accept/drop rules, and has its own timed validation/confirmation/rollback and boot recovery. Port selectors can cover bridged DNS/DoT/DoQ but do not inspect encrypted HTTPS/QUIC payloads. It never changes `inet fw4` or `inet stealth_suite`.
- Optional captive-portal router-service input exceptions: disabled by default, limited to a chosen client interface group, address family, transport and listener port/range. Explicit Suite input filters run first; the exception follows; the Suite WAN-input guard runs afterward. Later fw4 base chains may still reject traffic.
- Dual-stack Raw and stateful Filter rules across the five standard inet hooks, reusable IPv4/IPv6 address lists, ICMPv4/ICMPv6 numeric type/code selectors and static named Linux-device interface groups.
- Optional netifd interface-group hotplug refresh on `ifup`/`ifdown`/`ifupdate` (default off): re-resolves logical network members against current `l3_device`, checks the last-confirmed UCI policy checksum and suite-table ownership, and uses timed apply/confirm/rollback without reloading fw4 or external WAN managers.
- IPv4/IPv6 masquerade, static SNAT, DNAT and TCP, UDP or combined TCP+UDP redirect, subject to the target kernel's nftables NAT support. SNAT also supports typed IPv4/IPv6 address ranges and optional TCP/UDP source-port ranges; the existing nftables syntax check validates the generated expression before apply. The combined match supports both UDP/53 and TCP/53 in one scoped DNS redirect. Encrypted DNS transports are not intercepted. IPv6 NAT is optional and is not needed for ordinary routed IPv6.
- Optional per-interface IPv4 TTL / IPv6 Hop Limit rewrite, DSCP marking and TCP SYN MSS ceiling rules. These are disabled unless explicitly configured and applied.
- Optional, disabled-by-default encrypted-DNS standard-port guard: reject/drop TCP/853 (DoT default port per [RFC 7858](https://www.rfc-editor.org/rfc/rfc7858)) and/or UDP/853 (DoQ default port per [RFC 9250](https://www.rfc-editor.org/rfc/rfc9250)) for forwarded clients entering one selected interface group, plus an independently enabled router-output guard scoped to a selected egress interface group. Both are dual-stack in the owned `inet stealth_suite` table and use the normal timed-apply/rollback flow. They are port matches only (and can match non-DNS applications on those ports); they do not block HTTPS-based DoH, alternate ports, VPN tunnels or traffic bridged without routing.
- Forward-only source-MAC matching and static MAC device groups in the suite-owned Filter policy. This is a network selector, not authentication; MAC randomization/spoofing and same-bridge switching are outside its guarantee.
- Firewall validation before mutation, owned-table checks, timed confirmation, watchdog rollback and drift protection.
- Read-only `stealth-suite firewall stats` summarizes inline packet/byte counters for the Suite-owned `inet stealth_suite` rules, separating drop/reject from accept actions. DSCP policers expose per-rule counters only when the live rule's family, class, rate and burst match UCI; missing, ambiguous, uninstrumented and mismatched rule markers are unknown. It refuses same-named tables without the Suite ownership marker and never resets counters. These are rule-level firewall counters, not DNS-query totals or per-device attribution.
- Unbound statistics use `unbound-control stats_noreset`. When the installed Unbound exposes all RPZ action counters, the adapter reports per-action counts and a blocked-query total equal only to RPZ `NXDOMAIN` + `NODATA` + `DROP`; ordinary NXDOMAIN responses are not misclassified as blocks. Per-device DNS attribution remains unavailable.
- dnsmasq per-client observations are available only when the administrator has already enabled OpenWrt `logqueries=1` (`--log-queries=extra`). The read-only stats command aggregates query records by requester IP from the current syslog ring buffer, emits only IP/count pairs, and never outputs or stores query domain names. It is not durable history, stable device identity or a complete lifetime counter; log-buffer truncation and IP changes affect coverage. Logging is not enabled or changed by Stealth Suite ([dnsmasq logging reference](https://thekelleys.org.uk/dnsmasq/docs/dnsmasq-man.html), [OpenWrt UCI mapping](https://git.openwrt.org/openwrt/staging/hauke/tree/?path=package%2Fnetwork%2Fservices%2Fdnsmasq%2Ffiles%2Fdnsmasq.init)).
- Separate optional fw4 zone-default input transaction for one existing zone (`DROP`/`REJECT` only), with `fw4 check`, staged-UCI refusal, timed rollback, boot recovery, confirmed restore and drift protection.
- A separate transactional fw4 UCI manager supports create/update/delete for Suite-prefixed zones, named forwardings, DNAT redirects and SNAT/masquerade rules. Redirects use strict TCP/UDP/TCP+UDP port-forward fields; SNAT supports masquerade or fixed-address rewriting with validated protocol, family, address and port matches. Writes use allowlisted UCI keys, zone-reference checks, `fw4 check`/`fw4 reload`, a protected firewall snapshot, timed confirmation, watchdog/boot rollback and administrator-drift refusal. The manager changes `/etc/config/firewall` through UCI; it does not directly edit `inet fw4`. Arbitrary `config rule`, arbitrary nft `extra`, advanced NAT maps/pools beyond these fields and broad advanced fw4 controls remain absent. A LuCI fw4 UCI Manager page now invokes the typed CLI with shell-quoted fields; it does not write firewall UCI directly.
- On-demand presence anchors with `any`/`all`, Wi-Fi/observed confidence, grace, local-time windows, manual overrides and 128-event volatile history, bounded to 32 groups and 64 members/group; informational only, without background polling or firewall enforcement.
- Ten explicit global sysctl controls (including four optional conntrack limits/timeouts) plus nine per-interface IPv4/IPv6 controls (seven IPv4 and two IPv6 selectors). All are opt-in, range-checked and ownership-tracked; interface values retry on netifd `ifup`/`ifupdate` without a polling daemon. Other discovered tunables remain read-only.
- Standalone, opt-in weighted PCC dataplane: IPv4 and optional IPv6 use independent `inet stealth_suite_pcc` classification expressions and family-specific route/RPDB state, sharing each WAN's reserved mark and table ID. New original-direction connections receive weighted conntrack marks for affinity. PCC weights can also be set to manual (default) or derived from one exact enabled SQM queue's upload/download shaping rate on each live WAN device; per-family weights are normalized over eligible routes and health checks, and missing/duplicate/zero-rate or over-8,000,000-kbit/s matches fail closed. The Suite does not modify SQM settings or qdiscs. Apply, Confirm, Disable and timed rollback own separate IPv4/IPv6 manifests; pending changes are rolled back at boot and confirmed profiles refresh only on selected netifd events, with no polling daemon. The allocator refuses an installed/configured mwan3, mwan4 or ISP-Split manager; PBR is allowed only with disjoint marks. IPv6 is disabled by default; IPv6-less WANs are omitted, while IPv6-only WANs can participate without an IPv4 default route. Unspecified, loopback, link-local and multicast IPv6 destinations bypass classification. Optional IPv4 and IPv6 ICMP probes have separate per-family targets and exclusion decisions. A separately opt-in procd health monitor repeats these probes at a configured 15–3600 second interval and only reconciles the dataplane when eligible routes change. Live router acceptance remains outstanding.
- Conditional native PBR, mwan3 and mwan4 UCI editors. The editors write only their respective external UCI files; each external service owns runtime marks, routes, queues and service lifecycle. A separate SQM editor writes only `/etc/config/sqm` and validates installed scripts/devices without invoking the SQM service.
- ISP-Split coexistence safeguards for the nftables `mwan3-nft` backend: exact `render_config_ipsets` renderer-marker detection, a minimum-version gate requiring mwan3 3.6.0+, an explicit `inet mwan3` runtime-table gate matching the linked `kiddin9/openwrt-isp-split` CLI/preflight, PBR/mwan3 mask overlap reporting, and protection of `isp_split=1` tagged first-match rules from the generic Suite mwan3 editor. Same-named `ip`/`ip6` tables are inventory-only and do not satisfy that fork's requirement. The adapter does not manage ISP-Split or `inet mwan3`.
- The tunables catalogue also discovers CPUFreq policy/governor data on demand when the kernel exposes it. CPU frequencies/governors remain read-only observations, not writable Suite controls.
- Administrator-declared resource ownership ledger for PBR, mwan3/mwan4, SQM, firewall, netifd and custom backends. It records fwmark masks, routing-table IDs, ip-rule priorities, Linux interfaces and qdiscs; declared mark masks are compared with detected manager masks. Declarations are inventory only, never kernel reservations or runtime ownership proof.

## Important limitations

The following are **not implemented or not target-verified**. They must not be interpreted as working controls merely because the UI has diagnostics or a related configuration field:

- Mark ownership remains conservative rather than omniscient: the PCC allocator checks configured PBR masks, the administrator ownership ledger, live ip-rule selectors, nftables/legacy mark expressions, route-table mappings and RPDB priorities. Arbitrary handwritten or dynamically generated expressions that cannot be parsed cause a refusal or may remain undiscovered; this is not proof that every mark resource on the router is exclusively known.
- PCC supports IPv4 and opt-in IPv6 with independent weighted maps, routes, RPDB rules, conntrack affinity and rollback. Optional per-WAN IPv4/IPv6 ICMP checks exclude only the failed family lane; the separately opt-in procd health monitor runs them periodically and reconciles only when eligible routes change. Per-device source-MAC policies can pin new forwarded flows to an enabled PCC uplink using the Suite-reserved mark; when the selected WAN has no eligible family route, that family falls back to weighted lanes. MAC selection is not authenticated identity, arbitrary source-IP/port selectors remain outstanding, and existing conntrack entries are not rebalanced. Manual weights remain default; optional SQM upload/download-derived weights require one exact enabled queue on the live netifd device and never change SQM rates/qdiscs. External PBR/mwan3/mwan4/ISP-Split remain separate owners.
- mwan3 UCI configuration editing is implemented for interfaces, weighted members, policies and traffic rules. Runtime health probes, mark ownership, firewall changes and service reload remain with upstream mwan3 and are not managed by Stealth Suite.
- Exact-version live coexistence tests for PBR + mwan4 and other WAN managers.
- Partial QoS integration: SQM UI maps PCC WANs to enabled queues by exact live netifd `l3_device`, reports rates/qdisc and resolves ingress/egress CAKE Diffserv modes after script defaults and final options. Optional PCC weights derive new-connection shares from an exact SQM upload/download rate; manual weights remain default and SQM is never modified. DSCP-class aggregate per-rule token-bucket policing and read-only matching counters are implemented; the counter audit now distinguishes a matching uninstrumented rule from an actual config mismatch. Per-device/per-client fairness, hierarchical shaping, counter-triggered QoS actions and automatic qdisc management remain outstanding.
- Advanced NAT maps, automatic port-forward discovery/lifecycle, unrestricted fw4 options, automatic VLAN/port isolation, STP/IGMP/MLD, bridge Raw ingress and flow-offload remain unimplemented. Typed IPv4/IPv6 DNAT and SNAT address ranges are supported. IPv6 DNAT address pools allow one translated target port but reject target-port ranges; actual NAT behavior still depends on the target kernel's nftables capabilities. Explicit bridge input/forward MAC/EtherType/VLAN and TCP/UDP port selectors do not provide automatic switch/VLAN isolation. Target-kernel acceptance remains required.
- General conntrack tuple management and per-connection controls. Four bounded conntrack sysctl controls are implemented; they do not expose or enumerate connection tuples.
- Additional per-interface keys outside the nine-key allowlist, arbitrary `/proc/sys` writes, driver/module parameters and boot-parameter management are not implemented. Writable controls remain limited to the ten global and nine per-interface validated allowlists.
- Presence anchors are advisory only and do not authenticate devices or enforce access policy. Same-bridge/VLAN and port isolation remain unimplemented; static MAC-group matching is limited to routed forward firewall rules.
- Per-network/per-device DNS profiles, HTTPS DoH payload detection and universal encrypted-DNS/VPN bypass enforcement remain unimplemented. Routed ingress/router-output guards support TCP/853, UDP/853 and selected extra TCP/UDP ports; separate bridge-forward rules match explicit TCP/UDP ports on selected bridge ports. Network DNS Audit reports UCI selections and exact Suite-owned bridge counters when available. These are broad port matches, not payload inspection: TCP/443 also blocks ordinary HTTPS and UDP/443 blocks all QUIC/HTTP/3; unlisted ports and VPN tunnels remain uncovered.
- DNS blocked-query classification for dnsmasq/SmartDNS and HTTPS payload interception remain unimplemented. Browser URL-path and basic CSS cosmetic filtering are available only through the optional Chromium companion; it is not a complete EasyList/uBlock engine and does not automatically sync router feeds. Optional dnsmasq requester history stores IP, best-effort MAC/hostname and opaque event IDs with bounded retention when statistics and `logqueries=1` are enabled; queried domains are never stored, and this is not authentication-grade identity. Unbound RPZ action counters remain available when its control interface exposes them.
- CrowdSec decision synchronization/lifecycle remain owned by the installed bouncer. The read-only inspector reports non-secret topology, bouncer registry/last-pull evidence, bouncer-reported drop totals, aggregate Local API request counts and per-family nft counters on exact configured-set drop rules. Missing instrumentation is unknown, not zero. The Suite does not consume decision contents, manage decisions or alter CrowdSec configuration, sets or tables.
- Coordinated DNS/core configuration recovery: validates both component archives before writes, creates a durable pre-restore checkpoint and phase journal, restores DNS then core, and supports rollback after a partial failure. It restores configuration only; the currently active firewall table, tunables runtime, resolver fragments and external package configuration are deliberately preserved rather than imported.
- Live resolver, firewall, resource, flash-write and rollback acceptance on the Xiaomi Mi Router 3 or other physical devices.

See [Current status](docs/current-status.md), [Requirements traceability](docs/requirements-traceability.md), [SafeShield parity](docs/safeshield-parity.md), [native mwan3 / ISP-Split compatibility](docs/mwan3-integration.md), and the [modemfeed source review](docs/modemfeed-source-audit.md) for detailed status and acceptance gates.

## Installation

Choose the method by the firmware's package manager, not by the router CPU alone. Do not mix APK and IPK files, and do not install a package built for another OpenWrt release or derivative.

### OpenWrt 25.12.x and later — APK

OpenWrt 25.12 uses `apk`. The current pipeline builds the architecture-independent package set against the official OpenWrt 25.12.7 `ramips/mt7620` SDK. The resulting packages are unsigned CI artifacts; install a locally downloaded release bundle over SSH, not through the LuCI upload widget.

1. Back up the DNS and core configuration separately. Keep a recovery path and avoid doing this over the only management connection.
2. Download all four APKs and `SHA256SUMS` from Actions artifact `18016313723` for verified work-branch head `e7d3955`; no GitHub Release has been published yet. Verify `SHA256SUMS` before copying the packages.
3. Copy the four APK files to the router, for example with `scp`.
4. Install the packages from the local files:

```sh
apk add --allow-untrusted \
  /tmp/stealth-adblock-0.1.0-r19.apk \
  /tmp/stealth-suite-core-0.3.0-r82.apk \
  /tmp/luci-app-stealth-suite-0.1.0-r70.apk
```

The `stealth-suite` meta-package is optional. Install it too only when you want the convenience package:

```sh
apk add --allow-untrusted /tmp/stealth-suite-0.3.0-r12.apk
```

The `--allow-untrusted` flag is required for unsigned local APKs. Do not add an untrusted third-party repository to make this command work. Dependencies must be available from the router's configured, trusted OpenWrt feeds.

### OpenWrt 24.10.x and earlier OPKG releases — IPK

These releases use `opkg`, not `apk`. The OpenWrt 24.10.8 `ramips/mt7620` IPK set for verified commit `872a545` compiled, passed `Architecture: all` control-metadata checks and passed its SHA-256 manifest; download artifact `18018305483` for exact e7 branch head. Other OPKG releases/targets still require their own matching SDK build. OpenWrt 24.10 reached end of life in September 2026 and no longer receives security fixes; this IPK build is retained as a compatibility matrix, not a recommendation for new deployments. OpenWrt 25.12.7 is the current recommended stable release. Always use the **exact same OpenWrt release and target SDK** as the router.

After confirming dependencies are available from the correct 24.10 feed:

```sh
opkg update
opkg install \
  /tmp/stealth-adblock_0.1.0-r19_all.ipk \
  /tmp/stealth-suite-core_0.3.0-r82_all.ipk \
  /tmp/luci-app-stealth-suite_0.1.0-r70_all.ipk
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
