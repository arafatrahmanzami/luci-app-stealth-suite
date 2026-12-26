# Native PBR integration

Stealth Suite provides a conditional editor for an already-installed OpenWrt
Policy-Based Routing (PBR) service. The PBR menu is shown only when
/etc/config/pbr exists. The app does not make PBR a hard dependency and does
not create a substitute routing engine.

## Ownership and compatibility

- PBR remains the sole owner of its firewall marks, routing tables, ip rule
  entries, nftables chains/sets and fw4 include files.
- When PBR detects mwan4 integration, mwan4 remains the owner of its marks,
  tables and marking chains; PBR references the strategy targets supported by
  that installed PBR version.
- The PBR page writes only native UCI pbr records. It does not call PBR
  start/stop/reload commands and does not edit network, firewall, mwan3,
  mwan4 or sqm configurations. A separate conditional mwan4 page writes only
  native /etc/config/mwan4 sections and leaves mwan4 runtime ownership intact.
- Version-specific PBR options that are not represented in the UI are left
  untouched. The page intentionally exposes stable common options and native
  policy fields rather than guessing at version-specific resolver backends.
- The page does not install or replace dnsmasq, dnsmasq-full, Unbound,
  SmartDNS, mwan3, mwan4 or PBR packages.

## Read-only mark ownership report

The Routing & Multi-WAN page reports the effective PBR `fw_mask` and
`uplink_mark`, and the `mmx_mask` values used by installed mwan3/mwan4
packages (including package defaults when the UCI value is absent). It compares
the configured masks for overlap and reports live IPv4/IPv6 `ip rule`
fwmark selectors plus a bounded listing of the first 20 raw nftables and legacy iptables mark-expression lines (512 characters per line).
This is diagnostic evidence only: it does not attribute every handwritten rule
to an owner, declare unused bits safe, reserve a mask, or allocate marks. Manual
firewall rules and other packages may use bits not represented in manager UCI. The raw-line listing is evidence for human review, not a parser or proof that any remaining bit is unused.
Stealth Suite therefore continues to allocate no marks, route tables or ip rules.

## Administrator-declared resource ownership ledger

The Routing & Multi-WAN page can record declared external ownership for a backend/package and object: fwmark mask, routing-table ID, ip-rule priority, Linux interface or qdisc. Supported backend classes include PBR, mwan3, mwan4, SQM, firewall, netifd and custom services. Declared mark masks are compared with installed manager masks. When a record uses the same backend class as a detected manager, the mask is still compared, but this does not prove that the declared owner is the actual runtime owner.

These entries are not kernel reservations. A declaration does not prove service ownership, exclusivity, or that handwritten nftables/iptables rules use no additional mark bits. The report adds point-in-time read-only observations for non-mark declarations: IPv4/IPv6 route-table contents and policy-rule references, exact IPv4/IPv6 rule-priority presence, `/sys/class/net` interface presence, and qdisc-kind observations from `tc -s qdisc show`. A query failure is unknown/unavailable; an empty result is not observed, not free. These checks do not prove which manager owns a route, priority, interface or qdisc. Stealth Suite still allocates no mark bits, route tables or ip rules and never edits external manager configs.

Core backup validates the record schema and imports ownership entries disabled so they can be reviewed before being re-enabled. The ledger does not start, stop or reload PBR, mwan3, mwan4 or SQM.

## Policy types

The editor creates native PBR policy sections for traffic routing and
dns_policy sections for DNS redirection. A policy target is a logical network
interface, supported tunnel, or an mwan4 strategy when the installed PBR
release supports that mode. The UI suggestions come from existing UCI strategy sections and do not prove that mwan4 is currently running; PBR performs its own runtime integration detection. When an mwan4 config is present without a competing mwan3 config, the PBR target field displays the configured mwan4 strategy names as read-only suggestions; custom interface/tunnel target entry remains available and syntax-validated. The special ignore target is accepted.

The editor limits policy chains to prerouting, forward and output. These are
the supported PBR chains; input and postrouting are not valid PBR policy
targets. Port protocols are limited to TCP, UDP, SCTP, DCCP and UDPLITE. A
protocol selector qualifies a port match and does not independently match
all traffic, so do not set it without a source or destination port.

Domain-based routing requires resolver-set support that is actually available
in the installed PBR/resolver combination. The app leaves resolver selection
and version-specific settings untouched. It does not assume that stock
dnsmasq has nft-set support and does not silently replace the DNS resolver.

## Apply behavior

Saving the CBI page writes native UCI configuration. Runtime reload behavior is
left to the installed PBR release and its normal service integration. Review
policy order, interfaces, DNS support and strict-enforcement behavior before
enabling the PBR service. Keep a known-good recovery path before applying
changes that could affect WAN reachability.

Upstream references:

- PBR configuration and policy reference:
  https://docs.mossdef.org/pbr/1.2.4/
- mwan4 configuration and PBR integration:
  https://docs.mossdef.org/mwan4/
