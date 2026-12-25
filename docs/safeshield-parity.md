# SafeShield feature parity matrix

SafeShield is a functional reference only. Its GPL-3.0-or-later source is not copied into this MIT project. External feed data keeps its own license and attribution.

| SafeShield capability | Stealth Suite status | Notes |
|---|---|---|
| DNS ad-domain blocking | Implemented (development) | dnsmasq and detected OpenWrt UCI-managed Unbound; constrained OpenWrt SmartDNS adapter |
| Tracking-domain blocking | Implemented through feeds | Category metadata is source-managed |
| Phishing/malware domain blocking | Implemented through feeds | No feed data bundled by default |
| Multiple feeds | Implemented | UCI source sections; only enabled sources contribute rules |
| Block/allow feed action | Implemented | Per-source action plus basic AdBlock exceptions |
| SHA-256 verification | Implemented when digest supplied | Requires a SHA-256 utility |
| Normalization/deduplication | Implemented | Domain, hosts and basic AdBlock syntax |
| Local allow/block | Implemented in CLI and LuCI | Local files; validated CBI add/remove actions |
| CNAME-target domain blocking | Partial: implemented for constrained UCI-managed Unbound via RPZ | Live host integration verifies recursive CNAME-target blocking and exact `rpz-passthru` allow exceptions. dnsmasq and SmartDNS adapters do not inspect CNAME targets |
| Temporary exceptions | Implemented in CLI and LuCI | Temporary allow with selectable 1h/24h/7d or permanent lifetime |
| Parent/child policy | Implemented with resolver-specific guard | dnsmasq/Unbound preserve more-specific exceptions; SmartDNS rejects allow-ancestor/block-descendant policies that its suffix ignore flags cannot represent safely |
| Enable/disable | Implemented | CLI and LuCI actions call the engine |
| Manual refresh | Implemented | CLI and LuCI action; LuCI refresh starts a background job |
| Scheduled refresh | Implemented (host-tested) | Managed crontab block; existing administrator entries preserved |
| Refresh on boot | Implemented (host-tested; target test pending) | One sequential one-shot procd job applies cached policy before optional delayed refresh |
| Boot delay/interval | Implemented (host-tested; target test pending) | Bounded delay; cron supports representable intervals only |
| Optional WAN requirement | Implemented (host-tested path) | Optional `ifstatus` check using configured logical interface; target-device test pending |
| Pause/resume | Implemented | Stops scheduler/feed refresh; active rules remain enforced |
| Download timeout/retries | Implemented | Detected downloader |
| Source health/history | Implemented (basic history) | Source-level outcome/count history; detailed per-source event diagnostics are not retained |
| Effective rule provenance | Implemented on demand | `explain DOMAIN` identifies the exact/parent rule and winning feed/local source IDs; queried hostnames are not written to history |
| Candidate validation | Implemented with adapter-specific guarantees | `dnsmasq --test`, `unbound-checkconf`, and a pinned SmartDNS parser plus live loopback UDP/TCP A/AAAA query matrix pass host CI. The test covers `#` full-family NXDOMAIN/SOA, `#4`/`#6` family-specific NOERROR/SOA, `-` allow/pass-through and upstream-bypass prevention. Target DHCP/RA handoff and resource tests remain open |
| Atomic activation/rollback | Implemented | Resolver-specific fragment backup, last-good and rollback |
| Query counters | Partial | Optional Unbound aggregate total-query/cache counters require an already enabled `unbound-control` interface; standard dnsmasq counters unavailable |
| Dedicated block counters | Not implemented | NXDOMAIN totals are not equivalent to ad-block hits; UI reports unavailable |
| Historical DNS statistics | Partial | Optional cumulative Unbound counter snapshots; aggregate values only, default off |
| Per-device statistics | Not implemented | Requires reliable resolver client attribution |
| LuCI dashboard | Initial interface implemented | Status/source/local-rule pages, engine actions, async refresh output, resource/schedule controls and Backup / Restore page; full analytics remain planned |
| Configuration backup/restore | Implemented (version 1) | Includes feed settings, normalized caches and local rules; SHA-256 and archive validation; preserves live resolver enable/pause/selection state and active resolver fragment; unknown future formats rejected; LuCI transfer still needs target validation |
| Network topology diagnostics | Implemented (read-only) | Lists network, DHCP/RA and dnsmasq handoff; it does not enforce per-network profiles |
| Encrypted DNS controls | Partial: optional standard-port guard | Routed clients on one selected interface group can be blocked from TCP/853 and/or UDP/853; HTTPS-based DoH, alternate ports, VPN tunnels, bridged traffic and router-originated requests are not covered |
| Hub/device credential dependency | Removed | No cloud registration |
| Hub artifact API | Removed | User-managed UCI feeds |
| Custom dnsmasq extension | Removed | Standard directives only |

Per-network profiles and DoH/DoT/DoQ enforcement are not yet implemented; the Network DNS Audit page is diagnostic only. The dnsmasq adapter supports an automatically selected single instance or an explicitly selected instance in a multi-instance router; the selected instance must serve client DNS on port 53. The Unbound adapter supports only the OpenWrt UCI-managed generator that copies `unbound_ext.conf` into `/var/lib/unbound`; it does not support `manual_conf` mode or arbitrary Unbound installations. The SmartDNS adapter is limited to the OpenWrt package `custom.conf` include and standard single-LAN DHCP handoff; it requires SmartDNS port 53, exactly one service instance, `auto_set_dnsmasq=1`, the primary dnsmasq DNS port set to 0, and DHCP advertising the router LAN address. It separately verifies IPv6 DNS announcement only for standard odhcpd local RA/DHCPv6 server modes with SmartDNS IPv6 listening enabled; custom DNS lists and relay/hybrid modes are refused. It also refuses any policy with an allowed ancestor and blocked descendant, because SmartDNS suffix ignore flags can mask that child block. The pinned SmartDNS binary is checked with a loopback-only fake upstream: real UDP/TCP A/AAAA requests verify full-family `#` blocking (NXDOMAIN+SOA), family-specific `#4`/`#6` behavior (NOERROR+SOA), pass-through rules and no upstream leakage for blocked names. The host check passes; target DHCP/RA client delivery and resource tests remain release gates.

“Implemented” means the relevant host-side tests and resolver syntax checks exist. It does not mean the package has passed a real firmware, LAN traffic or performance test.
