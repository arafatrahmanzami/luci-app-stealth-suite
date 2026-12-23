# Architecture

## Core flow

1. Read UCI source records and determine which configured sources are enabled.
2. Fetch each enabled feed into a bounded staging file.
3. Verify optional SHA-256, normalize supported syntax and enforce entry/size limits.
4. Atomically replace that source's normalized cache only after successful validation.
5. Merge local rules with caches for currently enabled source sections only. A disabled or deleted feed cannot remain active because an old cache file exists; its cache/status file is pruned after the replacement policy applies successfully.
6. Resolve same-domain conflicts by source tier; keep more-specific child policies so supported resolvers can apply explicit exceptions.
7. Detect the selected DNS adapter and validate its current configuration.
8. Generate a candidate resolver-specific policy and validate syntax.
9. Atomically install only the uniquely named/marked Stealth Suite fragment.
10. Reload/restart the resolver and verify that the active configuration includes the candidate.
11. Retain the prior working policy and restore it if activation or runtime validation fails.
12. A refresh lock prevents overlapping feed jobs; scheduler changes rewrite only a marked block in the root crontab. One one-shot procd boot process reapplies cached policy first and then performs the optional delayed refresh.

## Rule semantics

For the same exact domain, policy priority is:

1. Local allow.
2. Local block.
3. Remote allow.
4. Remote block.

More-specific domain policies are retained so a child exception can override a broader parent policy. For dnsmasq, the more-specific domain-scoped rule takes precedence. For Unbound, local-zone selection uses the matching zone behavior; the generated `transparent` child zone allows the query to continue through normal resolution while a broader `always_nxdomain` zone blocks other names under its suffix.

For example, a block for `example.org` and allow exception for `safe.example.org` are represented as:

**dnsmasq:**

```text
address=/example.org/0.0.0.0
server=/safe.example.org/#
```

**Unbound:**

```text
server:
  local-zone: "example.org." always_nxdomain
  local-zone: "safe.example.org." transparent
```

For both adapters, source tier resolves conflicts for the same exact domain; the more-specific child domain remains available as an explicit exception.

## dnsmasq adapter

The OpenWrt adapter reads `/etc/config/dhcp`. If there is exactly one `config dnsmasq` section, it can select it automatically. With multiple instances, the administrator must configure the exact UCI section name; the engine validates it. The selected section must use the standard client DNS port 53 (or leave `port` unset, which defaults to 53). A secondary dnsmasq on port 1053 behind Unbound is rejected rather than mistaken for the client-facing resolver. The adapter resolves the selected section's `confdir`; when unset, it uses the OpenWrt dnsmasq init-script default `/tmp/dnsmasq.<section>.d`. It writes only `stealth-adblock-managed.conf` and refuses to overwrite a file that does not carry the project's ownership marker.

The standard dnsmasq `address` and `server` directives are used. IPv6 null-address rules are included only when the active dnsmasq build advertises IPv6 support and IPv6 blocking is enabled. The adapter does not change `confdir`, `addnhosts`, interfaces, firewall rules, DHCP ranges or upstream resolver configuration.

If the OpenWrt UCI dnsmasq integration is absent, if multiple instances exist without an explicit selection, if the selected instance does not listen on port 53, or if a usable `confdir` cannot be established, the adapter reports unsupported rather than guessing.

## OpenWrt UCI-managed Unbound adapter

The adapter is restricted to the OpenWrt packages integration that exposes `/usr/lib/unbound/defaults.sh` and `/usr/lib/unbound/unbound.sh` with the `UB_EXT_CONF` include path. In the inspected implementation, `UB_EXT_CONF` resolves to `/var/lib/unbound/unbound_ext.conf`; `unbound_mkdir()` copies `/etc/unbound/*.conf` into that runtime directory, and the generated `unbound.conf` includes the extension when the file exists.

Stealth Suite manages `/etc/unbound/unbound_ext.conf` only. It preserves all bytes outside its begin/end markers, rejects malformed or duplicate markers, validates the candidate with `unbound-checkconf`, atomically replaces the persistent extension, restarts Unbound, and checks that the generated runtime copy matches the persistent file. A failed restart restores the previous extension and attempts to restore the previous resolver state. Disable removes only the marked block. When Stealth Suite created the extension file because none existed, it leaves the resulting empty file after disable so that the OpenWrt UCI generator cannot keep using a stale tmpfs copy from a prior service restart.

The adapter requires a running/enabled UCI-managed Unbound instance listening on port 53. `manual_conf` mode, custom unrelated configuration generators, missing parser/include hooks and non-client-facing ports are unsupported. The adapter does not install Unbound, change its upstream behavior, or alter DNS/firewall routing.

### Optional Unbound statistics

When the administrator opts in, the engine calls `unbound-control -c /var/lib/unbound/unbound.conf stats_noreset` on a scheduled one-shot basis. It does not modify Unbound control settings or key material. Only numeric aggregate counters are parsed and retained. `stats_noreset` avoids resetting the resolver's counters; samples are cumulative and may restart from zero when Unbound restarts. A pause suppresses feed refresh jobs while preserving the explicitly enabled statistics job. Disabling protection removes the managed jobs. Because Unbound's general NXDOMAIN counter includes ordinary nonexistent names and the local-zone integration exposes no dedicated block-hit count, the suite reports blocked queries as unavailable.

## OpenWrt SmartDNS adapter

The optional SmartDNS adapter recognizes only the upstream OpenWrt package layout with the standard `conf-file /etc/smartdns/custom.conf` include. It verifies the generated config path, one UCI SmartDNS instance on port 53, enabled `auto_set_dnsmasq`, the primary dnsmasq DNS port set to 0, and the default `lan` DHCP option advertising the router's IPv4 address. It does not modify those UCI/firewall/DHCP settings. It separately reports IPv6 DNS handoff as verified only when odhcpd uses server mode with default local DNS announcement (RA RDNSS and/or DHCPv6), no explicit `dhcp.lan.dns` list, and SmartDNS IPv6 listening enabled. If IPv6 DNS is not advertised, status says `not-advertised`; explicit custom DNS lists and odhcpd relay/hybrid modes are refused because they may bypass the filtering resolver.

Stealth AdBlock owns only a begin/end marker block inside `custom.conf`. Block rules use SmartDNS `address /domain/#` or `address /domain/#4`; allow rules use `address /domain/-`. SmartDNS's suffix `-` rule can mask a more-specific blocked descendant, so the adapter checks compiled rules and refuses any allowed-ancestor/blocked-descendant combination. This avoids silently changing the policy, but means SmartDNS is not a drop-in replacement for dnsmasq or Unbound for every nested exception topology.

SmartDNS has no documented no-start parser check. The engine validates only its intentionally narrow generated syntax, then restarts the service and verifies process/include presence. The host lifecycle test is mocked; a real resolver parser/query, IPv4 and IPv6 DNS delivery, disable/rollback and resource test remain required before production support can be claimed.

## Persistence and temporary data

- `/etc/stealth-adblock/cache`: last successfully normalized source snapshots.
- `/etc/stealth-adblock/local.allow`: local allow rules.
- `/etc/stealth-adblock/local.block`: local block rules.
- `/etc/stealth-adblock/temporary.allow`: temporary allows with expiry epoch.
- `/tmp/stealth-adblock`: staging, candidate fragments, refresh locks and transient Unbound statistics output (counter values only).
- `/etc/stealth-adblock/statistics.tsv`: optional aggregate Unbound counter snapshots (default off; bounded retention and row count; no queried domains).
- `/etc/crontabs/cron.update`: BusyBox `crond` reload queue; Stealth Suite adds `root` without removing other queued users.
- `<dnsmasq-confdir>/stealth-adblock-managed.conf`: live dnsmasq rules.
- `/etc/unbound/unbound_ext.conf`: Unbound extension containing an isolated managed block plus any administrator-owned directives; the OpenWrt generator copies it into `/var/lib/unbound` during service start.

The persistent cache has a configurable aggregate size limit. Staging files are deleted after processing.

## Deliberate boundaries

- Query counters are not fabricated. An optional Unbound metrics adapter invokes `unbound-control stats_noreset` only when the administrator has already enabled Unbound's control interface. It records cumulative total-query, cache-hit, cache-miss, general NXDOMAIN and uptime counters. It does not enable control access or query logging, and stores no queried names. `NXDOMAIN` includes naturally nonexistent names and is not a policy block count; dedicated blocked-query counts remain unavailable. Standard dnsmasq and per-device counters remain unsupported.
- DoH over ordinary HTTPS and VPN-tunneled DNS cannot be reliably identified by a simple router port rule. Any future enforcement module must be optional and state its detection limits.
- DNS filtering cannot perform URL-path or cosmetic webpage filtering.

## Resolver choice and optional SmartDNS/Unbound chain

SmartDNS and Unbound are separate resolver roles, not duplicate implementations of the same feature. SmartDNS is an upstream-selecting DNS proxy: it can use multiple UDP/TCP/DoT/DoH/DoQ/DoH3 servers, group upstreams by domain, check response speed, and cache answers. Unbound is a recursive validating caching resolver: when configured for recursion it follows root/TLD/authoritative delegations itself, caches answers, and can validate DNSSEC. OpenWrt's Unbound UCI package exposes a `validator` switch; the installed package's active setting and trust-anchor state must be checked. The package template currently documents `validator` as default-off, so Stealth Suite must not infer DNSSEC validation merely from Unbound being installed.

An optional dual-resolver topology is technically possible with distinct, loopback-only listener ports:

```text
LAN clients
    |
    v
SmartDNS 127.0.0.1:53  (client-facing; cache + optional domain routing)
    |
    +---- default nameserver group ----> Unbound 127.0.0.1:5335
    |                                      (recursive + cache + DNSSEC if enabled)
    |
    +---- explicitly selected domain groups ----> configured SmartDNS upstreams
```

This diagram is an architectural option, not a currently implemented or tested Stealth Suite mode. It requires the SmartDNS listener, the Unbound UCI listener port/interface, dnsmasq DHCP handoff, resolver bootstrap, firewall exposure and startup ordering to be managed as one transaction. A forwarding loop must be impossible: Unbound must not forward its default route back to SmartDNS when SmartDNS's default route points to Unbound. Any SmartDNS domain routed directly to a public upstream bypasses Unbound's validation path unless a separate validating design is proven; it must be displayed as such, not silently treated as DNSSEC-validated.

For the low-memory MIR3 baseline, use only one active resolver engine: keep dnsmasq for the smallest footprint, or explicitly choose SmartDNS or Unbound after a target benchmark. The dual-resolver option must remain disabled by default. Two daemon processes and two caches add RAM/CPU and may not provide a measurable benefit on a 580 MHz MT7620A. Do not enable SmartDNS cache prefetch or persistent cache writes by default; upstream SmartDNS documentation states that prefetch consumes more CPU and cache persistence writes a cache file. A memory-derived cache size is safer than blindly choosing a large fixed cache, but it still needs measurement on target hardware.

A future hybrid implementation must provide independent listener-address/port fields, loop prevention, validated chain order, per-domain route rules, explicit DNSSEC status for each path, atomic apply/rollback of both resolver configs, boot-order handling and real query tests. It must refuse to activate if any listener overlaps, the route graph contains a cycle, either daemon cannot be bound to loopback as required, or a client network advertises the wrong resolver. It must also show a clear memory budget before activation. Until those tests exist, the supported product modes remain mutually exclusive.

## Shared suite core (0.3.0 development increment)

The `stealth-suite-core` package is independent of the DNS feed engine. It uses a small POSIX-shell command surface and detects optional subsystems at runtime rather than making fw4, nftables, PBR, mwan3/mwan4, wireless tooling, traffic control or CrowdSec hard dependencies.

Read-only inventory commands:

- `stealth-suite capabilities [--json]` reports binary/package presence. Presence is not a runtime compatibility guarantee.
- `stealth-suite interfaces` uses `ubus call network.interface dump` where available and falls back to iproute2 address/link output.
- `stealth-suite firewall inspect` reports fw4/nftables presence, existing table names and flow-offload configuration without changing them.
- `stealth-suite multiwan inspect` reports PBR/mwan/SQM package/config presence and IPv4/IPv6 route-rule/table state. It warns when both mwan3 and mwan4 packages are installed. An administrator-declared ownership ledger records masks, tables, priorities, interfaces and qdiscs; mask entries are compared with detected PBR/mwan masks, but declarations are not kernel reservations or runtime-owner proof.
- `stealth-suite presence inspect` shows wireless-station and neighbor-cache observations when the driver/tools expose them. `presence evaluate` evaluates up to 32 configured any/all anchor groups (64 member entries each) on demand; `presence history` displays up to 128 recent transitions. Grace state and history are volatile under `/tmp`. Schedule windows use device local time; equal start/end means all day, overnight ranges are supported, and the schedule gate is evaluated before manual overrides. These observations are not authentication, and the evaluator never enforces firewall or network policy. See `docs/presence-policy.md`.

The new typed firewall policy engine is separate from `firewall inspect`. It owns only `inet stealth_suite` and supports a limited IPv4 Filter + address-list + masquerade profile. It validates typed UCI values, runs `nft -c -f` before mutation, applies only a dedicated table replacement batch, and uses a confirmation deadline, detached rollback watchdog, previous-table snapshot and drift checks. It refuses same-named foreign tables and administrator edits made after confirmation. The policy module defaults to disabled. See `docs/firewall-policy.md` for the exact schema and current limits.

Neither diagnostics nor the new firewall engine flushes or edits `inet fw4`; the engine does create and update its own separate table. No route table, fwmark, `ip rule` or health tracker is created by this increment. Routing integrations must use documented ownership contracts and must not flush or repurpose external package state.

## Guarded fw4 WAN-zone policy

A separate optional transaction edits one existing fw4 zone's default `input` policy in `/etc/config/firewall`. It accepts only `DROP` and `REJECT`, resolves the zone by its unique configured name, and changes no other zone field, global default, forwarding, NAT or direct nftables table. The transaction writes a private pre-change record, validates fw4 before and after the UCI update, reloads fw4, and starts a token-bound timed rollback. Confirmation retains an ownership record for explicit restore. Both rollback and restore compare the live UCI value with the recorded managed/original values; a third value is treated as administrator drift and is never overwritten. An init hook retries a pending rollback after fw4 has loaded. The module is disabled by default, and this feature still requires live target-router validation.
## Managed Linux tunables

The initial editable tunables module exposes only six parameters explicitly carried forward from the user's requirements: TCP SYN cookies, IPv4/IPv6 global redirect acceptance, ICMP rate limiting, and core receive/send buffer maxima. All options and the module master switch default to disabled. The original handoff values are editable starting values, not universal hardening recommendations.

The writer:

1. accepts only those six parameter names and validated numeric ranges;
2. acquires a lock and rejects a concurrent transaction;
3. refuses to replace a pre-existing sysctl file without its exact ownership marker;
4. captures each original runtime value in a root-only persistent state file under `/etc/stealth-suite/`;
5. applies only the requested validated runtime changes;
6. reverses already-applied runtime changes when a later write or persistence step fails;
7. writes only `/etc/sysctl.d/99-stealth-suite-managed.conf` with an ownership header;
8. on disable, restores an original value only when the current value still equals the last value Stealth Suite applied; otherwise it preserves the administrator's changed value and reports the conflict.

The init hook reconciles enabled settings at boot. A boot-time change is accepted only when the runtime value is either the recorded original value or the last Stealth Suite-applied value; an unrelated value is treated as a conflict. The state file is persistent (not under `/var` or `/tmp`). The host tests mock sysctl and UCI and therefore do not replace validation on each supported kernel/firmware.

This is not yet the complete pfSense-style dynamic tunables catalogue. It does not currently expose per-interface sysctls, module/driver parameters, NIC rings/queues, offload controls, bootloader parameters or arbitrary custom tunables. Those must be capability-discovered and separately validated before becoming editable.
