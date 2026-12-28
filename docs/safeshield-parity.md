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
| Query counters | Partial | Optional Unbound aggregate total-query/cache counters require an already enabled `unbound-control` interface. dnsmasq provides current-log-ring requester-IP observations and bounded, deduplicated history only when the administrator has already enabled `logqueries=1`; these are not complete DNS counters and can be truncated by the log ring |
| Dedicated block counters | Partial | Unbound reports RPZ NXDOMAIN + NODATA + DROP totals when `unbound-control stats_noreset` exposes all actions. dnsmasq r25 adds a persisted aggregate for `config domain is 0.0.0.0/::` replies matching an active Suite-owned sinkhole rule, but only when `statistics_enabled=1` and administrator-enabled `logqueries=1` are active. Persistence stores epoch + salted SHA-256 event metadata fingerprints (no domains or clear client addresses), deduplicates overlapping ring snapshots, applies 1–30 day retention and caps at 50,000 rows. The current-ring scan is bounded to 4096 events/16384 suffix rules. This remains partial evidence; exclusive attribution is not proven, ordinary NXDOMAIN is not a block, and SmartDNS block hits are not counted. |
| Historical DNS statistics | Partial | Optional Unbound aggregate snapshots plus dnsmasq requester-IP aggregates and salted sinkhole-response fingerprints; default off, privacy-limited and bounded by retention. DNS names are not stored. |
| Per-device statistics | Partial | dnsmasq query observations aggregate requester IPs with bounded retention when statistics are enabled and the administrator has enabled `logqueries=1`. Optional device identity correlation joins unexpired DHCPv4 leases and current IPv6 neighbor `lladdr` entries and is best-effort only; stale/missing leases/neighbors, IP reuse and MAC randomization prevent stable or authenticated identity. Queried domains are not stored. Unbound still exposes no per-device counters. |
| LuCI dashboard | Initial interface implemented | Status/source/local-rule pages, engine actions, async refresh output, resource/schedule controls and Backup / Restore page; full analytics remain planned |
| Configuration backup/restore | Implemented (version 1) | Includes feed settings, normalized caches and local rules; SHA-256 and archive validation; preserves live resolver enable/pause/selection state and active resolver fragment; unknown future formats rejected; LuCI transfer still needs target validation |
| Network topology diagnostics | Implemented (read-only) | Lists network, DHCP/RA and dnsmasq handoff; it does not enforce per-network profiles |
| Encrypted DNS controls | Partial: routed and bridge port guards | Routed client ingress/router-output can select TCP/853, UDP/853 and extra TCP/UDP destination ports; separate bridge-forward rules target explicit TCP/UDP ports on verified bridge ports. Network DNS Audit reports configuration and Suite-owned bridge counters. HTTPS DoH payloads and VPN tunnels are not identified; port-443 guards also affect ordinary HTTPS/QUIC |
| Hub/device credential dependency | Removed | No cloud registration |
| Hub artifact API | Removed | User-managed UCI feeds |
| Custom dnsmasq extension | Removed | Standard directives only |

Per-network profiles and comprehensive DoH/DoT/DoQ enforcement are not implemented. Basic browser URL-path and cosmetic CSS filtering is provided only by the separate optional Chromium companion; it is not part of the router package and does not replace DNS/firewall controls. Routed standard/extra-port and bridge-forward selectors are opt-in broad port matches; Network DNS Audit reports UCI intent plus exact Suite-owned firewall/bridge counters when available but does not inspect payloads or prove every client uses the intended resolver.

“Implemented” means the relevant host-side tests and resolver syntax checks exist. It does not mean the package has passed a real firmware, LAN traffic or performance test.
