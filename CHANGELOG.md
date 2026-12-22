# Changelog

This changelog records the recovered DNS baseline, shared-core work, firewall/routing increments and packaging verification. A changelog entry does not imply live-router acceptance unless it explicitly says so.

## 0.3.0 release-candidate preparation — 2026-12-22

- Recovered and published the standalone `luci-app-stealth-suite` project on `recovered/stealth-suite-20261221`; OpenLink remains an independent project and is not a dependency.
- Preserved the four-package layout: `stealth-adblock`, `stealth-suite-core`, `luci-app-stealth-suite` and the optional `stealth-suite` meta-package.
- Added explicit package-architecture checks: all four package definitions are architecture-independent (`all`) and contain scripts/Lua/UCI/data rather than a per-target application binary.
- Added a tag-triggered GitHub Release pipeline that will attach the verified APK set and SHA-256 manifest when a release tag is pushed. A release is not published until that tag-triggered workflow completes.
- Added installation documentation separating APK-based OpenWrt 25.12+ from OPKG/IPK-based OpenWrt 24.10 and earlier; X-WRT requires a matching X-WRT build.
- Reconciled documentation against the CI-tested revisions and identified all remaining hardware- and runtime-gated features.
- OpenWrt 25.12.6 ramips/mt7620 SDK workflow passed on CI revision `0653e0c5` (host run `50989475273`, SDK run `50989475269`, artifact `17517278807`, SHA-256 `4ec38dc004aad7d05182685363d2f56c30cb21809f451cd2c59dccbcb392bacf`). The 25.12.7 workflow update is a new build gate and must pass before its artifact is called verified.
- No live MIR3/X-WRT install, resource benchmark or firewall forwarding acceptance is claimed.

## 0.3.0-dev-r10 — 2026-12-22

- Added a guarded native mwan4 LuCI editor for `globals`, `interface`, `route`, `strategy` and `rule` sections. The page writes only `/etc/config/mwan4`; the installed mwan4 package remains responsible for service lifecycle, marks, route tables and runtime nftables state.
- Validated mwan4 section IDs and cross-references, health-check fields, route metrics/weights, strategy references, rule protocol/port combinations and PBR/mwan3 mark-mask overlaps.
- Kept the PBR page conditional on an installed `/etc/config/pbr`; it writes only native PBR UCI sections and does not directly start/stop/reload PBR.
- Added read-only mark-mask diagnostics for PBR `fw_mask`/`uplink_mark`, mwan3/mwan4 `mmx_mask`, IPv4/IPv6 `ip rule` fwmark selectors and nftables/iptables mark-expression counts. The diagnostics deliberately do not infer free bits or allocate marks.
- Added POSIX, Lua, Unbound and BusyBox validation/integration coverage for PBR/mwan4 editors and diagnostics.
- Full host/native-nftables parser tests and OpenWrt 25.12.6 MT7620 SDK package build passed on code revision `2405c0bbe7`; documentation-only follow-up commit `0653e0c5` also passed host and SDK CI.
- No PCC, collision-safe mark allocator, mwan3 writer, QoS/SQM or live WAN forwarding has been implemented by this increment.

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
