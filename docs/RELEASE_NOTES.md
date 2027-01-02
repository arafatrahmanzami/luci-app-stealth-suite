# Stealth Suite release notes

## Current verified implementation checkpoint — 2027-01-02

The implementation candidate is `b102382db9e066f03acb2b637d3765691321962a` on `work/resolve-outstanding-20261225`. Package versions: DNS `0.1.0-r25`, core `0.3.0-r139`, LuCI `0.1.0-r84`, meta `0.3.0-r12`.

### Verification and package builds

- Host workflow [53175969081](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53175969081) passed native nftables, POSIX/Lua/feed, Chromium companion, real SmartDNS config/startup, real Unbound parser, BusyBox ash/awk and offline Git-bundle verification.
- Imou HX21 / LC-HX3001 ImmortalWrt 24.10.6 Filogic AArch64 IPK: workflow [53175969100](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53175969100), artifact `18415603334`, ZIP SHA-256 `5db892f27e805ad2faffba738fdd072a2b419e63657e698b443e9950e99fc5af`.
- OpenWrt 24.10.8 MT7620 IPK and OpenWrt 25.12.7 MT7620 APK: workflow [53175969131](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53175969131), artifacts `18415949925` (SHA-256 `7082aff14827d71481876b761256eea7aa871f2f4904f38099726a1fbba0df52`) and `18416602172` (SHA-256 `03bed76896fb97e905666e9b64d653ca81b950890e3313a9ab73264f5b68d146`).
- Native Xiaomi Mi Router 3 / X-WRT 6.18.55 MIPS/APK: workflow [53175969180](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53175969180), artifact `18417929049`, ZIP SHA-256 `172a5a0f63e69b6ada3e7b3dce1414212a73a95745813ef5bf7898b211d47784`. The build used pinned X-WRT source `d4ebb18563a339494615984509e9a149fb320090`, pinned package/LuCI feeds, the `xiaomi_miwifi-r3` profile and kernel 6.18.55. It built the four Suite APKs and `ip-bridge-7.3.0-r1.apk`; `ip-bridge` depends on `libnl-tiny1-2025.12.02~40493a65-r1.apk`.
- The four published target archives and their package manifests were downloaded and verified. The two IPK bundles' control records declare `Architecture: all`. The native X-WRT artifact's `SOURCE.txt` records exact source/feed/target information.
- A follow-up X-WRT packaging workflow is rebuilding the MIR3 archive with `ip-bridge` and `libnl-tiny1` included as an offline dependency closure. Until that new artifact passes checksum verification, keep the matching pinned X-WRT feed enabled or install those exact dependencies from the matching firmware package set.

These are host and package-build results only. Neither physical router has been installed, modified or tested for DHCP/RA delivery, resolver lifecycle, packet paths, VLAN apply/read-back, rollback or resource consumption. No production tag or GitHub Release was published. Generic OpenWrt MT7620 packages are not substitutes for the native X-WRT MIR3 build.

### Implemented scope in r139

- Router DNS protection with feed-based domain filtering, local allow/block rules, temporary exceptions, source provenance, constrained dnsmasq, UCI-managed Unbound RPZ and SmartDNS adapters, atomic activation, backup and rollback.
- Read-only topology/WAN discovery across netdevs, netifd logical networks, DSA/switch and legacy swconfig, bridges/VLANs, macvlan/ipvlan, wireless/mesh, tunnels and USB modem interfaces; DHCP/IPv4 neighbour/IPv6 neighbour/Wi-Fi associations and administrator labels feed advisory device inventory.
- Suite-owned dual-stack nftables Raw/Filter/NAT/mangle policy, typed IPv4/IPv6 NAT and hairpin rules, TTL / IPv6 Hop Limit rewriting, DSCP/MSS controls, address lists and interface groups, timed apply/confirm/rollback and drift/foreign-table guards.
- Separate bridge-family firewall table with early prerouting, input, forward, output and postrouting hooks; opt-in netifd bridge manager for STP, IGMP/MLD snooping, multicast querier/version and per-port isolation, with transactional journal, timed confirmation, rollback and kernel read-back.
- Typed fw4 manager for Suite-prefixed zones, forwardings, DNAT redirects, SNAT/masquerade, restricted firewall rules and bounded flow-offload defaults; no arbitrary fw4 expressions or generic unrestricted CRUD.
- Standalone optional dual-stack weighted PCC dataplane with separate IPv4/IPv6 maps, route tables/RPDB rules, conntrack affinity, transactional apply/rollback, optional ICMP family health checks and default-off periodic health reconciliation. It refuses unsafe coexistence with native mwan3/mwan4/ISP-Split ownership; PBR is allowed only with disjoint marks.
- Native PBR, mwan3 and mwan4 configuration editors, ISP-Split compatibility inventory/guards, read-only routing-resource diagnostics and administrator-declared external-resource ownership ledger.
- Ten bounded global sysctl tunables and nine per-interface IPv4/IPv6 tunables, each allowlisted and ownership-aware; event-driven netifd refresh without a polling daemon.
- SQM/CAKE integration remains externally owned by sqm-scripts. The Suite reads qdisc/rate/mode telemetry, exposes bounded CAKE advanced options through the upstream UCI model, derives optional PCC weights from an exact enabled SQM queue, and offers DSCP-class aggregate policing. It does not claim authenticated per-device QoS or hierarchical host shaping.
- Separate optional Chromium Manifest V3 browser companion for bounded local URL/cosmetic rules. It is not a router package and does not synchronize automatically with the router.

### Remaining limitations and acceptance gates

- Physical-router install/upgrade/remove, package manager dependency resolution, procd lifecycle, DNS DHCP/RA delivery, real client queries, firewall/bridge packet-path captures, recovery rollback and CPU/RAM/flash/CPU-load acceptance remain outstanding on both routers.
- Automatic VLAN membership/trunk/access/segmentation provisioning is not implemented. MIR3 swconfig/UCI VLAN rows match in the supplied snapshot, but physical connector and CPU-port mapping is not certified. The supplied Imou snapshot shows `br-lan vlan_filtering=0`; full DSA `phys_port_name` / `phys_switch_id` identity remains unavailable. Do not apply VLAN changes based on guessed port roles.
- Bridge STP, IGMP/MLD snooping, querier/version and port isolation controls are implemented as opt-in netifd transactions; the live kernel packet path and target rollback still need testing.
- MAC-based device identity and PCC pinning are spoofable. Authenticated device identity, same-bridge/VLAN enforcement and hierarchical per-device fairness are not implemented.
- HTTPS DoH payload inspection, arbitrary encrypted DNS/VPN tunnel detection and universal bypass prevention are not guaranteed by the current port/endpoint controls.
- Advanced NAT maps/pools, automatic port-forward discovery/lifecycle, unrestricted fw4 options and full generic fw4 CRUD remain unsupported.
- Full DNS blocked-query attribution is partial: dnsmasq observations are opt-in/privacy-limited; SmartDNS blocked-hit statistics and authenticated durable per-client attribution are not implemented. CNAME-target blocking remains Unbound RPZ-only.
- Additional arbitrary sysctl, driver/module and boot-parameter writes remain excluded outside the explicit allowlists.

## Historical milestones

### Bridge local-output and postrouting hooks — core r101 / LuCI r79

The bridge-family local-output hook and egress postrouting filter hook were added to the independently owned `bridge stealth_suite_bridge` table. The implementation validates egress bridge-port identity, rejects invalid ingress/egress selectors, retains hook priorities and uses the existing owned-table/timed rollback safeguards. The target packet path still requires on-device verification.

### CAKE advanced controls — LuCI r71

Bounded CAKE ingress/egress options were added through upstream SQM `iqdisc_opts` and `eqdisc_opts`: host isolation, NAT awareness, DiffServ preset, wash, ACK filtering, GSO splitting and ingress-only autorate when download shaping is active. These options require CAKE and the advanced-options switch; sqm-scripts remains the qdisc/service owner.

### Earlier package/branch checkpoints

Older r100/r78, r82/r71 and r40/r39 package/build snapshots are historical records only. Use the current r139 baseline and current firmware-specific artifacts above; do not install packages from an older artifact because the filename or package architecture looks compatible.
