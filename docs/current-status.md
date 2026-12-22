# Current implementation status

**Snapshot:** 2026-12-22 (published recovery branch `recovered/stealth-suite-20261221`; source baseline reconstructed from the `f8ba245` recovery bundle)
**Version line:** 0.3.0 development; not a release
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
- Typed nftables policy engine in the separate `inet stealth_suite` table: dual-stack Raw-priority hooks, optional TTL/IPv6 Hop Limit, DSCP and TCP MSS mangle hooks, and stateful Filter hooks across all five standard inet hooks (prerouting/input/forward/output/postrouting); family-specific IPv4/IPv6 addresses and reusable sets; Linux device matches and named interface groups; TCP/UDP, ICMPv4 and ICMPv6 selectors with numeric 8-bit type/code matches; TCP/UDP ports/ranges; conntrack-state matching intentionally unavailable in the Raw rule family; accept/drop/reject actions where valid; rate-limited logging; configurable per-hook ordering for Raw, mangle, Filter, NAT and masquerade. TTL/Hop Limit rules use positive values 1–255; DSCP uses 0–63; the TCP MSS ceiling is 536–65535 and only lowers larger MSS values on TCP SYN packets. Every enabled rewrite rule requires a direct device or named interface group. TTL/Hop Limit, DSCP and TCP MSS ceiling rules passed the full host/native-parser suite on current branch head `2405c0bbe7`. This is rule statement ordering, not nftables base-chain hook priority. NAT remains IPv4-only.
- Firewall validation before mutation, exact ownership marker, refusal of foreign same-named tables, confirmation deadline, detached token-bound rollback watchdog, previous-table snapshot, exact rollback verification and drift protection. The active policy is persisted as one atomic manifest and reloaded at boot only when the module is enabled.
- Read-only routing diagnostics for IPv4/IPv6 rules and routing tables; distinguishes the community nftables mwan3 fork by its ucode/nftables file fingerprints, reports PBR core and luci-app-pbr separately, reads mwan3/mwan4 UCI section-type inventories, and flags mwan3+mwan4 conflicts. The mark report shows PBR fw_mask/uplink_mark and mwan3/mwan4 mmx_mask values, compares configured masks for overlap, and counts runtime fwmark/ip rule plus nftables/iptables mark expressions. It does not declare any bits free or allocate marks. These are source/package fingerprints and read-only diagnostics, not a complete feed-origin or runtime compatibility proof.
- Read-only conntrack diagnostics for current entries, configured maximum, occupancy, hash buckets where exposed, table-interface presence and selected timeout values; never enumerates tuples.
- Read-only device inventory joins non-expired DHCPv4 leases, IPv4/IPv6 neighbor entries, Wi-Fi station associations and administrator MAC labels by MAC address. On older BusyBox `ip` applets without neighbor support, `/proc/net/arp` supplies an IPv4 fallback. The inventory makes no UCI writes and reports observation confidence rather than treating MAC/IP as identity proof.
- Presence telemetry inspection from wireless station and ARP/NDP data when available; explicitly not treated as authentication or enforcement.
- Bounded read-only dynamic tunables catalogue across available `/proc/sys` entries, loaded module parameters, selected NIC queue attributes and kernel command-line settings; prefix and result-count limits are enforced, and discovered entries are never made writable by discovery. Six-parameter Linux sysctl allowlist with per-parameter enable/value settings, runtime apply, the owned managed file `/etc/sysctl.d/99-stealth-suite-managed.conf`, persistent original-value state under `/etc/stealth-suite/`, ownership checks, conditional restore and rollback of already-applied runtime changes when a later apply in the same transaction fails.
- New LuCI pages for overview, network inventory with joined detected devices, firewall diagnostics and the limited policy editor, routing/multi-WAN diagnostics, system tunables, presence telemetry and separate core backup/restore. DNS pages remain available as a separate product area.
- Separate core backup/import for `/etc/config/stealth-suite`; DNS backup remains independent. Core restore rejects unsafe archive members, checks SHA-256 and UCI structure, validates device-label uniqueness, refuses pending unsaved UCI edits, creates a raw pre-restore checkpoint, disables imported activation switches, enables safe mode and atomically replaces only the core UCI file. External package configuration and active runtime state are excluded.
- Core, CLI, read-only safety and tunables-ownership regression tests, plus core backup/import, joined device inventory and resolver-specific CNAME-diagnostic tests. The complete POSIX host suite, real Unbound parser tests, native nftables syntax checks and complete BusyBox ash/awk suite all pass on current branch head `2405c0bbe7d3216c5cb853a3039438a30989154b` (host run `50977886006`); this includes the mwan4 UCI validation and LuCI integration checks.

## Partially implemented / read-only only

- Firewall enforcement: dual-stack Raw/Filter/address lists, IPv4 NAT, TTL/Hop Limit, DSCP and TCP MSS ceiling rules passed host and native `nft -c` checks on current branch head `2405c0bbe7`. No firewall action has been live-router/kernel verified.
- Network control: interface/route inventory plus read-only conntrack counters/timeouts; static named interface-group selectors are supported by the firewall rule renderer; bridge/VLAN changes, IPv6 NAT, conntrack tuning/control and QoS/SQM enforcement remain outstanding.
- Tunables: six allowlisted global sysctls are editable with ownership-aware apply/restore. The broader catalogue is read-only and reports kernel/module/NIC/boot values; per-interface/driver/module write controls, semantic range discovery and boot-parameter management are not implemented.
- Presence: joined device inventory and telemetry only. No anchor groups, any/all expressions, schedules, grace policy or client isolation enforcement yet.
- PBR/mwan: read-only package/version and routing diagnostics are supplemented by conditional native UCI editors for PBR and mwan4. The PBR editor writes only `/etc/config/pbr`; the mwan4 editor manages `globals`, `interface`, `route`, `strategy` and `rule` sections only when `/etc/config/mwan4` exists. Both leave external runtime ownership intact and do not directly start/stop/reload services. The mwan4 editor validates cross-section references, health-check settings, route metrics/weights, policy rules and PBR/mwan3 mark-mask overlap. Read-only mark diagnostics compare configured PBR/mwan3/mwan4 masks and report runtime `fwmark` selectors and mark-expression counts; they do not allocate marks or prove free bits. Exact-version coexistence, installed-service apply/reload and real forwarding remain outstanding.
- PCC: design/specification only; no connection classifier, mark allocation or load-balancing runtime exists.
- CrowdSec: package detection only; no bouncer configuration or decision synchronization.

## Not implemented yet

- Reversible WAN input/ICMP policy and preservation/restoration of original WAN zone settings.
- Raw ingress/bridge hooks; custom chains/jump targets; schedules; custom nftables base-chain hook priorities; symbolic ICMP type-name selectors; clone/reorder/full CRUD workflows beyond numeric per-hook ordering.
- IPv6 NAT/NAT66, NAT pools, hairpin/loopback automation, NAT priority management and advanced port-forward lifecycle/inspection. Raw/Filter and address-list selectors now support IPv4 and IPv6.
- Automatic logical-network/client selector discovery and interface hotplug lifecycle. Static named interface groups backed by nftables `ifname` sets are implemented and host-tested; the firewall status output now reports absent members as pending. Logical-interface resolution and automatic hotplug reconciliation remain outstanding.
- Packet/connection mark allocation and runtime collision-safe ownership enforcement, queue/classifier integration, QoS/SQM enforcement, rate policing and traffic counters UI remain outstanding. Read-only mask-overlap/runtime mark diagnostics are implemented and host-tested on branch head `2405c0bbe7` (host run `50977886006`). DSCP marking and TCP SYN MSS ceiling rules are also implemented; MSS rules only lower values above the configured ceiling.
- Bridge/VLAN filtering and flow-offload behavior acceptance.
- Conntrack tuning/control. Conntrack diagnostics alone do not change limits/timeouts or expose individual connection records.
- Full bridge/VLAN/port-isolation/STP/IGMP/MLD management and driver-specific NIC controls.
- Per-interface/driver/module writable tunables, semantic type/range discovery and boot-parameter management. The broader dynamic catalogue is read-only; runtime writes remain limited to the existing six-key allowlist.
- Presence/Trusted Device Control enforcement, group expressions, schedules, overrides and history.
- mwan3 configuration editing, automatic PBR/mwan4 strategy discovery, collision-safe mark allocation and exact-version coexistence acceptance remain outstanding. Native PBR and mwan4 UCI editors plus read-only mark-ownership diagnostics are implemented, but installed-service apply/reload and real routing behavior are not yet verified.
- PCC, weighted multi-WAN, health tracking, failover/failback and router-originated vs forwarded connection policies.
- DNS enforcement for DoT/DoQ/known DoH endpoints and bypass diagnostics; CNAME-target filtering remains unimplemented (status now reports the per-resolver limitation accurately).
- Browser/client URL and cosmetic filtering (separate optional package); no HTTPS interception.
- Dedicated dnsmasq blocked-query metrics, reliable per-device attribution and richer source/domain event history.
- Optional CrowdSec firewall-bouncer coordination.
- A unified runtime-state recovery coordinator remains outstanding. The new core archive covers `/etc/config/stealth-suite` only; DNS state has a separate archive. Firewall active runtime manifests, tunables runtime snapshots and external package state are deliberately not imported.

## Explicit tracked requirement status

Per-interface TTL / IPv6 Hop Limit rewriting remains in scope and is implemented as an optional typed `ttl_rule` family in the suite-owned `inet stealth_suite` table. It provides five mangle-priority hooks, interface/group scoping and strict positive values (1–255); full host and native `nft -c` tests passed. The optional `mangle_rule` actions for DSCP (0–63) and TCP SYN MSS ceiling (536–65535) are interface-scoped and disabled by default. They passed the full host suite and native parser checks, including IPv6 DSCP and MSS-ceiling behavior, on branch head `2405c0bbe7`. Live router/kernel behavior, mark allocation, queue/classifier integration and QoS/SQM remain unverified or outstanding.

## Tests run in this container

- `tests/test-core-backup-restore.sh` — PASS (POSIX shell and BusyBox ash): archive creation/import, checksums, activation-off import semantics, external-config isolation, pre-restore checkpoint, traversal/symlink rejection and duplicate device-label/MAC rejection.
- `tests/test-device-inventory.sh` — PASS (POSIX shell and BusyBox ash): lease expiry, IPv4/IPv6 neighbor merging, Wi-Fi association, MAC labels, ARP fallback and no-UCI-mutation assertions.
- Updated dnsmasq/Unbound/SmartDNS mocked CNAME status tests — PASS.
- `tests/test-core-cli.sh`, `tests/test-shell-syntax.sh` and `tests/test-lua-syntax.sh` — PASS.
- Shell syntax for the new core backup module, core CLI and focused test — PASS.
- `sh tests/run.sh` — PASS (exit 0): complete combined POSIX host suite, including firewall transaction/watchdog, device inventory, core backup/import, DNS mocks, mwan4 mask/address/reference validation and LuCI integration checks.
- `sh tests/run-busybox.sh` — PASS (exit 0): complete BusyBox ash/awk host suite, including the mwan4 validation/integration wrapper.
- `tests/test-lua-syntax.sh` — PASS (texlua loadfile); ACL JSON parsing and `git diff --check` — PASS.
- Native `nft -c`, POSIX/Lua, Unbound, BusyBox and OpenWrt 25.12.6 MT7620 SDK packaging passed on current branch head `2405c0bbe7`; X-WRT-specific packaging and target-device/kernel behavior remain separate verification gates.

The multi-WAN package/schema tests and dynamic tunables catalogue tests are fixture-based host/BusyBox checks; they do not verify an installed upstream service. All DNS resolver lifecycle tests using mocked processes/UCI/init scripts remain host tests, not real-router acceptance. The new tunables tests use mock sysctl/UCI and do not prove kernel behavior on target firmware.

## Build and deployment boundary

The OpenWrt 25.12.6 ramips/mt7620 APK SDK build passed on current branch head `2405c0bbe7d3216c5cb853a3039438a30989154b` (GitHub Actions run [50977885777](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/50977885777)); the complete host suite passed on the same head in run [50977886006](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/50977886006). All four packages compiled, the SDK job verified four distinct APK files, and the downloaded archive matched GitHub's SHA-256 digest (`stealth-suite-openwrt-25.12.6-ramips-mt7620`, artifact ID `17514026085`; 99,778 bytes; SHA-256 `b5bbef1fe2aa1acc681ec48d773f90a4b45737ad7b70650f7cd2cefe9ab4d9f0`). Package versions: LuCI app `r15`, DNS adblock `r1`, core `r10`, aggregate suite `r9`. This verifies packaging for that OpenWrt SDK target only. X-WRT-specific APK/package ABI validation, exact MIR3 kernel/SDK reconciliation, live resolver/firewall tests, resource measurements and hardware rollback tests remain outstanding. Do not install on the MIR3 or any production router based on host/SDK build tests alone.
