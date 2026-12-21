# Requirements-to-implementation traceability

This file keeps the complete 18 December 2026 handoff in scope. “Implemented” means code and tests exist at the stated level; it does not imply target-router acceptance. Unsupported and excluded features remain visible here rather than being silently dropped.

| Handoff area | Current state | Evidence / next implementation gate |
|---|---|---|
| Product separation and OpenLink coexistence | Standalone package structure retained; no OpenLink dependency or edits | Optional captive-portal network exceptions still need policy-engine implementation and tests |
| Shared UCI/core/capability architecture | Partial, implemented | `stealth-suite-core`; CLI capability inventory and host tests. rpcd API, unified event/transaction framework and full ownership ledger remain outstanding |
| Firewall WAN input/ICMP controls | Not implemented | Need per-WAN zone/interface selectors, ownership-safe original-value capture/restoration and explicit apply/rollback; the current independent nft policy engine does not rewrite WAN UCI zones |
| nftables Filter/address lists/NAT | Partial: dual-stack Raw/Filter (prerouting/input/forward/output/postrouting), family-specific IPv4/IPv6 address sets, ICMPv4/ICMPv6 numeric type/code matching; NAT remains IPv4-only | Typed UCI renderer, Raw/Filter/NAT hooks, reusable family-specific address sets and named `ifname` interface groups, `nft -c` precheck, dedicated `inet stealth_suite` table, pending confirmation/watchdog, rollback, foreign-table and drift protection; host-mocked nft only, native parser/kernel acceptance outstanding |
| nftables Raw/prerouting and IPv6 | Partial: dual-stack Raw-priority and Filter rules across prerouting/input/forward/output/postrouting | Typed rules reject conntrack-state matching throughout the Raw family, enforce hook-specific interface availability, and use the nftables raw priority. Prerouting/output are before conntrack; input/forward/postrouting are later. Ingress/bridge hooks and IPv6 NAT require separate family/hook validation, parser tests and transactional rollback |
| Bridge/VLAN and flow offload | Read-only capability/flow-offload inspection only | No bridge/VLAN control; kernel support must be detected and offload policy behavior tested |
| Per-interface/network/client selectors | Partial: static named Linux-device interface groups are supported in Raw/Filter/NAT; logical-network/client discovery and hotplug state remain outstanding | Static group-based policy targeting is implemented; `firewall status` reports members absent from `/sys/class/net` as pending. Logical-interface/client discovery and automatic hotplug reconciliation remain outstanding |
| Linux sysctl tunables | Partial: six global allowlisted parameters plus a bounded read-only dynamic catalogue | Runtime/persistent apply, original-value ownership and restore are tested with mocks; catalogue covers available `/proc/sys`, loaded module parameters, selected NIC queue attributes and boot command line. Per-interface/driver/module write controls and boot-only parameter changes remain excluded from the writable path |
| MikroTik-inspired filter/raw/address lists/mangle/NAT/conntrack | Partial: dual-stack Raw/Filter/address sets, IPv4 NAT, plus read-only conntrack diagnostics | Filter/actions, family-specific address sets, numeric ICMP type/code, masquerade, static SNAT, DNAT and redirect have host-tested render/apply/rollback. Mangle, marks, traffic control, IPv6 NAT and conntrack tuning remain outstanding |
| Routing/PBR/mwan3/mwan4 | Partial: native LuCI editor for installed PBR service and native `policy` / `dns_policy` UCI sections; mwan3/mwan4 diagnostics remain read-only | Conditional menu when `/etc/config/pbr` exists; validates target tokens, ports, protocol choices and supported chains; new policies default disabled; does not allocate marks/tables or modify firewall chains. PBR/mwan4 strategy compatibility, installed-service apply/reload and real forwarding acceptance remain outstanding. mwan3/mwan4 configuration adapters not implemented |
| PCC and weighted multi-WAN | Design only | Must implement complete conntrack affinity, collision-safe marks, route tables, NAT/return path and health/failover testing with exactly one WAN manager |
| Presence and Trusted Device Control | Read-only ARP/NDP/wireless observations | Not authentication; anchor groups, confidence, grace, schedules, enforcement and recovery remain outstanding |
| DNS AdBlock/SafeShield baseline | Implemented to a meaningful host-tested extent | See `docs/current-status.md`; live dnsmasq/Unbound/SmartDNS and broader SafeShield parity still need target tests |
| DNS resolver adapters | dnsmasq, constrained OpenWrt Unbound, constrained OpenWrt SmartDNS | Adapters reject unsupported topology rather than guessing; SmartDNS needs real tests |
| DNS enforcement/DoH/DoT/DoQ/bypass | Not implemented | Must remain optional, scoped, and avoid blanket HTTPS/VPN disruption |
| CNAME-aware / URL / cosmetic filtering | CNAME status diagnostics only; target filtering not implemented | dnsmasq/SmartDNS adapters report no upstream CNAME-target inspection; Unbound local-zone alias behavior needs live chain tests. Browser/client component remains separate; no default HTTPS interception |
| Statistics/privacy | Partial | Unbound aggregate counters are opt-in; no fabricated blocked counts or per-device reports |
| CrowdSec | Package presence detection only | Firewall-bouncer adapter, secret handling and external-config preservation outstanding |
| Device/network inventory | Partial | Read-only device list now joins non-expired DHCP leases, IPv4/IPv6 neighbors, Wi-Fi associations and administrator MAC labels with an ARP fallback; network groups, policy assignment, presence enforcement and history remain unimplemented |
| Unified LuCI UI | Partial | Existing DNS UI preserved; new core diagnostic/tunables pages added; major feature pages remain to be implemented alongside backends |
| Transaction/backup/recovery | Separate versioned DNS and core-UCI archives; tunables narrow ownership-aware transaction; firewall has owned-table timed rollback | DNS restore validates and rolls back DNS-owned files. Core restore validates UCI/labels, creates a pre-restore checkpoint, disables activation and atomically replaces only `/etc/config/stealth-suite`. External packages and live runtime are not restored. Shared cross-module runtime-state recovery/crash reconciliation remains outstanding |
| RPC/ACL security | Existing DNS ACL retained and extended for core UCI tunables | No arbitrary shell RPC; narrow ubus API still needs design and tests |
| APK/IPK/multiarch compatibility | Metadata and one OpenWrt 25.12.6 MT7620 SDK workflow | No current CI run/artifacts from this increment; X-WRT/APK and multiple architecture SDK builds remain unverified |
| MIR3 resource acceptance | Not tested | Exact matching SDK/kernel/package ABI, real device performance, flash writes and rollback are release gates |
| GitHub source publication | Recovery branch and subsequent development commits published | `recovered/stealth-suite-20261221`; verify latest remote SHA and latest host/SDK Actions runs before treating an increment as accepted |
| Full local PC Git clone and offline bundle | Not yet generated for this increment | Must be made from the accepted remote commit and verified against GitHub before final release delivery |
| TTL / IPv6 Hop Limit rewriting | Explicitly tracked, blocked/excluded | User requested it; excluded from implementation under the established safety boundary. Safe MSS/DSCP/classification/QoS remain in scope |

## Required anti-regression checks for every feature increment

1. Keep the DNS implementation and tests intact while expanding the suite.
2. Never silently enable a disruptive module or alter live router settings during source development.
3. Do not overwrite foreign nftables tables/chains/sets, routes, fwmarks, sysctl files or resolver configuration.
4. Keep external routing managers as owners of their state unless a documented adapter is implemented and exact-version tested.
5. Do not show a LuCI control as operational unless its backend operation, validation, lifecycle and failure path exist.
6. Mark every feature as runtime-tested, host-tested, read-only, experimental, unsupported or not implemented.
