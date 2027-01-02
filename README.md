# Stealth Suite for OpenWrt
[![Host tests](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/workflows/tests.yml/badge.svg?branch=work%2Fresolve-outstanding-20261225)](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/workflows/tests.yml)
[![OpenWrt SDK and release](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/workflows/openwrt-sdk.yml/badge.svg?branch=work%2Fresolve-outstanding-20261225)](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/workflows/openwrt-sdk.yml)
**A modular, low-overhead DNS protection and network-policy suite with a native LuCI interface.**
Stealth Suite combines a router-wide DNS domain-filtering engine with a shared OpenWrt core for firewall policy, network inventory, routing diagnostics, tunables and device telemetry. It is independent of OpenLink and OpenNDS.
> [!IMPORTANT]
> **Current development checkpoint:** branch `work/resolve-outstanding-20261225`; latest workflow fix [`100ffe8`](https://github.com/arafatrahmanzami/luci-app-stealth-suite/commit/100ffe869e2290c5f3c5d5faaad3f4729afd1fa2), followed by a test-comment-only correction [`4fc3d02`](https://github.com/arafatrahmanzami/luci-app-stealth-suite/commit/4fc3d025df12dd91c61169e6b9bbb2b477ef4af9). Package versions remain DNS `0.1.0-r25`, core `0.3.0-r139`, LuCI `0.1.0-r84`, meta `0.3.0-r12`. On `100ffe8`, the Imou HX21 / LC-HX3001 ImmortalWrt 24.10.6 AArch64 IPK build passed ([workflow 53287830579](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53287830579), [dependency-complete artifact 18462490299](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53287830579/artifacts/18462490299), ZIP SHA-256 `42b8798ddefb4cba053057c8d71d40d0a1aecf379ca1c513e939bb0aeeb4cf84`). The exact-head host suite [53287830512](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53287830512) passed all 16 steps; its source bundle [18461933482](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53287830512/artifacts/18461933482) has ZIP SHA-256 `9ce1a5bce0e2dd1563be50ffdbadcb1c9082f77887a4c33b5fa3309953139dd4` and exact HEAD `100ffe8`. The MIR3 exact-head rebuild and OpenWrt MT7620 matrix remain in progress. The 24.10.8 workflow now rescans package metadata after restoring `iproute2` so `ip-bridge` is visible before compilation. A successful build is not live-router acceptance; neither router has been modified and no production tag or GitHub Release exists.
## Package set on the work branch
| Package | Version | Purpose |
|---|---:|---|
| `stealth-adblock` | `0.1.0-r25` | DNS feeds, local rules, resolver adapters, opt-in DoH endpoint feed source, privacy-preserving dnsmasq statistics and persistent sinkhole-response observations |
| `stealth-suite-core` | `0.3.0-r139` | Shared diagnostics, recovery, route-correlated WAN discovery, firewall/NAT, bridge-family hooks and transactional netifd bridge controls, PCC, fw4 flow-offload defaults, ownership inventory and tunables |
| `luci-app-stealth-suite` | `0.1.0-r84` | Unified LuCI management interface; PBR/mwan4, bounded CAKE controls, typed fw4 manager, bridge firewall and netifd bridge manager |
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
## Current verified branch state
The Imou firmware's BusyBox `ip` lacks detailed `ip -d -o link` output; discovery now uses a unique netifd device-type fallback for macvlan/ipvlan/802.1Q/802.1ad and requires sysfs ifindex/iflink to resolve a unique live parent. It supplements this with read-only `bridge -d link show` lower-device and port-flag evidence, without claiming a complete DSA identity when `phys_port_name` / `phys_switch_id` are absent. The supplied MIR3 X-WRT image does have `swconfig`: captured `switch0` runtime VLAN 1/2/3 port sets match the captured UCI rows; port 6 is recorded only as the shared tagged 1-Gbit switch port, without inferring a CPU-port role from link speed. The branch contains standard DoT/DoQ and administrator-selected extra-port guards scoped to routed-client and router-output groups, plus bridge-forward TCP/UDP port rules and an opt-in DoH endpoint feed source. These are port/endpoint controls, not payload inspection: HTTPS DoH, unlisted ports and arbitrary VPN tunnels are not universally detectable. The bridge firewall has a separate owned `bridge stealth_suite_bridge` table with early prerouting (`-300`), input/forward/postrouting (`-200`) and local output (`200`) filter hooks. Early prerouting is a bridge-family filter chain at raw priority, not a distinct nftables bridge raw-chain type. The bridge selects egress before `NF_BR_LOCAL_OUT`, allowing output filtering to match its selected port. A separate opt-in netifd manager configures bridge STP, IGMP/MLD snooping, multicast querier and snooping versions, plus per-port isolation. Its v3 journal binds the network checksum, bridge-only Suite policy fingerprint, original network snapshot checksum and exact affected-port list; it detects concurrent policy changes, refuses stale confirmation, restores recorded ports after a policy is disabled, and verifies bridge netlink changes against kernel sysfs values. It does not configure bridge VLAN membership, VLAN IDs, trunks or automatic switch/VLAN segmentation; per-port isolation is not VLAN separation. PCC supports weighted IPv4 and optional IPv6 classification, family-separated routing and rollback, independent IPv4/IPv6 ICMP checks and a default-off procd health monitor. Per-device PCC source-MAC pinning is not authenticated identity or bandwidth fairness. Discovery correlates all-table IPv4/IPv6 default-route candidates and multipath nexthops with live netdev evidence without asserting reachability. Flow-offload inventory and the separate typed fw4 manager remain opt-in and do not prove hardware acceleration.
DNS `r25` includes the privacy-preserving dnsmasq requester history, opt-in DoH endpoint feed source, Network DNS Audit bridge-counter join, read-only tunnel/overlay interface inventory and persistent partial sinkhole-response counts: configured bridge-forward TCP/UDP drop rules are matched to exact Suite-owned runtime markers, action, instrumentation state and per-rule packet/byte counters. Missing instrumentation is reported as unknown/not-instrumented, not zero. IPv4 DHCP-lease and IPv6 neighbour `lladdr` correlation remains opt-in and best-effort; queried domain names are not retained. Counters are per-rule cumulative and may overlap; they do not detect HTTPS DoH payloads, VPN tunnels or unlisted ports.
## Build and verification status

Latest workflow configuration is commit `100ffe869e2290c5f3c5d5faaad3f4729afd1fa2`; package implementation versions remain DNS r25 / core r139 / LuCI r84 / meta r12. A separate comment-only test correction is at branch tip `4fc3d025df12dd91c61169e6b9bbb2b477ef4af9`.

| Target | Firmware / architecture | Format | Latest evidence |
|---|---|---|---|
| Imou LC-HX3001 / HX21 | ImmortalWrt 24.10.6, `mediatek/filogic`, `aarch64_cortex-a53` | IPK | **Passed on 100ffe8.** [Workflow 53287830579](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53287830579); [six-package bundle 18462490299](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53287830579/artifacts/18462490299); ZIP SHA-256 `42b8798ddefb4cba053057c8d71d40d0a1aecf379ca1c513e939bb0aeeb4cf84`. |
| Xiaomi Mi Router 3 / MIR3 | Pinned X-WRT 6.18.55, `xiaomi_miwifi-r3`, `ramips/mt7620`, `mipsel_24kc` | APK | A native dependency-complete build passed on package-source-identical commit `5432483`: [workflow 53273299134](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53273299134), [artifact 18458225307](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53273299134/artifacts/18458225307), ZIP SHA-256 `cf942562d901649e06232975a7a60f4b299d747089e02f9fb32f02c9ad4a76ff`. The exact-head rebuild on 100ffe8 is still running: [workflow 53287830590](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53287830590). |
| OpenWrt 24.10.8 MT7620 compatibility | `ramips/mt7620`, `mipsel_24kc` | IPK | Exact-head job [53287830535](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53287830535) is running. The 24.10 workflow now refreshes `tmp/.packageinfo` after restoring the bridge package recipe and asserts `Package: ip-bridge` before compilation. The prior 5432483 attempt failed because the restored package was absent from the SDK's earlier package scan; do not call this lane passed until the new job and artifact succeed. |
| OpenWrt 25.12.7 MT7620 compatibility | `ramips/mt7620`, `mipsel_24kc` | APK | Exact-head job [53287830535](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53287830535) is running. A prior 5432483 matrix attempt passed; this rerun is not yet complete. |
| Exact-head host suite | POSIX/Lua, native nftables, browser, real resolvers, BusyBox, offline bundle | Tests | **Passed 16/16 steps.** [Workflow 53287830512](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53287830512); source bundle [18461933482](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53287830512/artifacts/18461933482), ZIP SHA-256 `9ce1a5bce0e2dd1563be50ffdbadcb1c9082f77887a4c33b5fa3309953139dd4`, exact HEAD `100ffe8`. |

The Imou artifact contains all four architecture-independent Suite IPKs plus `ip-bridge` and `libnl-tiny1` for `aarch64_cortex-a53`. The previously passed MIR3 bundle contains all four Suite APKs plus `ip-bridge` and `libnl-tiny1` for the pinned X-WRT target. These are package-build and manifest checks—not installation, service lifecycle, DHCP/RA, packet-path, VLAN apply/rollback or resource acceptance.

The package payloads declare `Architecture: all`; this does not make firmware family, package format, base dependencies, kernel ABI or LuCI/ucode versions interchangeable. Generic OpenWrt MT7620 packages are not substitutes for native X-WRT MIR3 packages. Neither physical router has been modified; no production tag or GitHub Release exists.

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
- Device inventory joins DHCP leases, IPv4/IPv6 neighbors, Wi-Fi associations and administrator MAC labels. Static MAC groups can be reused as routed or bridge firewall selectors; bridge port isolation is configured separately through netifd. MAC matching remains spoofable and is not authenticated device identity.
- The read-only DNS handoff audit reports configured Stealth Suite port-53 redirects, family, TCP/UDP coverage, input scope and target port. This is configuration evidence only; the audit explicitly does not infer nftables runtime or resolver-listener state.
- The read-only DNS handoff audit reports forwarded-client and router-output standard-port guard configuration and, when the core CLI is installed, checks the corresponding live rules in the Suite-owned table. It reports per-transport rule presence and packet/byte counters without resetting or changing the table. HTTPS DoH payloads, VPN tunnels and unlisted alternate ports remain uncovered. Explicit bridge-forward TCP/UDP port rules can cover selected Linux bridge ports; the Network DNS Audit joins those configured rules to exact Suite-owned per-rule runtime state/action/counters. This remains port-level evidence, not universal bypass detection.
- A separate suite-owned `inet stealth_suite` nftables table. It does not edit `inet fw4`.
- Optional bridge-family filtering in the separately owned `bridge stealth_suite_bridge` table: explicit bridge-port ingress/egress, direct MACs or validated static `mac_group` sets, EtherType, VLAN ID and TCP/UDP port/ranges. Hooks are early prerouting (`-300`), input/forward/postrouting (`-200`) and local output (`200`). Early prerouting is a filter chain at raw priority, not a separate bridge raw chain. Egress selectors are only valid after the bridge forwarding decision. This firewall feature is disabled by default and uses timed Apply/Confirm/rollback; it does not edit `inet fw4` or `inet stealth_suite`.
- A separate opt-in netifd bridge manager configures STP, IGMP/MLD snooping, multicast querier and snooping versions, plus per-port `isolate`. It modifies only selected network UCI bridge/device options, with protected `/etc/config/network` snapshot, Apply/Confirm, timed rollback, boot recovery, drift refusal and post-reload sysfs verification. It does not write sysfs directly or configure VLAN memberships, VLAN IDs, trunks or automatic switch/VLAN segmentation. Per-port isolate is not VLAN separation.
- Optional captive-portal router-service input exceptions: disabled by default, limited to a chosen client interface group, address family, transport and listener port/range. Explicit Suite input filters run first; the exception follows; the Suite WAN-input guard runs afterward. Later fw4 base chains may still reject traffic.
- Dual-stack Raw and stateful Filter rules across the five standard inet hooks, reusable IPv4/IPv6 address lists, ICMPv4/ICMPv6 numeric type/code selectors and static named Linux-device interface groups.
- Optional netifd interface-group hotplug refresh on `ifup`/`ifdown`/`ifupdate` (default off): re-resolves logical network members against current `l3_device`, checks the last-confirmed UCI policy checksum and suite-table ownership, and uses timed apply/confirm/rollback without reloading fw4 or external WAN managers.
- IPv4/IPv6 masquerade, static SNAT, DNAT and TCP, UDP or combined TCP+UDP redirect, subject to the target kernel's nftables NAT support. SNAT also supports typed IPv4/IPv6 address ranges and optional TCP/UDP source-port ranges; the existing nftables syntax check validates the generated expression before apply. The combined match supports both UDP/53 and TCP/53 in one scoped DNS redirect. Encrypted DNS transports are not intercepted. IPv6 NAT is optional and is not needed for ordinary routed IPv6.
- Optional per-interface IPv4 TTL / IPv6 Hop Limit rewrite, DSCP marking and TCP SYN MSS ceiling rules. These are disabled unless explicitly configured and applied.
- Optional, disabled-by-default encrypted-DNS standard-port guard: reject/drop TCP/853 (DoT default port per [RFC 7858](https://www.rfc-editor.org/rfc/rfc7858)) and/or UDP/853 (DoQ default port per [RFC 9250](https://www.rfc-editor.org/rfc/rfc9250)) for forwarded clients entering one selected interface group, plus an independently enabled router-output guard scoped to a selected egress interface group. Both are dual-stack in the owned `inet stealth_suite` table and use the normal timed-apply/rollback flow. They are port matches only (and can match non-DNS applications on those ports); they do not block HTTPS-based DoH, alternate ports, VPN tunnels or traffic bridged without routing.
- Forward-only source-MAC matching and static MAC device groups in the suite-owned Filter policy. This is a network selector, not authentication; MAC randomization/spoofing and same-bridge switching are outside its guarantee.
- Firewall validation before mutation, owned-table checks, timed confirmation, watchdog rollback and drift protection.
- Read-only `stealth-suite firewall stats` summarizes inline packet/byte counters for the Suite-owned `inet stealth_suite` rules, separating drop/reject from accept actions. DSCP policers expose per-rule counters only when the live rule's family, class, rate and burst match UCI; missing, ambiguous, uninstrumented and mismatched rule markers are unknown. It refuses same-named tables without the Suite ownership marker and never resets counters. These are rule-level firewall counters, not DNS-query totals or per-device attribution.
- Unbound statistics use `unbound-control stats_noreset`. When the installed Unbound exposes all RPZ action counters, the adapter reports per-action counts and a blocked-query total equal only to RPZ `NXDOMAIN` + `NODATA` + `DROP`; ordinary NXDOMAIN responses are not misclassified as blocks. dnsmasq reports partial current-ring sinkhole-response evidence and a persistent aggregate when `statistics_enabled=1`, administrator-enabled `logqueries=1` is already active and periodic snapshots run. Persistent records contain only timestamp and salted SHA-256 event-metadata fingerprints—no domains or clear client addresses—with overlap deduplication, 1–30 day retention and a 50,000-row cap. The evidence is limited to config replies matching active Suite sinkhole rules; it is not an exhaustive blocked-query count, and SmartDNS block totals remain unavailable. Per-device DNS attribution remains best-effort, not authenticated identity.
- dnsmasq per-client observations are available only when the administrator has already enabled OpenWrt `logqueries=1` (`--log-queries=extra`). The scheduler adds periodic snapshots only when `statistics_enabled=1`; the existing `statistics_interval_minutes` setting must be a supported whole-hour interval. Query history stores requester-IP aggregates and opaque event IDs, not domain names. A separate block-response history stores a timestamp and salted hash of event metadata for only those `config ... is 0.0.0.0/::` replies matching active Suite sinkhole rules; it does not store domain names or clear client addresses. Both histories are bounded and privacy-limited, not complete lifetime counters. Logging is not enabled or changed by Stealth Suite ([dnsmasq logging reference](https://thekelleys.org.uk/dnsmasq/docs/dnsmasq-man.html), [OpenWrt UCI mapping](https://git.openwrt.org/openwrt/staging/hauke/tree/?path=package%2Fnetwork%2Fservices%2Fdnsmasq%2Ffiles%2Fdnsmasq.init)).
- Separate optional fw4 zone-default input transaction for one existing zone (`DROP`/`REJECT` only), with `fw4 check`, staged-UCI refusal, timed rollback, boot recovery, confirmed restore and drift protection.
- A separate transactional fw4 UCI manager supports Suite-prefixed zones, named forwardings, DNAT redirects, SNAT/masquerade, a restricted ACCEPT/REJECT/DROP `config rule` subset and the narrow `offload set defaults software=0|1 hardware=0|1` operation. Flow offload requires one unique `firewall.@defaults` section; hardware=1 requires software=1. All writes use allowlisted UCI keys, staged-edit refusal, `fw4 check`/reload, protected snapshots, timed confirmation, watchdog/boot rollback and drift refusal. The manager changes `/etc/config/firewall` through UCI; it does not directly edit `inet fw4`. Offloaded flows can bypass parts of firewall processing/counters and hardware acceleration depends on the target driver. Arbitrary nft `extra`, unrestricted fw4 options, advanced NAT maps/pools and broad hardware controls remain unsupported. The LuCI page invokes the typed CLI with shell-quoted fields; it never writes firewall UCI directly.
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
- Advanced NAT maps, automatic port-forward discovery/lifecycle and unrestricted fw4 options remain outstanding. The opt-in netifd bridge manager now configures STP, IGMP/MLD snooping, multicast querier/version and per-port `isolate`, with timed rollback and live sysfs verification. Bridge VLAN membership, VLAN IDs, trunks/access assignments and automatic switch/VLAN segmentation are not implemented; bridge per-port isolation is not VLAN separation. A separate bridge raw-chain type is not exposed: early prerouting uses a bridge-family filter chain at raw priority. The narrowly scoped, opt-in fw4 flow-offload defaults transaction is implemented with timed rollback; hardware-specific tuning, acceleration verification and live target-router packet-path acceptance remain outstanding. Typed IPv4/IPv6 DNAT and SNAT address ranges are supported. IPv6 DNAT address pools allow one translated target port but reject target-port ranges; actual NAT behavior still depends on the target kernel's nftables capabilities.
- General conntrack tuple management and per-connection controls. Four bounded conntrack sysctl controls are implemented; they do not expose or enumerate connection tuples.
- Additional per-interface keys outside the nine-key allowlist, arbitrary `/proc/sys` writes, driver/module parameters and boot-parameter management are not implemented. Writable controls remain limited to the ten global and nine per-interface validated allowlists.
- Presence anchors are advisory and do not authenticate devices or enforce access policy. The netifd bridge manager can apply explicit per-port isolation, but it is not VLAN separation. Static MAC-group matching is available in routed and bridge firewall policies; it remains spoofable and is not authenticated identity.
- Per-network/per-device DNS profiles, HTTPS DoH payload detection and universal encrypted-DNS/VPN bypass enforcement remain unimplemented. Routed ingress/router-output guards support TCP/853, UDP/853 and selected extra TCP/UDP ports; separate bridge-forward rules match explicit TCP/UDP ports on selected bridge ports. Network DNS Audit reports UCI selections and exact Suite-owned bridge counters when available. These are broad port matches, not payload inspection: TCP/443 also blocks ordinary HTTPS and UDP/443 blocks all QUIC/HTTP/3; unlisted ports and VPN tunnels remain uncovered.
- Full DNS blocked-query classification for dnsmasq/SmartDNS and HTTPS payload inspection remain unimplemented. dnsmasq r25 provides partial persistent sinkhole-response observations only; ordinary NXDOMAIN and SmartDNS block events are not classified. Browser URL-path and basic CSS cosmetic filtering are available only through the optional Chromium companion; it is not a complete EasyList/uBlock engine and does not automatically sync router feeds. Optional dnsmasq requester history stores IP, best-effort MAC/hostname and opaque event IDs with bounded retention when statistics and `logqueries=1` are enabled; queried domains are never stored, and this is not authentication-grade identity. Unbound RPZ action counters remain available when its control interface exposes them.
- CrowdSec decision synchronization/lifecycle remain owned by the installed bouncer. The read-only inspector reports non-secret topology, bouncer registry/last-pull evidence, bouncer-reported drop totals, aggregate Local API request counts and per-family nft counters on exact configured-set drop rules. Missing instrumentation is unknown, not zero. The Suite does not consume decision contents, manage decisions or alter CrowdSec configuration, sets or tables.
- Coordinated DNS/core configuration recovery: validates both component archives before writes, creates a durable pre-restore checkpoint and phase journal, restores DNS then core, and supports rollback after a partial failure. It restores configuration only; the currently active firewall table, tunables runtime, resolver fragments and external package configuration are deliberately preserved rather than imported.
- Live resolver, firewall, resource, flash-write and rollback acceptance on the Xiaomi Mi Router 3 or other physical devices.
See [Current status](docs/current-status.md), [Requirements traceability](docs/requirements-traceability.md), [SafeShield parity](docs/safeshield-parity.md), [native mwan3 / ISP-Split compatibility](docs/mwan3-integration.md), and the [modemfeed source review](docs/modemfeed-source-audit.md) for detailed status and acceptance gates.
## Installation

Choose an artifact by **firmware family, release, target, and package manager**. CPU architecture alone is not enough. Do not mix APK and IPK files or install an official OpenWrt build on X-WRT.

All four Suite packages in the bundles are architecture-independent (`all`); the firmware-specific dependency `ip-bridge` is not. Keep the device's matching firmware package feeds enabled so `opkg` or `apk` can resolve `ip-bridge`, LuCI and other dependencies. The package bundles contain the four Suite packages plus `SHA256SUMS`; they do not contain the complete firmware repository.

### Imou LC-HX3001 / HX21 — ImmortalWrt 24.10.6, AArch64, IPK

**Verified package build.** Target: board `imou,lc-hx3001`, SoC `mediatek,mt7981`, target `mediatek/filogic`, architecture `aarch64_cortex-a53`, kernel 6.6.133.

Download the [four-package IPK bundle (artifact 18415603334)](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53175969100/artifacts/18415603334). Verify the outer archive SHA-256:

```text
5db892f27e805ad2faffba738fdd072a2b419e63657e698b443e9950e99fc5af
```

Extract it, transfer the four IPKs to the router, verify the included `SHA256SUMS`, then install:

```sh
opkg update
opkg install \
  /tmp/stealth-adblock_0.1.0-r25_all.ipk \
  /tmp/stealth-suite-core_0.3.0-r139_all.ipk \
  /tmp/luci-app-stealth-suite_0.1.0-r84_all.ipk \
  /tmp/stealth-suite_0.3.0-r12_all.ipk
```

The meta-package is optional when all three component packages are installed directly. This is a package-build verification only; installation, service lifecycle, resolver delivery, packet paths, rollback and resource use have not been accepted on the physical Imou router.

### OpenWrt 24.10.8 MT7620 — MIPS, IPK

**Verified package build.** Target: `ramips/mt7620`, `mipsel_24kc`, OpenWrt 24.10.8. This is the generic OpenWrt SDK build, **not** the Xiaomi X-WRT firmware build.

Download [the four-package IPK bundle (artifact 18415949925)](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53175969131/artifacts/18415949925). Outer archive SHA-256:

```text
7082aff14827d71481876b761256eea7aa871f2f4904f38099726a1fbba0df52
```

Verify the included `SHA256SUMS`, copy the four packages to the matching OpenWrt 24.10.8 router, and install:

```sh
opkg update
opkg install \
  /tmp/stealth-adblock_0.1.0-r25_all.ipk \
  /tmp/stealth-suite-core_0.3.0-r139_all.ipk \
  /tmp/luci-app-stealth-suite_0.1.0-r84_all.ipk \
  /tmp/stealth-suite_0.3.0-r12_all.ipk
```

### OpenWrt 25.12.7 MT7620 — MIPS, APK

**Verified package build.** Target: `ramips/mt7620`, `mipsel_24kc`, OpenWrt 25.12.7.

Download [the four-package APK bundle (artifact 18416602172)](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53175969131/artifacts/18416602172). Outer archive SHA-256:

```text
03bed76896fb97e905666e9b64d653ca81b950890e3313a9ab73264f5b68d146
```

Verify the included `SHA256SUMS`, copy the four APKs to the matching OpenWrt 25.12.7 router, and install:

```sh
apk add --allow-untrusted \
  /tmp/stealth-adblock-0.1.0-r25.apk \
  /tmp/stealth-suite-core-0.3.0-r139.apk \
  /tmp/luci-app-stealth-suite-0.1.0-r84.apk \
  /tmp/stealth-suite-0.3.0-r12.apk
```

### Xiaomi Mi Router 3 / MIR3 — X-WRT 6.18.55, MIPS, APK

**Native target build passed.** Target: board `xiaomi,miwifi-r3`, `ramips/mt7620`, `mipsel_24kc`, X-WRT kernel 6.18.55, APK. The workflow pinned X-WRT source revision `d4ebb18563a339494615984509e9a149fb320090`, packages feed `9700179642946c2aa1a7bad5753a4586862b9a8d`, and LuCI feed `e12c6d6c4638b7fa4513205264aad1b202ea6ab2`. It built `ip-bridge` and all four Suite APKs.

Download [the native X-WRT MIR3 bundle (artifact 18417929049)](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53175969180/artifacts/18417929049). Outer archive SHA-256:

```text
172a5a0f63e69b6ada3e7b3dce1414212a73a95745813ef5bf7898b211d47784
```

Extract it, verify the four embedded APK hashes against `SHA256SUMS`, and confirm `SOURCE.txt` before installing. Keep the matching X-WRT feeds enabled so the package manager can resolve the core dependency `ip-bridge` (the native build produced `ip-bridge-7.3.0-r1.apk`, but it is not included in this four-package Suite artifact). Then transfer the Suite APKs and install:

```sh
apk update
apk add --allow-untrusted \
  /tmp/stealth-adblock-0.1.0-r25.apk \
  /tmp/stealth-suite-core-0.3.0-r139.apk \
  /tmp/luci-app-stealth-suite-0.1.0-r84.apk \
  /tmp/stealth-suite-0.3.0-r12.apk
```

Do not install the generic OpenWrt 25.12.7 APK or OpenWrt 24.10.8 IPK on X-WRT. They are not substitutes for the native X-WRT build. This verifies native package compilation and artifact integrity, not physical-router installation, service startup, packet paths, rollback or resource use.

### First start and recovery

After installation, sign in to LuCI and open **Services → Stealth Suite** (menu placement may vary by LuCI build). Start with Status and capability diagnostics. Review resolver selection and each core policy page before enabling anything; installing the packages does not globally activate firewall, DNS protection or writable tunables.

Before changing configuration, create a coordinated recovery bundle with `stealth-suite recovery create`, validate it with `stealth-suite recovery validate ARCHIVE`, and store it off-router. Use `stealth-suite recovery status` and `stealth-suite recovery rollback` to inspect or recover an interrupted DNS/core configuration restore. This bundle does not snapshot or replay the active firewall table, tunables runtime, active resolver fragments or external service configuration.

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