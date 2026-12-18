# Current implementation status

**Snapshot:** 2026-12-18 (development work in progress)
**Version line:** 0.2.0 development; not a release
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

### Shared suite core and LuCI foundation (new in this increment)

- New architecture-independent `stealth-suite-core` package, independent of the DNS engine and external routing/firewall managers.
- Read-only capability inventory for fw4, nftables, iproute2, ubus/UCI, DNS resolvers, PBR, mwan3/mwan4, wireless tools, tc, sysctl and CrowdSec package presence.
- Network interface inventory via `ubus network.interface dump`, with `ip` fallback.
- Read-only firewall diagnostics for fw4/nftables tables and flow-offload configuration.
- Read-only routing diagnostics for IPv4/IPv6 rules and routing tables; detects the package-level mwan3+mwan4 conflict and reports PBR/multi-WAN integration candidates.
- Read-only conntrack diagnostics for current entries, configured maximum, occupancy, hash buckets where exposed, table-interface presence and selected timeout values; never enumerates tuples.
- Presence telemetry inspection from wireless station and ARP/NDP data when available; explicitly not treated as authentication or enforcement.
- Validated six-parameter Linux sysctl allowlist with per-parameter enable/value settings, runtime apply, the owned managed file `/etc/sysctl.d/99-stealth-suite-managed.conf`, persistent original-value state under `/etc/stealth-suite/`, ownership checks, conditional restore and rollback of already-applied runtime changes when a later apply in the same transaction fails.
- New LuCI pages for overview, network inventory, firewall diagnostics, routing/multi-WAN diagnostics, system tunables and presence telemetry. DNS pages remain available as a separate product area.
- Core, CLI, read-only safety and tunables-ownership regression tests. The complete host test suite passes in this environment.

## Partially implemented / read-only only

- Firewall4/nftables: capability and existing table inspection only. No Stealth Suite firewall rules are applied yet.
- Network control: interface/route inventory plus read-only conntrack counters/timeouts; no interface-group policy enforcement, bridge/VLAN changes, NAT, conntrack tuning/control or QoS/SQM control yet.
- Tunables: six allowlisted global sysctls are editable with ownership-aware apply/restore. A complete dynamic catalogue, per-interface and driver/module tunables, type/range discovery and boot-only parameter management are not implemented.
- Presence: telemetry inputs only. No anchor groups, any/all expressions, schedules, grace policy or client isolation enforcement yet.
- PBR/mwan: package presence, installed version where package manager reports it, route/rule inventory and basic conflict warnings only. No write adapter and no verified coexistence matrix yet.
- PCC: design/specification only; no connection classifier, mark allocation or load-balancing runtime exists.
- CrowdSec: package detection only; no bouncer configuration or decision synchronization.

## Not implemented yet

- Reversible WAN input/ICMP policy and user-defined nftables Filter/Raw rules with transactional apply/confirm/rollback.
- Reusable address sets, NAT, conntrack tuning/control, per-interface/network/client policy selectors, mark registry and traffic classification. Conntrack diagnostics alone do not change limits/timeouts or expose individual connection records.
- MSS/DSCP/QoS/queue/SQM controls and hardware-offload compatibility testing.
- Full bridge/VLAN/port-isolation/STP/IGMP/MLD management and driver-specific NIC controls.
- Dynamic sysctl discovery/catalogue and tunable manager beyond the six allowlisted global settings.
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

- `./tests/run.sh` — PASS. Includes POSIX shell syntax, CLI/package-manifest checks, new core inventory/conflict/read-only guard tests, new tunables ownership/restore/collision tests, DNS normalization, compile generation, source precedence, scheduling, backup/restore, DNS resolver mocks and lifecycle tests.
- `./tests/run-busybox.sh` — PASS. BusyBox ash/awk engine regression suite.
- Lua syntax check — SKIP because no Lua compiler/parser is installed in this host environment.
- dnsmasq parser — SKIP because dnsmasq is not installed in this host environment.
- Unbound parser — SKIP because `unbound-checkconf` is not installed in this host environment.

All DNS resolver lifecycle tests using mocked processes/UCI/init scripts remain host tests, not real-router acceptance. The new tunables tests use mock sysctl/UCI and do not prove kernel behavior on target firmware.

## Build and deployment boundary

The OpenWrt 25.12.6 ramips/mt7620 SDK workflow now includes the new core package, but it has not been run in GitHub Actions from this source snapshot. No IPK/APK artifacts have been built or published in this session. X-WRT package ABI validation, exact MIR3 kernel/SDK reconciliation, live resolver/firewall tests, resource measurements and hardware rollback tests remain outstanding. Do not install on the MIR3 or any production router based on host tests alone.
