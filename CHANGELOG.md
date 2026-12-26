# Changelog

## Transactional fw4 UCI Manager LuCI page — 2026-12-26

- Added an admin-only CBI page for the typed zone, forwarding, filter-rule, DNAT redirect and SNAT/masquerade manager operations.
- The page submits one allowlisted key=value field per argument, shell-quotes every value and calls only the fixed `stealth-suite fw4-manager` CLI; it never writes `/etc/config/firewall` directly.
- Exposes status, stage, confirm, rollback and restore controls, and documents the timed recovery requirement.
- Advanced the LuCI package to `0.1.0-r47`; Lua syntax and both OpenWrt SDK builds must pass before release verification.

## Typed fw4 filter-rule lifecycle — 2026-12-26

- Extended the transactional `stealth-suite fw4-manager` with Suite-prefixed `config rule` create/set/delete.
- Supports standard ACCEPT/REJECT/DROP targets with typed source/destination zone, family, protocol, IP-prefix, port-range and numeric ICMP type/code selectors.
- Rejects arbitrary `extra`, mark, DSCP, helper, notrack and unsupported fw4 fields. Filter rules share the same UCI snapshot, timed confirmation, watchdog rollback, boot recovery and drift protection as zones, forwardings, DNAT redirects and SNAT.
- Advanced the core package to `0.3.0-r50`; host/SDK CI and target fw4 acceptance remain required.

## Live encrypted-DNS guard rule/counter audit — 2026-12-26

- Extended read-only `stealth-suite firewall stats` to verify the exact configured client-forward and router-output TCP/853 and UDP/853 rule selectors in the live Suite-owned table.
- Added per-transport rule counts, runtime states and packet/byte counters; distinguishes loaded, configured-but-not-loaded, present-while-config-disabled and unavailable/foreign-table states. Counters are never reset.
- Wired the counters into the read-only Network DNS Audit when the core CLI is installed; absence of the CLI is reported explicitly. The audit never applies policy or claims universal DoH/VPN detection.
- Added POSIX/BusyBox-oriented regressions for loaded rules, selector mismatch, missing core CLI and no-UCI-mutation behavior. Advanced DNS to `0.1.0-r9`, core to `0.3.0-r47`, and LuCI to `0.1.0-r46`.


## Clarify limited encrypted-DNS controls in Network DNS Audit — 2026-12-26

- Corrected the audit-page warning: the separate Firewall & NAT page provides opt-in TCP/853 and UDP/853 port guards for selected routed-client and router-output groups, but these are port matches rather than DNS payload inspection.
- Explicitly state that HTTPS DoH, arbitrary alternate ports, VPN tunnels and bridged traffic remain uncovered, and that the read-only audit reports UCI intent rather than loaded firewall rules or blocked packets.
- Added UI regression assertions and advanced `luci-app-stealth-suite` to `0.1.0-r45`.


## Privacy-preserving dnsmasq client statistics and scheduler first-run fix — 2026-12-26 (CI verified on `6fe7d20`)

- Added scheduled dnsmasq query-event snapshots when statistics are enabled and `logqueries=1` has already been enabled by the administrator. The Suite does not turn dnsmasq logging on.
- Snapshots deduplicate records from the current log ring and retain observation time, requester IP and non-domain event identifiers; queried domain names are neither emitted nor persisted. Retention defaults to 7 days and storage is capped at 50,000 events.
- Updated stats/history reporting and the LuCI status note. dnsmasq blocked-query totals remain unavailable; observations are bounded by log-ring retention and requester-IP stability.
- Advanced `stealth-adblock` to `0.1.0-r8` and `luci-app-stealth-suite` to `0.1.0-r44`.
- Restored executable Git modes (`100755`) on the two test scripts invoked directly by `tests/run.sh`; the first r8 host run exposed the mode regression. Fixed the separate first-run scheduler failure: reading an absent `active-resolver` file under shell `set -e` aborted scheduling, so the read now safely defaults to empty; a regression test verifies feed scheduling still works before resolver selection.
- Final host run [51891304849](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51891304849) passed all host steps, including BusyBox ash/awk and offline Git-bundle verification. SDK run [51891304886](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51891304886) passed both OpenWrt 24.10.8 MT7620 IPK and 25.12.7 MT7620 APK builds. Artifacts: IPK `17890047400`; APK `17890455450`. No tag or release was published.


## Typed DNAT/SNAT pools and IPv4 hairpin SNAT — 2026-12-26 (candidate; CI pending)

- Extended typed DNAT and SNAT rules with optional address start/end ranges and TCP/UDP target-port ranges. IPv4 range bounds must be ascending; final grammar and target-kernel support remain subject to the native nftables check-only gate.
- Added an opt-in per-DNAT IPv4 hairpin SNAT companion rule. It matches only DNAT conntrack state and the configured post-DNAT internal address, and is restricted to explicit client-ingress and server-egress interface groups. It is disabled by default; IPv6 hairpin is not enabled.
- Preserved Suite-owned table isolation and the existing timed-apply/confirm/rollback flow. No `inet fw4`, external manager or router state is changed by this source edit.
- Core candidate advanced to `0.3.0-r46`; LuCI candidate advanced to `0.1.0-r43`. Advanced arbitrary NAT maps, automatic port-forward discovery/lifecycle and general fw4 CRUD remain outstanding; host and dual-SDK verification are required before release.

## CrowdSec bouncer coexistence validation — 2026-12-25 (candidate; CI pending)

- Extended `stealth-suite crowdsec inspect` to read only non-secret YAML values from the firewall-bouncer base config and `.local` override: backend mode, IPv4/IPv6 enabled flags, managed/set-only modes, table, chain and blacklist-set names.
- Added read-only nftables checks for configured tables, chains, sets and chain-to-set references, supporting custom names rather than assuming `crowdsec`/`crowdsec6` defaults.
- The adapter never selects/emits API keys or TLS secrets, never edits external configuration and never writes decisions, sets or firewall tables. Decision streaming remains owned by the CrowdSec bouncer.
- Added fixtures for managed IPv4 and set-only IPv6, `.local` overrides and credential-output exclusion. Host/SDK verification pending.

## dnsmasq requester-IP query observations — 2026-12-25 (candidate; CI pending)

- Added an opt-in read-only stats adapter for OpenWrt dnsmasq when `logqueries=1` is already enabled by the administrator (`--log-queries=extra`).
- Aggregates query records by requester IP from the current syslog ring buffer; raw domain names are neither emitted nor persisted. IPv4 and IPv6 requester addresses are supported.
- Marks the observation window explicitly. Ring-buffer truncation and IP reassignment mean this is not a durable per-device history or a lifetime counter; dnsmasq blocked-query classification remains unimplemented.
- Advanced `stealth-adblock` to `0.1.0-r7`; host and SDK verification remain pending on the current work-branch HEAD.

## Explicit bridge-family filtering — 2026-12-25 (candidate; CI pending)

- Added an independently owned `bridge stealth_suite_bridge` table, isolated from both `inet fw4` and `inet stealth_suite`.
- Added typed input-to-router and inter-port forward rules matching sysfs-verified bridge ports plus source/destination MAC, EtherType or VLAN ID, with explicit accept/drop actions and deterministic order.
- Added independent validation, ownership checks, timed confirmation/rollback, drift protection, watchdog and boot recovery. No bridge-wide default-drop policy is installed; feature remains disabled by default.
- Added LuCI page, core CLI, UCI examples, package manifest and host regression cases. Core package candidate is `0.3.0-r44`; LuCI candidate is `0.1.0-r41`.
- Full VLAN/port-isolation workflows, STP/IGMP/MLD control, bridge Raw ingress and flow-offload management remain outstanding. Host and dual-SDK verification pending on final work-branch HEAD.

## Isolated work-branch follow-up — 2026-12-25 (candidate; CI pending)

- Added an independently opt-in router-output guard for standard DoT/DoQ ports TCP/853 and UDP/853, scoped to an explicitly selected egress interface group. It is separate from the forwarded-client ingress guard, uses the owned `inet stealth_suite` table, and uses the existing validation and timed-confirmation/rollback path.
- Corrected the DNS network-policy audit to report the configured client-ingress and router-output guard settings, while keeping runtime state explicitly unverified and listing HTTPS DoH, arbitrary alternate ports, VPN tunnels and bridged traffic as uncovered.
- Added `stealth-suite crowdsec inspect`: read-only agent/bouncer package/process and default IPv4/IPv6 nftables table presence diagnostics. It does not read API credentials, inspect custom table names or bouncer mode, synchronize decisions, or change CrowdSec-owned configuration/tables.
- Added `stealth-suite firewall stats`: read-only drop/reject and accept packet/byte totals for counters in the Suite-owned table. It refuses unowned tables and does not reset counters; these are per-rule firewall counters, not DNS-query totals or per-device attribution.
- Increased bounded retry handling for transient upstream 503s during pinned OpenWrt 24.10 SDK recipe downloads. Pinned source revisions and blob/hash checks remain unchanged.
- Candidate packages: DNS `0.1.0-r5`, core `0.3.0-r43`, LuCI `0.1.0-r40`, meta `0.3.0-r12`. Final host and both SDK gates must pass against the same branch HEAD before installation or release.
- General fw4 CRUD, arbitrary DoH/VPN/bridge bypass enforcement, browser URL/cosmetic filtering, DNS query/per-device statistics, active CrowdSec decision integration, Suite-owned mark allocation/PCC and queue runtime remain open acceptance/features; this increment does not claim full SafeShield parity.

## Recovery-branch captive-portal exceptions — 2026-12-25

- Added disabled-by-default, client-interface-group-scoped router-local captive-portal input exceptions in the isolated `inet stealth_suite` table.
- Added address-family, TCP/UDP/TCP+UDP, listener port/range validation, POSIX/BusyBox regression cases and LuCI configuration support.
- Kept OpenNDS, OpenLink, fw4, forwarding, resolver and external service lifecycle ownership unchanged; explicit Suite input drops precede the exception and later fw4 input policy can still deny a request.
- Verified code checkpoint `c2c7301` on host CI and both MT7620 SDK builds; source, IPK and APK artifacts are checksum-verified. The real SmartDNS loopback UDP/TCP query suite now passes with exact SOA response-code semantics.

## Recovery-branch follow-up — 2026-12-24

- Added nine validated per-interface IPv4/IPv6 sysctl controls alongside the ten global tunables, with ownership-aware original/applied state, administrator-change preservation and strict interface/parameter/range validation.
- Added event-driven netifd `ifup`/`ifupdate` retry without a polling daemon. Deferred restore records for missing interfaces are retired when the interface returns, even after the module has been disabled.
- Hardened tunables restore to refuse staged UCI edits and disable every per-interface row before restoring values. Added regressions for staged-edit refusal, administrator overrides, explicit re-enable, interface removal/return and restore-state isolation.
- Added a real SmartDNS parser/startup host check; it was subsequently extended to live loopback UDP/TCP query, A/AAAA, family-specific block, allow and upstream-bypass assertions. Target DHCP/RA handoff and resource acceptance remain required.
- Tightened ISP-Split compatibility diagnostics to require the exact `inet mwan3` table used by the linked `kiddin9/openwrt-isp-split` v0.2.1 CLI/preflight. Same-named `ip`/`ip6` tables now produce explicit incompatibility outcomes; added regression coverage without changing external tables or marks.
- Verified source checkpoint `728b94f289b498920ee86d247b77cdee757d1805` with host run [51636965114](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51636965114) and dual-SDK run [51636965041](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51636965041). Package set: DNS `0.1.0-r4`, core `0.3.0-r39`, LuCI `0.1.0-r38`, meta `0.3.0-r12`.
- Artifacts: source bundle `17788678513`, 24.10.8 IPK `17789891097`, 25.12.7 APK `17788123644`. No release tag or router installation was performed.
- OpenWrt 24.10 is EOL; the 24.10.8 IPK build remains a backward-compatibility check. OpenWrt 25.12.7 is the current recommended stable release.

## 0.3.0 keyed runtime evidence for resource ownership ledger — 2026-12-24 (CI verified on `68fb184`)

- Extended the Routing & Multi-WAN ownership ledger with point-in-time read-only checks for declared IPv4/IPv6 route-table contents and policy-rule references, exact rule-priority presence, sysfs interface presence, and qdisc-kind observations from `tc -s qdisc show`.
- Kept evidence non-authoritative: unavailable queries are unknown, empty results are not observed rather than free, interface link state/qdisc owner are not inferred, and no mark/table/priority allocator or reservation mechanism was added.
- Added the logical WAN interface to the read-only test fixture used by the broader inventory. Core is now `0.3.0-r34`; LuCI remains `0.1.0-r37`. Host run [51521459228](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51521459228) and SDK run [51521459170](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51521459170) passed; source bundle `17741707151`, IPK `17742217982`, APK `17740868779`.

## 0.3.0 opt-in logical-interface hotplug reconciliation — 2026-12-24 (CI verified on `a9a7e8c`)

- Added an optional iface hotplug hook for netifd `ifup`, `ifdown` and `ifupdate` events. When `firewall.auto_reconcile=1`, it re-resolves administrator-declared logical network members in enabled firewall interface groups and refreshes only the confirmed `inet stealth_suite` table.
- Kept the feature default-off and daemon-free. The handler skips staged UCI edits, committed-but-unapplied policy changes, pending transactions, missing/foreign/drifted tables and candidate changes during validation. It uses the existing timed confirmation/rollback transaction.
- Added a confirmed UCI configuration checksum to the firewall manifest and pending transaction. Changes made after apply block confirmation; the checksum ignores only the `auto_reconcile` toggle so enabling this feature does not alter the policy baseline. Existing manifests need one normal Apply and Confirm to establish this baseline.
- Advanced `stealth-suite-core` to `0.3.0-r33` and `luci-app-stealth-suite` to `0.1.0-r37`. Host run [51518688849](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51518688849) and SDK run [51518688839](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/51518688839) passed; source bundle `17740828793`, IPK `17739843796` and APK `17740807967`.

## 0.3.0 ISP-Split/mwan3-nft coexistence and CPUFreq diagnostics — 2026-12-24 (CI verified on `c093731`)

- Added explicit detection for the mwan3-nft package and the render_config_ipsets implementation marker required by openwrt-isp-split; diagnostics now report inet mwan3, ISP-Split-tagged rule sections, effective mwan3 mask and PBR overlap without changing any external state.
- Excluded UCI rule sections tagged isp_split=1 from the generic Suite mwan3 editor and validation loop to preserve ISP-Split first-match ordering and ownership.
- Extended the bounded tunables catalogue to discover exposed CPUFreq policies, current/min/max scaling frequencies, available governors/frequencies and ondemand/conservative values. CPUFreq remains observation-only; no governor, clock or driver setting is written.
- Reviewed modemfeed's TTL, CPU performance, modeminfo, ModemManager and IFB shaping components. No TTL or CPU performance package is imported: the existing typed Suite TTL engine is safer, while the third-party TTL nft initializer deletes shared family tables and the CPU-perf init service applies/reset settings outside the Suite's ownership transaction.
- Advanced stealth-suite-core to 0.3.0-r32 and luci-app-stealth-suite to 0.1.0-r36. Host run `51497429240` and SDK run `51497429282` passed; verified source bundle `17731079925`, IPK `17731642933` and APK `17732905230`.

## 0.3.0 on-demand presence anchor evaluation — 2026-12-23 (CI verified on `1776fc1`)

- Added bounded any/all member expressions (32 groups/64 members each), Wi-Fi-only or general observed confidence, bounded grace, local-time schedules, manual overrides and a 128-transition volatile history.
- Added on-demand `presence evaluate` and `presence history` commands plus LuCI configuration; no background daemon, device authentication or firewall enforcement is introduced.
- Advanced `stealth-suite-core` to `0.3.0-r31` and `luci-app-stealth-suite` to `0.1.0-r35`; Host run `51402007752` and SDK run `51402007755` passed on `1776fc1` for both MT7620 SDK matrices.

## 0.3.0 guarded fw4 WAN-zone input policy — 2026-12-23 (CI verified on `1776fc1`)

- Added a separate opt-in fw4 UCI transaction for one existing zone's default input policy; only DROP and REJECT are supported.
- Added unique-zone resolution, exact original-value capture (including unset), fw4 check/reload, confirmation timeout, token-bound watchdog, boot rollback, confirmed restore and drift refusal.
- Added a LuCI editor, POSIX/BusyBox tests and documentation. General fw4 zone CRUD, forwarding/NAT management, hotplug reconciliation and live-router acceptance remain outside this increment.
- Advanced `stealth-suite-core` to `0.3.0-r30` and `luci-app-stealth-suite` to `0.1.0-r34`; Host and both MT7620 SDK workflows passed on `1776fc1`.
## 0.3.0 coordinated DNS/core configuration recovery — 2026-12-23 (CI verified on 9c519d4)

- Added no-live-write validation for both the core UCI archive and DNS archive, plus a coordinated recovery bundle containing both validated component archives, runtime-exclusion policy and SHA-256 checksums.
- Added `stealth-suite recovery create|validate|restore|status|rollback`: strict archive validation, pending-transaction checks, durable pre-restore checkpoint, private phase journal, DNS-then-core restore, automatic DNS rollback after a core-stage failure and manual checkpoint rollback when a journal remains.
- The restore intentionally preserves the current live firewall table, tunables runtime/original-value state, active resolver fragments and external package/service configuration. It is coordinated configuration recovery, not an active-runtime clone or boot-time reconciliation daemon.
- Advanced `stealth-adblock` to `0.1.0-r4` and `stealth-suite-core` to `0.3.0-r29`. Host run `51383939170` and SDK run `51383939152` passed; IPK artifact `17682554946`, APK artifact `17685520682`, source bundle `17684283755`.

## 0.3.0 live routing-resource inventory — 2026-12-23 (CI verified on bb1fe4a)

- Extended read-only Multi-WAN diagnostics to parse IPv4/IPv6 policy-rule priorities, fwmark values and effective masks, non-main route-table references, `rt_tables` name mappings, explicit masks in nftables/iptables expressions where isolated, and per-interface `tc` qdisc kind/handle observations.
- Added bounded shell/awk fixtures for marked route selectors, route tables/name mappings, Cake and fq_codel qdiscs, and existing no-mutation assertions. The inventory does not infer owner identity or free bits and does not reserve/allocate runtime resources.
- Advanced `stealth-suite-core` to `0.3.0-r28`. Host run `51350809042` and SDK run `51350809087` passed; verified artifacts: IPK `17669772864`, APK `17671051515`, source bundle `17671060781`.

## 0.3.0 administrator-declared external resource ownership ledger — 2026-12-23 (CI verified on 9e079a1)

- Added a Routing & Multi-WAN ledger for administrator-declared PBR, mwan3/mwan4, SQM, firewall, netifd and custom resource ownership.
- Records cover non-zero fwmark masks, routing-table IDs, ip-rule priorities, Linux interfaces and qdiscs. Declared masks are compared with detected manager masks, including same-backend-class cases; owner identity and runtime use are never inferred. No mark/table/priority is allocated or reserved.
- Added bounded Lua validation, duplicate-record rejection, read-only CLI reporting, SQM package/config visibility, and semantic core-backup restore validation. Imported records are disabled for review.
- Advanced `stealth-suite-core` to `0.3.0-r27`, `luci-app-stealth-suite` to `0.1.0-r33`, and convenience meta-package `stealth-suite` to `0.3.0-r12`; host run `51336954090` and both SDK jobs in run `51336953991` passed. IPK, APK and recovery-branch source artifacts: `17664798085`, `17665655157`, and `17664946644`.

## 0.1.0 read-only DNS redirect handoff audit — 2026-12-23 (CI verified on c5cfc08)

- Extended the DNS network-policy audit to read the optional Stealth Suite firewall UCI config and report enabled port-53 redirect rules, family, TCP/UDP transport coverage, input scope and target port.
- The audit explicitly reports `dns_redirect_runtime_state=not_verified`; it does not infer that nftables loaded the rule or that a resolver listens on the target port.
- Added regression coverage for combined TCP+UDP versus UDP-only rules and for a disabled firewall module. No DHCP, RA, firewall or resolver config is modified.
- Advanced `stealth-adblock` to `0.1.0-r3` and convenience meta-package `stealth-suite` to `0.3.0-r11`; host run `51322192889` and both SDK jobs in run `51322192880` passed, with all package artifacts checksum-verified.

## 0.1.0 network DNS audit scratch cleanup — 2026-12-23 (CI verified on c5cfc08)

- Cleaned both per-run temporary UCI snapshots on the empty-network-inventory early-return path.
- Added an empty-topology regression to ensure the audit leaves no files in its runtime scratch directory.
- Kept the network DNS audit strictly read-only; per-network and encrypted-DNS enforcement remain unimplemented.
- Advanced `stealth-adblock` to `0.1.0-r2` and convenience meta-package `stealth-suite` to `0.3.0-r10`; host/BusyBox and both SDK checks passed cumulatively on c5cfc08.


## 0.3.0 combined TCP+UDP NAT matching and DNS redirect — 2026-12-23 (CI verified on c5cfc08)

- Added a `tcp_udp` protocol selector using nftables `meta l4proto { tcp, udp }` plus `th` source/destination-port matching.
- Enabled a single scoped DNS redirect rule to cover both UDP/53 and TCP/53 for IPv4 and IPv6; updated the disabled package example and LuCI selector.
- Added a negative unsupported-protocol test and native `nft -c` coverage for the combined IPv4/IPv6 redirect statements.
- Advanced core to `0.3.0-r26` and LuCI to `0.1.0-r32`; host/BusyBox and both SDK builds passed cumulatively on c5cfc08.


## 0.1.0 PBR/mwan4 strategy target suggestions — 2026-12-23 (CI verified on c5cfc08)

- Added read-only configured mwan4 strategy suggestions to the PBR target field when mwan4 is configured without a competing mwan3 config.
- Kept custom interface/tunnel target entry available and syntax-validated; PBR remains the owner of any runtime mwan4 integration detection, marks and route tables.
- Added UI assertions and advanced `luci-app-stealth-suite` to `0.1.0-r31`; host, BusyBox and dual-SDK validation passed cumulatively on c5cfc08.


## 0.1.0 complete native mwan3 health/conntrack controls — 2026-12-23 (CI verified on c5cfc08)

- Added the current mwan3 `flush_conntrack` `ifup`/`ifdown` event list to the native editor; regression tests reject obsolete `always`/`never` scalar values.
- Exposed `keep_failure_interval`, probe packet size/maximum TTL, `httping_ssl`, `check_quality`, and failure/recovery latency and packet-loss thresholds.
- Added positive/negative native-schema tests and LuCI field-wiring assertions. Advanced `luci-app-stealth-suite` to `0.1.0-r30`; host, BusyBox and dual-SDK validation passed cumulatively on c5cfc08.


## 0.3.0 802.1ad QinQ discovery — 2026-12-23 (CI verified on c5cfc08)

- Distinguish 802.1ad provider VLAN netdevs from ordinary 802.1Q VLAN devices while retaining parent-device and VLAN-ID metadata.
- Added a QinQ/802.1ad iproute2 fixture. Advanced `stealth-suite-core` to `0.3.0-r25`; host, BusyBox and both SDK checks passed cumulatively on c5cfc08.


## 0.1.0 mwan4 weighted/failover guidance — 2026-12-23 (CI verified on c5cfc08)

- Clarified same-metric weighted pools, higher-metric standby/failover tiers, health-check target/reliability controls, strategy last-resort actions and per-rule sticky affinity in the native mwan4 editor.
- Added regression assertions for the documented balancing/failover/sticky choices and practical strategy patterns in the integration guide.
- Did not add a competing PCC engine; mwan4 retains its native packet-mark, routing and failover runtime ownership.
- Advanced `luci-app-stealth-suite` to `0.1.0-r29`; host, BusyBox and SDK validation passed cumulatively on c5cfc08.


## 0.3.0 USB modem hardware discovery — 2026-12-23 (CI verified on c5cfc08)

- Added a bounded, read-only USB sysfs inventory for vendor/product IDs, sanitized manufacturer/product strings, USB interface driver hints and cdc-wdm/ttyUSB/ttyACM nodes, enabling modem detection before a WWAN network device appears.
- Explicitly excludes serial numbers, IMEI, SIM data and credentials. Added a fake sysfs modem with QMI driver/control-node regression fixture.
- Advanced `stealth-suite-core` to `0.3.0-r24`; host, BusyBox and both SDK gates passed cumulatively on c5cfc08.


## 0.1.0 presence device-label editor — 2026-12-23 (CI verified on c5cfc08)

- Added a LuCI editor for administrator-managed `device_label` metadata used by the read-only DHCP/neighbor/Wi-Fi inventory.
- Added strict MAC normalization/validation, bounded single-line labels, section-ID validation and duplicate-MAC rejection with Lua regression tests.
- Kept observations and MAC labels explicitly non-authenticating; no automatic allow/deny behavior or background presence daemon was added.
- Advanced `luci-app-stealth-suite` to `0.1.0-r28`; host, BusyBox and SDK validation passed cumulatively on c5cfc08.


## 0.1.0 mwan3/mwan4 mutual-exclusion guard — 2026-12-23 (CI verified on c5cfc08)

- Added a reciprocal guard to the native mwan4 editor when `/etc/config/mwan3` is present; both manager editors now refuse writes if both manager configurations coexist.
- The guard is read-only: it does not delete, migrate, stop or modify either manager.
- Added static regression assertions and advanced `luci-app-stealth-suite` to `0.1.0-r27`; host, BusyBox and SDK validation passed cumulatively on c5cfc08.


## 0.3.0 extended network-kind discovery — 2026-12-23 (CI verified on c5cfc08)

- Corrected bridge-port classification so physical interfaces enslaved to a bridge are not mislabelled as generic physical netdevs; DSA switch-port classification retains precedence.
- Added explicit VXLAN, Geneve, GRE/GRETAP, IPIP, SIT, ERSPAN, VRF, MACsec and IFB detection from detailed link metadata/name hints.
- Added fixtures for a driver-backed bridge port, overlay links, VRF and IFB. Advanced `stealth-suite-core` to `0.3.0-r23`; host, BusyBox and both SDK checks passed cumulatively on c5cfc08.


## 0.3.0 logical firewall interface-group increment — 2026-12-23 (CI verified on c5cfc08)

- Added optional logical netifd network members to reusable firewall interface groups.
- Resolve each active logical member to its current `l3_device` through ubus/jsonfilter only at explicit render/validate/apply time; merge with static device members, deduplicate, and omit down links (fail closed).
- Applied the same resolved membership to WAN-input overlap checking; added LuCI logical network pickers and regression coverage for PPPoE/WWAN mapping, link-down exclusion and WAN-input guard use.
- No hotplug daemon, background polling or fw4 mutation. Advanced core to `0.3.0-r22` and LuCI to `0.1.0-r26`; host, BusyBox and SDK validation passed cumulatively on c5cfc08.


## 0.3.0 switch/VLAN discovery increment — 2026-12-23 (CI verified on c5cfc08)

- Extended legacy switch discovery from `swconfig list` to bounded, read-only `swconfig dev <switch> show` for each validated switch identifier.
- Included UCI `switch` and `switch_vlan` section details in the logical topology report and added fixture coverage for legacy switch VLAN port output.
- Advanced `stealth-suite-core` to `0.3.0-r21`. Host, BusyBox and dual-SDK validation passed cumulatively on c5cfc08.


## 0.3.0 discovery-assisted mwan4 setup increment — 2026-12-23 (CI verified on c5cfc08)

- Kept WAN candidate discovery on the dedicated read-only Network & Interface Inventory and Routing & Multi-WAN pages; the shell-free native mwan4 editor validates against UCI logical interface sections.
- Validated mwan4 interface section IDs against configured logical network interfaces, made saved mwan4 interfaces selectable from route entries, and exposed current mwan4 ifup/ifdown `flush_conntrack` list values.
- Kept weighted route/strategy, sticky source affinity, probe tracking and failover execution in the installed mwan4 service; no competing PCC/mark allocator was added.
- Advanced luci-app-stealth-suite to `0.1.0-r25`. Host, BusyBox and dual-SDK validation passed cumulatively on c5cfc08.


## 0.3.0 on-demand network/WAN discovery increment — 2026-12-23 (CI verified on c5cfc08)

- Added a shared read-only discovery module for Linux netdev/sysfs and iproute2 detail, logical netifd/UCI interfaces and device sections, DSA/switch-port metadata, bridges and bridge ports, 802.1Q VLAN and bridge VLAN state, macvlan/ipvlan, PPP/bonds, wireless AP/client/mesh, batman-adv, USB cellular modem drivers and current IPv4/IPv6 default routes.
- Added WAN candidate hints for active default-route devices and logical PPPoE/QMI/MBIM/NCM/3G/WWAN/WAN-like interfaces. Candidates are advisory and are never automatically selected or applied.
- Added `stealth-suite wan discover`, updated the inventory and multi-WAN pages to rescan on page load, bounded enumeration at 128 netdevs and kept the scan read-only with no daemon/polling.
- Advanced core to `0.3.0-r20` and LuCI to `0.1.0-r24`. Host/BusyBox and both SDK artifact validations passed cumulatively on c5cfc08.


This changelog records the recovered DNS baseline, shared-core work, firewall/routing increments and packaging verification. A changelog entry does not imply live-router acceptance unless it explicitly says so.

## 0.3.0 latest recovery verification — 2026-12-23

- Verified source/package checkpoint `c298b03a92fd0ad40ed6d7282f272392aaa2dd78` on `recovered/stealth-suite-20261221`.
- Host workflow `51253304453` passed the POSIX/Lua suite, native nftables parser, Unbound RPZ/CNAME integration, BusyBox ash/awk and offline source-bundle verification.
- SDK workflow `51253304314` passed four-package builds and checksum verification for OpenWrt 24.10.8 MT7620 IPK and OpenWrt 25.12.7 MT7620 APK.
- Verified package set: `stealth-adblock 0.1.0-r1`, `stealth-suite-core 0.3.0-r19`, `luci-app-stealth-suite 0.1.0-r23`, `stealth-suite 0.3.0-r9`. Artifacts and source-bundle hashes are recorded in `docs/current-status.md`.
- These builds do not certify X-WRT/MIR3 ABI, live packet behavior, resource usage or hardware rollback. No GitHub Release/tag or router installation was performed.

## 0.3.0 WAN input guard increment — 2026-12-23 (validated on c298b03)

- Added an opt-in `wan_input_policy` in the suite-owned `inet stealth_suite` input chain. It is scoped to explicitly configured enabled Linux-device interface groups, rejects overlap between active WAN groups, preserves established/related traffic and essential ICMPv4/v6 plus IPv6 NDP/MLD, and supports optional DHCP client replies, inbound echo requests, rate-limited logging and a drop/reject terminal action.
- Added the matching LuCI policy editor, invalid-policy/overlapping-device regression fixtures, and a native `nft -c` fixture with the full optional policy enabled. The firewall transaction test now parses the emitted WAN guard with the real nftables binary in CI.
- Bumped `stealth-suite-core` to `0.3.0-r17` and `luci-app-stealth-suite` to `0.1.0-r22`.
- This increment does not rewrite fw4 WAN-zone UCI, discover logical network aliases, install interface hotplug hooks, or prove target-router behavior. Native nftables parser and both SDK package-build gates subsequently passed on `c298b03`; target-router behavior remains outstanding.

## 0.3.0 release-candidate verification update — 2026-12-23

- Advanced `stealth-suite-core` to `0.3.0-r16`; corrected CLI status text to report the ten-key writable sysctl allowlist and distinguish conditional PBR/mwan UCI editors from external routing services' runtime ownership.
- Added regression assertions for the corrected system-tunables and PBR/multi-WAN status output.
- Completed the Unbound RPZ CNAME-target path: the constrained UCI-managed Unbound adapter uses `respip`/RPZ QNAME rules, generates exact `rpz-passthru` allow exceptions, and transactionally restores active and persistent extension/zone files after failed apply, rollback or disable.
- Fixed the CNAME integration fixture to override Unbound's default `.test` local-zone behavior so the local test authority is actually queried.
- Verified checkpoint `91cc17bf15fa492bd2842dafa94b338f066d47c3`: host run `51238195007` passed native nftables, POSIX/Lua, real Unbound RPZ/CNAME, BusyBox and offline Git bundle checks. SDK run `51238194991` built and checksum-verified all four IPKs for OpenWrt 24.10.8 and all four APKs for OpenWrt 25.12.7, `ramips/mt7620`.
- Published verified Actions artifacts: source bundle `17622638072` (ZIP SHA-256 `5c16200a8a59052fd068a6c83eedcb942c40558ad41997c5daf1a046b786b45d`), 24.10.8 IPK `17622897427` (ZIP SHA-256 `c786f33b8973dddfee232510693d5bf63ec555d2746a5fe1789a3ee4093ee386`), and 25.12.7 APK `17623531641` (ZIP SHA-256 `d6b25566bbef122d76e4b4a5098b6b0d7a1726367ae58d8cb4fbb411cc8ad91a`). The source bundle clones to the exact recovery-branch HEAD.
- No tag or GitHub Release was created. X-WRT/MIR3 firmware ABI, target-router packet behavior, resource measurements and hardware rollback acceptance remain open.

## 0.3.0 release-candidate preparation — 2026-12-22

- Added family-aware IPv6 masquerade, DNAT and static SNAT, including `ip6` NAT rendering, bracketed address-with-port syntax, family-matched source validation and native nftables check-only coverage. IPv6 NAT is opt-in and target-kernel dependent.
- Added static MAC device groups and source-MAC selectors for routed forward Filter rules only; router input/output chains reject MAC matching. This is a firewall selector, not authentication or same-bridge isolation.
- Expanded the ownership-aware sysctl manager from six to ten explicit controls, adding conservative optional conntrack table/TCP/UDP timeout settings with opt-in, validation, restoration and rollback.
- Added a guarded native mwan3 UCI editor and a validated SQM configuration editor. These pages write only `/etc/config/mwan3` and `/etc/config/sqm`; external daemons retain health-check, mark, route, qdisc and service lifecycle ownership.
- Verified code checkpoint `a3a43907` with complete POSIX/Lua/Unbound/BusyBox host tests and native nftables parsing (host run `51087808266`) plus OpenWrt 25.12.7 MT7620 APK build (run `51087808355`, artifact `17559856768`).
- Added a dedicated OpenWrt 24.10.8 MT7620 IPK build and dual-format tag-release gate. The first IPK build runs on commit `482881e9`; the artifact is not yet verified.
- Recovered and published the standalone `luci-app-stealth-suite` project on `recovered/stealth-suite-20261221`; OpenLink remains an independent project and is not a dependency.
- Preserved the four-package layout: `stealth-adblock`, `stealth-suite-core`, `luci-app-stealth-suite` and the optional `stealth-suite` meta-package.
- Added explicit package-architecture checks: all four package definitions are architecture-independent (`all`) and contain scripts/Lua/UCI/data rather than a per-target application binary.
- Added a tag-triggered GitHub Release pipeline that will attach the verified APK set and SHA-256 manifest when a release tag is pushed. A release is not published until that tag-triggered workflow completes.
- Added installation documentation separating APK-based OpenWrt 25.12+ from OPKG/IPK-based OpenWrt 24.10 and earlier; X-WRT requires a matching X-WRT build.
- Reconciled documentation against the CI-tested revisions and identified all remaining hardware- and runtime-gated features.
- OpenWrt 25.12.6 ramips/mt7620 SDK workflow passed on CI revision `0653e0c5` (host run `50989475273`, SDK run `50989475269`, artifact `17517278807`, SHA-256 `4ec38dc004aad7d05182685363d2f56c30cb21809f451cd2c59dccbcb392bacf`). The 25.12.7 workflow update is a new build gate and must pass before its artifact is called verified.
- No live MIR3/X-WRT install, resource benchmark or firewall forwarding acceptance is claimed.

## 0.3.0-dev-r10 — 2026-12-22

- Added a guarded native mwan4 LuCI editor for `globals`, `interface`, `route`, `strategy` and `rule` sections. It writes only `/etc/config/mwan4`; mwan4 retains runtime ownership.
- Validated mwan4 identifiers and cross-section references, health-check settings, route metrics/weights, strategy references, protocol/port combinations and configured PBR/mwan3 mark-mask overlaps.
- Added read-only mark ownership diagnostics for PBR `fw_mask`/`uplink_mark`, mwan3/mwan4 `mmx_mask`, IPv4/IPv6 fwmark selectors and nftables/iptables mark-expression counts. The diagnostics do not determine free bits or allocate marks.
- Added PBR policy editor validation and integration tests. External PBR, mwan3 and mwan4 services remain responsible for their own runtime policy.
- Added per-interface IPv4 TTL and IPv6 Hop Limit rewrite rules across five mangle hooks. Rules are disabled unless explicitly configured, validate values from 1–255, and require a direct interface or named interface group.
- Added per-interface DSCP marking (0–63) and TCP SYN MSS ceiling rules (536–65535). MSS rules only lower advertisements above the configured ceiling; smaller MSS values are never increased.
- Added native nftables parser tests for TTL, IPv4/IPv6 DSCP and MSS behavior, plus regression tests for incorrect MSS hook/direction validation.
- Restored missing executable bits on shell test runners so CI actually executes the intended firewall and CLI tests.
- Recovered OpenWrt 25.12.6 SDK dependencies omitted from the binary SDK, pinning upstream recipes and staging Lua, ucode, json-c, libmd, libnl-tiny, libubox, ubus, UCI, iwinfo and rpcd development headers/files.
- Verified OpenWrt 25.12.6 ramips/mt7620 builds of all four package artifacts, with host tests, BusyBox compatibility and native nftables parser checks. This is a build verification, not X-WRT/MIR3 runtime certification.
- Added a pinned OpenWrt 25.12.7 APK workflow and tag-triggered release pipeline; this is a separate CI gate and its result must be recorded before its artifacts are called verified.

## 0.3.0 development — earlier recovered milestones

### PBR, routing and multi-WAN

- Added conditional native PBR UCI editing and policy validation for required selectors, supported protocol choices, DNS selectors and complete traffic-policy records.
- Kept PBR core and `luci-app-pbr` package detection distinct, distinguished the community nftables mwan3 implementation using file fingerprints, and inventoried mwan3/mwan4 UCI section types.
- Added explicit warning when mwan3 and mwan4 are both installed; the suite does not operate them as competing WAN managers.
- Added fixture tests for overlapping/disjoint/invalid mark masks, PBR-only behavior and the no-mark-allocation/no-route-mutation boundary.
- Multi-WAN diagnostics remain read-only except for the guarded native PBR and mwan4 UCI editors. No Stealth Suite mark allocator, PCC classifier, weighted balancer, health-check manager or failover runtime exists.

### Firewall and packet policy

- Recovered the suite-owned `inet stealth_suite` firewall policy engine with typed rules, a dedicated table, validation before mutation, foreign-table refusal, previous-state snapshot, timed confirmation, detached watchdog rollback and drift checks.
- Added dual-stack IPv4/IPv6 Raw and Filter matching across standard inet hooks, family-specific address sets, TCP/UDP ports/ranges, ICMPv4/ICMPv6 numeric type/code selectors and interface scoping.
- Added static named Linux-device interface groups backed by owned nftables `ifname` sets, with absent members reported as pending. Automatic logical-interface discovery and hotplug reconciliation remain outstanding.
- Added rule ordering within hooks while keeping statement order distinct from base-chain hook priorities.
- Added IPv4 masquerade, static SNAT, DNAT and TCP/UDP redirect. NAT remains IPv4-only; IPv6 NAT/NAT66, advanced NAT pools and hairpin automation are not implemented.
- Added timed firewall rollback token/deadline checks and refusal to replace foreign nftables tables. No live router kernel behavior has been accepted.

### Shared core, inventory and recovery

- Added `stealth-suite-core` with capability discovery for fw4/nftables, iproute2, DNS resolvers, PBR/mwan, wireless tooling, tc, sysctl and CrowdSec package presence.
- Added interface and route/rule inventory with ubus/iproute2 fallbacks, read-only firewall/flow-offload diagnostics and conntrack capacity/timeout diagnostics without enumerating tuples.
- Added a bounded read-only tunables catalogue covering sysctl files, selected module/NIC queue attributes and kernel command-line values.
- Added ownership-aware apply/restore for six explicit global sysctls; all writable settings remain disabled by default and are not expanded by the read-only catalogue.
- Added a read-only joined device inventory using DHCP leases, IPv4/IPv6 neighbor records, Wi-Fi station observations and administrator MAC labels, with an ARP fallback on older BusyBox ip applets.
- Added a separate core configuration backup/import for `/etc/config/stealth-suite`; archive validation, checksums, safe-mode import, pre-restore checkpoint and external-package-config isolation are covered by tests. DNS backup remains a separate archive.
- Presence is telemetry only; no device-authentication, grace-policy, schedule or client-isolation enforcement is implemented.

### DNS protection foundation and resolver adapters

- Added the initial low-resource dnsmasq feed-based domain-blocking engine and LuCI foundation.
- Added POSIX-shell CLI/library, hosts/domain/basic AdBlock normalization, multiple UCI-configured feeds, block/allow actions, bounded downloads, retries, optional checksums and cached last-known-good source data.
- Added local allow/block rules, temporary allow exceptions, source provenance/explanation, feed outcome history and retention limits without storing queried domain names.
- Added dnsmasq integration using standard directives in a uniquely owned `confdir` fragment, with candidate validation, atomic replacement and rollback.
- Added a capability-checked OpenWrt UCI-managed Unbound adapter with a real `unbound-checkconf` parser test, optional privacy-preserving aggregate statistics and separate DNS backup/restore.
- Added a constrained OpenWrt SmartDNS adapter using its native custom include. Its lifecycle tests are mocked; real parser/query/IPv4+IPv6 DHCP handoff tests remain required.
- Added scheduler/boot behavior that preserves unrelated administrator cron entries, applies cached rules in a one-shot procd startup job and leaves global protection disabled by default.
- Resolver-independent CNAME-target inspection, per-device query attribution, dedicated blocked-query counters, DoH/DoT/DoQ enforcement and browser URL/cosmetic filtering remain unimplemented.

## 0.2.0 development baseline

- Recovered the modular DNS protection engine and resolver adapters.
- Added the shared core, capability/interface/routing/conntrack/presence diagnostics and an ownership-aware six-parameter sysctl manager.

## 0.3.0-dev-r9 — 2026-12-22

- Added IPv4/IPv6 runtime fwmark-selector and nftables mark-expression diagnostics without exposing conntrack tuples or mutating routing state.
- Reconciled mark ownership findings against PBR/mwan3/mwan4 configured masks and explicitly report that manual firewall rules and other services may own additional mark bits.
- Added regression cases for overlapping, disjoint and malformed masks, PBR-only semantics and the no-allocation/no-route-mutation safety boundary.
- Mark allocation and PCC remain unfinished.

## 0.3.0-dev-r8 — 2026-12-21

- Added a separate core configuration backup/import command and LuCI page; the existing DNS backup remains a distinct archive and format.
- Core archives contain only `/etc/config/stealth-suite`, including supported policy/ownership sections and device labels; external package configuration and runtime state are excluded.
- Restore validates archive paths/types, SHA-256 checksums, UCI syntax, supported section types and duplicate device labels/MACs before any live write.
- Restore creates a pre-restore checkpoint, forces imported activation flags off and safe mode on, then atomically replaces only the core UCI file; it does not reload or activate services.
- Added POSIX and BusyBox-focused host tests for external-config isolation, activation-off semantics, pre-restore checkpointing, path/checksum rejection and duplicate-label rejection.
- Added a read-only device inventory that joins current DHCP leases, IPv4/IPv6 neighbor observations, Wi-Fi associations and administrator MAC labels; older BusyBox `ip` builds fall back to `/proc/net/arp`. No UCI mutation or identity/authentication claim is made.
- Added resolver-specific CNAME diagnostics to `stealth-adblock status`: dnsmasq/SmartDNS explicitly report that their current adapters do not inspect CNAME targets; Unbound reports the behavior as unverified pending live alias-chain testing. This is diagnostics only, not CNAME enforcement.
- Complete POSIX and BusyBox host suites pass. Native OpenWrt/LuCI target testing, SDK builds and live resolver CNAME verification remain separate gates.

## 0.3.0-dev-r7 — 2026-12-20

- Extended the suite-owned dual-stack nftables Raw-priority rule family to all five standard inet hooks: prerouting, input, forward, output and postrouting.
- Added direction-aware interface validation: prerouting/input accept input-device matches only; output accepts output-device matches only; forward/postrouting allow both.
- Documented conntrack timing: prerouting and output are before conntrack; input, forward and postrouting are later. Conntrack-state matching remains intentionally unsupported across Raw rules.
- Added POSIX/BusyBox fixtures for IPv4 Raw input/forward and IPv6 Raw postrouting, plus invalid direction-selector rejection before nftables validation.

## 0.3.0-dev-r6 — 2026-12-20

- Added configurable per-rule order values across Raw, Filter, DNAT/SNAT/redirect and masquerade rules. Lower values (0–65535, default 1000) run first within each hook; equal values preserve UCI section order, including interleaved SNAT and masquerade statements sharing postrouting.
- Kept rule statement ordering separate from nftables base-chain hook priorities; invalid, non-canonical or out-of-range values are rejected before nftables validation or mutation.
- Added POSIX and BusyBox regression coverage for Raw, Filter, NAT and masquerade ordering, stable ties across section types, and invalid order values.

## 0.3.0-dev-r5 — 2026-12-20

- Added stateful Filter `prerouting` and `postrouting` hooks with explicit priority `-5`: prerouting is after destination NAT and before routing selection; postrouting is before source NAT.
- Rejected output-device selectors in prerouting and rejected `reject` verdicts in postrouting before nftables is invoked.
- Added POSIX/BusyBox fixture cases for both additional hooks, hook-specific direction constraints and reject validity.

## 0.3.0-dev-r4 — 2026-12-20

- Extended the owned nftables Raw and stateful Filter renderers to IPv6 with strict IPv6 address/prefix validation and family-matched `ipv6_addr` address lists.
- Added typed numeric ICMPv4 and ICMPv6 type/code selectors (0–255), explicit protocol/family matching and validation before nftables is invoked.
- Kept NAT explicitly IPv4-only and added checks preventing IPv6 address lists from entering IPv4 masquerade rules.

## 0.3.0-dev-r3 — 2026-12-20

- Added reusable named Linux-device interface groups rendered as owned nftables `ifname` sets and selectable from Raw, Filter, DNAT, redirect, SNAT and masquerade rules.
- Added strict group ID/member validation, duplicate/empty/malformed-member refusal, direct-device/group ambiguity checks, address-list set-name collision detection and rule-hook direction validation.
- Added read-only firewall status output for configured group members, including present vs not-currently-present/pending state.
- Added LuCI interface-group fields and regression coverage for mixed rule types and ownership conflicts.
- Groups remain static device-name sets; logical-network discovery and hotplug reconciliation remain outstanding.

## 0.3.0-dev-r2 — 2026-12-20

- Expanded read-only multi-WAN inventory to distinguish the community nftables mwan3 implementation by installed ucode/nftables markers, report PBR core and `luci-app-pbr` separately, inventory mwan3/mwan4 UCI section schemas, and warn when mwan3 and mwan4 are both installed.
- Added a bounded read-only tunables catalogue for `/proc/sys`, loaded module parameters, selected network queue attributes and the kernel command line.
- Added a LuCI view of the tunables catalogue and a Lua `loadfile()` syntax-check fallback.
- Added fixture tests for multi-WAN fingerprints/schema inventory, PBR-only semantics, tunables filtering and read-only guarantees.

## 0.3.0-dev-r1 — 2026-12-20

- Recovered the typed nftables Raw/Filter/address-list/NAT policy engine isolated to `inet stealth_suite`, including IPv4 masquerade, static SNAT, DNAT and scoped TCP/UDP redirect.
- Added pre-mutation validation, timed confirmation, detached watchdog rollback, previous-table snapshots, drift checks and refusal to replace foreign same-named tables.
- Added a LuCI policy form for the supported Filter, IPv4 address-list and masquerade schema.
- Preserved the DNS engine and the shared read-only diagnostics/tunables work.

## 0.2.0 development baseline

- Recovered the modular DNS protection engine and resolver adapters.
- Added the shared core, capability/interface/routing/conntrack/presence diagnostics and an ownership-aware six-parameter sysctl manager.
