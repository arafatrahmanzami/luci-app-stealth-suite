# Changelog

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
