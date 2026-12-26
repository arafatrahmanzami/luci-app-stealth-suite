# Resolver guide: dnsmasq, SmartDNS and Unbound

This guide distinguishes resolver capability from Stealth Suite integration status. A feature in upstream SmartDNS or Unbound is not automatically enabled by Stealth Suite, and the package must verify the installed firmware's actual settings before claiming it.

## SmartDNS

SmartDNS is a local DNS proxy that selects upstream servers. It can query multiple configured upstreams, compare responses/IP latency according to its speed-check configuration, and return a selected result. It supports UDP, TCP, DNS-over-TLS, DNS-over-HTTPS, DNS-over-QUIC and DNS-over-HTTP/3 upstream modes. Domain rules can assign a name or suffix to a designated nameserver group, and the cache can reduce latency for repeated queries.

Useful when the administrator values upstream choice, split DNS routing, encrypted upstream transport, CDN/IP selection, or cache behavior. These functions depend on server selection, groups, bootstrap resolution, CA/certificate validation, and the quality/location of upstream servers. “Fastest” does not mean globally fastest for every ISP, and a DNS-selected CDN edge may not be the best route from the client's actual network.

SmartDNS can load domain blocking lists and Stealth Suite can manage DNS blocking rules through its native integration. SmartDNS is not by itself a complete malware, endpoint, exploit or intrusion-prevention system.

## Unbound

Unbound is a recursive caching resolver. In recursive mode it uses root hints, follows delegations through TLD and authoritative servers, caches answers for their TTL, and can validate DNSSEC. It can also be configured to forward some or all zones to another recursive resolver, so “Unbound” does not automatically mean direct recursion; the active configuration decides.

Useful when the administrator values independent recursion, local caching and DNSSEC validation. DNSSEC validation requires the validator module and a usable trust anchor. On the current OpenWrt packages feed, the UCI template exposes `validator` as a boolean whose documented default is `0`; therefore Stealth Suite must show the configured/active state and must not claim protection merely because Unbound is installed. Time synchronization and trust-anchor maintenance also matter.

Recursive DNS avoids relying on the ISP's DNS resolver when configured for direct recursion, but ordinary recursive DNS traffic is not inherently encrypted between the router and authoritative servers. QNAME minimization reduces the amount of query name information sent upstream, but is not equivalent to encrypted DNS. DNSSEC authenticates signed DNS data; it does not decide whether a domain is malicious and does not replace blocklists.

## Can both run together?

Yes, two independent DNS daemons can listen on different local addresses/ports, but port separation alone does not make the chain correct. They must have a clear direction and no forwarding loop.

The candidate hybrid design is:

- SmartDNS is the LAN-facing listener on the standard client DNS port.
- Unbound listens only on `127.0.0.1` at a separate upstream port such as `5335`.
- SmartDNS's default upstream group sends queries to that Unbound listener.
- Optional SmartDNS domain groups can route selected domains to explicitly configured alternative upstreams.
- Those alternative routes must be marked as not using Unbound's DNSSEC validation path unless validation is independently demonstrated.
- DHCP/RA advertise only the SmartDNS front end; Unbound's alternate port stays loopback-only.

This gives Unbound the default recursive/DNSSEC role and SmartDNS the front-end policy/upstream-selection role. It does not preserve Unbound validation for domains explicitly sent directly to a different upstream. A second possible direction (Unbound front end forwarding zones to SmartDNS) is a different design: a catch-all forward zone delegates recursion to SmartDNS, so Unbound is no longer doing its own iterative recursion for those names. Unbound's documentation also warns that forwarding and DNSSEC behavior depends on the forwarder's DNSSEC support and configuration.

**Stealth Suite does not implement this dual mode yet.** Today the resolver adapters are mutually exclusive and auto selection chooses one supported client-facing resolver. Dual mode is a future opt-in module, gated on actual listener, service, DHCP/RA and DNS-response tests. The fact that both packages are installed is not sufficient.

## Performance and MIR3 resource policy

For the Xiaomi Mi Router 3 class (MT7620A, 580 MHz, 128 MiB RAM), the lowest-resource default is a single resolver path. Avoid running SmartDNS and Unbound together until measured. Both can cache; two caches consume additional memory. Unbound's OpenWrt config exposes one worker thread by default. SmartDNS can size its cache based on available memory, while its documentation warns that cache prefetch increases CPU use. Stealth Suite should therefore keep prefetch, expired-cache behavior and persistent cache writes off unless the administrator opts in after measurement.

Measure idle and peak RSS, CPU during cold/warm lookups, flash writes, DNS latency, query throughput, memory pressure and reboot recovery using representative feed sizes and client counts. Compare dnsmasq-only, SmartDNS-only and Unbound-only first. Only then assess the dual chain. Do not make a speed claim from features or a synthetic desktop benchmark.

## Claims that should not be made

- SmartDNS does not guarantee streaming-region access. DNS routing can affect which address a service returns, but service region checks may also use the client's public IP, account, payment region and other signals.
- A cache does not guarantee that a website remains accessible when its origin is unavailable; cached DNS only supplies address data while it remains usable.
- DNSSEC does not block ads, phishing or malware by reputation; domain feeds and policy rules serve that purpose.
- DNS-over-TLS/HTTPS/QUIC protects the link to the selected resolver, but the resolver provider still sees the names it resolves. Direct Unbound recursion has a different privacy trade-off and is not encrypted end-to-end to authoritative servers by default.
- “ISP DNS bypass” means not using the ISP's DNS resolver. It does not hide all DNS traffic or guarantee higher speed.

## Upstream references

- [SmartDNS upstream protocols and server groups](https://pymumu.github.io/smartdns/en/config/upstream-dns/)
- [SmartDNS cache configuration and prefetch resource note](https://pymumu.github.io/smartdns/en/config/cache/)
- [SmartDNS domain rules and per-domain nameserver groups](https://pymumu.github.io/smartdns/en/config/domain-rule/)
- [SmartDNS ad-blocking feeds](https://pymumu.github.io/smartdns/en/config/ad-block/)
- [Unbound resolver behavior](https://unbound.docs.nlnetlabs.nl/en/latest/manpages/unbound.html)
- [Unbound DNSSEC module configuration](https://unbound.docs.nlnetlabs.nl/en/latest/manpages/unbound.conf.html)
- [OpenWrt Unbound UCI template](https://github.com/openwrt/packages/blob/master/net/unbound/files/unbound.uci)
- [OpenWrt Unbound package README](https://github.com/openwrt/packages/blob/master/net/unbound/files/README.md)
