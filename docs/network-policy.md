# Network policy roadmap and safety boundary

## Current implementation: read-only topology audit

`stealth-adblock network-policy inspect` and the LuCI **Network DNS Audit** page inventory the current OpenWrt UCI view of:

- logical network interfaces, protocol, device and configured IPv4/IPv6 addresses;
- DHCP sections associated with each interface;
- DHCPv4 mode and whether an explicit option 6 is present;
- odhcpd RA, RA DNS and DHCPv6 modes, plus whether a custom DNS list is configured; and
- dnsmasq instance count, DNS port and interface binding flag.

The command reports that per-network DNS profile enforcement is not implemented and inventories routed-client ingress/router-output TCP/853, UDP/853 and administrator-selected extra TCP/UDP destination-port guards. When the Core CLI is installed, it also invokes the read-only interface inventory and reports detected WireGuard, TUN/TAP, GRE/GRETAP, IPIP, SIT and overlay/virtual links (VXLAN, Geneve, ERSPAN, MACsec, batman-adv) as possible policy-coverage surfaces. It reports bridge membership where available, but does not infer that an interface carries DNS, that a selected port guard covers it, or that a tunnel is a VPN service. It also reads separate bridge-forward drop rules with explicit TCP/UDP/TCP+UDP destination ports on selected Linux bridge ports, including ports used for DoT/DoQ, broad HTTPS/QUIC restrictions or alternate ports. These are broad port matches, not payload inspection: TCP/443 also matches ordinary HTTPS and UDP/443 matches all QUIC/HTTP/3. VPN tunnels, unlisted alternate ports and payload-level DoH remain uncovered. Tunnel inventory is diagnostic evidence only; tunnel policy coverage is not verified. The audit invokes read-only `stealth-suite firewall stats` and `stealth-suite bridge stats` when the core CLI is installed. It reports bridge UCI selections separately from the `bridge stealth_suite_bridge` runtime table state and joins configured rule IDs to exact Suite-owned runtime action, instrumentation state and packet/byte counters. Missing instrumentation is unknown, not zero; counters are cumulative per rule and may overlap if configured rules overlap. It makes no UCI or firewall changes, does not reset counters or touch DHCP, RA, resolver configuration or active DNS policy; temporary files are removed after inspection.

## Design required before per-network profiles

A later profile implementation must not infer isolation from interface names alone. Before enabling policy on any network, it must identify:

1. the exact client-facing resolver instance and its bind/listen interface and port;
2. the DNS handoff for IPv4 DHCP option 6 and IPv6 RA RDNSS / DHCPv6 DNS;
3. whether multiple interfaces share a resolver or upstream policy namespace;
4. whether a client can reach another router-local resolver port or an upstream DNS server directly;
5. the supported firewall backend and exact existing ruleset ownership; and
6. a recoverable previous state for every managed file and firewall object.

The implementation should use isolated resolver instances or a resolver-supported per-client/per-subnet policy mechanism where available. If the chosen resolver cannot reliably distinguish the target client networks, Stealth Suite must refuse to create separate profiles rather than pretend the policies are isolated.

The intended UX is named profiles (for example, default, guest, strict and custom), assignable to a verified network or subnet, with per-profile feeds/categories and local exceptions. A policy preview should show the exact interfaces, resolver listeners, DHCP/RA DNS advertisements and rules that would change before the administrator confirms activation. Existing networks must retain their current DNS path unless explicitly selected.

## Encrypted DNS boundaries

Router DNS filtering applies to queries that traverse a resolver instance managed by the router. A device using its own DoH, DoT or DoQ resolver can bypass that policy. Reporting should distinguish observed evidence from inferred bypass; it must not claim that every encrypted DNS session is detectable.

Any enforcement is a separate, explicit opt-in module. It must be narrowly scoped to selected networks/devices, preview the affected firewall rules, preserve an undo path, and avoid blanket TCP/443 blocking. Blocking TCP/853 alone does not cover DoH or all DoQ deployments and must not be marketed as complete encrypted-DNS prevention. IP/domain endpoint lists are inherently incomplete and can create collateral damage when providers share addresses. Managed browser/OS policy remains the more reliable control for enrolled devices.

## Rollback and acceptance tests

Before profile enforcement can be advertised, automated tests must prove:

- one profile applies only to its assigned network and a different profile remains active elsewhere;
- IPv4 and IPv6 clients receive the intended resolver through DHCP/RA/DHCPv6;
- clients cannot accidentally fall back to an unfiltered local resolver because of an added listener or stale advertisement;
- reload, reboot, WAN reconnect and package upgrade preserve assignments;
- a failed resolver restart or firewall commit restores the previous state;
- disabling/uninstalling the feature removes only Stealth Suite-owned rules and leaves pre-existing administrator rules unchanged; and
- resource use stays within the budget on a low-memory MT7620A-class device.

Until these gates pass, no per-network DNS profile or comprehensive encrypted-DNS enforcement control should be shown as implemented. The separate Firewall & NAT page may expose only the limited opt-in TCP/853 and UDP/853 port guards, with the scope warning above. The Network DNS Audit remains read-only; its live counter inspection does not modify firewall state or claim universal encrypted-DNS detection.
