# Starter feed provenance (reviewed 2026-12-28)

The package contains only source metadata; it does not bundle third-party feed data.
Two sources are enabled by default; global protection remains disabled until the
administrator enables it. A third, DoH-only endpoint source is shipped disabled and
must be explicitly selected by an administrator.

| Name | URL | Category | Upstream format/coverage | Default | License |
|---|---|---|---|---|---|
| HaGeZi Multi LIGHT | `https://raw.githubusercontent.com/hagezi/dns-blocklists/main/adblock/light.txt` | Ads | Adblock domain rules; ads, trackers, metrics, telemetry and some badware | Enabled | GPL-3.0 (upstream repository) |
| HaGeZi Threat Intelligence Feeds - Mini | `https://raw.githubusercontent.com/hagezi/dns-blocklists/main/adblock/tif.mini.txt` | Threat intelligence | Adblock domain rules; phishing and malware domains | Enabled | GPL-3.0 (upstream repository) |
| HaGeZi Encrypted DNS Bypass - DoH only | `https://raw.githubusercontent.com/hagezi/dns-blocklists/main/adblock/doh.txt` | Encrypted DNS | Adblock domain rules for known DoH resolver endpoints; it does not cover direct-IP use or inspect traffic payloads | **Disabled (opt-in)** | GPL-3.0 (upstream repository) |

Upstream project and license: https://github.com/hagezi/dns-blocklists

The DoH-only source is deliberately disabled by default because enabling it can block
clients' use of listed DoH providers. It is a domain-endpoint denylist, not an IP
firewall or payload detector; hard-coded/direct-IP endpoints and unknown providers
remain uncovered. It is not a complete bypass-prevention feature and should be combined
with separately scoped DNS redirection and DoT/DoQ firewall policies where appropriate.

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
