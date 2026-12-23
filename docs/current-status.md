# Current implementation status

**Snapshot:** 2026-12-23 (recovery branch `recovered/stealth-suite-20261221`; latest fully validated source/package commit `c298b03a92fd0ad40ed6d7282f272392aaa2dd78`)
**Last verified artifacts:** DNS `0.1.0-r3`; core `0.3.0-r19`; LuCI `0.1.0-r23`; meta `0.3.0-r9` on `c298b03`. **Current source versions:** DNS `0.1.0-r3`; core `0.3.0-r26`; LuCI `0.1.0-r32`; meta `0.3.0-r11`; the latest source includes discovery, mwan4 validation and switch-state fixes. Last verified package artifacts remain r19/r23 until the current commit's host and both SDK workflows complete. **Version line:** 0.3.0 release-candidate preparation; no tag or GitHub Release exists yet.
**Remote publication:** source and development follow-ups are published on `recovered/stealth-suite-20261221`; the original placeholder/default branches remain untouched. This branch is not a release.
**Deployment:** no router has been modified or installed from this source tree

This status distinguishes host-tested code from runtime integrations and roadmap items. A package compile, UCI field, LuCI label or diagnostic output is not evidence of enforcement.

## Implemented and host-tested

### DNS protection baseline (recovered and preserved)

- Independent POSIX-shell feed engine with BusyBox ash/awk regression coverage.
- dnsmasq adapter for standard OpenWrt UCI integration, with exact section selection for multi-instance systems and standard `address`/`server` rules.
- Optional Unbound adapter for the OpenWrt UCI-managed extension generator layout; refuses manual mode and unsupported custom layouts.
- Optional SmartDNS adapter for the detected OpenWrt init layout and standard `custom.conf` include; verifies the constrained single-LAN IPv4 DHCP handoff and reports IPv6 handoff separately.
- Resolver auto-selection with a recorded active adapter; no silent resolver switching while protection is enabled.
- Multiple configurable HTTP(S) block/allow feeds, category metadata, timeout/retry and optional SHA-256; domain/hosts/basic AdBlock normalization and deduplication.
- Local permanent allow/block and expiring temporary allow rules, exact-domain source precedence and more-specific child exceptions for supported resolvers.
- Bounded download/cache/candidate sizes, refresh lock, staging, last-known-good data, atomic managed fragments and rollback behavior.
- Enable/disable/pause/resume, refresh scheduling, source-level update history, a DNS-only backup/restore archive and read-only DNS handoff audit.
- Optional Unbound aggregate statistics only when the administrator has already enabled the control interface; no query-name retention, fabricated block counts or per-device attribution.
- Resolver-specific CNAME behavior is explicit: dnsmasq and SmartDNS report that their current adapters do not inspect recursively followed CNAME targets. The constrained UCI-managed Unbound adapter now generates QNAME RPZ policies through `respip`, including block wildcards and exact `rpz-passthru` allow records. The live host integration test verifies blocked CNAME targets return NXDOMAIN, exact allow exceptions survive, and blocked target A data is not returned. This is Unbound-only; it is not resolver-independent CNAME inspection.
- Existing host lifecycle tests for dnsmasq/Unbound/SmartDNS are predominantly mocked. The SmartDNS path still requires a live parser/query and DHCP-delivery test.

### Shared suite core and LuCI foundation

- Opt-in WAN-local-input guard policies in the suite-owned `inet stealth_suite` input hook. Policies require an enabled, non-empty Linux-device interface group; overlapping active policy groups are rejected. They preserve established/related replies, essential IPv4 ICMP errors, essential IPv6 ICMP errors, Neighbor Discovery and MLD control, optionally allow DHCPv4/DHCPv6 client replies and inbound echo requests, then apply a terminal drop/reject with optional rate-limited logging. Explicit `filter_rule` input accepts are rendered before the final WAN guard to exempt traffic from this suite guard only; later fw4 base-chain policy still applies and may require its own matching allowance. This does not mutate `/etc/config/firewall` WAN zones or claim logical UCI network discovery; apply remains protected by the existing timed-confirmation and rollback transaction.

- New architecture-independent `stealth-suite-core` package, independent of the DNS engine and external routing/firewall managers.
- Read-only capability inventory for fw4, nftables, iproute2, ubus/UCI, DNS resolvers, PBR, mwan3/mwan4, wireless tools, tc, sysctl and CrowdSec package presence. Multi-WAN diagnostics include IPv4/IPv6 fwmark selectors and a bounded sample (first 20 lines, 512 characters each) of nftables and legacy iptables mark expressions; ownership is not inferred and no free bits are allocated.
- On-demand, read-only network discovery across sysfs/iproute2 netdevs, netifd logical interfaces, UCI bridge/device/VLAN/switch topology, DSA physical-port metadata, bridge VLAN membership, wireless modes, batman-adv interfaces, USB/modem drivers and active IPv4/IPv6 default routes. The scan is bounded to 128 netdevs and never applies configuration.
- Read-only firewall diagnostics for fw4/nftables tables and flow-offload configuration.
- Typed nftables policy engine in the separate `inet stealth_suite` table: dual-stack Raw-priority hooks, optional TTL/IPv6 Hop Limit, DSCP and TCP MSS mangle hooks, and stateful Filter hooks across all five standard inet hooks (prerouting/input/forward/output/postrouting); family-specific IPv4/IPv6 addresses and reusable sets; Linux device matches and named interface groups; TCP/UDP, ICMPv4 and ICMPv6 selectors with numeric 8-bit type/code matches; TCP/UDP ports/ranges; conntrack-state matching intentionally unavailable in the Raw rule family; accept/drop/reject actions where valid; rate-limited logging; configurable per-hook ordering for Raw, mangle, Filter, NAT and masquerade. TTL/Hop Limit rules use positive values 1–255; DSCP uses 0–63; the TCP MSS ceiling is 536–65535 and only lowers larger MSS values on TCP SYN packets. Every enabled rewrite rule requires a direct device or named interface group. TTL/Hop Limit, DSCP and TCP MSS ceiling rules passed the full host/native-parser suite on CI-tested revision `2405c0bbe7`. This is rule statement ordering, not nftables base-chain hook priority. Family-aware IPv4/IPv6 masquerade, DNAT and static SNAT are implemented in the `inet` NAT chains; IPv6 NAT remains optional and requires matching kernel support. Forward Filter rules can also match explicit MAC addresses or enabled static MAC device groups, but router input/output MAC selectors are rejected.
- Firewall validation before mutation, exact ownership marker, refusal of foreign same-named tables, confirmation deadline, detached token-bound rollback watchdog, previous-table snapshot, exact rollback verification and drift protection. The active policy is persisted as one atomic manifest and reloaded at boot only when the module is enabled.
- Routing diagnostics inspect IPv4/IPv6 rules, tables and marks without assigning free bits. Conditional native UCI editors now cover PBR, mwan3 and mwan4; they validate references, policies, routes, health settings and mask overlap but write only their respective external UCI files. External services still own mark allocation, probes, firewall rules, route tables and service lifecycle. The editor refuses a simultaneous mwan3+mwan4 configuration conflict. These edits are not proof of runtime routing coexistence or forwarding.
- Conntrack diagnostics report table occupancy and selected timeouts without enumerating tuples. A separate opt-in, ownership-aware conntrack sysctl extension adds a bounded connection-table maximum and TCP/UDP timeout controls; these are global kernel tunables, not per-flow conntrack management.
- Device inventory joins non-expired DHCPv4 leases, IPv4/IPv6 neighbors, Wi-Fi associations and administrator MAC labels. Older BusyBox `ip` applets use `/proc/net/arp` as an IPv4 fallback. The joined inventory is observational; separately, the firewall can match configured MAC groups on forwarded traffic only. MAC matching is not authentication and does not cover same-bridge switching.
- Presence telemetry reads wireless station and ARP/NDP observations. Static forward-chain MAC groups now provide a limited firewall selector, but presence still has no anchor-group expressions, confidence/grace policy, schedule, override workflow or history.
- Bounded read-only dynamic tunables catalogue across available `/proc/sys` entries, loaded module parameters, selected NIC queue attributes and kernel command-line settings; prefix and result-count limits are enforced, and discovered entries are never made writable by discovery. Ten-parameter Linux sysctl allowlist with per-parameter enable/value settings, runtime apply, the owned managed file `/etc/sysctl.d/99-stealth-suite-managed.conf`, persistent original-value state under `/etc/stealth-suite/`, ownership checks, conditional restore and rollback of already-applied runtime changes when a later apply in the same transaction fails.
- LuCI pages cover overview, device inventory, firewall and diagnostics, routing/multi-WAN editors, SQM configuration, system tunables, presence telemetry and separate core backup/restore. The SQM editor writes only `/etc/config/sqm`; upstream sqm-scripts owns qdisc creation and service lifecycle.
- Separate core backup/import for `/etc/config/stealth-suite`; DNS backup remains independent. Core restore rejects unsafe archive members, checks SHA-256 and UCI structure, validates device-label uniqueness, refuses pending unsaved UCI edits, creates a raw pre-restore checkpoint, disables imported activation switches, enables safe mode and atomically replaces only the core UCI file. External package configuration and active runtime state are excluded.
- The complete POSIX/Lua host suite, real Unbound parser and live RPZ/CNAME integration, native nftables parser (including IPv6 NAT and the WAN-local-input guard), BusyBox ash/awk suite, offline Git bundle creation/verification and source artifact upload passed on `c298b03` (host run `51253304453`). The OpenWrt 24.10.8 IPK and 25.12.7 APK SDK jobs both passed on the same source/package checkpoint (SDK run `51253304314`), including four-package compilation, IPK architecture-independence checks, artifact verification and upload.

## Partially implemented / read-only only

- Firewall enforcement: dual-stack Raw/Filter/address lists, family-aware IPv4/IPv6 NAT, static MAC-group selectors on forward rules, TTL/Hop Limit, DSCP and TCP MSS ceiling policies, plus opt-in WAN-local-input guards passed host tests. Native nftables parser acceptance of the new WAN guard passed on `c298b03`. No live router/kernel packet behavior has been accepted.
- Network control: the firewall includes IPv6 NAT; the ownership-managed tunables include optional conntrack maximum/TCP/UDP timeout values; a guarded SQM UCI editor is present. Full bridge/VLAN/port isolation, flow-offload acceptance, general queue/classifier management and live SQM/qdisc behavior remain outstanding.
- Tunables: ten explicit sysctl keys are writable through the ownership-aware apply/restore transaction, including four opt-in conntrack values with conservative bounds. The wider sysctl/module/NIC/boot catalogue stays read-only; per-interface/driver/module changes and boot-parameter management remain excluded.
- Presence: joined inventory and radio/neighbor telemetry remain observational. Static MAC groups can be applied to forward-chain firewall rules, but anchor groups, any/all expressions, schedule/grace/override/history and same-bridge/VLAN isolation are not implemented.
- PBR/mwan: conditional UCI editors cover PBR, mwan3 and mwan4. Each editor is limited to that manager's UCI file, validates cross-section references and configured mask overlap, and does not directly start/stop/reload the external service. mwan3 and mwan4 simultaneous installation is treated as an ownership conflict. Runtime manager coexistence, service apply/reload and real forwarding remain outstanding.
- PCC: no standalone Stealth Suite-owned connection-classifier/mark-allocation dataplane exists. The native mwan4 editor can configure weighted routes, strategies, health checks, failover behavior and sticky source-affinity rules; the installed mwan4 service owns their runtime packet/conntrack marks, routes and failover. The diagnostics remain read-only and cannot prove unclaimed mark bits because manual firewall rules or other packages can own bits outside their UCI defaults.
- CrowdSec: package detection only; no bouncer configuration or decision synchronization.

## Not implemented yet

- Automatic fw4 WAN-zone UCI editing and restoration are not implemented. The new WAN-local-input guard acts only in the separately owned `inet stealth_suite` table; logical UCI network discovery/hotplug and live WAN policy acceptance remain outstanding.
- Raw ingress/bridge hooks; custom chains/jump targets; schedules; custom nftables base-chain hook priorities; symbolic ICMP type-name selectors; clone/reorder/full CRUD workflows beyond numeric per-hook ordering.
- NAT pools, hairpin/loopback automation, advanced port-forward lifecycle/inspection and WAN-zone policy management. Basic family-aware IPv4/IPv6 NAT is implemented but depends on kernel NAT support and remains live-router unverified.
- Automatic read-only discovery of logical network/device/VLAN/bridge/DSA/wireless/mesh/USB-modem topology and WAN candidate hints is implemented in the current source increment. Automatic mapping of every logical network to stable firewall selectors, event-driven hotplug reconciliation and automatic policy re-application remain outstanding. Static named interface groups backed by nftables `ifname` sets remain the only policy selectors in the firewall engine.
- A Stealth Suite-owned packet/connection mark allocator, collision-safe dataplane ownership and standalone PCC/weighted-balancing runtime remain outstanding. Native mwan4 configuration exposes weighted routes, source-affinity/sticky rules, health tracking and failover strategies, but the upstream service owns runtime behavior and target forwarding/failure acceptance is still outstanding. Integrated queue/classifier policy, rate policing and traffic counters are also outstanding. DSCP and MSS policies are packet markings/ceilings, not a bandwidth scheduler; the SQM editor writes configuration only and upstream sqm-scripts owns qdisc runtime.
- Bridge/VLAN filtering and flow-offload behavior acceptance.
- Full conntrack tuple/flow inspection and per-connection control. The only writable conntrack settings are the four bounded global sysctls in the explicit tunables allowlist.
- Full bridge/VLAN/port-isolation/STP/IGMP/MLD management and driver-specific NIC controls.
- Per-interface/driver/module writable tunables, semantic discovery and boot-parameter management. The broader dynamic catalogue is read-only; runtime writes remain restricted to ten explicit allowlisted sysctls.
- Presence anchor expressions (any/all), schedules, confidence/grace/override policy, history and bridge/VLAN isolation. Static MAC groups may filter routed forwarded clients but are not an identity/authentication system.
- Automatic PBR/mwan strategy discovery, collision-safe mark allocation and exact-version coexistence acceptance remain outstanding. Native PBR, mwan3 and mwan4 UCI editors exist, but external service lifecycle, runtime behavior and forwarding are not managed by Stealth Suite.
- A standalone Stealth Suite PCC/weighted-balancing runtime and router-originated vs forwarded connection policies. Native mwan4 UCI editing already exposes route weights, sticky source-affinity rules, health checks and failover strategies; actual routing/mark/failover execution and exact-version coexistence remain owned by and dependent on the external service.
- DNS enforcement for DoT/DoQ/known DoH endpoints and bypass diagnostics remains unimplemented. dnsmasq/SmartDNS CNAME-target inspection remains unavailable; Unbound RPZ CNAME-target blocking is implemented and live host-tested.
- Browser/client URL and cosmetic filtering (separate optional package); no HTTPS interception.
- Dedicated dnsmasq blocked-query metrics, reliable per-device attribution and richer source/domain event history.
- Optional CrowdSec firewall-bouncer coordination.
- A unified runtime-state recovery coordinator remains outstanding. The new core archive covers `/etc/config/stealth-suite` only; DNS state has a separate archive. Firewall active runtime manifests, tunables runtime snapshots and external package state are deliberately not imported.

## Explicit tracked requirement status

Per-interface TTL / IPv6 Hop Limit rewriting remains in scope and is implemented as an optional typed `ttl_rule` family in the suite-owned `inet stealth_suite` table. It provides five mangle-priority hooks, interface/group scoping and strict positive values (1–255); full host and native `nft -c` tests passed. The optional `mangle_rule` actions for DSCP (0–63) and TCP SYN MSS ceiling (536–65535) are interface-scoped and disabled by default. The family-aware NAT, forward-only MAC selectors and the WAN-local-input guard are included in the later `c298b03` native nftables CI pass. Live router/kernel behavior, fw4 WAN-zone integration, Stealth Suite-owned mark allocation and runtime queue behavior remain unverified or outstanding.

## Tests run in this container

- `tests/test-core-backup-restore.sh` — PASS (POSIX shell and BusyBox ash): archive creation/import, checksums, activation-off import semantics, external-config isolation, pre-restore checkpoint, traversal/symlink rejection and duplicate device-label/MAC rejection.
- `tests/test-device-inventory.sh` — PASS (POSIX shell and BusyBox ash): lease expiry, IPv4/IPv6 neighbor merging, Wi-Fi association, MAC labels, ARP fallback and no-UCI-mutation assertions.
- Updated dnsmasq/Unbound/SmartDNS mocked CNAME status tests and the live Unbound RPZ blocked-chain/PASSTHRU allow integration — PASS.
- `tests/test-core-cli.sh`, `tests/test-shell-syntax.sh`, `tests/test-lua-syntax.sh` and `tests/test-wan-input-policy.sh` — PASS in the latest host run.
- Shell syntax for the new core backup module, core CLI and focused test — PASS.
- `sh tests/run.sh` — PASS on `c298b03` in host run `51253304453`: complete POSIX/Lua suite, including firewall transaction/watchdog, IPv6 NAT, MAC selector tests, conntrack tunables, mwan3/mwan4/PBR/SQM validators, DNS mocks and Unbound RPZ lifecycle tests.
- `sh tests/run-busybox.sh` — PASS on `c298b03` in host run `51253304453`: complete BusyBox ash/awk suite.
- `tests/test-lua-syntax.sh` — PASS (texlua loadfile); ACL JSON parsing and `git diff --check` — PASS.
- Native `nft -c`, POSIX/Lua, real Unbound parser/live RPZ CNAME, BusyBox, OpenWrt 24.10.8 MT7620 IPK and OpenWrt 25.12.7 MT7620 APK packaging all passed on `c298b03`. This does not certify X-WRT or target-device/kernel behavior.

The multi-WAN package/schema tests and dynamic tunables catalogue tests are fixture-based host/BusyBox checks; they do not verify an installed upstream service. All DNS resolver lifecycle tests using mocked processes/UCI/init scripts remain host tests, not real-router acceptance. The new tunables tests use mock sysctl/UCI and do not prove kernel behavior on target firmware.

## Build and deployment boundary

Latest fully verified source/package commit: `c298b03a92fd0ad40ed6d7282f272392aaa2dd78` (`c298b03`).
- Host run [51253304453](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51253304453) passed the full POSIX/Lua suite, native nftables parser and firewall transaction (including the WAN-input guard), real Unbound parser/live RPZ CNAME block/allow integration, BusyBox ash/awk, multi-WAN mark-inventory regression tests, offline Git bundle verification and source artifact upload.
- SDK run [51253304314](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51253304314) passed both four-package SDK builds and artifact checks: OpenWrt 24.10.8 MT7620 IPK artifact `17628684450` (ZIP SHA-256 `d0e7d546513347899c92856ca67850d58a0a7785405594a20c4118feeabd4972`) and OpenWrt 25.12.7 MT7620 APK artifact `17629344072` (ZIP SHA-256 `529395688e4db5cc7cfce93f0eddd441f7d67bff510c29b03dc8d4a095695b9d`).
- Matching source bundle artifact `17628763104` (ZIP SHA-256 `fa0c0b04c1e25dab6996c269f96cf17a05ef326c5e0f628475480179129d5119`); its `SOURCE.txt` and cloned Git bundle both resolve to `c298b03a92fd0ad40ed6d7282f272392aaa2dd78` on `recovered/stealth-suite-20261221`.
- Verified package set: DNS `r1`, core `r19`, LuCI `r23`, meta `r9`. No tag or GitHub Release has been published.

X-WRT-specific package ABI, exact MIR3 kernel/SDK reconciliation, live router packet behavior, resource measurements and hardware rollback tests remain outstanding. Do not install on the MIR3 or any production router based on host/SDK build tests alone.


## On-demand discovery increment (validation pending)

The latest source adds sysfs/iproute2, netifd/UCI, DSA/switch-port, legacy swconfig state, bridge/VLAN, wireless/mesh, batman-adv, USB modem and IPv4/IPv6 default-route discovery, with candidate WAN hints. It is read-only, capped at 128 netdevs and has no background polling. Current source releases are core r22 and LuCI r26; host/BusyBox and SDK verification is tracked per exact commit.


## WAN setup workflow increment (validation pending)

The dedicated Network & Interface Inventory and Routing & Multi-WAN pages provide read-only WAN discovery; the native mwan4 editor remains shell-free and consumes its own live UCI logical-interface inventory. It requires mwan4 interface section IDs to match an existing logical network interface, exposes the current `flush_conntrack` ifup/ifdown list values, and offers saved mwan4 interface sections in route selectors. This improves configuration and validation only: weighted routing/PCC, health checks, sticky affinity and failover runtime remain owned by the installed mwan4 package. LuCI source release r26 awaits host/BusyBox and both SDK checks.


## Switch/VLAN discovery increment (validation pending)

Legacy `swconfig` switches are now enumerated individually and queried with read-only `swconfig dev <switch> show`, in addition to the configured `switch`/`switch_vlan` UCI sections. This complements DSA sysfs metadata and `bridge vlan show`. Core source release r21 awaits host/BusyBox and SDK validation.


## Logical firewall interface-group increment (validation pending)

Firewall interface groups can include UCI logical network members. The renderer resolves each active network's current netifd `l3_device` through ubus/jsonfilter during explicit render/validate/apply, merges it with static Linux-device members, deduplicates values and omits down/unresolved links from the set. WAN-input overlap validation uses the same resolved membership. No hotplug daemon, polling or fw4 edits are added. Source releases are core r22 and LuCI r26; host/BusyBox and both SDK checks remain pending.


## Expanded netdev-kind detection (validation pending)

The read-only inventory now distinguishes bridge-enrolled physical ports from DSA switch ports and identifies common overlay/tunnel and virtual networking devices including VXLAN, Geneve, GRE/GRETAP, IPIP, SIT, ERSPAN, VRF, MACsec and IFB. Fixture coverage exercises bridge-port versus DSA-port precedence. Core source release r23 awaits host/BusyBox and both SDK checks.


## Multi-WAN manager mutual-exclusion guard (validation pending)

The mwan4 editor now refuses writes when `/etc/config/mwan3` is also present, matching the existing reciprocal guard in the mwan3 editor. This prevents Stealth Suite from exposing two competing WAN-manager editors simultaneously; it does not remove, migrate, stop or rewrite either manager. LuCI source release r27 awaits host/BusyBox and both SDK checks.


## Presence device-label editor (validation pending)

The Presence & Trusted Devices page now manages local `device_label` metadata consumed by the existing read-only joined inventory. MAC addresses are normalized and validated, labels are bounded and single-line, section IDs are constrained, and duplicate MAC labels are rejected. This does not authenticate devices or enforce access policy; the static MAC groups remain separately configured optional firewall selectors. LuCI source release r28 awaits host/BusyBox and both SDK checks.


## USB modem/control-node discovery (validation pending)

On-demand Network & Interface Inventory now includes a bounded USB sysfs scan for vendor/product IDs, sanitized manufacturer/product names, USB interface driver hints and `/sys/class/usbmisc/cdc-wdm*` plus `ttyUSB`/`ttyACM` nodes. It does not read serial numbers, IMEI, SIM data or credentials. Core source release r24 awaits host/BusyBox and both SDK checks.


## Native mwan4 load-balancing and failover guidance (validation pending)

The mwan4 editor now explains same-metric weighted pools, higher-metric standby/failover routes, health-check thresholds, strategy last-resort behavior and per-rule sticky assignment. The fields already existed; this increment makes their native semantics and common patterns explicit and adds corresponding static UI assertions. LuCI source release r29 awaits host/BusyBox and both SDK checks. Runtime traffic distribution and failover still require target-router tests.


## 802.1ad QinQ VLAN classification (validation pending)

The network inventory now distinguishes 802.1ad provider VLAN devices from ordinary 802.1Q VLAN netdevs and continues reporting parent interface and VLAN ID. The fixture covers a parent Ethernet interface with both protocols. Core source release r25 awaits host/BusyBox and both SDK checks.


## Complete native mwan3 health/conntrack editor (validation pending)

The mwan3 LuCI editor now exposes migrated `ifup`/`ifdown` `flush_conntrack` events and the native tracking options already handled by its validator: failure/recovery probe intervals, keep-failure-interval behavior, packet size, maximum TTL, SSL for httping, quality checks, and failure/recovery latency and packet-loss thresholds. Legacy `always`/`never` values are not written by this editor. LuCI source release r30 awaits host, BusyBox and both SDK checks.


## PBR/mwan4 target suggestions (validation pending)

The native PBR editor now lists existing `/etc/config/mwan4` strategy section names as read-only target suggestions when mwan4 config exists and mwan3 config does not. It retains free-form, syntax-validated target entry for supported custom interfaces/tunnels and does not change PBR or mwan4 runtime ownership. When both manager configs exist, the UI displays a warning and does not offer mwan4 strategy suggestions. LuCI source release r31 awaits host, BusyBox and both SDK checks.


## Combined TCP+UDP NAT / complete DNS redirect match (validation pending)

The firewall engine now accepts `protocol 'tcp_udp'` and renders `meta l4proto { tcp, udp } th dport ...` (or `th sport ...`) so one scoped redirect can cover both UDP/53 and TCP/53 for IPv4 or IPv6. The disabled sample redirect and LuCI selector use the combined option. This does not implement encrypted DNS interception: DoT/DoH/DoQ remain outside the redirect. Core `r26` and LuCI `r32` await host, BusyBox and both SDK checks.


## Empty network inventory cleanup (validation pending)

The read-only DNS handoff audit now removes its per-run network/DHCP scratch snapshots before returning when no logical network interfaces are found. A regression test covers the empty-topology early return and confirms the runtime scratch directory is empty afterward. The audit remains read-only; per-network DNS and encrypted-DNS enforcement are still not implemented. DNS package `r2` and convenience meta-package `r10` await host/BusyBox and both SDK checks.


## Read-only DNS redirect handoff visibility (validation pending)

The DNS handoff audit now inspects the separate Stealth Suite UCI file and reports enabled port-53 redirect sections, family, `tcp_udp` versus single-transport coverage, input device/group and target port, plus the firewall module switch. It always reports `dns_redirect_runtime_state=not_verified`: UCI configuration does not prove that the owned nftables table is loaded or that a resolver is listening on the target port. The audit performs no changes to firewall, DHCP or RA. DNS package r3 and meta-package r11 await host/BusyBox and both SDK checks.


## Read-only DNS redirect handoff visibility (validation pending)

The DNS handoff audit now inspects the optional Stealth Suite firewall UCI file and reports enabled port-53 redirect sections, family, `tcp_udp` versus single-transport coverage, input device/group and target port, plus the firewall module switch. It always reports `dns_redirect_runtime_state=not_verified`: UCI configuration does not prove that the owned nftables table is loaded or that a resolver is listening on the target port. The audit performs no DHCP, RA, firewall or resolver changes. DNS package r3 and convenience meta-package r11 await host/BusyBox and both SDK checks.
