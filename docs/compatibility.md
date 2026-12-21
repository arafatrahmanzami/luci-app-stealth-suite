# Compatibility policy

Compatibility is capability-based, not a blanket claim for every OpenWrt derivative. A resolver is supported only when its exact integration path is detected and a safe apply/restart/disable path is tested. Use the resolver parser for candidate validation where one exists. If a resolver has no documented non-starting parser check, use a narrow generated-rule validator and runtime verification, publish that limitation, and require a live DNS-query test before production support is claimed.

## Implemented in this development snapshot

| Capability | Current state |
|---|---|
| POSIX shell / BusyBox-style processing | Implemented; host and BusyBox ash/awk suites are included |
| Standard dnsmasq `address` and `server` directives | Implemented; no custom dnsmasq extension, nftset or ipset required |
| OpenWrt `/etc/config/dhcp` dnsmasq section | Implemented for one unambiguous section; multi-instance systems require an explicit validated section |
| Configured/default dnsmasq `confdir` | Implemented without changing the existing UCI option or include paths |
| IPv4 null-address blocking | Implemented |
| IPv6 null-address blocking | Conditional on the selected dnsmasq binary reporting IPv6 support and the option being enabled |
| OpenWrt UCI-managed Unbound extension adapter | Implemented for the OpenWrt `unbound_ext.conf` generator layout described below; host lifecycle mock and real `unbound-checkconf` CI test included; DNSSEC validator/module/trust-anchor configuration is reported separately and still needs live signed/bogus query verification |
| OpenWrt SmartDNS | Capability-limited adapter implemented; host-mocked lifecycle tests; real SmartDNS parser/runtime query test still pending |
| SmartDNS + Unbound on separate ports | Not implemented; documented as a future opt-in chain with loopback listeners, loop prevention, per-domain validation-path reporting and an atomic dual-service rollback gate |
| CNAME-target filtering | Not implemented. `stealth-adblock status` distinguishes the current resolver adapters: dnsmasq/SmartDNS do not inspect upstream CNAME targets; Unbound local-zone interaction remains unverified pending a live CNAME-chain test |
| DNS backup/restore | Implemented for version 1 DNS archives; host/BusyBox tests cover checksums, unsafe paths/types, size limits, semantic source validation and rollback; LuCI transfer still needs target validation |
| Core backup/restore | Added as a separate version 1 core-UCI archive; only `/etc/config/stealth-suite` is restored, after checksum/UCI/device-label validation and a pre-restore checkpoint; imported activation switches are disabled; external package config is excluded |
| Network topology audit | Implemented read-only; host/BusyBox fixtures cover IPv4 DNS option 6, RA/DHCPv6 and dnsmasq inventory; no network/firewall settings are written |
| Device inventory | Read-only DHCPv4 lease, IPv4/IPv6 neighbor, Wi-Fi station and administrator MAC-label join; IPv4 `/proc/net/arp` fallback when `ip neigh` is unavailable; POSIX/BusyBox fixtures pass | Presence confidence is evidence-based only; caches can be stale, MAC/IP are not identity proof, and policy enforcement/history remain unimplemented |
| OpenWrt SDK CI | Workflow added for OpenWrt 25.12.6 ramips/mt7620; first successful workflow run and resulting APK/IPK artifacts are still pending |
| APK packaging metadata | OpenWrt package Makefiles provided; actual target build not yet run |
| IPK packaging | Same source package Makefiles; actual target build not yet run |
| Scheduled refresh | BusyBox/OpenWrt crond with a managed `/etc/crontabs/root` block; unrelated entries preserved and `cron.update` queues an immediate root crontab reload |
| WAN-gated refresh | Optional; uses `ifstatus` and a configurable logical interface |
| Feed update history | Local source-level outcomes only; capped and retention-controlled; no query names or feed URL history |
| Boot refresh | One-shot procd job applies cached rules first, then performs an optional delayed refresh sequentially |
| HTTPS feeds | Requires a working TLS-capable downloader and CA trust on the target |
| DoH/DoT/DoQ network enforcement | Not implemented |
| Per-network/per-device profiles | Not implemented |
| Unbound aggregate query/cache/NXDOMAIN counters | Optional; uses `unbound-control stats_noreset` only when administrator has already enabled its control interface |
| Dedicated blocked-query counts | Not available from the supported adapters; NXDOMAIN is not treated as a block count |
| dnsmasq query counters | Not exposed by this standard adapter; UI reports unavailable |
| Per-device query counters | Not implemented; no reliable attribution is claimed |
| Browser URL/cosmetic filtering | Not implemented; intended as a separate optional client-side component |

## Firmware build and package validation

The repository now includes `.github/workflows/openwrt-sdk.yml`, which downloads the official OpenWrt 25.12.6 `ramips/mt7620` SDK, verifies its pinned SHA-256, installs the LuCI feed, and attempts to compile the engine, LuCI and convenience meta-packages. This is a CI build target, not a declaration that the packages are compatible with X-WRT. The workflow must complete and produce all three artifacts before the OpenWrt SDK build is considered validated. X-WRT buildroot/SDK validation is separate: the X-WRT package ABI, package manager metadata, kernel/build version, and actual resolver integration must match the intended router firmware. Do not install either artifact on the MIR3 until the exact firmware/buildroot match and live-router tests are complete.

## dnsmasq runtime detection

Before applying, the engine checks:

- dnsmasq executable and version/build feature output;
- UCI availability and `/etc/config/dhcp` structure;
- number of configured dnsmasq instances;
- optional explicit dnsmasq UCI section selector; selected section must exist and have type `dnsmasq`;
- selected section's DNS listening port (unset means the standard dnsmasq default, 53);
- selected section's configured `confdir` or the OpenWrt init-script default for that section;
- presence of the dnsmasq service reload action;
- `dnsmasq --test` support;
- optional IPv6 build feature;
- downloader and checksum capabilities needed by configured feeds.

It refuses ambiguous or unsafe configurations and leaves the prior managed fragment untouched. With multiple dnsmasq instances, the administrator must select the exact instance serving the target clients. A secondary dnsmasq on port 1053 behind another resolver is not mistaken for the client-facing resolver.

## Unbound runtime detection and boundary

The Unbound adapter is **not** a generic arbitrary-Unbound adapter. It supports the OpenWrt packages integration only when all of the following are verified:

- `/etc/init.d/unbound` exists and the service is enabled and running;
- `unbound-checkconf` is available;
- `/usr/lib/unbound/defaults.sh` and `/usr/lib/unbound/unbound.sh` expose the expected `UB_EXT_CONF` / `include:` integration;
- the UCI-managed Unbound instance is not in `manual_conf` mode;
- its configured listener port is 53;
- the active generated config passes `unbound-checkconf`;
- `/etc/unbound/unbound_ext.conf` is a regular non-symlink file or can be safely created.

The OpenWrt package's current generator sets `UB_EXT_CONF` to `/var/lib/unbound/unbound_ext.conf`, copies `/etc/unbound/*.conf` into `/var/lib/unbound`, and conditionally includes that extension in the generated configuration. Stealth Suite edits only its own marked block in `/etc/unbound/unbound_ext.conf`, validates candidate syntax, restarts Unbound, and verifies that the runtime copy matches the persistent file. Administrator-owned content is preserved. If the extension file did not previously exist, disable leaves an empty extension file so the package's `/var/lib/unbound` copy step cannot leave a stale tmpfs copy active across restarts.

Unbound configuration uses repeated `server:` clauses and `local-zone` rules. Block rules use `always_nxdomain`; allow exceptions use `transparent`. Parent/child behavior follows Unbound's local-zone matching rules and is verified through a real parser test plus a mocked lifecycle test. Manual Unbound configurations, custom unrelated generators, non-standard client-facing ports, and unverified layouts are refused rather than guessed.

The OpenWrt package UCI template exposes `validator` as a boolean and currently documents its default as `0`. Stealth Suite therefore reports the UCI validator option, the generated `module-config` validator module and the configured trust-anchor file separately. A present module and anchor are only configuration evidence; DNSSEC must be tested against a known-valid signed name and a deliberately bogus signed name on the actual router before being called verified. See [the resolver guide](resolver-comparison.md).


## SmartDNS runtime detection and boundary

The SmartDNS adapter is deliberately limited to the standard OpenWrt package integration. It does not treat the presence of a `smartdns` executable as sufficient. Before application it requires:

- the SmartDNS init script to match the known OpenWrt integration that generates `/var/etc/smartdns/smartdns.conf` and includes `/etc/smartdns/custom.conf` through `conf-file`;
- exactly one UCI `smartdns` instance, enabled and running, listening on port 53;
- `auto_set_dnsmasq=1`;
- exactly one configured dnsmasq DHCP frontend with its DNS port set to `0`, as performed by the standard SmartDNS handoff;
- a configured IPv4 `network.lan.ipaddr` and a matching `6,<router-address>` DHCP option in `dhcp.lan`;
- no explicit `dhcp.lan.dns` list, and no odhcpd relay/hybrid mode that could advertise upstream IPv6 DNS;
- when RA RDNSS and/or DHCPv6 DNS is enabled, odhcpd's default local DNS announcement and SmartDNS `ipv6_server=1` must both be active; otherwise the adapter reports IPv6 handoff as `not-advertised` rather than claiming dual-stack coverage; and
- a readable generated SmartDNS configuration containing the expected `custom.conf` include; and
- a regular, non-symlink custom configuration file (or a path that can safely be created).

It edits only a marker-delimited block in `/etc/smartdns/custom.conf`; administrator-owned content outside that block is preserved. It does not change DHCP, firewall, interface, or SmartDNS UCI settings. This adapter therefore does not claim support for custom multi-LAN/DHCP layouts, multiple SmartDNS instances, alternate ports, custom IPv6 DNS lists, odhcpd relay/hybrid modes, or manual DNS handoffs. The status output distinguishes verified IPv6 DNS handoff from `not-advertised`; an IPv4 DHCP handoff alone is not presented as proof that IPv6 clients use the router resolver.

The generated rules use SmartDNS native `address` directives: blocks use `address /domain/#` for A+AAAA or `address /domain/#4` for A-only; allow exceptions use `address /domain/-` to pass the name to upstream resolution. SmartDNS's `-` rule sets an ignore-address flag which is accumulated during suffix matching. As a result, an allowed parent domain could mask a more-specific blocked descendant. The adapter detects and rejects any compiled policy containing an allowed ancestor with a blocked descendant rather than silently weakening the child block. Use dnsmasq or Unbound for such nested policies.

SmartDNS does not expose a documented non-starting syntax-check mode in the supported OpenWrt build. The adapter checks the narrow grammar it emits, applies atomically, restarts SmartDNS, and verifies that the process and generated include are present. This is not equivalent to a resolver parser test or a live DNS-policy query. The current lifecycle test mocks these operations; real SmartDNS parser, DNS response, IPv4/IPv6 DHCP/RA delivery, disable and rollback tests remain a release gate. Relevant upstream implementation references reviewed: [OpenWrt SmartDNS package/init integration](https://github.com/openwrt/packages/tree/master/net/smartdns), [SmartDNS configuration examples](https://github.com/pymumu/smartdns/blob/master/etc/smartdns/smartdns.conf), [address-rule parser](https://github.com/pymumu/smartdns/blob/master/src/dns_conf/address.c), and [suffix-rule processing](https://github.com/pymumu/smartdns/blob/master/src/dns_server/rules.c).

## Resolver combination boundary

The current adapter selector activates one client-facing resolver only. It does not automatically configure SmartDNS to forward to Unbound, nor Unbound to forward to SmartDNS. A dual-service chain must use separate loopback listeners, verify the route direction and prevent circular forwarding; it must also distinguish queries that pass through Unbound's validator from SmartDNS domains routed directly to another upstream. This is not implemented. Refer to [the resolver comparison](resolver-comparison.md) for the candidate topology and low-resource acceptance gates.

## Release claims

Do not publish a target as supported until build/install/upgrade/disable/uninstall tests pass on that firmware and resolver combination. Package format alone does not prove kernel or firmware ABI compatibility. Host mocks and parser tests are useful checks, not substitutes for live-router tests.

## Optional Unbound aggregate statistics

The statistics module is disabled by default. When enabled, it uses `unbound-control stats_noreset` against the active generated Unbound configuration only if the administrator has already configured and enabled Unbound's control interface, including its required control key/certificate setup. It never creates control keys, changes `control-enable`, enables query logging, or sends counters off-router. The adapter exposes Unbound's total-query, cache-hit, cache-miss, general NXDOMAIN and uptime counters.

These counters are cumulative since the Unbound process start or its last reset. Historical snapshots are scheduled at a configurable whole-hour interval (1, 2, 3, 4, 6, 12 or 24 hours), retain aggregate values only, and are capped at 720 rows and 30 days. Pausing feed updates does not suppress an enabled statistics schedule; disabling protection removes all Stealth Suite scheduled jobs.

The adapter does not report `blocked_queries`: Unbound's general NXDOMAIN counter includes naturally nonexistent names and is not a dedicated local-zone policy-hit counter. Standard dnsmasq query counters and per-device attribution are likewise not available through this implementation. The UI leaves these values unavailable instead of estimating them.

Scheduler cadence: sub-hour intervals must divide evenly into 60 minutes, and whole-hour intervals must divide evenly into 24 hours. Unsupported intervals are rejected rather than approximated.

## Shared core and optional subsystem discovery

`stealth-suite-core` is architecture-independent POSIX shell and depends only on UCI at package level. It does not require nftables, fw4, iproute2, PBR, mwan3/mwan4, `iw`, `iwinfo`, `tc`, CrowdSec or a particular DNS resolver. Optional capabilities are checked when their diagnostics run. A detected executable/package means only that the component is present; it does not prove that its kernel modules, service, configuration mode or API are usable.

The current `multiwan inspect` command is read-only. It distinguishes the community nftables mwan3 line when both its installed ucode library and nftables skeleton markers are present; otherwise it labels the package as legacy/custom or unknown rather than assuming that every `mwan3` package is the same implementation. It inventories PBR core and `luci-app-pbr` separately and reads the configured UCI section types for mwan3/mwan4. These fingerprints do not prove feed origin, exact upstream commit, a running service or PBR adapter compatibility. Before exposing write operations, an adapter must additionally verify feed origin, version/commit, firmware family, running state, mark masks, route-table ownership and service API behavior. Both mwan3 and mwan4 installed together are reported as a conflict; Stealth Suite does not coordinate writes in that state.

The tunables CLI also provides a bounded read-only dynamic catalogue. `stealth-suite tunables catalog all 500` discovers existing `/proc/sys` files, loaded module parameter files, selected network queue attributes and `/proc/cmdline`. A prefix such as `net.ipv4` narrows sysctl results. The catalogue shows current values and a filesystem writability hint only; it does not expose generic write controls. The only writable tunables remain the six explicitly validated global sysctls described below.

The managed tunables subset uses only six explicitly allowlisted global Linux sysctls. It requires a writable `sysctl` utility and creates the owned file `/etc/sysctl.d/99-stealth-suite-managed.conf`. It will not overwrite an existing file that lacks its exact Stealth Suite ownership marker. It keeps persistent original-value state under `/etc/stealth-suite/` and restores only while the live value still matches the recorded managed value. The wider dynamic catalogue and NIC/module tuning are not yet supported.
