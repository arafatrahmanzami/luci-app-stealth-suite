# Current implementation status

**Snapshot:** 2026-12-24 (recovery branch `recovered/stealth-suite-20261221`; latest CI-verified source commit `0e780d061438893d5fb67b73eaac6257f07ff0b1`)
**CI-verified package set:** DNS `0.1.0-r4`; core `0.3.0-r36`; LuCI `0.1.0-r38`; meta `0.3.0-r12`, built from `0e780d0`. Host run [51610850672](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51610850672) passed native nftables checks, POSIX/Lua/feed tests, real dnsmasq and Unbound parsers, Unbound RPZ CNAME-query checks, BusyBox ash/awk, firewall/TTL/ISP-Split regressions, recovery tests and offline Git-bundle verification. SDK run [51610850738](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51610850738) built and checksum-verified all four packages for OpenWrt 24.10.8 MT7620 IPK and OpenWrt 25.12.7 MT7620 APK. Source bundle artifact `17778716798` (ZIP SHA-256 `bcda57c7e8914639c9afa7eef0d41c208039afeb7cab8899adc3d15e742117fb`); OpenWrt 25.12.7 APK artifact `17777804223` (ZIP SHA-256 `91394bdbcdc34b3fb8b1555eb8653259449348961756d7b2f35ea3c12f6b7d4d`); OpenWrt 24.10.8 IPK artifact `17779331377` (ZIP SHA-256 `4dc628a16a28b9c73429b248588bd2d658df4e928a8a44ab3af761ba2176565b`). All IPK control records report `Architecture: all`. **Version line:** 0.3.0 release-candidate preparation; no tag or GitHub Release exists yet.
**Remote publication:** source and development follow-ups are published on `recovered/stealth-suite-20261221`; the original placeholder/default branches remain untouched. This branch is not a release.
**Deployment:** no router has been modified or installed from this source tree. The ISP-Split/mwan3-nft compatibility and CPUFreq read-only catalogue increment is host-tested and both SDK package builds are verified; live MIR3/ISP-Split runtime acceptance remains open.

This status distinguishes host-tested code from runtime integrations and roadmap items. A package compile, UCI field, LuCI label or diagnostic output is not evidence of enforcement.

## ISP-Split and modemfeed compatibility audit (adapter code introduced on 1a917c0; package-name regression verified on 0e780d0)

The read-only ISP-Split adapter checks the `render_config_ipsets` nftables shell-renderer marker, parses the installed mwan3 manager version and requires **3.6.0 or newer** before reporting a version pass. APK-style (`mwan3-nft-3.6.12-r1`) and opkg-style (`3.6.12-1`) strings are covered, as are the inclusive 3.6.0 threshold, older-version failure and unparseable-version UNKNOWN cases. It reports runtime `inet mwan3` presence, ISP-Split-tagged rule sections and PBR/mwan3 mask overlap. ISP-Split-owned sections remain excluded from the Suite's generic mwan3 editor. The adapter does not install, configure, reload or modify ISP-Split, mwan3-nft, its UCI, nftables table, marks, routes or sets.

The modemfeed audit confirms that `luci-app-ttl` is an fw3-era firewall-menu extension, not a separate `luci-app-firewall` implementation. Its supplied nft helper deletes shared `ip`/`ip6` mangle and NAT tables, so it is intentionally not imported; Stealth Suite retains its isolated `inet stealth_suite` TTL/Hop Limit path. Other reviewed components (`modeminfo`, `mmconfig`, `atinout`, `ndpi-netfilter` and `mwan3-ledhelper`) are optional hardware- or legacy-backend-specific references and are not new Suite dependencies. See [mwan3/ISP-Split integration](mwan3-integration.md) and [modemfeed source audit](modemfeed-source-audit.md).

**Acceptance boundary:** host tests and both MT7620 SDK builds are green. This is not live-router certification. The linked ISP-Split fork documents ARM/MIPS support as theoretical; real ISP-Split routing, multi-WAN failover, target nftables behavior, and resource use still require the exact firmware/device acceptance tests.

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

- Opt-in WAN-local-input guard policies in the suite-owned `inet stealth_suite` input hook. Policies require an enabled, non-empty Linux-device interface group; overlapping active policy groups are rejected. They preserve established/related replies, essential IPv4 ICMP errors, essential IPv6 ICMP errors, Neighbor Discovery and MLD control, optionally allow DHCPv4/DHCPv6 client replies and inbound echo requests, then apply a terminal drop/reject with optional rate-limited logging. Explicit `filter_rule` input accepts are rendered before the final WAN guard to exempt traffic from this suite guard only; later fw4 base-chain policy still applies and may require its own matching allowance. Logical interface-group members may be configured as netifd logical networks and are resolved to current `l3_device` values; an opt-in netifd hotplug hook refreshes eligible groups after `ifup`, `ifdown` or `ifupdate`. This guard does not mutate `/etc/config/firewall` WAN zones; apply remains protected by the existing timed-confirmation and rollback transaction.

- New architecture-independent `stealth-suite-core` package, independent of the DNS engine and external routing/firewall managers.
- Read-only capability inventory for fw4, nftables, iproute2, ubus/UCI, DNS resolvers, PBR, mwan3/mwan4, wireless tools, tc, sysctl and CrowdSec package presence. Multi-WAN diagnostics include IPv4/IPv6 fwmark selectors and a bounded sample (first 20 lines, 512 characters each) of nftables and legacy iptables mark expressions; ownership is not inferred and no free bits are allocated.
- On-demand, read-only network discovery across sysfs/iproute2 netdevs, netifd logical interfaces, UCI bridge/device/VLAN/switch topology, DSA physical-port metadata, bridge VLAN membership, wireless modes, batman-adv interfaces, USB/modem drivers and active IPv4/IPv6 default routes. The scan is bounded to 128 netdevs and never applies configuration.
- Read-only firewall diagnostics for fw4/nftables tables and flow-offload configuration.
- Typed nftables policy engine in the separate `inet stealth_suite` table: dual-stack Raw-priority hooks, optional TTL/IPv6 Hop Limit, DSCP and TCP MSS mangle hooks, and stateful Filter hooks across all five standard inet hooks (prerouting/input/forward/output/postrouting); family-specific IPv4/IPv6 addresses and reusable sets; Linux device matches and named interface groups; TCP/UDP, ICMPv4 and ICMPv6 selectors with numeric 8-bit type/code matches; TCP/UDP ports/ranges; conntrack-state matching intentionally unavailable in the Raw rule family; accept/drop/reject actions where valid; rate-limited logging; configurable per-hook ordering for Raw, mangle, Filter, NAT and masquerade. TTL/Hop Limit rules use positive values 1–255; DSCP uses 0–63; the TCP MSS ceiling is 536–65535 and only lowers larger MSS values on TCP SYN packets. Every enabled rewrite rule requires a direct device or named interface group. TTL/Hop Limit, DSCP and TCP MSS ceiling rules passed the full host/native-parser suite on CI-tested revision `2405c0bbe7`. This is rule statement ordering, not nftables base-chain hook priority. Family-aware IPv4/IPv6 masquerade, DNAT and static SNAT are implemented in the `inet` NAT chains; IPv6 NAT remains optional and requires matching kernel support. Forward Filter rules can also match explicit MAC addresses or enabled static MAC device groups, but router input/output MAC selectors are rejected.
- Firewall validation before mutation, exact ownership marker, refusal of foreign same-named tables, confirmation deadline, detached token-bound rollback watchdog, previous-table snapshot, exact rollback verification and drift protection. The active policy is persisted as one atomic manifest and reloaded at boot only when the module is enabled.
- Routing diagnostics inspect IPv4/IPv6 rules/tables and configured marks without assigning free bits. The read-only runtime inventory now parses live IPv4/IPv6 ip-rule priorities, fwmark values and effective masks, non-main route-table references, configured `rt_tables` mappings, explicit masks in nftables/iptables expressions where syntactically isolated, and live `tc` qdisc kinds/handles by interface. It states its parser boundary and does not reserve resources or infer unclaimed bits. Conditional native UCI editors cover PBR, mwan3 and mwan4; they validate references, policies, routes, health settings and configured mask overlap but write only their respective external UCI files. External services still own mark allocation, probes, firewall rules, route tables and service lifecycle. This is live-state observation, not runtime collision prevention or forwarding acceptance.
- Conntrack diagnostics report table occupancy and selected timeouts without enumerating tuples. A separate opt-in, ownership-aware conntrack sysctl extension adds a bounded connection-table maximum and TCP/UDP timeout controls; these are global kernel tunables, not per-flow conntrack management.
- Device inventory joins non-expired DHCPv4 leases, IPv4/IPv6 neighbors, Wi-Fi associations and administrator MAC labels. Older BusyBox `ip` applets use `/proc/net/arp` as an IPv4 fallback. The joined inventory is observational; separately, the firewall can match configured MAC groups on forwarded traffic only. MAC matching is not authentication and does not cover same-bridge switching.
- Presence includes CI-verified on-demand advisory anchor evaluation over the joined DHCP/neighbor/Wi-Fi inventory: `any`/`all` members, Wi-Fi-only or any-observation confidence, a 0–86400 second grace interval, local-time windows and explicit manual overrides. Evaluation is capped at 32 groups and 64 member entries per group; the latest 128 state transitions are kept under `/tmp`. No polling daemon, authentication claim or firewall enforcement is added.
- Bounded read-only dynamic tunables catalogue across available `/proc/sys` entries, loaded module parameters, selected NIC queue attributes and kernel command-line settings; prefix and result-count limits are enforced, and discovered entries are never made writable by discovery. Ten-parameter Linux sysctl allowlist with per-parameter enable/value settings, runtime apply, the owned managed file `/etc/sysctl.d/99-stealth-suite-managed.conf`, persistent original-value state under `/etc/stealth-suite/`, ownership checks, conditional restore and rollback of already-applied runtime changes when a later apply in the same transaction fails.
- LuCI pages cover overview, device inventory, firewall and diagnostics, routing/multi-WAN editors, SQM configuration, system tunables, presence telemetry and advisory anchor evaluation, and separate core backup/restore. The SQM editor writes only `/etc/config/sqm`; upstream sqm-scripts owns qdisc creation and service lifecycle.
- CI-verified optional fw4 WAN-zone input-policy management edits only one selected existing `config zone` `input` option in `/etc/config/firewall`; it is disabled by default, accepts only `DROP` or `REJECT`, validates with `fw4 check`, reloads with `fw4 reload`, uses a token-bound timed rollback and boot recovery, refuses staged unrelated firewall UCI edits, and protects later administrator changes. It is a narrow default-policy control, not general firewall-zone CRUD or live-router acceptance.
- Coordinated DNS/core configuration backup and restore is implemented and host/BusyBox tested. It validates both nested archives before mutation, creates a durable pre-restore checkpoint and phase journal, restores DNS then core, rolls DNS back after a core-stage failure, and preserves a journal for explicit recovery when automatic rollback cannot finish. Core definitions imported by core restore are disabled in safe mode; DNS enabled/paused/resolver controls and active resolver fragments remain on the current device.
- Host run `51402007752` passed native nftables syntax/capability, POSIX/Lua/feed tests (including presence validation/evaluation and fw4 transaction regressions), real Unbound parser/RPZ CNAME, BusyBox ash/awk compatibility, coordinated recovery success/failure/manual-rollback regressions, and offline Git-bundle verification on `1776fc1`. SDK run `51402007755` built and checksum-verified all four packages for OpenWrt 24.10.8 MT7620 IPK and 25.12.7 MT7620 APK; every IPK declares `Architecture: all`. The workflow artifacts are `17692886945` (source bundle), `17691013365` (24.10.8 IPK) and `17691971847` (25.12.7 APK).

## Partially implemented / read-only only

- Firewall enforcement: dual-stack Raw/Filter/address lists, family-aware IPv4/IPv6 NAT, static MAC-group selectors on forward rules, TTL/Hop Limit, DSCP and TCP MSS ceiling policies, opt-in WAN-local-input guards, and the separate guarded fw4 zone default-input transaction passed the current host suite. No live router/kernel packet behavior has been accepted.
- Network control: the firewall includes IPv6 NAT; the ownership-managed tunables include optional conntrack maximum/TCP/UDP timeout values; a guarded SQM UCI editor is present. Full bridge/VLAN/port isolation, flow-offload acceptance, general queue/classifier management and live SQM/qdisc behavior remain outstanding.
- Tunables: ten explicit sysctl keys are writable through the ownership-aware apply/restore transaction, including four opt-in conntrack values with conservative bounds. The on-demand catalogue also reports CPUFreq scaling policy/governor files and ondemand/conservative parameters where exposed; these remain read-only. Wider sysctl/module/NIC/boot catalogue stays read-only; per-interface/driver/module changes and boot-parameter management remain excluded.
- Presence: joined inventory and radio/neighbor telemetry feed a CI-verified on-demand advisory anchor evaluator with any/all expressions, Wi-Fi/observed confidence, grace, local schedules, manual overrides and a bounded volatile event history. It is limited to 32 groups and 64 members/group, does not authenticate devices or enforce network policy, and resets its state/history on reboot. Same-bridge/VLAN isolation remains unimplemented.
- PBR/mwan: conditional UCI editors cover PBR, mwan3 and mwan4. Each editor is limited to that manager's UCI file, validates cross-section references and configured mask overlap, and does not directly start/stop/reload the external service. The added ISP-Split adapter detects the nftables `render_config_ipsets` renderer marker, requires the installed mwan3 manager to be at least 3.6.0 (unknown/unparseable versions are not certified), checks `inet mwan3`, reports the ISP-Split tagged rule count and mask overlap, and hides `isp_split=1` sections from the Suite's generic mwan3 editor. It performs no writes to ISP-Split or `inet mwan3`. mwan3 and mwan4 simultaneous installation remains an ownership conflict; real forwarding/failover still require target acceptance.
- External resource ledger: the Routing & Multi-WAN page declares PBR/mwan3/mwan4/SQM/firewall/netifd/custom ownership of mark masks, route tables, rule priorities, interfaces and qdiscs. Declared mark masks are compared against detected manager masks, including same-backend-class cases. The read-only ledger report also checks each declared route-table ID and rule priority against IPv4/IPv6 `ip route`/`ip rule`, interfaces against `/sys/class/net`, and qdisc kinds against `tc -s qdisc show`. These are point-in-time observations, not proof of owner identity, exclusivity, kernel reservation or resource availability.
- PCC: no standalone Stealth Suite-owned connection-classifier/mark-allocation dataplane exists. The native mwan4 editor can configure weighted routes, strategies, health checks, failover behavior and sticky source-affinity rules; the installed mwan4 service owns their runtime packet/conntrack marks, routes and failover. The diagnostics remain read-only and cannot prove unclaimed mark bits because manual firewall rules or other packages can own bits outside their UCI defaults.
- CrowdSec: package detection only; no bouncer configuration or decision synchronization.

## Coordinated DNS/core configuration recovery (CI verified on 9c519d4)

The `stealth-suite recovery` command supports `create`, `validate`, `restore`, `status` and `rollback`. A coordinated bundle contains the separately validated core UCI archive and DNS UCI/local-rule/feed-cache archive, a manifest, explicit runtime-exclusion policy and SHA-256 checksums. `validate` is a no-live-write operation. `restore` validates both components before writing, refuses pending UCI edits and active firewall/tunables/DNS-refresh transactions, creates a durable pre-restore checkpoint, and records phases in a private journal. It restores DNS then core; an unsuccessful second stage triggers a DNS checkpoint rollback. If that rollback cannot complete, `status` reports the journal and `rollback` retries restoration from the checkpoint. Imported core activation flags are disabled and safe mode is enabled by the existing core component restore path.

**Deliberate boundary:** the bundle does not import the firewall-owned `inet stealth_suite` live table/manifest, kernel tunables runtime or original-value state, active resolver fragments, cron contents, external PBR/mwan/SQM configuration or service state. The current device's live runtime is preserved. This is a coordinated configuration recovery mechanism, not a full router image/runtime clone and not an automatic boot-time crash-reconciliation daemon.

Host run `51383939170` passed native nftables, POSIX/Lua/feed, real Unbound parser, BusyBox and offline bundle gates. The POSIX suite includes successful restore, simulated core-stage failure, failed automatic DNS rollback, journal inspection and manual rollback. SDK run `51383939152` built the DNS `r4` and core `r29` packages for both supported CI SDK matrices.

## Not implemented yet

- General fw4 WAN-zone CRUD, automatic zone creation/network assignment, forwarding/NAT management and fw4-zone lifecycle orchestration remain unimplemented. The guarded editor changes only an existing selected zone’s default `input` policy to `DROP` or `REJECT`, with transaction rollback and drift protection. The separate suite-owned logical-interface hotplug refresh is documented below; it does not manage fw4 zones. Live WAN policy acceptance is still required.
- Raw ingress/bridge hooks; custom chains/jump targets; schedules; custom nftables base-chain hook priorities; symbolic ICMP type-name selectors; clone/reorder/full CRUD workflows beyond numeric per-hook ordering.
- NAT pools, hairpin/loopback automation, advanced port-forward lifecycle/inspection and WAN-zone policy management. Basic family-aware IPv4/IPv6 NAT is implemented but depends on kernel NAT support and remains live-router unverified.
- Automatic read-only discovery of logical network/device/VLAN/bridge/DSA/wireless/mesh/USB-modem topology and WAN candidate hints is implemented. Administrators still define the logical networks included in each firewall interface group; the renderer resolves those names to current `l3_device` values. An opt-in netifd hotplug hook now refreshes matching enabled groups after `ifup`, `ifdown` or `ifupdate`. Universal automatic policy creation, automatic discovery of every selector and non-group network policy mapping remain outside scope. Static named interface groups backed by nftables `ifname` sets remain the firewall engine’s policy selectors.
- A Stealth Suite-owned packet/connection mark allocator, automatic exclusive ownership registry and standalone PCC/weighted-balancing runtime remain outstanding. The new manual ledger is a declaration/overlap aid only; it does not reserve marks, parse every handwritten firewall rule or prove runtime exclusivity. Native mwan4 configuration exposes weighted routes, source-affinity/sticky rules, health tracking and failover strategies, but upstream services own runtime behavior. Integrated queue/classifier policy, rate policing and traffic counters are also outstanding. DSCP and MSS policies are packet markings/ceilings, not a bandwidth scheduler; the SQM editor writes configuration only and upstream sqm-scripts owns qdisc runtime.
- Bridge/VLAN filtering and flow-offload behavior acceptance.
- Full conntrack tuple/flow inspection and per-connection control. The only writable conntrack settings are the four bounded global sysctls in the explicit tunables allowlist.
- Full bridge/VLAN/port-isolation/STP/IGMP/MLD management and driver-specific NIC controls.
- Per-interface/driver/module writable tunables, semantic discovery and boot-parameter management. The broader dynamic catalogue, including CPUFreq, is read-only; runtime writes remain restricted to ten explicit allowlisted sysctls.
- Presence-driven allow/deny enforcement, stable device identity/authentication, same-bridge/VLAN isolation and scheduled network-policy actions. The new presence anchors are advisory observations only; static MAC groups may filter routed forwarded clients but are not an identity/authentication system.
- Automatic PBR/mwan strategy discovery, collision-safe mark allocation and exact-version coexistence acceptance remain outstanding. Native PBR, mwan3 and mwan4 UCI editors exist; ISP-Split-tagged rules are protected by the compatibility editor filter, but external service lifecycle, runtime behavior and forwarding are not managed by Stealth Suite.
- A standalone Stealth Suite PCC/weighted-balancing runtime and router-originated vs forwarded connection policies. Native mwan4 UCI editing already exposes route weights, sticky source-affinity rules, health checks and failover strategies; actual routing/mark/failover execution and exact-version coexistence remain owned by and dependent on the external service.
- An optional, disabled-by-default standard encrypted-DNS port guard now covers TCP/853 and/or UDP/853 for forwarded clients entering one selected interface group, within `inet stealth_suite` and the normal timed rollback transaction. This is port matching only; HTTPS-based DoH, alternate ports, VPN tunnels, bridged traffic and router-originated DNS remain outside its scope. General bypass diagnostics remain outstanding. dnsmasq/SmartDNS CNAME-target inspection remains unavailable; Unbound RPZ CNAME-target blocking is implemented and live host-tested.
- Browser/client URL and cosmetic filtering (separate optional package); no HTTPS interception.
- Dedicated dnsmasq blocked-query metrics, reliable per-device attribution and richer source/domain event history.
- Optional CrowdSec firewall-bouncer coordination.
- Active-runtime recovery remains intentionally out of scope: the coordinated recovery bundle restores DNS/core configuration only. It preserves the current live firewall table, tunables runtime/original-value state, active resolver fragments and external package/service configuration; it does not import or replay those resources from another device. Automatic boot-time reconciliation after power loss, active firewall manifest restore, sysctl runtime replay and external-service recovery remain outstanding.

## Explicit tracked requirement status

Per-interface TTL / IPv6 Hop Limit rewriting remains in scope and is implemented as an optional typed `ttl_rule` family in the suite-owned `inet stealth_suite` table. It provides five mangle-priority hooks, interface/group scoping and strict positive values (1–255); full host and native `nft -c` tests passed. The optional `mangle_rule` actions for DSCP (0–63) and TCP SYN MSS ceiling (536–65535) are interface-scoped and disabled by default. The family-aware NAT, forward-only MAC selectors and the WAN-local-input guard are included in the `9e079a1` native nftables CI pass. Live router/kernel behavior for the guarded fw4 WAN-zone editor, Stealth Suite-owned mark allocation and runtime queue behavior remain unverified or outstanding.

## Tests run in this container

- `tests/test-core-backup-restore.sh` — PASS (POSIX shell and BusyBox ash): archive creation/import, checksums, activation-off import semantics, external-config isolation, pre-restore checkpoint, traversal/symlink rejection and duplicate device-label/MAC rejection.
- `tests/test-coordinated-recovery.sh` — PASS (POSIX shell and BusyBox ash): no-write bundle validation, successful DNS/core restore, injected core-stage failure, failed automatic DNS rollback, durable journal inspection and manual checkpoint rollback; token uniqueness and validation-workspace cleanup are asserted.
- `tests/test-device-inventory.sh` — PASS (POSIX shell and BusyBox ash): lease expiry, IPv4/IPv6 neighbor merging, Wi-Fi association, MAC labels, ARP fallback and no-UCI-mutation assertions.
- Updated dnsmasq/Unbound/SmartDNS mocked CNAME status tests and the live Unbound RPZ blocked-chain/PASSTHRU allow integration — PASS.
- `tests/test-core-cli.sh`, `tests/test-shell-syntax.sh`, `tests/test-lua-syntax.sh` and `tests/test-wan-input-policy.sh` — PASS in the latest host run.
- Shell syntax for the new core backup module, core CLI and focused test — PASS.
- `sh tests/run.sh` — PASS on `9e079a1` in host run `51336954090`: complete POSIX/Lua suite, including firewall transaction/watchdog, IPv6 NAT, MAC selector tests, conntrack tunables, mwan3/mwan4/PBR/SQM validators, DNS mocks and Unbound RPZ lifecycle tests.
- `sh tests/run-busybox.sh` — PASS on `9e079a1` in host run `51336954090`: complete BusyBox ash/awk suite.
- `tests/test-lua-syntax.sh` — PASS (texlua loadfile); ACL JSON parsing and `git diff --check` — PASS.
- The host workflow reported its native nftables syntax/capability check as PASS; POSIX/Lua, PBR/mwan3/mwan4 UI and validator checks, read-only DNS handoff audit, real `unbound-checkconf`/RPZ CNAME tests, BusyBox ash/awk, and the source-bundle gate also passed on `9e079a1`. The two SDK builds and artifact checksum checks passed. This does not certify X-WRT or target-device/kernel behavior.

The multi-WAN package/schema tests and dynamic tunables catalogue tests are fixture-based host/BusyBox checks; they do not verify an installed upstream service. All DNS resolver lifecycle tests using mocked processes/UCI/init scripts remain host tests, not real-router acceptance. The new tunables tests use mock sysctl/UCI and do not prove kernel behavior on target firmware.

- Source artifact `17684283755` (ZIP SHA-256 `70400652c694c8cab8f185f6c34af265c89f2975e2e17c7464d85c1c038ff5bc`; inner bundle SHA-256 `c65500fc0f2fd32bc0b1a23773e40d4e7ab30c643d04dc334b7934d6a4b17556`); `git bundle verify` and a fresh clone pass, resolving to `9c519d46b098903f1ff2d8662688d2b88e495870` on `feature/coordinated-recovery-20261223`.
- Current SDK package artifacts: OpenWrt 24.10.8 MT7620 IPK `17682554946` (ZIP SHA-256 `b92a632c65169ef6dae53786b9be8cb130e3063efc3183525be64701597f70c9`) and OpenWrt 25.12.7 MT7620 APK `17685520682` (ZIP SHA-256 `c00acbfd35b233d96be896c360365a3d27f4c53b4188f8b979ca2e97f821d2af`). Both contain DNS `r4`, core `r29`, LuCI `r33`, and meta `r12`; every IPK control record reports `Architecture: all`.

## Build and deployment boundary

- Recovery branch checkpoint: `4e4414eed6ce8c9cf25075064d17b86300aeaa75` (`4e4414e`). The coordinated recovery feature `9c519d46b098903f1ff2d8662688d2b88e495870` is published on `feature/coordinated-recovery-20261223` and has passing host and dual-SDK CI; promotion to the recovery branch remains pending.


Latest fully verified source/package commit: `9c519d46b098903f1ff2d8662688d2b88e495870` (`9c519d4`) on `feature/coordinated-recovery-20261223`; draft PR #1 targets the recovery branch.
- Host run [51336954090](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51336954090) passed the POSIX/Lua and BusyBox host suites, native nftables syntax/capability check, PBR/mwan3/mwan4 validator and LuCI integration checks, read-only DNS handoff tests, real Unbound parser and RPZ CNAME block/allow integration, offline bundle verification and source artifact upload.
- SDK run [51336953991](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51336953991) passed both four-package SDK builds and artifact checks: OpenWrt 24.10.8 MT7620 IPK artifact `17664798085` (ZIP SHA-256 `9ae99a2d8dead61a142b114aedfe9f2c61d184e6444a4de69cedf76ea0226c34`) and OpenWrt 25.12.7 MT7620 APK artifact `17665655157` (ZIP SHA-256 `eeabce4dbd458c2387f31d5f7e1a6e7ca7095c1cded550c26737c8f1dac21b08`).
- Matching source bundle artifact `17657099990` (ZIP SHA-256 `ad883625283e01dbee43274cdb3db76fa299bbb91be1449cf1b1ca14a68c4a5e`); its `SOURCE.txt`, `git bundle verify`, and a fresh clone resolve to `9e079a176721a48f85262a50203315874f77b7ad` on `recovered/stealth-suite-20261221`, with a clean worktree.
- Verified package set: DNS `r3`, core `r26`, LuCI `r32`, meta `r11`. All four IPK control records declare `Architecture: all`. No tag or GitHub Release has been published.

X-WRT-specific package ABI, exact MIR3 kernel/SDK reconciliation, live router packet behavior, resource measurements and hardware rollback tests remain outstanding. Do not install on the MIR3 or any production router based on host/SDK build tests alone.


## On-demand discovery increment (CI verified on 9e079a1)

The latest source adds sysfs/iproute2, netifd/UCI, DSA/switch-port, legacy swconfig state, bridge/VLAN, wireless/mesh, batman-adv, USB modem and IPv4/IPv6 default-route discovery, with candidate WAN hints. It is read-only, capped at 128 netdevs and has no background polling. Current source releases are core r22 and LuCI r26; host/BusyBox and SDK verification is tracked per exact commit.


## WAN setup workflow increment (CI verified on 9e079a1)

The dedicated Network & Interface Inventory and Routing & Multi-WAN pages provide read-only WAN discovery; the native mwan4 editor remains shell-free and consumes its own live UCI logical-interface inventory. It requires mwan4 interface section IDs to match an existing logical network interface, exposes the current `flush_conntrack` ifup/ifdown list values, and offers saved mwan4 interface sections in route selectors. This improves configuration and validation only: weighted routing/PCC, health checks, sticky affinity and failover runtime remain owned by the installed mwan4 package. LuCI source release r26 passed host/BusyBox and both OpenWrt SDK checks on 9e079a1.


## Switch/VLAN discovery increment (CI verified on 9e079a1)

Legacy `swconfig` switches are now enumerated individually and queried with read-only `swconfig dev <switch> show`, in addition to the configured `switch`/`switch_vlan` UCI sections. This complements DSA sysfs metadata and `bridge vlan show`. Core source release r21 passed host/BusyBox and both OpenWrt SDK checks on 9e079a1.


## Logical firewall interface-group update and hotplug refresh (CI verified on `a9a7e8c`)

Firewall interface groups accept static Linux-device members and administrator-declared logical netifd network names. During render, the core resolves each logical network's current `l3_device` through ubus/jsonfilter, merges it with static devices, deduplicates members and omits down/unresolved links. WAN-input overlap validation uses that same resolved membership.

The new `/etc/hotplug.d/iface/95-stealth-suite-firewall` hook handles netifd `ifup`, `ifdown` and `ifupdate` events. It is controlled by `firewall.auto_reconcile`, default `0`. When enabled, only an event for a logical network referenced by an enabled interface group can trigger refresh. The hook changes only the confirmed `inet stealth_suite` table; it does not reload fw4, edit `inet fw4`, alter netifd, or manage PBR/mwan3/mwan4 services. There is no polling daemon.

Safety gates are fail-closed: staged UCI edits, committed policy changes that differ from the last confirmed UCI checksum, an outstanding transaction, a missing/foreign/drifted suite table, unreadable UCI export, or a candidate that changes during validation prevent refresh. The UCI checksum is captured at apply and checked again at confirmation; only the `auto_reconcile` option is excluded so enabling the feature does not change the policy baseline. Existing confirmed manifests without this checksum require one normal manual Apply and Confirm before enabling the hotplug option. A changed policy still uses the normal timed confirmation and rollback path.

Host run [51518688849](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51518688849) and SDK run [51518688839](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51518688839) passed on `a9a7e8c`. Verified outputs: source bundle `17740828793`, OpenWrt 24.10.8 MT7620 IPK `17739843796`, and OpenWrt 25.12.7 MT7620 APK `17740807967`. Package versions are core `0.3.0-r33` and LuCI `0.1.0-r37`.


## Expanded netdev-kind detection (CI verified on 9e079a1)

The read-only inventory now distinguishes bridge-enrolled physical ports from DSA switch ports and identifies common overlay/tunnel and virtual networking devices including VXLAN, Geneve, GRE/GRETAP, IPIP, SIT, ERSPAN, VRF, MACsec and IFB. Fixture coverage exercises bridge-port versus DSA-port precedence. Core source release r23 passed host/BusyBox and both OpenWrt SDK checks on 9e079a1.


## Multi-WAN manager mutual-exclusion guard (CI verified on 9e079a1)

The mwan4 editor now refuses writes when `/etc/config/mwan3` is also present, matching the existing reciprocal guard in the mwan3 editor. This prevents Stealth Suite from exposing two competing WAN-manager editors simultaneously; it does not remove, migrate, stop or rewrite either manager. LuCI source release r27 passed host/BusyBox and both OpenWrt SDK checks on 9e079a1.


## Guarded fw4 WAN-zone input policy (CI verified on `1776fc1`)

The separate Firewall & NAT editor can change the default `input` option of one existing fw4 zone to `DROP` or `REJECT`. It is disabled by default and deliberately does not create zones, alter network membership, forwarding, NAT, explicit allow rules or global firewall defaults. The transaction uses exact unique-zone resolution, refuses staged unrelated `uci changes firewall`, runs `fw4 check` before and after the UCI update, reloads fw4, records the previous value (including unset), starts a token-bound timed rollback, retries pending rollback at boot and retains a confirmed ownership record for explicit restore. Rollback/restore refuses to overwrite an administrator's third-value change.

Host tests cover scoped edits, missing/duplicate zones, DROP/REJECT validation, restore of unset values, timed rollback, confirmation, drift refusal and staged-UCI refusal. The full host and both MT7620 SDK workflows passed on `1776fc1`; actual fw4 packet behavior and remote-management recovery still require testing on the target firmware with a separate LAN/console path.
## Presence labels and advisory anchor evaluation (CI verified on `1776fc1`)

The Presence & Trusted Devices page retains bounded local `device_label` metadata and adds optional `presence_anchor` groups. Anchors evaluate `any`/`all` saved MAC members using either Wi-Fi association or any current inventory observation, with a 0–86400 second grace interval, local-time windows (equal start/end means all day), explicit force-present/force-absent overrides and a latest-128 transition history. Evaluation runs only when the page/CLI requests it; state/history live under `/tmp` and reset on reboot. DHCP/neighbor observations can be stale, Wi-Fi association is not authentication, and the feature does not enforce access policy. Static MAC groups remain separately configured forward-filter selectors. Core r31 and LuCI r35 passed host/BusyBox and both OpenWrt SDK build matrices on `1776fc1`. See `docs/presence-policy.md` for precedence and state semantics.


## USB modem/control-node discovery (CI verified on 9e079a1)

On-demand Network & Interface Inventory now includes a bounded USB sysfs scan for vendor/product IDs, sanitized manufacturer/product names, USB interface driver hints and `/sys/class/usbmisc/cdc-wdm*` plus `ttyUSB`/`ttyACM` nodes. It does not read serial numbers, IMEI, SIM data or credentials. Core source release r24 passed host/BusyBox and both OpenWrt SDK checks on 9e079a1.


## Native mwan4 load-balancing and failover guidance (CI verified on 9e079a1)

The mwan4 editor now explains same-metric weighted pools, higher-metric standby/failover routes, health-check thresholds, strategy last-resort behavior and per-rule sticky assignment. The fields already existed; this increment makes their native semantics and common patterns explicit and adds corresponding static UI assertions. LuCI source release r29 passed host/BusyBox and both OpenWrt SDK checks on 9e079a1. Runtime traffic distribution and failover still require target-router tests.


## 802.1ad QinQ VLAN classification (CI verified on 9e079a1)

The network inventory now distinguishes 802.1ad provider VLAN devices from ordinary 802.1Q VLAN netdevs and continues reporting parent interface and VLAN ID. The fixture covers a parent Ethernet interface with both protocols. Core source release r25 passed host/BusyBox and both OpenWrt SDK checks on 9e079a1.


## Complete native mwan3 health/conntrack editor (CI verified on 9e079a1)

The mwan3 LuCI editor now exposes migrated `ifup`/`ifdown` `flush_conntrack` events and the native tracking options already handled by its validator: failure/recovery probe intervals, keep-failure-interval behavior, packet size, maximum TTL, SSL for httping, quality checks, and failure/recovery latency and packet-loss thresholds. Legacy `always`/`never` values are not written by this editor. LuCI source release r30 passed host/BusyBox and both OpenWrt SDK checks on 9e079a1.


## PBR/mwan4 target suggestions (CI verified on 9e079a1)

The native PBR editor now lists existing `/etc/config/mwan4` strategy section names as read-only target suggestions when mwan4 config exists and mwan3 config does not. It retains free-form, syntax-validated target entry for supported custom interfaces/tunnels and does not change PBR or mwan4 runtime ownership. When both manager configs exist, the UI displays a warning and does not offer mwan4 strategy suggestions. LuCI source release r31 passed host/BusyBox and both OpenWrt SDK checks on 9e079a1.


## Combined TCP+UDP NAT / complete DNS redirect match (CI verified on 9e079a1)

The firewall engine now accepts `protocol 'tcp_udp'` and renders `meta l4proto { tcp, udp } th dport ...` (or `th sport ...`) so one scoped redirect can cover both UDP/53 and TCP/53 for IPv4 or IPv6. The disabled sample redirect and LuCI selector use the combined option. This does not implement encrypted DNS interception: DoT/DoH/DoQ remain outside the redirect. Core `r26` and LuCI `r32` passed host/BusyBox and both OpenWrt SDK checks on 9e079a1.


## Empty network inventory cleanup (CI verified on 9e079a1)

The read-only DNS handoff audit removes its per-run network/DHCP snapshots on the empty-inventory return. Its regression test confirms the scratch directory is empty afterward. The audit remains read-only; per-network DNS and encrypted-DNS enforcement are not implemented. DNS package `r2` and meta-package `r10` were included in the 18c9 test lineage; the current package versions are DNS `r3` and meta `r11`.

## Read-only DNS redirect handoff visibility (CI verified on 9e079a1)

The DNS handoff audit reads the optional Stealth Suite firewall UCI file and reports enabled port-53 redirect sections, family, TCP/UDP coverage, input device/group and target port, plus the firewall module switch. It always reports `dns_redirect_runtime_state=not_verified`: UCI configuration does not prove that the owned nftables table is loaded or that a resolver is listening on the target port. The audit performs no DHCP, RA, firewall or resolver changes. Regression tests cover combined TCP+UDP, UDP-only, disabled module state, and no-mutation/scratch cleanup. DNS r3 and meta r11 were built and verified in both SDKs.

## Declared external resource ownership ledger and keyed runtime evidence (CI verified on `68fb184`)

The Routing & Multi-WAN page stores administrator-declared `backend_ownership` records for PBR, mwan3, mwan4, SQM, firewall, netifd and custom backends. Supported resources include non-zero 32-bit fwmark masks, routing-table IDs, ip-rule priorities, Linux interfaces and qdiscs. Declared masks are compared with detected PBR/mwan masks, including same-backend-class declarations.

The report adds resource-specific read-only evidence: IPv4/IPv6 route-table contents and `lookup`/`table` rule references; exact IPv4/IPv6 rule-priority observations; `/sys/class/net` presence for declared interfaces; and qdisc-kind observations from `tc -s qdisc show`. Failed/unavailable queries are reported as unknown or unavailable; empty queries are reported as not observed, never free. Interface link state and actual qdisc ownership are not established. The ledger still does not allocate/reserve resources, conclusively identify an owner, change external package configuration or invoke external services. Core backup validates the schema and imports records disabled for review.

Host run [51521459228](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51521459228) and SDK run [51521459170](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51521459170) passed. Source bundle `17741707151`, OpenWrt 24.10.8 MT7620 IPK `17742217982` and OpenWrt 25.12.7 MT7620 APK `17740868779` contain core `0.3.0-r34`.

## Live routing resource inventory (CI verified on bb1fe4a)

The read-only Multi-WAN diagnostic parses active IPv4/IPv6 `ip rule` priorities, fwmark values and masks (including Linux's default full-width mask when no mask is printed), non-main route-table references, configured `/etc/iproute2/rt_tables` and `rt_tables.d` names, explicit nftables and iptables mark-mask expressions where syntactically isolated, and `tc -s qdisc show` queue kinds/handles by interface. Output is bounded to 64 observations per class and explicitly reports unknown/unavailable observations. It does not allocate/reserve resources, infer free mark bits, reconcile route/qdisc ownership or mutate network state. Host POSIX and BusyBox regressions cover PBR/mwan mark selectors, route tables, table-name mappings, Cake/fq_codel qdiscs and read-only command assertions. Host run `51350809042` and SDK run `51350809087` passed; core package is now `0.3.0-r28`.
