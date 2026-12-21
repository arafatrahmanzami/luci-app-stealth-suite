# Changelog

## 0.3.0-dev-r8 — 2026-12-21 (recovered source increment)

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
- Documented the actual conntrack timing: prerouting and output are before conntrack; input, forward and postrouting are later. Conntrack-state matching remains intentionally unsupported across Raw rules.
- Added POSIX/BusyBox fixtures for IPv4 Raw input/forward and IPv6 Raw postrouting, plus invalid direction-selector rejection before nftables validation.
- Native nftables parser/kernel validation and target SDK/router acceptance remain separate release gates.

## 0.3.0-dev-r6 — 2026-12-20

- Added configurable per-rule order values across Raw, Filter, DNAT/SNAT/redirect and masquerade rules. Lower values (0–65535, default 1000) run first within each hook; equal values preserve UCI section order, including interleaved SNAT and masquerade statements sharing postrouting.
- Kept rule statement ordering separate from nftables base-chain hook priorities; invalid, non-canonical or out-of-range values are rejected before nftables validation or mutation.
- Added POSIX and BusyBox regression coverage for Raw, Filter, NAT and masquerade ordering, stable ties across section types, and invalid order values.
- Native nftables parser/kernel validation and target SDK/router acceptance remain separate release gates.

## 0.3.0-dev-r5 — 2026-12-20

- Added stateful Filter `prerouting` and `postrouting` hooks with explicit priority `-5`: prerouting is after destination NAT and before routing selection; postrouting is before source NAT.
- Rejected output-device selectors in prerouting and rejected `reject` verdicts in postrouting before nftables is invoked.
- Added POSIX/BusyBox fixture cases for both additional hooks, hook-specific direction constraints and reject validity.
- Native nftables parser/kernel validation and target SDK/router acceptance remain separate release gates.

## 0.3.0-dev-r4 — 2026-12-20

- Extended the owned nftables Raw and stateful Filter renderers to IPv6 with strict hexadecimal IPv6 address/prefix validation and family-matched `ipv6_addr` address lists.
- Added typed numeric ICMPv4 and ICMPv6 type/code selectors (0–255), explicit protocol/family matching and validation before nftables is invoked.
- Kept NAT explicitly IPv4-only and added checks preventing IPv6 address lists from entering IPv4 masquerade rules.
- Added POSIX regression cases for compressed/full IPv6 forms, malformed prefixes, ICMP type/code boundaries, wrong-family protocols/lists, IPv6 NAT refusal and generated Raw/Filter output.
- Native nftables parser/kernel validation and target SDK/router acceptance remain separate release gates.

## 0.3.0-dev-r3 — 2026-12-20

- Added reusable named Linux-device interface groups rendered as owned nftables `ifname` sets and selectable from Raw, Filter, DNAT, redirect, SNAT and masquerade rules.
- Added strict group ID/member validation, duplicate/empty/malformed-member refusal (including values containing `=`), direct-device/group ambiguity checks, address-list set-name collision detection, and filter-hook direction validation.
- Added read-only firewall status output for configured group members, including present vs not-currently-present/pending state.
- Added LuCI interface-group CRUD fields with DynamicList validation and per-rule input/output group selectors.
- Fixed masquerade source address/address-list selector reads and added regression coverage for mixed source selectors with both input/output groups.
- POSIX and BusyBox transaction tests cover generated sets, Raw/Filter/NAT use, duplicate/invalid/disabled groups, selector conflicts and cross-type set-name collisions.
- Interface groups are static configured device-name sets; automatic netifd logical-interface resolution, missing-device state and hotplug reconciliation remain outstanding. Native nftables and target SDK checks are still separate release gates.


## 0.3.0-dev-r2 — 2026-12-20

- Expanded read-only multi-WAN inventory to distinguish the community nftables mwan3 implementation by installed ucode/nftables markers, report PBR core and `luci-app-pbr` separately, inventory mwan3/mwan4 UCI section schemas, and retain a hard warning when mwan3 and mwan4 are both installed.
- Added a bounded, read-only tunables catalogue for `/proc/sys`, loaded module parameters, selected network queue attributes and the kernel command line, with prefix/row limits and explicit separation from the six-key writable sysctl allowlist.
- Added a LuCI view of the read-only dynamic tunables catalogue and a LuaTeX `loadfile()` syntax-check fallback for environments without `luac`.
- Added fixture tests for multi-WAN fingerprints/schema inventory, PBR-only semantics, tunables scope filtering and read-only guarantees; POSIX and BusyBox suites pass.
- These are source-level diagnostics, not proof of upstream service compatibility, nftables runtime behavior or SDK/MIR3 acceptance.

## 0.3.0-dev — 2026-12-19

- Added a typed, IPv4-only nftables Raw/Filter/address-list/NAT policy engine isolated to `inet stealth_suite`, including masquerade, static SNAT, DNAT and scoped TCP/UDP redirect.
- Added validation-before-mutation, a confirmation deadline, detached watchdog rollback, previous-table snapshots, drift checks and refusal to replace foreign same-named tables.
- Added a LuCI policy form for the currently implemented Filter, IPv4 address-list and masquerade schema.
- Added POSIX and BusyBox regression coverage for firewall rendering, validation, confirmation, rollback, watchdog token handling and ownership conflicts.
- Preserved the DNS engine and existing read-only diagnostics/tunables work.
- Not a release: native nftables parser/kernel verification, SDK builds, X-WRT/APK compatibility, full firewall/network feature coverage and hardware acceptance remain outstanding.

## 0.2.0 development baseline

- Recovered modular DNS protection and resolver adapters.
- Added the shared core, capability/interface/routing/conntrack/presence diagnostics and an ownership-aware six-parameter sysctl manager.
