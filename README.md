# Stealth Suite for OpenWrt

**Lightweight, DNS-based protection for OpenWrt — block ads and phishing sites with a powerful Web UI.**

Stealth Suite is an independent, modular network-protection project. Its first implementation increment is `stealth-adblock`: a local, feed-driven DNS filtering engine designed to work with the standard OpenWrt dnsmasq integration without SmartSafeHub registration, a patched dnsmasq, or a mandatory client application.

> **Development status:** early development (`0.1.0-dev`). The first dnsmasq/feed-processing increment has host-side and BusyBox regression coverage; firmware integration and package builds remain pending. This is not yet a release and has not been installed on a router.

## Project rules

- This repository is independent of OpenLink and has no OpenLink/openNDS dependency.
- No SmartSafeHub account, credential, cloud API, or cloud telemetry is required.
- The DNS baseline is router-wide. Devices using the router's DNS service need no per-device setup.
- Standard dnsmasq configuration is used; the SafeShield custom `safeshield-block` directive is not required.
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
- DNSmasq `confdir` adapter using standard `address=/domain/0.0.0.0`, optional IPv6 `address=/domain/::`, and `server=/domain/#` allow exceptions.
- Candidate fragment syntax test before activation, atomic replacement, a last-known-good copy and rollback command.
- Enable/disable/pause/resume, status and capability detection; the LuCI manual-refresh action runs asynchronously and exposes current job state/output.
- A LuCI CBI interface with working protection controls, source management and validated local-rule add/remove actions.
- Optional WAN reachability gating before feed refresh.
- Local feed-update outcome history with configurable retention, a 500-record cap and no feed URL or queried-domain logging.
- Managed crontab scheduling that preserves unrelated administrator jobs and reports whether a scheduler is detected.
- A single one-shot procd boot job reapplies cached policy before an optional delayed refresh; package install enables the hook but leaves global protection disabled.
- Host-side and BusyBox ash/awk regression tests, including mocked install/refresh/rollback/disable lifecycle.

Not yet implemented in this increment: Unbound/SmartDNS adapters, DoT/DoQ/DoH enforcement, detailed query accounting, per-network profiles, browser URL/cosmetic filtering, package CI for all targets, and live-router resource measurements. These are planned modules and must not be advertised as complete.

## Repository layout

```text
packages/
  stealth-adblock/            # resolver-independent feed engine + dnsmasq adapter
  luci-app-stealth-suite/     # LuCI interface
  stealth-suite/             # zero-overhead convenience meta-package

docs/                         # architecture, compatibility and parity matrix
tests/                        # host-side regression tests
```

## Build integration

Copy/link the two package directories into an OpenWrt/X-WRT buildroot's package feed, run `make menuconfig`, select `stealth-suite` (convenience meta-package), or select `stealth-adblock` and `luci-app-stealth-suite` separately, then build against that exact buildroot/SDK.

The core package intentionally does not hard-depend on `dnsmasq`, `curl`, `wget`, `uclient-fetch`, `rpcd-mod-ucode`, Python, Node.js or Go. It detects an available downloader (`uclient-fetch`, `wget`, or `curl`) and the dnsmasq UCI integration at runtime. For HTTPS sources, a working TLS-capable downloader and CA bundle are needed on the router.

## CLI

```sh
stealth-adblock detect
stealth-adblock status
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
```

`refresh` downloads enabled UCI sources and rebuilds the cached candidate. It only activates a candidate when protection is enabled and not paused. `apply` uses the currently cached feed snapshots and local rules; it does not need the WAN.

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

The tests exercise parsing, source precedence, history privacy, scheduler preservation, mocked DNS activation and rollback, and BusyBox ash/awk behavior. The dnsmasq service and UCI layer in the lifecycle test are mocked; these tests do not replace a real OpenWrt package build or firmware/dnsmasq integration test.

## License and feed attribution

The project code is MIT-licensed. External blocklist contents retain their respective upstream terms. Do not bundle feed data into this repository without reviewing its license, attribution and redistribution terms. Optional feed presets should record the exact source URL, category, upstream license and review date.

## Safety and operational scope

DNS filtering blocks hostnames at name-resolution time. It cannot remove cosmetic page elements or selectively block ad URLs sharing the same hostname as normal content. Optional client-side filtering is a future separate component. Do not enable broad firewall or encrypted-DNS restrictions without explicit administrator choice and compatibility checks.

## Current implementation status

See [docs/current-status.md](docs/current-status.md) for the exact implemented/unfinished feature list, test coverage and compatibility boundary. The project is an early development snapshot, not a release.
