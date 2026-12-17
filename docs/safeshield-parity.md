# SafeShield feature parity matrix

SafeShield is a functional reference only. Its GPL-3.0-or-later source is not copied into this MIT project. External feed data keeps its own license and attribution.

| SafeShield capability | Stealth Suite status | Notes |
|---|---|---|
| DNS ad-domain blocking | Implemented (first increment) | dnsmasq adapter |
| Tracking-domain blocking | Implemented through feeds | Category metadata is source-managed |
| Phishing/malware domain blocking | Implemented through feeds | No feed data bundled by default |
| Multiple feeds | Implemented | UCI source sections; only enabled sources contribute rules; disabled/deleted caches are pruned after successful apply |
| Block/allow feed action | Implemented | Per-source action plus basic AdBlock exceptions |
| SHA-256 verification | Implemented when digest supplied | Requires a SHA-256 utility |
| Normalization/deduplication | Implemented | Domain, hosts and basic AdBlock syntax |
| Local allow/block | Implemented in CLI and LuCI | Local files; validated CBI add/remove actions |
| Temporary exceptions | Implemented in CLI and LuCI | Temporary allow with selectable 1h/24h/7d or permanent lifetime |
| Parent/child policy | Implemented | More-specific dnsmasq domain rule wins; priority resolves same-domain conflict |
| Enable/disable | Implemented | CLI and LuCI actions call the engine; managed fragment only |
| Manual refresh | Implemented | CLI and LuCI action |
| Scheduled refresh | Implemented (host-tested) | Managed crontab block; existing administrator entries are preserved |
| Refresh on boot | Implemented (host-tested; target test pending) | One sequential one-shot procd job applies cached policy before optional delayed refresh; no cron @reboot dependency |
| Boot delay/interval | Implemented (host-tested; target test pending) | Boot delay is bounded; cron supports sub-hour intervals dividing 60, whole hours and daily refresh |
| Optional WAN requirement | Implemented (host-tested path) | Optional `ifstatus` check using configured logical interface; target-device test pending |
| Pause/resume | Implemented | Stops scheduler/feed refresh; active rules remain enforced |
| Download timeout/retries | Implemented | Detected downloader |
| Source health/history | Implemented (basic history) | Latest per-source outcome plus a capped, retention-controlled source-level history; detailed diagnostics planned |
| Candidate validation | Implemented | `dnsmasq --test` |
| Atomic activation/rollback | Implemented | Fragment backup and rollback command |
| Query/block counters | Not implemented | Dashboard explicitly reports unavailable until a real metrics adapter is available |
| Historical/hourly DNS statistics | Not implemented | Feed update history exists; DNS query history requires a separate metrics adapter |
| Per-device statistics | Not implemented | Requires reliable resolver client attribution |
| LuCI dashboard | Initial interface implemented | Status/source/local-rule pages, working engine actions, async refresh output and resource/schedule controls; statistics and advanced dashboards remain planned |
| Hub/device credential dependency | Removed | No cloud registration |
| Hub artifact API | Removed | User-managed UCI feeds |
| Custom dnsmasq extension | Removed | Standard directives |

The dnsmasq adapter supports an automatically selected single instance or an explicitly selected instance in a multi-instance router; the selected instance must serve client DNS on port 53. The parity matrix must be updated when implementation and tests change. “Implemented” in this table means host-side tests exist; it does not mean the package has passed a real firmware test.
