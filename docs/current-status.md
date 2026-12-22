# Current implementation status

**Snapshot:** 2026-12-22 (recovery branch `recovered/stealth-suite-20261221`; code checkpoint `a3a43907`; workflow update `482881e9` is running the 25.12.7 and 24.10.8 SDK jobs)
**Package set:** DNS `0.1.0-r1`; core `0.3.0-r13`; LuCI `0.1.0-r20`; meta `0.3.0-r9`. **Version line:** 0.3.0 release-candidate preparation; no GitHub Release/tag exists yet.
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
- Resolver-specific CNAME diagnostics in `stealth-adblock status`: dnsmasq/SmartDNS explicitly report that the current adapters do not inspect upstream CNAME targets; Unbound reports its generated local-zone behavior as unverified until a live alias-chain test. This does not implement CNAME-aware filtering.
- Existing host lifecycle tests for dnsmasq/Unbound/SmartDNS are predominantly mocked. The SmartDNS path still requires a live parser/query and DHCP-delivery test.

### Shared suite core and LuCI foundation

- New architecture-independent `stealth-suite-core` package, independent of the DNS engine and external routing/firewall managers.
- Read-only capability inventory for fw4, nftables, iproute2, ubus/UCI, DNS resolvers, PBR, mwan3/mwan4, wireless tools, tc, sysctl and CrowdSec package presence.
- Network interface inventory via `ubus network.interface dump`, with `ip` fallback.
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
- The complete POSIX/Lua host suite, real Unbound parser, native nftables parser (including IPv6 NAT), and BusyBox ash/awk suite passed on `a3a43907` (host run `51087808266`). The OpenWrt 25.12.7 ramips/mt7620 SDK build passed on the same checkpoint (run `51087808355`, artifact `17559856768`). The subsequent `482881e9` commit only updates the packaging workflow; its rerun and first 24.10.8 IPK build are in progress.

## Partially implemented / read-only only

- Firewall enforcement: dual-stack Raw/Filter/address lists, family-aware IPv4/IPv6 NAT, static MAC-group selectors on forward rules, TTL/Hop Limit, DSCP and TCP MSS ceiling policies passed host/native nftables checks on `a3a43907`. No live router/kernel packet behavior has been accepted.
- Network control: the firewall includes IPv6 NAT; the ownership-managed tunables include optional conntrack maximum/TCP/UDP timeout values; a guarded SQM UCI editor is present. Full bridge/VLAN/port isolation, flow-offload acceptance, general queue/classifier management and live SQM/qdisc behavior remain outstanding.
- Tunables: ten explicit sysctl keys are writable through the ownership-aware apply/restore transaction, including four opt-in conntrack values with conservative bounds. The wider sysctl/module/NIC/boot catalogue stays read-only; per-interface/driver/module changes and boot-parameter management remain excluded.
- Presence: joined inventory and radio/neighbor telemetry remain observational. Static MAC groups can be applied to forward-chain firewall rules, but anchor groups, any/all expressions, schedule/grace/override/history and same-bridge/VLAN isolation are not implemented.
- PBR/mwan: conditional UCI editors cover PBR, mwan3 and mwan4. Each editor is limited to that manager's UCI file, validates cross-section references and configured mask overlap, and does not directly start/stop/reload the external service. mwan3 and mwan4 simultaneous installation is treated as an ownership conflict. Runtime manager coexistence, service apply/reload and real forwarding remain outstanding.
- PCC: no connection classifier, collision-safe mark allocator, weighted balancer or connection-affinity runtime exists. The read-only mask diagnostics cannot prove unclaimed mark bits because manual firewall rules or other packages can own bits outside their UCI defaults.
- CrowdSec: package detection only; no bouncer configuration or decision synchronization.

## Not implemented yet

- Reversible WAN input/ICMP policy and preservation/restoration of original WAN zone settings.
- Raw ingress/bridge hooks; custom chains/jump targets; schedules; custom nftables base-chain hook priorities; symbolic ICMP type-name selectors; clone/reorder/full CRUD workflows beyond numeric per-hook ordering.
- NAT pools, hairpin/loopback automation, advanced port-forward lifecycle/inspection and WAN-zone policy management. Basic family-aware IPv4/IPv6 NAT is implemented but depends on kernel NAT support and remains live-router unverified.
- Automatic logical-network/client selector discovery and interface hotplug lifecycle. Static named interface groups backed by nftables `ifname` sets are implemented and host-tested; the firewall status output now reports absent members as pending. Logical-interface resolution and automatic hotplug reconciliation remain outstanding.
- Packet/connection mark allocation, collision-safe runtime ownership, PCC, connection affinity, weighted load balancing, WAN health/failover/failback, integrated queue/classifier policy, rate policing and traffic counters remain outstanding. DSCP and MSS policies are packet markings/ceilings, not a bandwidth scheduler. SQM UCI configuration editing is present but upstream sqm-scripts owns the qdisc runtime.
- Bridge/VLAN filtering and flow-offload behavior acceptance.
- Full conntrack tuple/flow inspection and per-connection control. The only writable conntrack settings are the four bounded global sysctls in the explicit tunables allowlist.
- Full bridge/VLAN/port-isolation/STP/IGMP/MLD management and driver-specific NIC controls.
- Per-interface/driver/module writable tunables, semantic discovery and boot-parameter management. The broader dynamic catalogue is read-only; runtime writes remain restricted to ten explicit allowlisted sysctls.
- Presence anchor expressions (any/all), schedules, confidence/grace/override policy, history and bridge/VLAN isolation. Static MAC groups may filter routed forwarded clients but are not an identity/authentication system.
- Automatic PBR/mwan strategy discovery, collision-safe mark allocation and exact-version coexistence acceptance remain outstanding. Native PBR, mwan3 and mwan4 UCI editors exist, but external service lifecycle, runtime behavior and forwarding are not managed by Stealth Suite.
- PCC, weighted multi-WAN, health tracking, failover/failback and router-originated vs forwarded connection policies.
- DNS enforcement for DoT/DoQ/known DoH endpoints and bypass diagnostics; CNAME-target filtering remains unimplemented (status now reports the per-resolver limitation accurately).
- Browser/client URL and cosmetic filtering (separate optional package); no HTTPS interception.
- Dedicated dnsmasq blocked-query metrics, reliable per-device attribution and richer source/domain event history.
- Optional CrowdSec firewall-bouncer coordination.
- A unified runtime-state recovery coordinator remains outstanding. The new core archive covers `/etc/config/stealth-suite` only; DNS state has a separate archive. Firewall active runtime manifests, tunables runtime snapshots and external package state are deliberately not imported.

## Explicit tracked requirement status

Per-interface TTL / IPv6 Hop Limit rewriting remains in scope and is implemented as an optional typed `ttl_rule` family in the suite-owned `inet stealth_suite` table. It provides five mangle-priority hooks, interface/group scoping and strict positive values (1–255); full host and native `nft -c` tests passed. The optional `mangle_rule` actions for DSCP (0–63) and TCP SYN MSS ceiling (536–65535) are interface-scoped and disabled by default. The family-aware NAT and forward-only MAC selector tests also passed native nftables checks on code checkpoint `a3a43907`. Live router/kernel behavior, WAN-zone integration, mark allocation and runtime queue behavior remain unverified or outstanding.

## Tests run in this container

- `tests/test-core-backup-restore.sh` — PASS (POSIX shell and BusyBox ash): archive creation/import, checksums, activation-off import semantics, external-config isolation, pre-restore checkpoint, traversal/symlink rejection and duplicate device-label/MAC rejection.
- `tests/test-device-inventory.sh` — PASS (POSIX shell and BusyBox ash): lease expiry, IPv4/IPv6 neighbor merging, Wi-Fi association, MAC labels, ARP fallback and no-UCI-mutation assertions.
- Updated dnsmasq/Unbound/SmartDNS mocked CNAME status tests — PASS.
- `tests/test-core-cli.sh`, `tests/test-shell-syntax.sh` and `tests/test-lua-syntax.sh` — PASS.
- Shell syntax for the new core backup module, core CLI and focused test — PASS.
- `sh tests/run.sh` — PASS in CI at `a3a43907` (run `51087808266`): complete POSIX/Lua suite, including firewall transaction/watchdog, IPv6 NAT, MAC selector tests, conntrack tunables, mwan3/mwan4/PBR/SQM validators and DNS mocks.
- `sh tests/run-busybox.sh` — PASS in CI at `a3a43907` (run `51087808266`): complete BusyBox ash/awk suite.
- `tests/test-lua-syntax.sh` — PASS (texlua loadfile); ACL JSON parsing and `git diff --check` — PASS.
- Native `nft -c`, POSIX/Lua, real Unbound, BusyBox and OpenWrt 25.12.7 MT7620 APK packaging passed on code checkpoint `a3a43907`. This does not certify X-WRT or target-device/kernel behavior.

The multi-WAN package/schema tests and dynamic tunables catalogue tests are fixture-based host/BusyBox checks; they do not verify an installed upstream service. All DNS resolver lifecycle tests using mocked processes/UCI/init scripts remain host tests, not real-router acceptance. The new tunables tests use mock sysctl/UCI and do not prove kernel behavior on target firmware.

## Build and deployment boundary

The OpenWrt 25.12.7 ramips/mt7620 SDK build passed on code checkpoint `a3a43907e6331019268b71ea8cfbbd014bf338e7` (GitHub Actions run [51087808355](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51087808355)); the full host suite passed on that revision in run [51087808266](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51087808266). The verified Actions artifact is [17559856768](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51087808355), 105,702 bytes, SHA-256 `21656465a4a551a4c1981673178c2c664297764fbe613f94826775d9df6009e7`. It contains all four packages: DNS `r1`, core `r13`, LuCI `r20`, meta `r9`. The later workflow-only commit `482881e9` adds a dedicated 24.10.8 MT7620 IPK job and is being checked in runs `51095375653` (SDK builds) and `51095375054` (host suite). X-WRT-specific package ABI, exact MIR3 kernel/SDK reconciliation, live resolver/firewall tests, resource measurements and hardware rollback tests remain outstanding. Do not install on the MIR3 or any production router based on host/SDK build tests alone.
