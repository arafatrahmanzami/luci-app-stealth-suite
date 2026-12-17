# Starter feed provenance (reviewed 2026-12-17)

The package contains only source metadata; it does not bundle third-party feed data.
The initial UCI configuration preconfigures two feed records. They are enabled as
sources, but global protection remains disabled until the administrator enables it.

| Name | URL | Category | Source license/terms reviewed |
|---|---|---|---|
| Block List Project Ads | `https://blocklistproject.github.io/Lists/ads.txt` | Ads | Project root `LICENSE` is Unlicense; feed README describes project as free/open-source |
| Block List Project Phishing | `https://blocklistproject.github.io/Lists/phishing.txt` | Phishing | Feed header identifies MIT |

Upstream projects:

- https://github.com/blocklistproject/Lists
- https://github.com/blocklistproject/Lists/blob/main/LICENSE

The feed data is downloaded directly from upstream at runtime. The project does not
copy or redistribute the feed contents. Upstream lists can change; administrators
should review each source and its current license/terms before enabling it in a
commercial or sensitive environment. A feed's license does not establish its
accuracy or guarantee that every domain is malicious.
