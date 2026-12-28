# Stealth Suite Browser Companion

An optional Manifest V3 Chromium companion for local URL and cosmetic filtering. It is separate from the OpenWrt router packages and does not add CPU, RAM, flash or network services to the router.

## Scope

- Domain blocking and domain exceptions using the browser's declarative network request engine.
- Anchored URL-path blocking using the `||hostname^` / `||hostname/` filter form.
- Domain-scoped CSS cosmetic selectors. Invalid selectors are ignored individually; selectors cannot provide scripts or CSS declarations.
- Local JSON import/export and browser-profile storage.
- No request interception, browsing-history permission, webRequest listener, external list downloader, telemetry endpoint or remote account.

The browser's declarative rule engine evaluates network rules without exposing request contents to this extension. The `declarativeNetRequest` permission is required for blocking across sites. Cosmetic rules request optional site access only for domains named in the cosmetic policy. The user can decline cosmetic access; network rules remain available.

## Supported browser

Chromium Manifest V3, Chrome 121 or later. The extension is not currently certified for Firefox, Safari, mobile browsers or managed enterprise policy environments.

## Install for development

1. Open `chrome://extensions` in a supported Chromium browser.
2. Enable Developer mode.
3. Select **Load unpacked** and choose this directory.
4. Open the extension's **Details → Extension options** page.
5. Import or edit a JSON policy, set `enabled` to `true`, then select **Validate and save**.

Network rules start disabled. The extension does not fetch any feeds. Import only rulesets you trust. The extension's JSON is local to the browser profile and is not synchronized to the router.

## Policy format

```json
{
  "version": 1,
  "enabled": true,
  "blockDomains": ["ads.example.org"],
  "allowDomains": ["trusted.example.org"],
  "blockUrlFilters": ["||example.org^/advertising/*"],
  "cosmetic": [
    { "domain": "news.example.org", "selectors": [".ad-slot", "#sponsor"] }
  ]
}
```

- `blockDomains`: blocks all network requests to the domain and its subdomains.
- `allowDomains`: allows requests to the domain and its subdomains against domain block rules.
- `blockUrlFilters`: anchored host/path filters. These rules have the highest priority, so a path block still applies within an allowed domain.
- `cosmetic`: hides matching CSS selectors only on the named domain and its subdomains.

All fields are optional except the overall object. Unknown fields, duplicate entries, malformed hostnames, unanchored URL filters and unsafe CSS syntax are rejected. Limits are intentionally bounded: at most 4,500 network rules, 1,500 entries per domain list, 1,500 URL filters, 500 cosmetic domains and 3,000 CSS selectors. DNR rules are replaced atomically within the extension-owned ID range.

## Privacy and limitations

The extension stores only its policy in `chrome.storage.local`. It does not record visited pages, URLs, domains encountered, request bodies, query strings or per-site browsing history. It does not request the `history`, `webRequest` or `declarativeNetRequestFeedback` permissions, so it does not expose matched-request counters. CSS cosmetic filtering is a simple selector subset, not a complete EasyList/uBlock procedural-filter engine. It does not inspect HTTPS payloads, bypass VPNs, filter non-browser applications or force browser DNS to use Stealth Suite.

Browser rules are independent of router DNS rules. A browser exception does not alter the router's DNS/firewall policy, and router policy does not synchronize automatically into this companion.

## Tests

Run from the repository root:

```sh
node --test clients/stealth-suite-browser/tests/*.test.mjs
```
