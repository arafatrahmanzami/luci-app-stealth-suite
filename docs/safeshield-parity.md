# SafeShield feature parity matrix

SafeShield is a functional reference only. Its GPL-3.0-or-later source is not copied into this MIT project. External feed data keeps its own license and attribution.

| SafeShield capability | Stealth Suite status | Notes |
|---|---|---|
| DNS ad-domain blocking | Implemented (development) | dnsmasq and detected OpenWrt UCI-managed Unbound adapters |
| Tracking-domain blocking | Implemented through feeds | Category metadata is source-managed |
| Phishing/malware domain blocking | Implemented through feeds | No feed data bundled by default |
| Multiple feeds | Implemented | UCI source sections; only enabled sources contribute rules |
| Block/allow feed action | Implemented | Per-source action plus basic AdBlock exceptions |
| SHA-256 verification | Implemented when digest supplied | Requires a SHA-256 utility |
| Normalization/deduplication | Implemented | Domain, hosts and basic AdBlock syntax |
| Local allow/block | Implemented in CLI and LuCI | Local files; validated CBI add/remove actions |
| Temporary exceptions | Implemented in CLI and LuCI | Temporary allow with selectable 1h/24h/7d or permanent lifetime |
| Parent/child policy | Implemented | More-specific child policy overrides broad parent; resolver-specific behavior is syntax checked |
| Enable/disable | Implemented | CLI and LuCI actions call the engine |
| Manual refresh | Implemented | CLI and LuCI action; LuCI refresh starts a background job |
| Scheduled refresh | Implemented (host-tested) | Managed crontab block; existing administrator entries preserved |
| Refresh on boot | Implemented (host-tested; target test pending) | One sequential one-shot procd job applies cached policy before optional delayed refresh |
| Boot delay/interval | Implemented (host-tested; target test pending) | Bounded delay; cron supports representable intervals only |
| Optional WAN requirement | Implemented (host-tested path) | Optional `ifstatus` check using configured logical interface; target-device test pending |
| Pause/resume | Implemented | Stops scheduler/feed refresh; active rules remain enforced |
| Download timeout/retries | Implemented | Detected downloader |
| Source health/history | Implemented (basic history) | Source-level outcome/count history; detailed per-domain diagnostics are not retained |
| Candidate validation | Implemented | `dnsmasq --test` or `unbound-checkconf` depending on selected adapter |
| Atomic activation/rollback | Implemented | Resolver-specific fragment backup, last-good and rollback |
| Query counters | Partial | Optional Unbound aggregate total-query/cache counters require an already enabled `unbound-control` interface; standard dnsmasq counters unavailable |
| Dedicated block counters | Not implemented | NXDOMAIN totals are not equivalent to ad-block hits; UI reports unavailable |
| Historical DNS statistics | Partial | Optional cumulative Unbound counter snapshots; aggregate values only, default off |
| Per-device statistics | Not implemented | Requires reliable resolver client attribution |
| LuCI dashboard | Initial interface implemented | Status/source/local-rule pages, engine actions, async refresh output and resource/schedule controls; full analytics and backup/restore remain planned |
| Hub/device credential dependency | Removed | No cloud registration |
| Hub artifact API | Removed | User-managed UCI feeds |
| Custom dnsmasq extension | Removed | Standard directives only |

The dnsmasq adapter supports an automatically selected single instance or an explicitly selected instance in a multi-instance router; the selected instance must serve client DNS on port 53. The Unbound adapter supports only the OpenWrt UCI-managed generator that copies `unbound_ext.conf` into `/var/lib/unbound`; it does not support `manual_conf` mode or arbitrary Unbound installations. SmartDNS is not yet supported for enforcement.

“Implemented” means the relevant host-side tests and resolver syntax checks exist. It does not mean the package has passed a real firmware, LAN traffic or performance test.
