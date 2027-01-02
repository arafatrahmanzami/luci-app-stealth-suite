# Stealth Suite release notes

## Current validation checkpoint — 2027-01-02

The current package implementation remains DNS `0.1.0-r25`, core `0.3.0-r139`, LuCI `0.1.0-r84`, meta `0.3.0-r12`. The OpenWrt 24.10.8 build-workflow metadata correction is commit [`100ffe869e2290c5f3c5d5faaad3f4729afd1fa2`](https://github.com/arafatrahmanzami/luci-app-stealth-suite/commit/100ffe869e2290c5f3c5d5faaad3f4729afd1fa2); a subsequent test-comment-only correction is `4fc3d025df12dd91c61169e6b9bbb2b477ef4af9`.

### Passed on the latest workflow head

- **Imou LC-HX3001 / HX21:** ImmortalWrt 24.10.6 Filogic AArch64 IPK build [workflow 53287830579](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53287830579) passed all steps. Dependency-complete artifact [18462490299](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53287830579/artifacts/18462490299), ZIP SHA-256 `42b8798ddefb4cba053057c8d71d40d0a1aecf379ca1c513e939bb0aeeb4cf84`. It contains the four Suite IPKs, target `ip-bridge` and its `libnl-tiny1` runtime dependency; all embedded checksums pass.
- **Previously passed native MIR3 target build:** package-source-identical commit `5432483` passed the X-WRT 6.18.55 MIR3 MIPS/APK workflow [53273299134](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53273299134). Dependency-complete artifact [18458225307](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53273299134/artifacts/18458225307), ZIP SHA-256 `cf942562d901649e06232975a7a60f4b299d747089e02f9fb32f02c9ad4a76ff`. It contains all four Suite APKs plus `ip-bridge` and `libnl-tiny1`.

### Exact-head jobs still running when this checkpoint was recorded

- Host suite [53287830512](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53287830512) passed all 16 steps, including native nftables, POSIX/Lua/feed, Chromium companion, real SmartDNS parser/startup, real Unbound parser, BusyBox ash/awk and offline Git-bundle verification. Source bundle [18461933482](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53287830512/artifacts/18461933482), ZIP SHA-256 `9ce1a5bce0e2dd1563be50ffdbadcb1c9082f77887a4c33b5fa3309953139dd4`, exact HEAD `100ffe8`.
- X-WRT MIR3 rebuild [53287830590](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53287830590): still building host tools/toolchain/kernel config. It reruns the successful native package build on workflow head `100ffe8`.
- OpenWrt MT7620 matrix [53287830535](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53287830535): OpenWrt 24.10.8/IPK and 25.12.7/APK jobs are still downloading their pinned SDK archives. The prior `5432483` 24.10.8 attempt failed because the restored `ip-bridge` recipe was missing from the SDK's generated package metadata. The new workflow invalidates the stale scan files, runs `make prepare-tmpinfo`, and asserts `Package: ip-bridge` exists before compilation. This correction is not considered passed until the exact-head job produces the expected six-package bundle.
- Imou's exact-head package job [53287830579](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53287830579) is complete and successful.

No physical router was modified or installed. These are cross-build, host-test and artifact-integrity checks, not runtime acceptance. Package install/upgrade/remove, service lifecycle, DHCP/RA, actual client traffic, firewall and PCC packet paths, VLAN apply/read-back/rollback, failover and resource use remain on-device gates. No production tag or GitHub Release exists.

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
