# Current implementation status

**Snapshot:** 2026-12-17
**Version line:** 0.1.0 development (not a release)
**Deployment:** No router has been modified or installed from this source tree.

## Implemented and host-tested

- Independent POSIX-shell feed engine with BusyBox ash/awk regression coverage.
- dnsmasq adapter for one unambiguous OpenWrt UCI dnsmasq instance, or an explicitly selected/validated instance on multi-instance systems; standard `address`/`server` directives only.
- Detection of dnsmasq, Unbound and SmartDNS candidates, with only dnsmasq currently supported by an adapter.
- Default HaGeZi Multi LIGHT and Threat Intelligence Feeds Mini source metadata; data is downloaded at runtime and not bundled. Source size, license, category and coverage are recorded in `docs/starter-feeds.md`.
- Multiple configurable HTTP(S) sources, block/allow source actions, category metadata, per-source timeout/retry and optional SHA-256.
- Domain/hosts/basic AdBlock normalization, conservative invalid-line rejection and deduplication.
- Local permanent allow/block and expiring temporary allow rules.
- Exact-domain precedence and more-specific parent/child domain exceptions.
- Bounded enabled-source count (default 32), source download size (4 MiB), normalized cache (8 MiB), candidate size (250,000 entries), minimum candidate count (3,000) and optional WAN-up gate.
- Feed staging, cache transactions, refresh lock, enabled-source-only cache merging/pruning, source-level update status and capped retention-controlled history.
- Candidate dnsmasq syntax test, atomic managed-fragment replacement, last-known-good recovery and explicit rollback.
- Enable/disable, pause/resume, manual refresh/apply and marked cron scheduling that preserves unrelated root crontab entries.
- One-shot procd boot job applies cached rules first, then optionally performs a delayed refresh without competing for the refresh lock; host-tested sequence; package installation only enables the boot hook, not protection.
- LuCI overview/control page, asynchronous manual refresh with job state/output, source CRUD, local rule add/remove page and resolver/health diagnostics.
- Architecture-independent package metadata for the shell engine and a zero-overhead `stealth-suite` convenience meta-package.
- MIT license for project code; external feed contents remain subject to their own terms.

## Not implemented yet

- Unbound and SmartDNS enforcement adapters.
- Detailed DNS query/blocked counters, hourly DNS analytics or per-device attribution.
- A metrics adapter for dnsmasq variants with query counters.
- Browser/client URL filtering and cosmetic page-element hiding.
- Router-wide DoT/DoQ/known-DoH endpoint enforcement and bypass reporting.
- Per-network or per-device profiles.
- Source-specific rule provenance and full per-source event diagnostics.
- Full backup/restore UI and configuration migration tools.
- Package builds in a real OpenWrt/X-WRT SDK, APK/IPK artifact validation, live resolver tests and MIR3 resource measurements.

These features remain planned; no inactive control is presented as implemented.

## Tests run in the local development container

- `./tests/run.sh` — passed: shell syntax, feed parser, domain policy precedence, scheduler preservation, refresh locking, history cap/privacy, mocked DNS activation, failed refresh rollback, failed local-rule apply rollback, failed disable rollback and ownership protection.
- `./tests/run-busybox.sh` — passed: same behavior using BusyBox ash and awk.
- Lua source and embedded LuCI template blocks — passed a local Lua 5.4 parser check. The repository's standard Lua 5.1 CI test remains configured; no `luac` executable is installed in this container.

The lifecycle test mocks UCI, the dnsmasq executable and dnsmasq init service. It is not a real router or actual dnsmasq runtime test.

## Current compatibility boundary

The first runnable adapter is for the standard OpenWrt dnsmasq UCI integration. A single configured `config dnsmasq` section is selected automatically; multi-instance setups require the administrator to set and validate the exact section that serves the target clients. It does not edit UCI dnsmasq settings, `confdir`, firewall rules, interfaces or DHCP ranges. Other resolver candidates are detected but explicitly reported as lacking an adapter.

Do not install this development snapshot on the MIR3 until it has been built against the exact active X-WRT/OpenWrt buildroot and validated against the router's installed dnsmasq build and configuration.
