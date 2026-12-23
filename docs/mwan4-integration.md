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
- route: a mwan4 interface section reference, route metric and positive weight.
- strategy: one or more route references, weighted at equal metric, plus
  last-resort default, unreachable or blackhole behavior.
- rule: source/destination IP selectors, source logical interface, ports,
  protocol, family, optional existing fw4 IP set, sticky source affinity,
  timeout, logging and strategy/action target.

The dedicated Network & Interface Inventory and Routing & Multi-WAN pages
show on-demand read-only discovery. The native mwan4 editor does not execute
shell commands; it lists logical network sections from UCI, validates each
mwan4 interface ID against those names, and route entries can select saved
mwan4 interface sections. The user saves the interface first, then adds its route.
The editor never guesses that a Linux parent, bridge port, VLAN member or
physical NIC is itself a logical WAN.

The UI validates section identifiers and references, logical-network mapping,
flush_conntrack values, family/address consistency, tracking reliability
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
