## 2027-01-02 — exact-head target build and package-discovery follow-up

- Package versions remain DNS `0.1.0-r25`, core `0.3.0-r139`, LuCI `0.1.0-r84`, meta `0.3.0-r12`; no functional package implementation version was changed.
- The Imou HX21 / LC-HX3001 ImmortalWrt 24.10.6 Filogic AArch64/IPK workflow passed on workflow head `100ffe8` ([run 53287830579](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53287830579)). Its six-package bundle [18462490299](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53287830579/artifacts/18462490299) includes the four Suite IPKs, AArch64 `ip-bridge` and `libnl-tiny1`; all checksums and control/dependency metadata were verified.
- The MIR3 X-WRT 6.18.55 native build passed on package-source-identical commit `5432483` ([run 53273299134](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53273299134), dependency-complete artifact [18458225307](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53273299134/artifacts/18458225307)). Exact workflow-head rerun `100ffe8` [run 53287830590](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53287830590) is still in progress.
- The exact-head host suite [run 53287830512](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53287830512) passed all 16 steps, including native nftables, POSIX/Lua/feed, Chromium, real SmartDNS and Unbound, BusyBox ash/awk and offline source-bundle verification. Source artifact 18461933482 has ZIP SHA-256 `9ce1a5bce0e2dd1563be50ffdbadcb1c9082f77887a4c33b5fa3309953139dd4` and exact HEAD 100ffe8.
- The OpenWrt 24.10.8/25.12.7 MT7620 matrix [run 53287830535](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53287830535) was still downloading SDK archives. The previous 24.10.8 attempt exposed a real SDK metadata-order defect: `ip-bridge` was restored after package scan. Workflow commit `100ffe8` now invalidates stale scan outputs, runs `make prepare-tmpinfo`, and verifies `Package: ip-bridge` is present before compiling. That fix remains unverified until the fresh 24.10.8 job builds/uploads its artifact.
- Corrected the MIR3 no-`swconfig` test comment: it describes a generic missing-utility fallback, not the supplied MIR3 snapshot. The test behavior is unchanged.
- Physical-router install/upgrade/remove, procd/resolver lifecycle, DHCP/RA, packet paths, VLAN apply/read-back/rollback, multi-WAN failover and resource measurements remain unverified. Neither router was modified; no production tag or GitHub Release was created.

## 2027-01-02 — bridge lower-link discovery and target evidence correction (core r139)

- Network inventory now supplements unavailable BusyBox `ip -d -o link` metadata with bounded, read-only `bridge -d link show` output. It records bridge-member lower-device names and whitelisted runtime bridge-port flags; this does not claim DSA `phys_port_name` / `phys_switch_id` identity.
- Regression fixtures include the Imou HX21-style `lan1@eth0`, `lan2@eth0`, `lan3@eth0` output, state and bridge flags. Unknown/unrecognized values remain `unknown`.
- Corrected target evidence: the supplied MIR3 dump does have `swconfig`; live VLAN 1/2/3 port sets match captured UCI rows with `enable_vlan=1`. Port 6 is recorded as the shared tagged 1-Gbit port, not automatically asserted to be the CPU port. The Imou dump shows the three `lan*@eth0` bridge members, VLAN 1 untagged membership and `br-lan vlan_filtering=0`.
- Core package revision advanced to `0.3.0-r139`. The Filogic AArch64 IPK and OpenWrt 24.10.8/25.12.7 MT7620 IPK/APK package builds passed. Exact-head host acceptance passed, including BusyBox ash/awk and offline Git-bundle verification ([workflow 53175969081](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53175969081), source artifact `18416572426`).
- Native X-WRT MIR3 build subsequently passed: pinned X-WRT revision `d4ebb18563a339494615984509e9a149fb320090`, target `xiaomi_miwifi-r3`, `ramips/mt7620`, `mipsel_24kc`, kernel 6.18.55, APK. Toolchain/kernel configuration, `ip-bridge`, all four Suite package builds, checksum creation and artifact upload passed ([workflow 53175969180](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53175969180), artifact `18417929049`, ZIP SHA-256 `172a5a0f63e69b6ada3e7b3dce1414212a73a95745813ef5bf7898b211d47784`). The artifact includes four Suite APKs; `ip-bridge-7.3.0-r1.apk` was built as a dependency but is not inside that bundle.
- README installation steps, current-status and requirements traceability now record the native MIR3 result and distinguish X-WRT from generic OpenWrt builds. These are package-build results only: neither physical router was installed, modified or packet-path tested. No production tag or GitHub Release exists.

## 2027-01-01 — Imou BusyBox and MIR3 switch-preflight fixes (core r138)

- Imou LC-HX3001 discovery now classifies explicitly declared macvlan/ipvlan/802.1Q/802.1ad devices when BusyBox `ip` lacks `ip -d -o link`, and still requires a unique live sysfs parent via `ifindex/iflink`. Regression coverage exercises interface inventory and WAN route correlation without network mutations.
- MIR3 bridge preflight now preserves selected `switch`/`switch_vlan` UCI configuration in its report when `swconfig` is unavailable. It reports runtime unavailable and never claims a hardware VLAN consistency match from UCI-only evidence.
- Core package advanced to `0.3.0-r138`. Implementation commit [`ccf9dab`](https://github.com/arafatrahmanzami/luci-app-stealth-suite/commit/ccf9dab03cb737bed4f5454352a9a9d5d37459ae) has a passed ImmortalWrt 24.10.6 Filogic AArch64 IPK build ([workflow](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53173651416), [artifact](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53173651416/artifacts/18415697209)); host tests, X-WRT MIR3 APK and OpenWrt 24.10.8/25.12.7 MT7620 builds were still running when this entry was written.
- Neither router was modified. Physical switch membership, runtime packet paths, target rollback and resource acceptance remain separate on-device gates. No production tag or GitHub Release was published.

## 2026-12-29 — bridge egress postrouting filter hook (core r100 / LuCI r78)

- Exact implementation commit `8305d59a65627d34e68f1ed15fba453226e3ee97` passed host run [52430924415](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52430924415) and dual-SDK run [52430924401](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52430924401).
- The bridge-family renderer now exposes `postrouting` as a filter hook at priority `-200`, after the forwarding-database decision. It requires a currently verified egress bridge port and rejects ingress-port selectors. It reuses existing packet selectors, static MAC groups, ordering, owned table and timed Apply/Confirm/rollback safeguards.
- LuCI makes ingress optional only for postrouting, requires egress there, and rejects an ingress selector; existing prerouting/input/forward validations are preserved. Bridge `output` is not exposed because it runs before physical bridge egress selection.
- Tests cover chain generation, egress matching, invalid ingress matching, missing/invalid egress, refusal to emit an output chain, UI selector validation, native nftables syntax, POSIX and BusyBox behavior.
- Package set: DNS `0.1.0-r25`, core `0.3.0-r100`, LuCI `0.1.0-r78`, meta `0.3.0-r12`.
- OpenWrt 24.10.8 MT7620 IPK artifact `18107066986` (SHA-256 `9852a3acc7bd1b9ca1870ea5c11723a6d16c4620e33c0a7b2f12c373bbdb2cc5`); OpenWrt 25.12.7 MT7620 APK artifact `18106288755` (SHA-256 `5db0b88e7583a9e7567fc67ed46e0171ab2d3d280a44143a5a37bd296a65a79d`); exact-head source bundle `18107248768` (SHA-256 `9adb1043917788db22fed12dbf2bb37b0c6e3423ca55378a35e30f9eb0178220`).
- No router install, OpenLink change, production tag or GitHub Release was performed. X-WRT/MIR3 ABI, live bridge/routing behavior, automatic VLAN isolation and target resource acceptance remain unverified.

# Changelog

## 2026-12-29 — bridge local-output filtering and early notrack (core r101, LuCI r79)

- Added the bridge-family local-output hook to the independently owned `bridge stealth_suite_bridge` table. The bridge selects the physical egress port before `NF_BR_LOCAL_OUT`; the backend therefore requires and sysfs-validates an egress bridge-port selector and rejects ingress selectors for this hook.
- Local-output filtering uses the bridge output filter priority (`200`), after the bridge destination-NAT priority. Existing prerouting/input/forward/postrouting hooks retain their established behavior. `notrack` is limited to early bridge prerouting before bridge connection tracking; it is rejected on output, input, forward and postrouting.
- Added regression coverage for output chain rendering, selected egress requirements, non-bridge/ingress rejection, prerouting `notrack`, later-hook rejection, and LuCI selectors. The same bridge regression scripts pass under the normal shell and BusyBox `ash`; native nftables and SDK CI remain the release gates for this increment.
- Package releases: core `0.3.0-r101`, LuCI `0.1.0-r79`. No router was modified; X-WRT/MIR3 ABI and live dataplane acceptance remain deferred until the matching environment is supplied.

## 2026-12-28 — route-correlated WAN discovery and early bridge ingress filtering (core r98/r99, LuCI r77)

- Exact implementation commit `350b3c672064641994d816abbae42ca08e538803` passed host run [52356252924](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52356252924) and dual-SDK run [52356252937](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52356252937).
- Core r98 correlates all-table IPv4/IPv6 default routes with the live netdev inventory, preserving per-route table, gateway, metric, protocol, source, multipath weight, link kind, operstate, carrier, parent and bridge master. The report is strictly read-only: route presence is not reachability, routes are not selected, and nothing is configured or modified.
- Core r99 adds a separately owned bridge-family `prerouting` filter chain at priority `-300`, before the forwarding-database decision. Existing bridge input/forward filter hooks remain at `-200`. LuCI exposes the early-ingress hook and rejects egress-port selectors there because the destination bridge port is not yet known. A prerouting accept only leaves this early chain; subsequent bridge input/forward policy still applies.
- Regressions cover IPv4/IPv6 defaults, weighted multipath, PPPoE/cellular/bridge-port route correlation, BusyBox compatibility, bridge prerouting rendering and rejection of invalid egress matching. Host CI additionally passed native nftables, POSIX/Lua/feed, browser, real resolver and exact source-bundle checks.
- Package set: DNS `0.1.0-r25`, core `0.3.0-r99`, LuCI `0.1.0-r77`, meta `0.3.0-r12`.
- OpenWrt 24.10.8 MT7620 IPK artifact `18074444620` (SHA-256 `b535d0ce6c00ce8a22ff864ad4fc29ee5e6f7bfd1d1e0eea96a0ea8ace2d986a`); OpenWrt 25.12.7 MT7620 APK artifact `18076091480` (SHA-256 `095871a03769a1fbe5ba53eb10b5b4da0d17a5755dfaaab415e7443ce29cd6be`); exact-head source bundle `18075817722` (SHA-256 `862e0432c071189b7831e06043ab9674233913b62e1e044de968b505823f1561`).
- No router install, OpenLink change, production tag or GitHub Release was performed. X-WRT/MIR3 ABI, live bridge/routing behavior, automatic VLAN isolation, STP/IGMP/MLD and target resource acceptance remain unverified.

## 2026-12-28 — bridge trusted-device MAC groups and UCI drift guard (core r96 / LuCI r76)

- Implementation commit `3d8680ffcbdc24dc6eeca56768f3532098a2c7dd` passed host run [52348401016](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52348401016) and dual-SDK run [52348400911](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52348400911). Host checks passed native nftables, POSIX/Lua/feed, Chromium, real dnsmasq/Unbound, SmartDNS, BusyBox ash/awk—including bridge tests—and offline Git-bundle verification.
- Bridge input/forward rules now reuse existing enabled `mac_group` sections as source/destination selectors. The backend validates group existence, enabled state, non-empty membership, valid/unique MACs and direct-MAC/group conflicts before mutation; it emits bridge-local `ether_addr` sets only for referenced groups. The LuCI bridge editor exposes the existing groups.
- Bridge Apply records the committed `stealth-suite` UCI checksum. Confirm refuses staged edits, export errors and committed configuration drift; rollback remains available. Changing a group requires an explicit bridge re-apply; MAC selection is not authentication or switch-level VLAN isolation.
- Package set: DNS `0.1.0-r25`, core `0.3.0-r96`, LuCI `0.1.0-r76`, meta `0.3.0-r12`.
- OpenWrt 24.10.8 MT7620 IPK artifact `18070664982` (SHA-256 `e7d92d8c547bf579505b0dfb06487d31a009003dd1f97ef1758cafad582a8393`); OpenWrt 25.12.7 MT7620 APK artifact `18074060031` (SHA-256 `b9af581ec062b3591b047fc0c167e3e0356123265b8a257c1309ea868e77e9d1`); exact-head source bundle `18073386468` (SHA-256 `67aade92fc025833aafb02bc484bc4dd82d03693a93cc8e51200302ab96a6b39`).
- No router install, OpenLink change, production tag or GitHub Release was performed. X-WRT/MIR3 ABI and live dataplane acceptance remain unverified.

## 2026-12-28 — LuCI DNS statistics clarity and r75 verification

- Implementation commit `642cebd4f7465840376bc18379ce03f433b3ee75` passed host run [52336395818](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52336395818) and dual-SDK run [52336395787](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52336395787). Host gates passed native nftables, POSIX/Lua/feed, 14 Chromium tests, real dnsmasq/Unbound parsers, real SmartDNS startup/query, BusyBox ash/awk and exact-head offline Git-bundle verification.
- LuCI advanced to `0.1.0-r75`. The DNS statistics page accurately describes dnsmasq requester history and partial persistent sinkhole-response observations, including the administrator-owned `logqueries=1` requirement, salted event-metadata storage, retention and attribution limits. Regression assertions cover the Lua form and status template.
- Package set: DNS `0.1.0-r25`, core `0.3.0-r94`, LuCI `0.1.0-r75`, meta `0.3.0-r12`.
- OpenWrt 24.10.8 MT7620 IPK artifact `18068545844` (SHA-256 `8467aac34f5953b11b78ea8c638c30da24e488b37ab5b34333e04971fb1f22ac`); OpenWrt 25.12.7 MT7620 APK artifact `18066279542` (SHA-256 `338d4e207b12e82911dc82d4bc5a49c6019d194d8f8999ccbf27efc274cf95d3`); exact-head source bundle `18068756182` (SHA-256 `ede99e4fa1615c887ed047251c70a65df1759c23d37755ab15da971068aa245e`).
- No router installation, OpenLink change, production tag or GitHub Release was performed. X-WRT/MIR3 ABI and live dataplane behavior remain unverified.

## 2026-12-28 — dnsmasq persistent sinkhole-response observations (DNS r25)

- Implementation commit `a974a4db3adb4991a2b53283a1fc78e1c4e97183` passed host run [52315856170](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52315856170) and dual-SDK run [52315856100](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52315856100). Host gates passed native nftables, POSIX/Lua/feed, all 14 Chromium tests, real dnsmasq/Unbound parsers, real SmartDNS startup/query, BusyBox ash/awk and exact-head offline Git-bundle verification.
- DNS package advanced to `0.1.0-r25`; core remains `0.3.0-r94`, LuCI `0.1.0-r74`, meta `0.3.0-r12`.
- dnsmasq periodic statistics now retain matched sinkhole-response observations as timestamp + salted SHA-256 event-metadata fingerprints. Persistent rows omit queried domains and clear requester addresses, deduplicate overlapping log-ring snapshots, prune by configured 1–30 day retention and cap at 50,000 rows. The feature requires the existing statistics opt-in and administrator-enabled `logqueries=1`; it never changes resolver logging. It remains partial evidence, not comprehensive DNS block classification.
- OpenWrt 24.10.8 MT7620 IPK artifact `18058662957` (SHA-256 `1dba76eff81f462c7ad6f8336e021488ac7a929ddc994ab260b9409017b2c7ca`); 25.12.7 MT7620 APK artifact `18059303733` (SHA-256 `ae3279fef446baa76588211640eb95e4ba31bb1545e6eafc5c2e435be66921f`); exact-head source bundle `18058864853` (SHA-256 `42a7177ccad2ed7f6b04002ba01b3eceb8669389ce958b21df130d33085f8a2b`). Both builds and source verification passed.
- No router installation, OpenLink change, tag or GitHub Release was performed. X-WRT/MIR3 ABI and live dataplane behavior remain unverified.

## 2026-12-28 — verified fw4 flow-offload defaults management (DNS r24 / core r94 / LuCI r74)

- Implementation commit `c29983b1feb4ba9dab615d13165fef325bfb88d1` passed host run [52309093527](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52309093527) and dual-SDK run [52309093366](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52309093366). Host gates passed native nftables, the full POSIX/Lua/feed suite, 14 Chromium tests, real SmartDNS startup/query, real Unbound, BusyBox ash/awk and exact-head Git-bundle verification. The fw4 flow-offload UI and public CLI dispatcher tests passed in POSIX and BusyBox.
- Both SDK jobs built and checksum-verified all four packages: OpenWrt 24.10.8 MT7620 IPK artifact `18055284992` (ZIP SHA-256 `cf9f16fdaaab1c4c7d22ec334d36071580b05aebaa53a2272adf3d59cf69311f`) and OpenWrt 25.12.7 MT7620 APK artifact `18056006868` (ZIP SHA-256 `cbb584a3fb5eb276edbcd652ec817a009b9a3a6dbf8bf716cefc744c9a7af804`). Exact-head source bundle `18054919284` (ZIP SHA-256 `725a53596370fbc493b07bf7dd3f52d8a4a0dea9d53d7a044777b48fa5b4556c`) passed `git bundle verify` and contains source metadata plus the browser companion archive.
- Package set: DNS `0.1.0-r24`, core `0.3.0-r94`, LuCI `0.1.0-r74`, meta `0.3.0-r12`.
- Added a narrow opt-in fw4 UCI manager operation for the unique `firewall.@defaults` section. Software/hardware flow-offload settings use snapshots, validation, timed confirmation, token watchdog, rollback and drift protection. The CLI dispatcher now preserves action/ID/field arguments correctly; wrong confirmation tokens are rejected. Flow offload is not enabled automatically; hardware acceleration depends on the platform/driver, and accelerated flows may bypass some firewall hooks/counters.
- No router installation, OpenLink change, production tag or GitHub Release was performed. X-WRT/MIR3 ABI and live dataplane behavior remain unverified.

## 2026-12-28 — verified DNS r24 / core r92 / LuCI r73 implementation

- Implementation commit `76e263f397c604c0390d94b9bff4a7b7ae439bb3` passed host run [52286807986](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52286807986) and dual-SDK run [52286807931](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52286807931). Host gates passed native nftables, the full POSIX/Lua/feed suite, 14 Chromium companion tests, real SmartDNS, real Unbound, BusyBox ash/awk and offline Git-bundle verification.
- Both SDK jobs built/checksummed all four packages: OpenWrt 24.10.8 MT7620 IPK artifact `18047380744` (ZIP SHA-256 `226cd5c59c01dffbc6bf1fcab201e72437cd686c4c431501eb540a5f03a287cb`) and OpenWrt 25.12.7 MT7620 APK artifact `18047076004` (ZIP SHA-256 `fd6fcf96e53443bbc9b6f0c77425d37154f2712861e8d0e11a8aca7e96844b95`). Exact-head source bundle `18047347476` (ZIP SHA-256 `7981c0850587efe262178308d0d671c6b2aac0c51639e1646248ae55d9287955`) contains the complete Git bundle and nested browser companion archive; Git bundle verification passed.
- Verified package set: DNS `0.1.0-r24`, core `0.3.0-r92`, LuCI `0.1.0-r73`, meta `0.3.0-r12`.
- Added an opt-in DoH endpoint feed source; this is feed-based endpoint policy, not HTTPS payload inspection. WAN discovery now detects anonymous netifd interface sections and default-route candidates. Core network discovery adds strictly read-only software/hardware flow-offload settings and live fw4 flowtable/rule inspection. It never changes firewall UCI, nftables tables or offload settings and does not infer hardware acceleration.
- No router installation, OpenLink change, production tag or GitHub Release was performed. X-WRT/MIR3 ABI and live dataplane behavior remain unverified.

## Historical checkpoint — verified r71 baseline, PBR and CAKE compatibility (2026-12-28)

- Exact work-branch head `64f97bd78cd7dc28747b8dfdbc1689c7843efac9` passed host run [52220697905](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52220697905) and MT7620 dual-SDK run [52220697907](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52220697907). Host gates passed native nftables parsing, POSIX/Lua/feed including CAKE validation, browser, SmartDNS, Unbound, BusyBox ash/awk and offline source-bundle verification.
- Verified package set: DNS `0.1.0-r19`, core `0.3.0-r82`, LuCI `0.1.0-r71`, meta `0.3.0-r12`. APK artifact `18020576330`; IPK artifact `18018774872`; source bundle `18019414435`.
- The PBR adapter now checks the installed Makefile-substituted PBR version, exact mwan4 UCI/service/strategy existence and manager conflicts. Strategy pseudo-targets use the native `mwan4_strategy_<name>` form, including full UCI section-name length.
- The standalone Chromium MV3 companion remains separately versioned `0.1.0`; it is not an OpenWrt package and starts disabled.
- No router installation, OpenLink change, production tag or GitHub Release was performed. X-WRT/MIR3 and live dataplane behavior are not certified.

## 2026-12-28 — verified CAKE SQM advanced options (r71)

- Adds strictly allowlisted CAKE ingress/egress options using upstream SQM `iqdisc_opts` and `eqdisc_opts` for host isolation, NAT awareness, DiffServ, wash, ACK filtering, GSO splitting and ingress autorate. The editor is gated behind the CAKE advanced switch, does not accept arbitrary `tc` text or `fwmark`, and never restarts/manages the external SQM service.
- Preserves existing out-of-band SQM option values while the advanced editor is disabled. Regression tests cover supported combinations, injection, conflicting modes, unsupported qdiscs, autorate direction/rate and preservation semantics.
- LuCI package release `0.1.0-r71` passed host run `52220697905` and both OpenWrt MT7620 SDK jobs in run `52220697907`.

## Unreleased — 2026-12-27

### Fixed
- Corrected the DSCP policer counter audit to validate the live family/class/rate/burst independently of `counter packets/bytes`; matching rules without inline counters now report `not_instrumented` instead of a false configuration mismatch.

### Added
- DSCP-class aggregate per-rule policing in the existing Suite-owned mangle transaction. Rules match IPv4/IPv6 DSCP plus ordinary interface/address/protocol/port selectors and drop traffic above a bounded token-bucket rate/burst. A lower-order `set_dscp` rule can classify traffic before a later policer. Stable owner markers let read-only `firewall stats` report packet/byte counts only when the live rule's family, DSCP class, rate and burst match current UCI; missing, ambiguous, uninstrumented or mismatched markers remain unknown. This is aggregate policing, not per-client fairness or hierarchical shaping, and does not manage CAKE/SQM.

### Fixed
- IPv6 DNAT now supports validated ascending host-address ranges with a single optional translated target port, and the optional hairpin postrouting match uses the same translated-address range. Target-port ranges on IPv6 address pools fail closed because the native nftables parser rejects that combination. Validation checks both endpoints and compares eight IPv6 hexadecimal groups without 128-bit arithmetic. Tests cover valid, equal, descending, malformed and prefix endpoints plus native nftables check-only for IPv6 pool/hairpin output.
- Network DNS Audit now joins each configured bridge-forward TCP/UDP drop rule to its exact Suite-owned runtime marker, action, instrumentation state and packet/byte counters. It distinguishes not-loaded, not-instrumented, unknown and not-checked evidence instead of presenting missing data as zero; counters are per-rule, cumulative and may overlap when rules overlap.
- The Network DNS Audit warning now accurately explains that selected bridge-port TCP/UDP destination-port rules can cover bridged ports; this does not inspect HTTPS DoH payloads or VPN tunnels.
- Network DNS Audit now populates the Suite UCI snapshot before bridge-rule parsing; failed UCI reads yield an empty snapshot and explicit unknown coverage rather than a missing-file error.

### Added
- Read-only bridge statistics report the owned `bridge stealth_suite_bridge` table state and exact Suite-owned rule action/instrumentation/packet/byte counters without creating, deleting or resetting bridge rules.
- Network DNS Audit counts enabled forward-chain bridge drop rules with explicit TCP/UDP/TCP+UDP destination ports, reports selected DoT/DoQ/HTTPS/QUIC/alternate ports, and joins that UCI evidence to read-only owner-marked bridge table counters. Payload-level DoH recognition, VPN inspection and universal bridged DNS enforcement remain unavailable.
- Bridge firewall rules now support optional TCP, UDP and combined TCP+UDP destination-port/range selectors in input/forward bridge hooks. This allows explicit bridged DNS, DoT and DoQ port guards using the existing per-rule port, ingress-port, action and timed transaction controls. It remains a port match, not DNS/TLS/QUIC payload inspection; HTTPS DoH and VPN tunnel contents are not identified.
- Network DNS Audit now reports configured custom TCP/UDP guard port lists and separately indicates whether TCP/443 or UDP/443 is selected. It continues to mark payload-level DoH/DoQ recognition as unavailable and does not infer that configured rules are live or effective.
- Encrypted-DNS port guards now accept up to 16 additional distinct TCP and UDP destination ports per client-ingress and/or router-output scope. Ports 53 and 853 are reserved for the existing standard controls. This remains broad port matching, not payload inspection; TCP/443 blocks ordinary HTTPS and UDP/443 blocks all QUIC/HTTP/3.
- Optional PCC weight source can remain manual (default) or derive per-WAN weights from the exact enabled SQM queue's upload/download rate on the live netifd device. Family maps normalize only healthy, routed lanes with a bounded largest-remainder allocator (total 255); rates outside 1–8000000 kbit/s and missing, duplicate or zero-rate SQM matches fail closed. This is read-only and never edits SQM config, rates or qdiscs.
- PCC/SQM mapping also compares configured PCC weight shares with enabled SQM upload/download rate shares when every enabled uplink has an exact runtime-device queue match. Missing queue matches suppress capacity percentages; this is a diagnostic only and never rewrites PCC weights or SQM rates.
- Read-only PCC-to-SQM mapping resolves enabled logical WANs through netifd `l3_device` and joins only an exact Linux-interface match to an enabled SQM queue. It reports queue rates/qdisc without inferring from logical names or coupling PCC weights to capacity.
- CAKE Diffserv reporting follows upstream sqm-scripts order: script defaults and squash flags first, then final `iqdisc_opts`/`eqdisc_opts` overrides. Ingress/egress modes and `wash`/`nowash` are reported separately.
- Independent opt-in IPv6 PCC upstream probes per WAN, using strict numeric IPv6 target validation and a separate `ping6` executable/timeout. A failed IPv6 target set excludes only that WAN's IPv6 lane; IPv4 route selection and IPv4 health probes remain independent. If all IPv6 lanes are unavailable, eligible IPv4 lanes continue with IPv4-only classification. Probes stay event/manual-refresh driven and add no polling daemon.
- Optional IPv6 PCC: independent IPv6 weighted `numgen` classification, `ip -6` route/RPDB state and family-separated snapshots within the existing timed Apply/Confirm/Rollback transaction. IPv6 is disabled by default; IPv6-less WANs are omitted from the IPv6 map, and IPv6-only WANs can operate without generating empty IPv4 rules. IPv6 local, loopback, link-local (`fe80::/10`) and multicast (`ff00::/8`) destinations bypass classification. Host tests cover dual-stack and IPv6-only apply/confirm/disable plus rollback after a partial IPv6 rule installation.
- IPv6 DNAT hairpin SNAT: adds a family-matched postrouting masquerade rule for DNATed connections, validated against the internal IPv6 target and restricted to explicit client-ingress/server-egress interface groups. IPv6 DNAT address pools remain unsupported.
- Read-only SQM/DSCP handling summary: associates enabled Suite egress DSCP policies with enabled CAKE queues by direct output device and static interface-group member (logical-network membership is shown as possible, not resolved). Reports `piece_of_cake.qos` best-effort mode, ingress `squash_ingress` ignore and `squash_dscp` wash behavior on the download/IFB path, and leaves firewall and SQM state untouched.
- Read-only CrowdSec per-family kernel drop counters: aggregate numeric nftables `counter packets`/`bytes` only on rules containing the exact configured set token and a `drop` verdict. Comments and similarly named sets are excluded; missing counters report `not_instrumented`, not zero. No CrowdSec tables, sets or decisions are modified.
- Exercise durable dnsmasq DHCP identity correlation through the BusyBox ash/awk suite as well as POSIX host tests; a missing DHCP lease file is a soft attribution miss, not a failed snapshot.
- Opt-in IPv4 DHCPv4 lease and IPv6 neighbor-table correlation for persistent dnsmasq client statistics: a separate capped history records timestamp, requester IP, MAC, best-effort hostname and opaque event ID without storing queried domains. IPv6 matching requires a valid neighbor `lladdr`; missing/invalid, FAILED/INCOMPLETE, multicast and unspecified neighbor entries are ignored. Missing lease/neighbor data is a soft attribution miss and does not interrupt per-IP statistics. Correlation remains best-effort, not authentication.
- Read-only CrowdSec firewall-bouncer registry evidence plus firewall-bouncer dropped byte/packet totals and aggregated Local API decision-stream GET/HEAD request counts. Bouncer identities are used only as internal selectors; output omits names/addresses. Metrics remain CrowdSec-reported evidence, not independent packet capture or a decision-sync replacement.
- On-demand, read-only SQM qdisc/class/filter telemetry for at most eight enabled queue interfaces, with bounded output and no changes to sqm-scripts runtime ownership.
- Standalone, opt-in IPv4 weighted PCC using conntrack-persistent connection marks, reserved per-WAN routing tables and RPDB priorities.
- Separate `inet stealth_suite_pcc` nftables ownership, with timed apply/confirm/rollback, one-shot watchdog, boot rollback for pending changes and boot reconstruction of confirmed profiles.
- Event-driven PCC reconciliation on selected WAN `ifup`, `ifdown` and `ifupdate` events; no polling daemon.
- Optional per-uplink IPv4 ICMP reachability checks with one or two literal targets; an unresponsive WAN is excluded during Validate/Apply/Refresh and matching netifd events. Probes are interface-bound, bounded to 1–5 seconds per target and disabled by default. They do not run periodically, so silent upstream outages are detected only at the next refresh.
- Local-destination bypass set generated from the IPv4 main routing table, merged into non-overlapping intervals before nftables rendering.
- PCC preflight/release collision checks for PBR marks, configured route-table IDs and rule priorities, live ip rules, nftables/legacy mark expressions, and administrator-declared resources.
- LuCI PCC profile/uplink/weight controls and fixed-subcommand validate/apply/confirm/rollback/disable controls.

### Added
- Optional per-rule incoming IPv4 TTL / IPv6 Hop Limit equality matching before rewrite, including first-hop-only matching when explicitly set.

### Corrected
- DNS `r14` fixes the POSIX AWK line-continuation error in IPv6 neighbor-to-hostname correlation; missing/invalid neighbor data remains a soft attribution miss.
- Make the persistent dnsmasq event-key validators portable to BusyBox awk; the accepted alphabet now matches the opaque key actually emitted. The same DHCP identity test runs in POSIX and BusyBox suites.
- Avoid awk exponentiation in IPv4 CIDR interval generation so BusyBox builds without math support can calculate local-route exclusions.
- Render the weighted `numgen ... map` expression directly in the mark bitwise-OR expression; avoid invalid inner parentheses rejected by nft.
- Guard all optional PCC tool/path/watchdog and saved transaction environment reads under `set -e`.
- Exercise confirmed PCC refresh with the optional lock/watchdog overrides unset.
- Guard optional PCC state-directory lookup against `set -e` when its environment override is unset.
- Report inactive, pending, confirmed-record and waiting-for-route PCC record states separately from live nftables status.
- Defer event-driven PCC refresh while a timed Apply transaction is awaiting administrator confirmation.
- Exercise the PCC nftables render with the host nft executable rather than the test's nft mock.
- Run PCC mark-allocation and dataplane suites under BusyBox ash/awk, and isolate the init boot smoke test's PCC state directory.

### Safety and scope
- PCC is IPv4 only and requires one unambiguous IPv4 default route per active uplink.
- Internet reachability probes are not implemented; link/default-route events are the only automatic failover signals.
- The PCC dataplane refuses to compete with installed/configured mwan3, mwan4 or ISP-Split; PBR is allowed only with separated mark masks and rule precedence.
- No X-WRT/MIR3 target-router acceptance is implied by host tests or official OpenWrt SDK package builds.
