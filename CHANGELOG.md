# Changelog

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
