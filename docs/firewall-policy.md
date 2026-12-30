# Firewall policy engine (development increment)

**Status:** The dual-stack Raw/mangle/Filter/address-list profile, family-aware IPv4/IPv6 NAT, forward-only source-MAC selectors, TTL/Hop Limit rewriting, DSCP marking, TCP MSS ceilings, routed exact-host byte policers, client DNS egress ports (TCP/UDP 53 and 853) and the optional router tunnel-egress guard are source-implemented. The last green full host/SDK predecessor is `9915e13`; the tunnel-egress implementation and current r59 diagnostic are undergoing exact-head verification ([host](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52699580227), [SDK](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52699580243)). None of this is live-router/kernel runtime acceptance.

## Ownership model

The engine owns exactly one independent table: `inet stealth_suite`. It does not flush the ruleset, edit `inet fw4`, rewrite fw4 UCI zones, create routes, or allocate packet marks. An existing `inet stealth_suite` table is replaceable only when it contains the suite ownership marker and its live content still matches the last confirmed policy manifest. A same-named table without that marker, or a table that has drifted since confirmation, is preserved and causes the operation to fail closed.

The `inet` table family is used with an explicit `meta nfproto ipv4` or `meta nfproto ipv6` selector on each Raw/Filter rule. Address lists are family-specific (`ipv4_addr` or `ipv6_addr`) and a rule cannot reference a list of the other family. IPv6 NAT66, DNAT and SNAT are now supported as optional family-matched rules in the existing `inet` table, subject to target-kernel nftables NAT capability. IPv6 NAT is not required for ordinary routed IPv6 and should only be enabled when the topology specifically needs it. The IPv6 validator accepts compressed and full hexadecimal forms with an optional `/0`–`/128` prefix; dotted IPv4-embedded IPv6 literals and zone identifiers are not accepted in this increment.

## Current supported rule model

- Raw-priority hooks: `prerouting`, `input`, `forward`, `output` and `postrouting`, with IPv4/IPv6 address, interface, protocol, ICMP type/code and TCP/UDP port matches plus `accept`/`drop` actions. `prerouting` and router `output` run before conntrack attaches state; `input`, `forward` and `postrouting` run later. Conntrack-state matches are intentionally not exposed by this Raw rule family at any hook.
- TTL/Hop Limit mangle hooks: `prerouting`, `input`, `forward`, `output`, and `postrouting` at nftables `mangle` priority (`-150`). IPv4 uses `ip ttl set N`; IPv6 uses `ip6 hoplimit set N`. Values are positive integers from 1–255. Every enabled rule must select at least one direct Linux device or named interface group; rules can additionally match address family, address lists, protocol, ports and conntrack state. Prerouting/input cannot select an output device; output cannot select an input device.
- DSCP/TCP MSS actions use separate five-hook chains at priority `-149` (one step after TTL/Hop Limit). `set_dscp` writes IPv4 `ip dscp` or IPv6 `ip6 dscp` using a six-bit value (0–63). `clamp_mss` applies a fixed TCP MSS ceiling (536–65535) only to TCP SYN packets whose existing advertised MSS is greater than the configured ceiling, then sets that value. It never raises a smaller MSS. MSS rules are limited to `forward`, `output` or `postrouting`. Both actions require direct device or named interface-group scope and are disabled by default.
- Routed exact-host byte policers: the optional `rate_limit_rule` is disabled by default and emits a forward-chain `limit rate over` byte-token-bucket drop rule for one IPv4 /32 or IPv6 /128 address, one direction, and one enabled client-facing interface group. Upload matches the client input device/source address; download matches the client output device/destination address. Each rule has its own bucket and an nftables comment containing the UCI section ID, so the existing read-only packet/byte counter report can identify it. Values and duplicate targets are validated before rendering. This is packet-drop policing for routed traffic only, not fair sharing, smooth shaping or guaranteed per-device throughput; it does not catch same-bridge traffic or follow dynamic address changes.
- Client DNS egress port guard: an optional `firewall.encrypted_dns_enabled` policy can drop/reject TCP/UDP destination port 53 and/or TCP/UDP 853 for forwarded clients entering one enabled interface group. It is emitted only in `forward`, not `input` or `output`, so DNS addressed to the router remains available. It matches ports only, not DNS payloads; it can affect non-DNS applications on those ports, and it does not block HTTPS-based DoH/DoQ, alternate ports or bridged traffic.
- Router tunnel egress guard: `firewall.vpn_tunnel_egress_enabled` defaults off. When enabled, the renderer emits `iifname @ss_if_<client_group> oifname @ss_if_<tunnel_group> counter drop|reject` in the owned forward chain before generic Suite filter rules. Both groups must exist, be enabled/non-empty and resolve to disjoint devices. It blocks only routed clients entering the selected group when their router egress device belongs to the selected tunnel/overlay group. It does not block VPN software running directly on a client, physical-WAN HTTPS proxies, router-originated tunnel traffic or same-bridge traffic. This is a narrow interface policy, not a comprehensive VPN kill switch.
- Match fields: family-specific IPv4/IPv6 source/destination address or prefix; input/output Linux device names or reusable named interface groups; optional source MAC or source MAC device-group matches on `forward` filter rules only; TCP, UDP or combined TCP+UDP (`tcp_udp`), ICMPv4 and ICMPv6 protocol; numeric ICMP type/code (0–255); TCP/UDP source and destination port/range; conntrack state; reusable IPv4/IPv6 address-list sets.
- Actions: `accept`, `drop`, and `reject` on `prerouting`, `input`, `forward`, and `output`; `postrouting` supports `accept` and `drop` only because nftables does not permit `reject` on that hook.
- Optional rate-limited logging, emitted as a separate log-only rule before the action rule.
- IPv4 or IPv6 source masquerading in a `postrouting` NAT chain with an explicit output device or output interface group, plus optional input device/group and family-matched source-address/address-list selectors.
- IPv4/IPv6 DNAT and static SNAT, plus TCP-only, UDP-only or combined TCP+UDP redirect with input-device/group scoping. The combined protocol uses `meta l4proto { tcp, udp }` and `th` source/destination-port matching so both DNS transports can be redirected by one rule. This requires nftables 0.9.2 or later and Linux 5.3 or later; IPv6 target literals remain subject to kernel NAT support. IPv6 address-with-port targets are rendered in bracketed form.
- Per-rule ordering is configurable within each generated hook across Raw, mangle, Filter, NAT and masquerade rules. Lower numeric `order` values run first (range `0`–`65535`, default `1000`); equal values preserve original UCI section order. SNAT and masquerade entries are merged and ordered together because they share the same postrouting NAT chain. This controls rule statement order only, not nftables base-chain hook priority. Reusable interface groups can contain static Linux device names and/or logical netifd network names. Logical names resolve through netifd's current `l3_device` during render/validate/apply. A down or unresolved link contributes no element (fail closed). With `firewall.auto_reconcile='1'`, the installed iface hotplug hook re-resolves groups referenced by a changed logical network on `ifup`, `ifdown` and `ifupdate` events and refreshes the confirmed suite table through the timed transaction path. It is default-off; it does not run a daemon or reload fw4. Forward Filter rules may also match an explicit source MAC or an enabled MAC device group; router input/output hooks reject MAC selectors. Logical group membership remains administrator-declared; no automatic policy creation or universal network-to-rule mapping is performed.
- DNAT and redirect are input-device/group scoped in prerouting; static SNAT is output-device/group scoped in postrouting. IPv4 targets use the `ip` address-family qualifier; IPv6 targets use `ip6` and IPv6 address-with-port values are bracketed. Targets are single addresses, not prefixes. Target ports are single TCP/UDP ports; port ranges are supported only for packet match selectors. IPv6 NAT requires native kernel NAT support and remains hardware acceptance pending. The `tcp_udp` option is appropriate for DNS redirection because it covers both UDP/53 and TCP/53; it does not intercept encrypted DNS.

The stateful Filter base chains use priority `-5`, before the usual filter priority `0`. The Filter `prerouting` chain therefore runs after the destination-NAT priority (`dstnat`, normally `-100`) and sees the post-DNAT destination; its output-device selectors are rejected because routing has not yet selected an output device at prerouting. The Filter `postrouting` chain runs before the source-NAT priority (`srcnat`, normally `100`) and sees the pre-SNAT source. A matching `drop`/`reject` (where reject is supported) is terminal and can prevent a packet reaching later fw4 chains. An `accept` ends only this table's base-chain evaluation; a later base chain such as fw4 may still drop the packet. This is additive composition, not an override of fw4. See the nftables evaluation and priority rules in the [upstream nftables manual](https://www.netfilter.org/projects/nftables/manpage.html).

## Apply lifecycle

The CLI requires the firewall module master flag to be enabled, then uses this sequence:

1. Acquire a root-only transaction lock and reject an existing pending transaction.
2. Inspect `inet stealth_suite`; refuse foreign ownership or drift from the last confirmed policy.
3. Render the typed UCI configuration to a staged nft file. Values are validated before insertion into the generated file.
4. Run `nft -c -f` before any mutation.
5. Snapshot the previous owned table, if present, and write a root-only pending transaction record with a 30–600 second confirmation window (default 90 seconds).
6. Apply a single nft batch that replaces only `inet stealth_suite`.
7. Verify that the resulting table carries the expected owner marker and record its normalized content checksum.
8. Require explicit confirmation before the deadline. Late confirmation is rejected and triggers rollback. The detached watchdog also requests rollback if the token remains pending after its timeout. Confirmation atomically retires the exact pending token before the watchdog can later undo the confirmed policy.
9. Rollback restores the previous owned-table snapshot or removes the newly-created table. It refuses to overwrite a foreign table or a table that has changed since apply. If a crash interrupts apply before the applied checksum is durable, rollback fails closed rather than deleting/restoring an unverified live table. Live packet-counter values are normalized out of the drift checksum; rule/set/comment changes are not.
10. Confirmation atomically stores the active nft file and an integrity marker in one manifest. The init hook reloads only that confirmed policy after checking the module switch and ownership state.

The `disable` command first persists `stealth-suite.firewall.enabled=0`, then removes only the confirmed suite-owned table and retains the saved confirmed policy for a later explicit re-enable. Setting the module flag to disabled prevents boot-time reapplication; if immediate table removal fails, boot recovery retries while leaving the module disabled.

## CLI

```sh
stealth-suite firewall status
stealth-suite firewall render
stealth-suite firewall validate
stealth-suite firewall apply
stealth-suite firewall confirm
stealth-suite firewall rollback
stealth-suite firewall disable
```

`render` is preview-only. `validate` invokes nftables check-only mode and does not load rules. `apply` starts a pending timed transaction; run `confirm` only after reviewing the effect, or use `rollback`. The policy is not active until the administrator enables the module and applies it explicitly.

## Configuration example

The package ships only disabled examples. A basic enabled list/rule profile is expressed with normal UCI sections; the LuCI form provides fields for the currently supported schema. For example:

```text
config module 'firewall'
        option enabled '1'
        option confirm_timeout '90'

config address_list 'blocked_v4'
        option family 'ipv4'
        option enabled '1'

config filter_rule 'early_guest_block'
        option enabled '1'
        option chain 'forward'
        option family 'ipv4'
        option iifname 'br-guest'
        option protocol 'tcp'
        option dport '22'
        option action 'drop'
        option order '100'

config address_entry 'blocked_example'
        option list 'blocked_v4'
        option address '203.0.113.0/24'
        option enabled '1'

config filter_rule 'block_guest_ssh'
        option enabled '1'
        option chain 'forward'
        option family 'ipv4'
        option iifname 'br-guest'
        option src_list 'blocked_v4'
        option protocol 'tcp'
        option dport '22'
        option action 'drop'
        option log '1'
        option log_rate '5'
        option log_burst '10'
```

An IPv6 list and an ICMPv6 filter rule use the same typed schema. ICMP type/code values are numeric 8-bit fields; the selected `family` and `protocol` must agree:

```text
config address_list 'blocked_v6'
        option family 'ipv6'
        option enabled '1'

config address_entry 'blocked_v6_example'
        option list 'blocked_v6'
        option address '2001:db8:1234::/48'
        option enabled '1'

config filter_rule 'match_neighbor_solicit'
        option enabled '1'
        option chain 'input'
        option family 'ipv6'
        option iifname 'br-lan'
        option protocol 'icmpv6'
        option icmp_type '135'
        option icmp_code '0'
        option action 'accept'
```

IPv4 ICMP uses `protocol 'icmp'` and the `icmp` header expression; IPv6 uses `protocol 'icmpv6'` and the `icmpv6` header expression. The generated match explicitly scopes the transport protocol before selecting the numeric type/code, avoiding cross-family ambiguity.

An interface group is an ordinary UCI `interface_group` section with repeated `list member` Linux device names. For example:

```text
config interface_group 'lan_devices'
        option name 'LAN devices'
        option enabled '1'
        list member 'br-lan'
        list member 'br-guest'

config filter_rule 'block_group_ssh'
        option enabled '1'
        option chain 'forward'
        option family 'ipv4'
        option iif_group 'lan_devices'
        option protocol 'tcp'
        option dport '22'
        option action 'drop'
```

The renderer creates an owned nftables `ifname` set and matches it using `iifname` or `oifname`. Group IDs are validated, members are restricted to safe Linux interface-name characters and 15 characters, duplicate/empty/invalid groups fail before nftables is invoked, and a group cannot be combined with a direct device selector for the same direction. Enabled groups must be non-empty. Logical members are mapped using `ubus call network.interface.<name> status` and `jsonfilter -e '@.l3_device'`. WAN-input overlap validation uses resolved members too. The opt-in iface hotplug hook refreshes the suite-owned table for matching logical groups after netifd state events; it refuses staged or unapplied UCI changes, pending transactions, and ownership/drift mismatches. It does not edit `/etc/config/firewall`, reload fw4, or run a background polling process. `stealth-suite firewall status` reports each configured member as present or not currently present (pending) using `/sys/class/net`; absent members are not silently replaced with another device. Validate group membership against the router's intended device names before applying.

## Captive-portal router-service exceptions

An enabled `portal_input_exception` is a small, explicit exception for a service listening on the router itself (for example, a captive-portal landing page or FAS endpoint). Each entry requires one enabled client-facing `interface_group`, an address family (`any`, `ipv4` or `ipv6`), a transport (`tcp`, `udp` or `tcp_udp`) and one destination port or inclusive port range. Separate entries are used for separate listener ports. The default is disabled; the renderer emits only a scoped `accept` in the Suite-owned input chain, ahead of the Suite WAN input guard.

Example:

```text
config portal_input_exception 'voucher_fas'
        option name 'Voucher portal FAS'
        option enabled '1'
        option iif_group 'voucher_clients'
        option family 'any'
        option protocol 'tcp'
        option dport '7891'
```

This does not start or configure OpenNDS, alter OpenLink, forward clients through the portal, bypass a captive-portal firewall, or modify `/etc/config/firewall`. An accept in `inet stealth_suite` only ends evaluation in this table; later fw4 base chains can still drop the packet, so the corresponding fw4 input allowance must also exist when required. Use only ports actually bound by the router-local portal service. The exception is not a per-network DNS profile and does not change DNS/DoH policy.

## WAN router-input guard

Create an enabled `interface_group` containing the actual Linux device names used by each WAN link, then add an enabled `wan_input_policy` referencing that group. Active WAN policies may not overlap in their member devices. The guard is appended after the ordinary suite `filter_rule` input entries, so explicit per-service input accept rules can exempt traffic from this suite guard. An `accept` verdict in the suite's `inet stealth_suite` base chain does not bypass later base chains such as fw4; a matching fw4 zone/rule allowance can still be required. The guard always permits established/related traffic, IPv4 ICMP errors (types 3, 11 and 12), IPv6 ICMP errors, Router/Neighbor Discovery and MLD (types 1-4, 130-136 and 143), and configurable DHCP client replies. Inbound echo requests are opt-in. Unmatched WAN-local input is dropped by default, or rejected when selected; optional logging is rate-limited.

This policy is intentionally confined to `inet stealth_suite`. It does not edit OpenWrt `firewall` zone UCI or automatically discover/create logical network group membership. When `firewall.auto_reconcile` is enabled, the separate iface hook re-renders groups that reference the event's logical network and transactionally refreshes this suite-owned table; it does not manage fw4 or external WAN services. Administrators must verify the physical/logical Linux device names and retain a LAN recovery path. The suite table runs at input priority -5; a suite-level `accept` ends only this base chain and does not override later fw4 base-chain policy. Use a corresponding fw4 zone/rule allowance for services that fw4 would otherwise reject. Apply through the timed confirmation mechanism; do not treat the generated policy as tested until the target kernel has accepted it.

## Guarded fw4 WAN-zone default input policy

The Firewall & NAT page includes a separate opt-in editor for an existing fw4 zone. It changes only that zone's UCI `input` option and accepts only `DROP` or `REJECT`; it does not change global `defaults.input`, forwarding policy, network membership, explicit allow rules, NAT, or the fw4 nftables table directly. Existing explicit rules that match the zone remain in place, so this control changes the zone's default verdict rather than removing all permitted traffic.

The transaction resolves the selected zone by its exact UCI zone name and refuses missing or duplicate names. It refuses to proceed if `uci changes firewall` reports any pre-existing staged firewall edits, so its `uci commit firewall` cannot sweep unrelated administrator changes. Before changing anything it runs `fw4 check`; after the one-option UCI commit it verifies the committed value, checks again and then runs `fw4 reload`. A private token-bound pending record captures the exact previous value, including an unset option. Confirmation moves that record to a confirmed ownership ledger; timeout or boot recovery restores the previous value. Restore is conditional: when the current value differs from both the recorded original and the managed value, Stealth Suite refuses to overwrite the administrator's later edit and retains the journal for review. This is deliberately separate from the `inet stealth_suite` nftables policy transaction.

Only `DROP` and `REJECT` are available. A restrictive WAN input policy can interrupt remote router administration; keep a separate LAN or console recovery path when applying it. Explicit fw4 allow rules may still permit selected traffic. Host tests cover the UCI transaction and rollback logic; target firmware behavior must still be tested on the intended OpenWrt release before deployment.
## Client DNS, QUIC and physical-WAN egress guards

The Firewall & NAT page has default-off, interface-group-scoped egress controls in the \`inet stealth_suite\` forward chain. The DNS port selector can block forwarded TCP/UDP 53 and TCP/UDP 853 from one client ingress group. Its optional UDP/443 selector blocks all QUIC/HTTP/3 from that group, not only DNS; it can affect non-DNS applications and does not block DoH over TCP/443. DNS addressed to the router is input traffic and is not matched by these forward rules.

The router-tunnel egress guard blocks selected client traffic when the chosen router-owned tunnel group is the egress interface. The physical-WAN egress guard instead blocks all selected-client forwarded traffic leaving through the chosen WAN/WWAN group. When every direct and failover uplink is included and routes for the client network use a router-owned tunnel interface, the latter can function as a tunnel-only kill switch: tunneled inner packets leave via the tunnel and direct client VPN endpoints, HTTPS proxies or DoH over TCP/443 routed to a listed physical WAN are rejected/dropped. It does not identify tunnels, discover all uplinks automatically or enforce same-bridge traffic; an omitted uplink remains a possible path. Router-originated tunnel encapsulation is not matched because it traverses the output path.

Both group-based guards require enabled, non-empty client and egress groups and reject overlapping interface membership. They run before generic Suite forward filters, are default-off, and use the existing \`nft -c\`, timed confirmation and rollback transaction. Use an independently reachable LAN/console during testing: a wrongly populated WAN group can block the selected clients' direct Internet access.

## Explicitly not implemented in this increment

- Automatic fw4 zone creation, network assignment, general zone CRUD, forwarding/NAT management and fw4-zone lifecycle orchestration. The narrow existing-zone default-input transaction above is implemented separately.
- Raw ingress/bridge-family hooks; custom chains/jump targets; symbolic ICMP type-name selectors; schedules; custom base-chain hook priorities; cloning and full CRUD tooling.
- DNAT/SNAT pools, hairpin/loopback automation, NAT rule priorities, flow-affinity helpers and advanced port-forward lifecycle/inspection. Basic family-aware IPv6 NAT is implemented but must be validated on the target kernel.
- Packet/connection mark allocation, PCC, queue/classifier integration and smooth per-device shaping remain unimplemented. The exact-host forward policer above is only byte-rate drop enforcement, not integrated QoS/SQM. A separate SQM editor validates and writes `/etc/config/sqm`; upstream sqm-scripts owns qdisc creation and runtime lifecycle. DSCP and MSS policies are not queueing or bandwidth-shaping features.
- Automatic creation of logical-interface/network/client selectors, bridge-family enforcement, bridge/VLAN filtering, STP/IGMP/MLD configuration and flow-offload acceptance. Read-only bridge controls and bridge nft base-chain hooks are inventoried, but no bridge table/chain is changed. Firewall interface groups can use administrator-declared logical network names with optional event-driven refresh; static MAC matching does not authenticate devices and does not inspect same-bridge traffic switched without routing.
- Cross-package mark/table ownership, PBR/mwan adapters, PCC, health checks and WAN failover.
- Hardware/kernel runtime acceptance and performance measurements.

Do not treat the current rules as a replacement firewall, a complete RouterOS feature set, or proof of end-to-end packet behavior. The host tests use a fake nft executable to exercise validation, ownership and rollback logic; native `nft -c` checks (including family-aware IPv6 NAT) and both OpenWrt SDK package builds passed on validated recovery checkpoint `91cc17b` (host run `51238195007`, SDK run `51238194991`). Kernel behavior, live-router transaction/rollback, X-WRT-specific packaging, resource usage and target-device acceptance are still required before advertising production support or installing on a live router.


## Redirecting both DNS transports

To hand off ordinary DNS to a local filtering resolver, define a prerouting redirect scoped to the intended LAN device or interface group, destination port 53, and `protocol 'tcp_udp'`. The renderer emits a combined layer-4 selector and generic transport-header destination-port match, covering both UDP/53 and TCP/53 for IPv4 or IPv6. Do not redirect all router or WAN traffic unless that is specifically intended. DNS-over-TLS, DNS-over-HTTPS and DNS-over-QUIC are separate encrypted transports and are not blocked or intercepted by this rule.

The generic `th` transport-header expression requires nftables 0.9.2 or later and Linux kernel 5.3 or later. Check the exact firmware version before enabling it. See the [upstream nftables packet-header matching guide](https://wiki.nftables.org/wiki-nftables/index.php/Matching_packet_headers).
