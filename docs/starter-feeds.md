# Starter feed provenance (reviewed 2026-12-17)

The package contains only source metadata; it does not bundle third-party feed data.
Two sources are enabled by default, but global protection remains disabled until
the administrator enables it. These were chosen to fit the first release's bounded
low-resource defaults while providing advertising/tracking coverage and a separate
threat-intelligence feed.

| Name | URL | Category | Upstream format/coverage | License |
|---|---|---|---|---|
| HaGeZi Multi LIGHT | `https://raw.githubusercontent.com/hagezi/dns-blocklists/main/adblock/light.txt` | Ads | Adblock domain rules; ads, trackers, metrics, telemetry and some badware | GPL-3.0 (upstream repository) |
| HaGeZi Threat Intelligence Feeds - Mini | `https://raw.githubusercontent.com/hagezi/dns-blocklists/main/adblock/tif.mini.txt` | Threat intelligence | Adblock domain rules; a size-optimized threat feed including phishing and malware domains | GPL-3.0 (upstream repository) |

Upstream project and license: https://github.com/hagezi/dns-blocklists

The default source files are fetched at runtime from upstream. They are not copied
into or redistributed with this package. Their licenses apply to the feed data and
any separate redistribution of that data; they do not change the license of the
independently implemented Stealth Suite software. Upstream contents and sizes change
over time. The engine enforces 4 MiB per-source, 8 MiB aggregate normalized-cache,
250,000 active-rule and 32-enabled-source defaults; adjust these bounds only after
considering available RAM, temporary storage and DNS resolver capacity.

Administrators should review each source's current license, coverage and update
behavior before using it in a commercial or sensitive environment. A feed's
license does not establish its accuracy or guarantee that every listed domain is
malicious.
