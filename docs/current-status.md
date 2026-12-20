# Current implementation status

**Snapshot:** 2026-12-20 (development work in progress)
**Version line:** 0.3.0 development; not a release
**Remote publication:** not yet published; the current remote default branch is still the one-file placeholder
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
- Enable/disable/pause/resume, refresh scheduling, source-level update history, safe backup/restore and read-only DNS handoff audit.
- Optional Unbound aggregate statistics only when the administrator has already enabled the control interface; no query-name retention, fabricated block counts or per-device attribution.
- Existing host lifecycle tests for dnsmasq/Unbound/SmartDNS are predominantly mocked. The SmartDNS path still requires a live parser/query and DHCP-delivery test.

### Shared suite core and LuCI foundation

- New architecture-independent `stealth-suite-core` package, independent of the DNS engine and external routing/firewall managers.
- Read-only capability inventory for fw4, nftables, iproute2, ubus/UCI, DNS resolvers, PBR, mwan3/mwan4, wireless tools, tc, sysctl and CrowdSec package presence.
- Network interface inventory via `ubus network.interface dump`, with `ip` fallback.
- Read-only firewall diagnostics for fw4/nftables tables and flow-offload configuration.
- Typed nftables policy engine in the separate `inet stealth_suite` table: dual-stack Raw-priority hooks and stateful Filter hooks across all five standard inet hooks (prerouting/input/forward/output/postrouting); family-specific IPv4/IPv6 addresses and reusable sets; Linux device matches and named interface groups; TCP/UDP, ICMPv4 and ICMPv6 selectors with numeric 8-bit type/code matches; TCP/UDP ports/ranges; conntrack-state matching intentionally unavailable in the Raw rule family (including later Raw-priority hooks); accept/drop/reject actions where valid; rate-limited logging; configurable per-hook rule order for Raw, Filter, NAT and masquerade (lower 0–65535 value first, default 1000, stable UCI order for ties). This is rule statement ordering, not nftables base-chain priority. NAT remains IPv4-only: masquerade, static SNAT, DNAT and TCP/UDP redirect.
- Firewall validation before mutation, exact ownership marker, refusal of foreign same-named tables, confirmation deadline, detached token-bound rollback watchdog, previous-table snapshot, exact rollback verification and drift protection. The active policy is persisted as one atomic manifest and reloaded at boot only when the module is enabled.
- Read-only routing diagnostics for IPv4/IPv6 rules and routing tables; distinguishes the community nftables mwan3 fork by its ucode/nftables file fingerprints, reports PBR core and luci-app-pbr separately, reads mwan3/mwan4 UCI section-type inventories, and flags mwan3+mwan4 conflicts. These are source/package fingerprints, not a complete feed-origin or runtime compatibility proof.
- Read-only conntrack diagnostics for current entries, configured maximum, occupancy, hash buckets where exposed, table-interface presence and selected timeout values; never enumerates tuples.
- Presence telemetry inspection from wireless station and ARP/NDP data when available; explicitly not treated as authentication or enforcement.
- Bounded read-only dynamic tunables catalogue across available `/proc/sys` entries, loaded module parameters, selected NIC queue attributes and kernel command-line settings; prefix and result-count limits are enforced, and discovered entries are never made writable by discovery. Six-parameter Linux sysctl allowlist with per-parameter enable/value settings, runtime apply, the owned managed file `/etc/sysctl.d/99-stealth-suite-managed.conf`, persistent original-value state under `/etc/stealth-suite/`, ownership checks, conditional restore and rollback of already-applied runtime changes when a later apply in the same transaction fails.
- New LuCI pages for overview, network inventory, firewall diagnostics and the limited policy editor, routing/multi-WAN diagnostics, system tunables and presence telemetry. DNS pages remain available as a separate product area.
- Core, CLI, read-only safety and tunables-ownership regression tests. The complete host test suite passes in this environment, including named interface-group rendering and failure-path tests.

## Partially implemented / read-only only

- Firewall enforcement: the dual-stack Raw/Filter/address-list and IPv4 NAT profile is host-tested but not yet validated by a native `nft` parser or kernel. The following firewall subareas remain read-only or unimplemented as listed below.
- Network control: interface/route inventory plus read-only conntrack counters/timeouts; static named interface-group selectors are supported by the firewall rule renderer; bridge/VLAN changes, IPv6 NAT, conntrack tuning/control and QoS/SQM enforcement remain outstanding.
- Tunables: six allowlisted global sysctls are editable with ownership-aware apply/restore. The broader catalogue is read-only and reports kernel/module/NIC/boot values; per-interface/driver/module write controls, semantic range discovery and boot-parameter management are not implemented.
- Presence: telemetry inputs only. No anchor groups, any/all expressions, schedules, grace policy or client isolation enforcement yet.
- PBR/mwan: package presence and version, PBR LuCI separation, community nft mwan3 file fingerprints, UCI section-schema inventory and route/rule diagnostics. No write adapter and no verified coexistence matrix yet.
- PCC: design/specification only; no connection classifier, mark allocation or load-balancing runtime exists.
- CrowdSec: package detection only; no bouncer configuration or decision synchronization.

## Not implemented yet

- Reversible WAN input/ICMP policy and preservation/restoration of original WAN zone settings.
- Raw ingress/bridge hooks; custom chains/jump targets; schedules; custom nftables base-chain hook priorities; symbolic ICMP type-name selectors; clone/reorder/full CRUD workflows beyond numeric per-hook ordering.
- IPv6 NAT/NAT66, NAT pools, hairpin/loopback automation, NAT priority management and advanced port-forward lifecycle/inspection. Raw/Filter and address-list selectors now support IPv4 and IPv6.
- Automatic logical-network/client selector discovery and interface hotplug lifecycle. Static named interface groups backed by nftables `ifname` sets are implemented and host-tested; the firewall status output now reports absent members as pending. Logical-interface resolution and automatic hotplug reconciliation remain outstanding.
- Mark/connection classification and collision-safe mark allocation, MSS clamping, DSCP/QoS/SQM, rate policing and traffic counters UI.
- Bridge/VLAN filtering and flow-offload behavior acceptance.
- Conntrack tuning/control. Conntrack diagnostics alone do not change limits/timeouts or expose individual connection records.
- Full bridge/VLAN/port-isolation/STP/IGMP/MLD management and driver-specific NIC controls.
- Per-interface/driver/module writable tunables, semantic type/range discovery and boot-parameter management. The broader dynamic catalogue is read-only; runtime writes remain limited to the existing six-key allowlist.
- Presence/Trusted Device Control enforcement, group expressions, schedules, overrides and history.
- PBR/mwan3/mwan4 write adapters; exact version/branch detection, mark/table ownership integration and integration acceptance tests.
- PCC, weighted multi-WAN, health tracking, failover/failback and router-originated vs forwarded connection policies.
- DNS enforcement for DoT/DoQ/known DoH endpoints and bypass diagnostics; CNAME-aware filtering.
- Browser/client URL and cosmetic filtering (separate optional package); no HTTPS interception.
- Dedicated dnsmasq blocked-query metrics, reliable per-device attribution and richer source/domain event history.
- Optional CrowdSec firewall-bouncer coordination.
- Full backup/restore coverage for the new core, firewall rules, tunables, presence policies, routing adapters and device inventory.

## Explicit tracked exclusion

The original TTL / IPv6 Hop Limit rewriting request remains documented in the requirements handoff but is excluded from implementation. Safe adjacent capabilities—MSS, DSCP, packet/connection classification, QoS, firewall policies and diagnostics—remain in scope.

## Tests run in this container

- `./tests/run.sh` — PASS. Includes POSIX shell syntax, CLI/package-manifest checks, core inventory/conflict/read-only guard tests, firewall validation/ownership/transaction/watchdog tests, tunables ownership/restore/collision tests, DNS normalization, compile generation, source precedence, scheduling, backup/restore, DNS resolver mocks and lifecycle tests.
- `./tests/run-busybox.sh` — PASS. BusyBox ash/awk regression suite, including firewall transaction/watchdog tests and interface-group membership/selector validation.
- Lua syntax check — PASS using the `texlua` `loadfile()` parser fallback (syntax-only; LuCI runtime behavior is not exercised).
- Native `nft -c` parser/kernel check — SKIP because `nft` is not installed in this host environment. The transaction tests use a fake executable and do not prove nftables syntax or kernel hook behavior.
- dnsmasq parser — SKIP because dnsmasq is not installed in this host environment.
- Unbound parser — SKIP because `unbound-checkconf` is not installed in this host environment.

The multi-WAN package/schema tests and dynamic tunables catalogue tests are fixture-based host/BusyBox checks; they do not verify an installed upstream service. All DNS resolver lifecycle tests using mocked processes/UCI/init scripts remain host tests, not real-router acceptance. The new tunables tests use mock sysctl/UCI and do not prove kernel behavior on target firmware.

## Build and deployment boundary

The OpenWrt 25.12.6 ramips/mt7620 SDK workflow includes the core package, but it has not been run in GitHub Actions from this source snapshot. No IPK/APK artifacts have been built or published in this session. X-WRT/APK package ABI validation, exact MIR3 kernel/SDK reconciliation, live resolver/firewall tests, resource measurements and hardware rollback tests remain outstanding. Do not install on the MIR3 or any production router based on host tests alone.
