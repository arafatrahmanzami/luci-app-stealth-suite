# Stealth Suite for OpenWrt

**Modular OpenWrt network protection and control, with router-wide DNS AdBlock.**

Stealth Suite is an independent LuCI application and modular package suite. It combines a feed-driven DNS protection engine with a new shared core for capability detection, interface and route inventory, firewall diagnostics, PBR/multi-WAN inspection, wireless/neighbor telemetry and ownership-aware system tunables. It works without SmartSafeHub registration, a vendor cloud account, a patched dnsmasq, or a mandatory client application.

> **Development status:** `0.3.0-dev`, not a release. The recovered DNS baseline remains preserved. The shared core now includes a host-tested, transactional dual-stack nftables Raw/Filter/address-list engine and an IPv4-only NAT engine with ICMPv4/ICMPv6 type/code matching, timed confirmation and rollback, in addition to read-only inventory/diagnostics and the six-parameter tunables manager. Native nftables/kernel behavior, SDK builds and router acceptance are not yet verified. The remaining modules listed below are still incomplete.

## Project rules

- This repository is independent of OpenLink and has no OpenLink/openNDS dependency.
- No SmartSafeHub account, credential, cloud API, or cloud telemetry is required.
- The DNS baseline is router-wide. Devices using the router's DNS service need no per-device setup.
- Standard dnsmasq configuration is used; the SafeShield custom `safeshield-block` directive is not required. An optional Unbound adapter uses the detected OpenWrt UCI-managed `unbound_ext.conf` include.
- Existing dnsmasq configuration is inspected and preserved. The adapter writes only its uniquely named managed fragment in the active dnsmasq `confdir`.
- A more-specific domain rule takes precedence over a parent-domain rule. Source priority breaks ties for the same domain: local allow, local block, remote allow, remote block. This allows an explicit child-domain exception under a blocked parent.
- A resolver feature is enabled only after its capabilities and configuration path are detected. Unsupported resolvers are reported, not silently treated as protected.
- No HTTPS interception, compulsory browser extension, mandatory per-device policy, or full web proxy is part of the baseline.
- The shared core detects installed subsystems and clearly reports diagnostic-only modules; it does not replace fw4, netifd, PBR, mwan3, mwan4, VPN or resolver ownership.
- Managed sysctl writes are restricted to six explicit Linux parameters, disabled by default, backed by original-value state and restored only when runtime ownership can be verified.
- TTL / IPv6 Hop Limit rewriting remains a tracked request but is excluded from implementation. MSS, DSCP, classification, QoS and firewall functionality remain in scope.

## Initial implementation

Existing DNS implementation retained from the recovered development history:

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

Shared-core and firewall increment (`0.3.0-dev`):

- `stealth-suite-core` package with read-only capability detection for fw4/nftables, routing, resolvers, PBR/mwan3/mwan4, wireless tools, tc, sysctl and CrowdSec.
- Interface inventory using ubus with an iproute2 fallback; IPv4/IPv6 routing-rule and routing-table diagnostics.
- Read-only firewall table and flow-offload inspection, plus a typed firewall engine for the independently owned `inet stealth_suite` table. The engine supports IPv4/IPv6 Raw/pre-conntrack and all five standard stateful Filter hooks (prerouting/input/forward/output/postrouting), reusable family-specific address sets, ICMPv4/ICMPv6 type/code selectors, and IPv4 masquerading, static SNAT, DNAT and TCP/UDP redirect, with per-hook numeric rule ordering (stable UCI order for ties), validation, timed confirmation, rollback and drift/foreign-table protection. It does not touch `inet fw4`.
- PBR core/LuCI separation, community nftables mwan3 implementation fingerprinting, mwan3/mwan4 UCI schema inventory and explicit conflict detection; no WAN manager configuration is modified.
- Presence telemetry from AP station and neighbor cache information where available; this is not authentication or access enforcement.
- Validated sysctl apply/restore for six explicit global parameters, each off by default. Runtime writes use ownership state and only a Stealth Suite-managed sysctl.d file; foreign files and administrator-changed values are preserved.
- LuCI pages for the shared overview, network inventory, firewall diagnostics/policy configuration, routing/multi-WAN, system tunables (including a bounded read-only kernel/module/NIC/boot catalogue) and presence telemetry; the DNS pages remain a separate area.

Still pending: reversible WAN input/ICMP policies, additional Raw hooks and advanced Filter/NAT features, IPv6 NAT, automatic logical-interface/client selectors and interface hotplug reconciliation (static named Linux-device groups are supported), bridge/VLAN policy, mark allocation, MSS/DSCP/QoS controls, conntrack tuning, per-interface/driver sysctl write controls, presence policy enforcement, PBR/mwan3/mwan4 write adapters, PCC balancing/failover, DoT/DoQ/DoH enforcement, resolver-independent blocked-query/per-device counters, CNAME-aware filtering, browser URL/cosmetic filtering, CrowdSec adapter, X-WRT SDK/package validation, live resolver/firewall tests and MIR3 resource measurements. Read-only conntrack diagnostics report capacity and selected timeout counters without enumerating connection tuples or changing kernel state. A read-only Network DNS Audit page reports DHCP/RA/resolver topology but does not enforce per-network policies. Backup/restore is implemented with archive validation and rollback; target LuCI upload/download validation remains pending. SmartDNS remains a constrained, host-mocked adapter; it has no documented non-starting parser check and still needs real SmartDNS parser, query-response and DHCP-delivery tests before production support is claimed. Unbound aggregate counters are available only when its administrator has already enabled `unbound-control`; `NXDOMAIN` is not interpreted as a block count. These remaining features must not be advertised as complete.

## Repository layout

```text
packages/
  stealth-suite-core/        # capability detection, network/routing inventory, tunables
  stealth-adblock/           # feed engine + dnsmasq, OpenWrt Unbound and opt-in stats adapter
  luci-app-stealth-suite/     # unified LuCI interface
  stealth-suite/             # convenience meta-package

docs/                         # architecture, compatibility and parity matrix
tests/                        # host-side regression tests
```

## Build integration

Copy/link the package directories into an OpenWrt/X-WRT buildroot's package feed, run `make menuconfig`, and select `stealth-suite` (convenience meta-package), or select `stealth-suite-core`, `stealth-adblock` and `luci-app-stealth-suite` separately. Build against the exact target buildroot/SDK and package format; the 25.12.6 MT7620 CI workflow is a build target, not a MIR3/X-WRT compatibility claim.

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
stealth-suite devices
stealth-suite backup create
stealth-suite backup restore /tmp/stealth-suite-core-restore/stealth-suite-core-backup.tar.gz
```

`network-policy inspect` produces a read-only inventory of the configured network/DHCP/RA/dnsmasq topology; it does not alter DNS, DHCP, firewall or RA settings. The separate `stealth-suite` core CLI reports active capabilities, interface inventory, firewall backend state, PBR/multi-WAN packages and schema fingerprints, routing rules/tables, the six supported tunables, a bounded read-only dynamic tunables catalogue (`stealth-suite tunables catalog all 500`), a joined device inventory (`stealth-suite devices`) and presence telemetry. The device inventory joins non-expired DHCP leases, IPv4/IPv6 neighbor entries, Wi-Fi associations and saved administrator MAC labels; `/proc/net/arp` is used as an IPv4 fallback when the installed `ip` applet lacks neighbor support. It is observation-only, may contain stale cache data, and is not device authentication or presence-policy enforcement. These diagnostics do not claim enforcement. See [the network policy roadmap](docs/network-policy.md). `stealth-adblock backup create|restore` writes and restores the DNS-engine archive under `/tmp/stealth-adblock-backups`; it includes feed definitions, normalized caches and DNS local rules, while preserving the live resolver selection and enable/pause state. `stealth-suite backup create|restore` is a separate core archive under `/tmp/stealth-suite-core-backups`; it contains only `/etc/config/stealth-suite`, including supported policy/ownership UCI sections and device labels. The core import validates section types and label uniqueness, creates a pre-restore checkpoint, forces activation switches off and safe mode on, and atomically replaces only the Stealth Suite core config. It does not import DNS state, firewall runtime manifests or any external PBR/mwan/SQM/firewall/resolver package configuration, and it does not restart services. Both archive types are available from separate LuCI pages and are stored temporarily in RAM; download them off-router before reboot. DNS feed URLs may contain private credentials, so keep DNS archives private.

`status` reports resolver-specific CNAME handling. The current dnsmasq and SmartDNS adapters do not inspect CNAME targets in upstream answers; Unbound's generated local-zone behavior is explicitly marked unverified until an alias-chain test runs against a real resolver. This status is diagnostic only: CNAME-target filtering is not implemented. `explain DOMAIN` evaluates the effective exact/parent suffix rule from currently enabled feed caches and local exceptions, reporting the winning source IDs without storing the queried name. `refresh` downloads enabled UCI sources and rebuilds the cached candidate. It only activates a candidate when protection is enabled and not paused. `apply` uses the currently cached feed snapshots and local rules; it does not need the WAN. `stats` reads live aggregate counters when Unbound is the active adapter and its administrator has already enabled `unbound-control`; `history stats` displays opt-in snapshots, and `stats snapshot` is used by the scheduled collector only when statistics are enabled in LuCI/UCI.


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

See [docs/current-status.md](docs/current-status.md) for the exact implemented/unfinished feature list, test coverage and compatibility boundary, and [docs/requirements-traceability.md](docs/requirements-traceability.md) for the full handoff-to-code status. The project is an early development snapshot, not a release.

## Backup and restore

The LuCI DNS **Backup / Restore** page exports feed definitions, normalized caches and local DNS rules. The separate **Core Backup / Restore** page exports only `/etc/config/stealth-suite`, including the core policy and device-label UCI sections. Core restore verifies archive paths/types/checksums, parses the UCI file, rejects duplicate device labels/MACs, creates a pre-restore checkpoint, then atomically replaces only the core config with activation flags disabled and safe mode enabled. It does not write external PBR/mwan3/mwan4/SQM/firewall/resolver config, alter active DNS fragments, apply firewall rules, apply tunables, or restart services. Review imported definitions and explicitly enable modules after restore. Archives are stored temporarily in RAM and must be downloaded off-router before reboot; DNS feed URLs may contain private credentials.
