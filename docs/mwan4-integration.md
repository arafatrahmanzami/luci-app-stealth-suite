# Native mwan4 integration

Stealth Suite exposes a conditional editor for an already-installed mwan4
package. The menu appears only when /etc/config/mwan4 exists and /etc/config/mwan3 is absent. If both manager configs exist, both WAN-manager editors show a conflict notice and refuse writes. The editor writes
only this native UCI config and does not install packages, allocate mark bits,
create route tables, edit nftables/iptables chains or directly start, stop or
reload mwan4. The reciprocal mwan3 page applies the same manager-exclusion rule.

## Supported native sections

- globals: the mwan4 mark mask, source-routing toggle and logging options.
  A proposed mask is checked against the installed PBR fw_mask and, when
  present, the mwan3 mmx_mask. Overlap or an invalid external mask blocks a
  changed mask. Other manual mark consumers remain visible in the separate
  read-only diagnostics and are not assumed absent.
- interface: section ID mapped to an existing logical interface in
  /etc/config/network; enabled state, IPv4/IPv6 families, tracking IPs/hosts,
  reliability, supported track method, native ifup/ifdown conntrack flushing,
  and health-check timing/threshold parameters.
- route: a mwan4 interface section reference, route metric and positive weight. Same-metric online routes form a weighted pool; higher-metric routes are standby tiers when lower-metric routes are unavailable.
- strategy: one or more route references, weighted at equal metric, plus
  last-resort default, unreachable or blackhole behavior. Lower metric tiers
  are preferred, and the strategy last-resort action applies when every route
  is offline.
- rule: source/destination IP selectors, source logical interface, ports,
  protocol, family, optional existing fw4 IP set, sticky source affinity,
  timeout, logging and strategy/action target. Sticky affinity is maintained
  by mwan4 per matching rule/connection assignment, not by a Stealth-owned
  client identity or packet-mark engine.

The dedicated Network & Interface Inventory and Routing & Multi-WAN pages
show on-demand read-only discovery. The native mwan4 editor does not execute
shell commands; it lists logical network sections from UCI, validates each
mwan4 interface ID against those names, and route entries can select saved
mwan4 interface sections. The user saves the interface first, then adds its route.
The editor never guesses that a Linux parent, bridge port, VLAN member or
physical NIC is itself a logical WAN.

The UI validates section identifiers and references, logical-network mapping,
flush_conntrack values, family/address consistency for numeric tracking targets
and traffic selectors, DNS hostname syntax for tracking targets, tracking reliability
versus target count, route metrics/weights,
strategy route references, rule protocol/port combinations and mark-mask
overlap. It intentionally does not expose version-specific mwan4 options that
are not confirmed by the current schema.

Saving changes native UCI. The installed mwan4 package owns its runtime procd
triggers and rebuild process; the LuCI page does not directly apply service
commands. Review the configuration and maintain a recovery path before
applying WAN changes. PBR remains separately owned. Where the installed PBR release supports
mwan4 strategy targets, policies can reference an existing mwan4 strategy
instead of a raw WAN interface. No second mark allocator or competing PCC
dataplane is introduced by Stealth Suite.

Upstream schema reference:
https://github.com/mossdef-org/mwan4/blob/main/files/etc/config/mwan4


## Practical strategy patterns

- **Weighted load balancing:** create one route per active WAN, assign the same metric to those routes, and set relative weights (for example 3 and 1). Put both routes in one strategy.
- **Primary/backup failover:** give the primary a lower metric and the backup a higher metric; include both in the same strategy and select `unreachable` (or the desired `blackhole`/`default`) as its last resort.
- **Per-rule sticky affinity:** enable Sticky on a traffic rule and choose an appropriate timeout. The behavior is implemented by the installed mwan4 service.

These are native mwan4 configuration patterns, not a separate Stealth Suite PCC dataplane. Validate actual connection distribution, NAT/return path, link-down detection and recovery on the target firmware before production use.
