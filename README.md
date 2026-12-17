# Stealth Suite for OpenWrt

**Lightweight, DNS-based protection for OpenWrt — block ads and phishing sites with a powerful Web UI.**

Stealth Suite is an independent, modular network-protection project. Its first implementation increment is `stealth-adblock`: a local, feed-driven DNS filtering engine with a standard OpenWrt dnsmasq adapter and an optional adapter for the OpenWrt UCI-managed Unbound extension integration. It works without SmartSafeHub registration, a patched dnsmasq, or a mandatory client application.

> **Development status:** early development (`0.1.0-dev`). dnsmasq and the OpenWrt UCI-managed Unbound adapter have host-side lifecycle coverage. A real Unbound configuration parser check is included in CI. Firmware integration, real package builds and live-router testing remain pending. This is not a release and has not been installed on a router.

## Project rules

- This repository is independent of OpenLink and has no OpenLink/openNDS dependency.
- No SmartSafeHub account, credential, cloud API, or cloud telemetry is required.
- The DNS baseline is router-wide. Devices using the router's DNS service need no per-device setup.
- Standard dnsmasq configuration is used; the SafeShield custom `safeshield-block` directive is not required. An optional Unbound adapter uses the detected OpenWrt UCI-managed `unbound_ext.conf` include.
- Existing dnsmasq configuration is inspected and preserved. The adapter writes only its uniquely named managed fragment in the active dnsmasq `confdir`.
- A more-specific domain rule takes precedence over a parent-domain rule. Source priority breaks ties for the same domain: local allow, local block, remote allow, remote block. This allows an explicit child-domain exception under a blocked parent.
- A resolver feature is enabled only after its capabilities and configuration path are detected. Unsupported resolvers are reported, not silently treated as protected.
- No HTTPS interception, compulsory browser extension, mandatory per-device policy, or full web proxy is part of the baseline.

## Initial implementation

Included in this first increment:

- POSIX-shell CLI and library, using BusyBox-compatible tools where practical.
- Hosts/domain/AdBlock-basic feed normalization.
- Two preconfigured starter feeds (HaGeZi Multi LIGHT for ads/tracking and HaGeZi Threat Intelligence Feeds Mini for phishing/malware), enabled as sources while global protection remains OFF until the administrator turns it on. Their data is fetched at runtime, not included in the package.
- Multiple independent UCI-configured feeds with block/allow action, categories, checksum option, retries and timeout.
- Cached normalized feeds; a failed feed does not overwrite its last successful cache, and disabled/deleted sources are excluded from the active policy and pruned after successful application.
- Local allow and block rules, with temporary allow support in the CLI.
- dnsmasq `confdir` adapter using standard `address=/domain/0.0.0.0`, optional IPv6 `address=/domain/::`, and `server=/domain/#` allow exceptions.
- Optional OpenWrt UCI-managed Unbound adapter with `local-zone: ... always_nxdomain` blocks and more-specific `transparent` exceptions; administrator-owned extension content is preserved and the active generated configuration is checked.
- Optional SmartDNS adapter using its existing OpenWrt `custom.conf` include and native `address` rules; verifies the standard IPv4 DHCP handoff and reports IPv6 RA/DHCPv6 handoff separately, preserves administrator-owned content, and rejects DNS relay/custom handoffs and nested allow-parent/block-child policies that SmartDNS cannot represent safely.
- Candidate fragment syntax test before activation, atomic replacement, a last-known-good copy and rollback command.
- Enable/disable/pause/resume, status and capability detection; the LuCI manual-refresh action runs asynchronously and exposes current job state/output.
- A LuCI CBI interface with working protection controls, source management and validated local-rule add/remove actions.
- Optional WAN reachability gating before feed refresh.
- Local feed-update outcome history with configurable retention, a 500-record cap and no feed URL or queried-domain logging.
- Optional Unbound aggregate query/cache/NXDOMAIN counters and historical snapshots, using an already enabled `unbound-control` interface; no query logging or domain history is enabled.
- Managed crontab scheduling that preserves unrelated administrator jobs and queues an immediate BusyBox `crond` reload through `cron.update` while preserving other queued users.
- A single one-shot procd boot job reapplies cached policy before an optional delayed refresh; package install enables the hook but leaves global protection disabled.
- Host-side and BusyBox ash/awk regression tests, including mocked install/refresh/rollback/disable lifecycle.

Still pending: DoT/DoQ/DoH network enforcement, resolver-independent blocked-query or per-device counters, per-network profiles, browser URL/cosmetic filtering, X-WRT SDK/package validation, live resolver tests and MIR3 resource measurements. A read-only Network DNS Audit page reports DHCP/RA/resolver topology but does not enforce per-network policies. Backup/restore is implemented with archive validation and rollback; target LuCI upload/download validation remains pending. SmartDNS remains a constrained, host-mocked adapter; it has no documented non-starting parser check and still needs real SmartDNS parser, query-response and DHCP-delivery tests before production support is claimed. Unbound aggregate counters are available only when its administrator has already enabled `unbound-control`; `NXDOMAIN` is not interpreted as a block count. These remaining features must not be advertised as complete.

## Repository layout

```text
packages/
  stealth-adblock/            # feed engine + dnsmasq, OpenWrt Unbound and opt-in stats adapter
  luci-app-stealth-suite/     # LuCI interface
  stealth-suite/             # zero-overhead convenience meta-package

docs/                         # architecture, compatibility and parity matrix
tests/                        # host-side regression tests
```

## Build integration

Copy/link the two package directories into an OpenWrt/X-WRT buildroot's package feed, run `make menuconfig`, select `stealth-suite` (convenience meta-package), or select `stealth-adblock` and `luci-app-stealth-suite` separately, then build against that exact buildroot/SDK.

The core package intentionally does not hard-depend on `dnsmasq`, `curl`, `wget`, `uclient-fetch`, `rpcd-mod-ucode`, Python, Node.js or Go. It detects an available downloader (`uclient-fetch`, `wget`, or `curl`) and the configured resolver integration at runtime. The Unbound adapter supports only the OpenWrt UCI-managed extension generator; it refuses `manual_conf` mode and custom layouts it cannot verify. The SmartDNS adapter supports only the standard OpenWrt init integration with the `custom.conf` include and verified single-LAN DHCP handoff; it does not reconfigure DHCP, checks IPv6 RA/DHCPv6 DNS advertisement and SmartDNS IPv6 listening before reporting IPv6 handoff as verified, and refuses custom DNS lists/relay layouts and unrepresentable nested allow-parent/block-child policies. For HTTPS sources, a working TLS-capable downloader and CA bundle are needed on the router.

## CLI

```sh
stealth-adblock detect
stealth-adblock status
stealth-adblock stats
stealth-adblock history stats
stealth-adblock refresh
stealth-adblock apply
stealth-adblock pause
stealth-adblock resume
stealth-adblock disable
stealth-adblock enable
stealth-adblock rollback
stealth-adblock rule add allow example.org 3600
stealth-adblock rule add block ads.example.org
stealth-adblock rule remove allow example.org
stealth-adblock rule list
stealth-adblock explain example.org
stealth-adblock network-policy inspect
stealth-adblock backup create
stealth-adblock backup restore /tmp/stealth-adblock-restore/backup.tar.gz
```

`network-policy inspect` produces a read-only inventory of the configured network/DHCP/RA/dnsmasq topology; it does not alter DNS, DHCP, firewall or RA settings. See [the network policy roadmap](docs/network-policy.md). `backup create` writes a versioned archive under `/tmp/stealth-adblock-backups`; `backup restore` validates a version-1 archive and restores persistent Stealth Suite settings/rules while preserving the currently selected resolver and live enable/pause state. The LuCI Backup / Restore page supports exporting and restoring these archives; downloaded backups should be kept private because source URLs may include credentials.

`explain DOMAIN` evaluates the effective exact/parent suffix rule from currently enabled feed caches and local exceptions, reporting the winning source IDs without storing the queried name. `refresh` downloads enabled UCI sources and rebuilds the cached candidate. It only activates a candidate when protection is enabled and not paused. `apply` uses the currently cached feed snapshots and local rules; it does not need the WAN. `stats` reads live aggregate counters when Unbound is the active adapter and its administrator has already enabled `unbound-control`; `history stats` displays opt-in snapshots, and `stats snapshot` is used by the scheduled collector only when statistics are enabled in LuCI/UCI.


## Resolver choices

Stealth Suite currently activates one resolver adapter at a time. dnsmasq is the low-resource baseline; SmartDNS offers upstream selection, domain-based upstream groups, encrypted upstream transports and caching; Unbound offers recursive caching and DNSSEC validation when the installed OpenWrt package has its validator module and trust anchor configured (the current package template documents its validator default as off). The Status page reports Unbound DNSSEC configuration evidence where available; it does not call DNSSEC verified until live signed/bogus query tests have passed.

SmartDNS plus Unbound on separate ports is a valid future hybrid design, but is not implemented or supported yet. See [the resolver comparison and hybrid design](docs/resolver-comparison.md). On the MIR3, keep a single resolver active until measured tests prove that two daemons and two caches fit the RAM/CPU/flash budget.

## Source configuration

Add a `config source` section to `/etc/config/stealth-adblock`:

```uci
config source 'ads'
        option name 'Example advertising list'
        option url 'https://example.invalid/hosts.txt'
        option category 'ads'
        option action 'block'
        option enabled '1'
        option timeout '30'
        option retries '2'
        # Optional SHA-256 of the downloaded file:
        # option sha256 '0123456789abcdef...'
```

Supported input forms in this increment:

- One domain per line.
- Hosts files (`0.0.0.0 domain` / `127.0.0.1 domain`).
- Basic AdBlock domain rules (`||domain.example^`) and domain exceptions (`@@||domain.example^`).

Unsupported filter syntax is ignored rather than interpreted as a wildcard. This is intentionally conservative: URL paths, regular expressions and cosmetic selectors cannot be represented by the router DNS adapter.

## Resource defaults

The initial defaults are bounded for low-memory devices: 4 MiB maximum per downloaded feed, 8 MiB maximum normalized cache, 250,000 active entries, 32 enabled sources, a 3,000-entry minimum candidate, no query logging, no always-running statistics collector and a refresh interval of 8 hours. The starter feeds currently contain approximately 91,545 and 126,284 entries respectively; upstream content changes over time. These are configuration limits, not claims of measured MIR3 performance. The target router requires a dedicated benchmark before release. See [starter-feed provenance](docs/starter-feeds.md).

## Tests

Run on a Linux development host:

```sh
./tests/run.sh
./tests/run-busybox.sh
```

The tests exercise parsing, source precedence, feed-history privacy, Unbound statistics parsing and snapshot retention, scheduler preservation, mocked dnsmasq, Unbound and SmartDNS activation/rollback, DHCP handoff refusal, and BusyBox ash/awk behavior. CI also installs Unbound and runs `unbound-checkconf` against a representative generated extension. The resolver lifecycle and control-counter tests are mocked; the SmartDNS adapter has no non-starting parser gate and has not yet been verified against a running SmartDNS daemon. None of these tests replace a real OpenWrt package build or live firmware/resolver integration test.

## License and feed attribution

The project code is MIT-licensed. External blocklist contents retain their respective upstream terms. Do not bundle feed data into this repository without reviewing its license, attribution and redistribution terms. Optional feed presets should record the exact source URL, category, upstream license and review date.

## Safety and operational scope

DNS filtering blocks hostnames at name-resolution time. It cannot remove cosmetic page elements or selectively block ad URLs sharing the same hostname as normal content. Optional client-side filtering is a future separate component. Do not enable broad firewall or encrypted-DNS restrictions without explicit administrator choice and compatibility checks.

## Current implementation status

See [docs/current-status.md](docs/current-status.md) for the exact implemented/unfinished feature list, test coverage and compatibility boundary. The project is an early development snapshot, not a release.

## Backup and restore

The LuCI **Network → Stealth Suite → Backup / Restore** page exports a versioned archive of Stealth Suite settings, feed definitions, normalized feed caches and local allow/block/temporary-allow rules. Restore validates archive paths and file types, verifies SHA-256 checksums, parses UCI and validates rules before replacing persistent files with rollback protection. It preserves the current protection enabled/paused state and resolver selection, and it does not change the active DNS fragment; review the imported rules and choose Apply or Disable explicitly. Archives are stored temporarily in RAM and must be downloaded off-router before reboot. Feed URLs may contain private credentials, so keep archives private.
