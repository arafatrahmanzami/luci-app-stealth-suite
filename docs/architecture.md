# Architecture

## Core flow

1. Read UCI source records.
2. Fetch each enabled feed into a bounded staging file.
3. Verify optional SHA-256, normalize supported syntax and enforce entry/size limits.
4. Atomically replace that source's normalized cache only after successful validation.
5. Merge local and cached remote rules.
6. Resolve same-domain conflicts by source tier; allow/block rules for more-specific domains are emitted independently so dnsmasq's suffix specificity supports child exceptions.
7. Generate a candidate dnsmasq fragment.
8. Run `dnsmasq --test --conf-file=<candidate>`.
9. Atomically place the managed fragment in the detected dnsmasq `confdir` and reload dnsmasq.
10. Verify that the service remains available; retain a prior fragment for rollback.
11. A refresh lock prevents overlapping feed jobs; scheduler changes rewrite only a marked block in the root crontab. Boot refresh uses a one-shot procd instance rather than relying on optional cron `@reboot` syntax.

## Rule semantics

For the same exact domain, policy priority is:

1. Local allow.
2. Local block.
3. Remote allow.
4. Remote block.

Across parent/child domains, dnsmasq's more-specific domain match takes precedence. Therefore a more-specific child policy overrides a broader parent policy even when its source tier is normally lower; source priority is the tie-breaker for the same exact domain. This deliberate specificity rule is what makes parent/child exceptions representable in a standard dnsmasq configuration. For example, a block rule for `example.org` and an allow exception for `safe.example.org` become:

```text
address=/example.org/0.0.0.0
server=/safe.example.org/#
```

The more-specific allow forwards that subtree through dnsmasq's normal upstream servers. Conversely, a more-specific block can override a parent allow. This is deliberate, documented exception behavior. It differs from a simplistic global list-priority merge and avoids making a broad parent rule impossible to override.

## dnsmasq adapter

The OpenWrt adapter reads the first `config dnsmasq` section from `/etc/config/dhcp` and resolves its `confdir` option. When unset, it uses the OpenWrt dnsmasq init-script default `/tmp/dnsmasq.<section>.d`. It writes only `stealth-adblock-managed.conf` and refuses to overwrite a file that does not carry the project's ownership marker.

The standard dnsmasq `address` and `server` directives are used. IPv6 null-address rules are included only when the active dnsmasq build advertises IPv6 support and IPv6 blocking is enabled. The adapter does not change `confdir`, `addnhosts`, interfaces, firewall rules, DHCP ranges or upstream resolver configuration.

If there is no OpenWrt-style UCI dnsmasq section, if multiple dnsmasq instances make selection ambiguous, or if a usable `confdir` cannot be established, the adapter reports unsupported rather than guessing.

## Persistence and temporary data

- `/etc/stealth-adblock/cache`: last successfully normalized source snapshots.
- `/etc/stealth-adblock/local.allow`: local allow rules.
- `/etc/stealth-adblock/local.block`: local block rules.
- `/etc/stealth-adblock/temporary.allow`: temporary allows with expiry epoch.
- `/tmp/stealth-adblock`: staging, candidate fragments and current runtime metadata.
- `<dnsmasq-confdir>/stealth-adblock-managed.conf`: live resolver rules.

The persistent cache has a configurable aggregate size limit. Staging files are deleted after processing.

## Deliberate boundaries

- Query counters are not fabricated. Generic dnsmasq installations do not expose a safe, low-overhead, resolver-independent blocked-query counter. Dashboard statistics must report unavailable until a supported metrics adapter exists.
- DoH over ordinary HTTPS and VPN-tunneled DNS cannot be reliably identified by a simple router port rule. Any future enforcement module must be optional and state its detection limits.
- DNS filtering cannot perform URL-path or cosmetic webpage filtering.
