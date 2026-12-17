# Current implementation status

**Snapshot:** 2026-12-17
**Version line:** 0.1.0 development (not a release)
**Deployment:** No router has been modified or installed from this source tree.

## Implemented and host-tested

- Independent POSIX-shell feed engine with BusyBox ash/awk regression coverage.
- dnsmasq adapter for standard OpenWrt UCI dnsmasq integration, with exact section selection for multi-instance systems and standard `address`/`server` rules only.
- Optional Unbound adapter for the OpenWrt UCI-managed `unbound_ext.conf` generator layout; refuses manual configuration mode, unsupported custom layouts and non-client-facing listener ports.
- Optional SmartDNS adapter for the detected OpenWrt SmartDNS init integration and its standard `custom.conf` include; verifies the single-LAN IPv4 DHCP handoff, separately reports IPv6 RA/DHCPv6 handoff, refuses relay/custom DNS handoffs and unrepresentable nested allow/block precedence.
- Resolver auto-selection prefers one unambiguous client-facing dnsmasq instance, then supported OpenWrt Unbound, then supported SmartDNS; the active resolver is recorded to prevent silent resolver switching while protection is enabled.
- Default HaGeZi Multi LIGHT and Threat Intelligence Feeds Mini source metadata; data is downloaded at runtime and not bundled. Source size, license, category and coverage are recorded in `docs/starter-feeds.md`.
- Multiple configurable HTTP(S) sources, block/allow source actions, category metadata, per-source timeout/retry and optional SHA-256.
- Domain/hosts/basic AdBlock normalization, conservative invalid-line rejection and deduplication.
- Local permanent allow/block and expiring temporary allow rules.
- Exact-domain precedence and more-specific parent/child domain exceptions for supported adapters.
- Bounded enabled-source count (default 32), source download size (4 MiB), normalized cache (8 MiB), candidate size (250,000 entries), minimum candidate count (3,000) and optional WAN-up gate.
- Feed staging, cache transactions, refresh lock, enabled-source-only cache merging/pruning, source-level update status and capped retention-controlled history.
- Candidate syntax validation, atomic managed-fragment replacement, last-known-good recovery and explicit rollback for dnsmasq; Unbound candidate/active config validation and extension rollback; SmartDNS narrow-rule grammar validation, restart/include verification and marked-block rollback (SmartDNS exposes no documented non-starting config-test command).
- Enable/disable, pause/resume, manual refresh/apply and marked cron scheduling that preserves unrelated root crontab entries and queues immediate BusyBox `crond` reloads through `cron.update`.
- One-shot procd boot job applies cached rules first, then optionally performs a delayed refresh without competing for the refresh lock; package installation enables the boot hook but not protection.
- LuCI overview/control page, asynchronous manual refresh with job state/output, source CRUD, local rule editor and resolver/health diagnostics.
- Architecture-independent package metadata for the shell engine and a zero-overhead `stealth-suite` convenience meta-package.
- MIT license for project code; external feed contents remain subject to their own terms.

## Not implemented yet

- Dedicated ad-block-hit counters, resolver-independent query/block metrics, or per-device attribution. Generic NXDOMAIN totals are not treated as blocked-domain counts.
- A dnsmasq metrics adapter; standard dnsmasq does not provide the aggregate counters used by this optional Unbound adapter.
- Browser/client URL filtering and cosmetic page-element hiding.
- Router-wide DoT/DoQ/known-DoH endpoint enforcement and bypass reporting.
- Per-network or per-device profiles.
- Source-specific rule provenance and full per-source event diagnostics.
- Full backup/restore UI and configuration migration tools.
- Package builds in a real OpenWrt/X-WRT SDK, APK/IPK artifact validation, live resolver tests and MIR3 resource measurements.

These features remain planned; no inactive control is presented as implemented.

## Tests run in the local development container

- `./tests/run.sh` — host regression suite for shell syntax, Lua parsing when a parser is provided, feed normalization, domain policy precedence, scheduler preservation (including pause-with-statistics), refresh locking, feed-history privacy, Unbound counter parsing/snapshot retention, mocked dnsmasq lifecycle, Unbound lifecycle, rollback and ownership protection.
- `./tests/run-busybox.sh` — corresponding engine tests using BusyBox ash and awk.
- `./tests/test-unbound-config.sh` — real Unbound parser test; it is run in CI after installing the `unbound` package. On hosts without `unbound-checkconf`, it reports a skip.

The lifecycle and `unbound-control` counter tests mock UCI, init services and resolver processes. They are not live router tests. The parser test validates Unbound configuration syntax, not actual LAN traffic or firewall integration. Real Unbound statistics require its control interface to have been enabled independently by the administrator; Stealth Suite does not enable it.

## Current compatibility boundary

The dnsmasq adapter supports the standard OpenWrt UCI integration, selecting one unambiguous client-facing instance automatically or requiring an exact validated section name when there are multiple instances. It does not edit UCI dnsmasq settings, `confdir`, firewall rules, interfaces or DHCP ranges.

The Unbound adapter supports only the detected OpenWrt UCI generator that copies `/etc/unbound/*.conf` to `/var/lib/unbound` and conditionally includes `unbound_ext.conf`. It does not support arbitrary manual Unbound installations or `manual_conf` mode.

The SmartDNS adapter is limited to the upstream OpenWrt init layout with `/etc/smartdns/custom.conf` included from `/var/etc/smartdns/smartdns.conf`. It verifies a single SmartDNS instance on port 53, `auto_set_dnsmasq=1`, the primary dnsmasq DNS service disabled on port 0 and the standard `lan` DHCP DNS option advertising `network.lan.ipaddr`. It does not edit these DHCP settings. Custom multi-LAN/manual DNS arrangements, multiple SmartDNS instances, alternate ports and ambiguous handoff are refused. SmartDNS native `address /domain/-` exceptions can mask more-specific blocked descendants; the adapter rejects an allow-parent/block-child candidate rather than weakening the more-specific block. SmartDNS has no documented non-starting config-test command, so this remains a host-mocked adapter requiring a real SmartDNS runtime/query test before claiming production support.

Do not install this development snapshot on the MIR3 until it has been built against the exact active X-WRT/OpenWrt buildroot and validated against the router's installed resolver, configuration and package ABI.
