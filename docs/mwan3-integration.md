# Native mwan3 integration

Stealth Suite exposes this editor only when `/etc/config/mwan3` exists and `/etc/config/mwan4` does not. If both WAN-manager configuration files are present, both manager editors refuse writes. The page edits only native `/etc/config/mwan3` UCI sections; the installed mwan3 service remains responsible for probes, packet marks, firewall policy rules, routing tables, policy selection and runtime lifecycle. The firewall backend is implementation-specific: older packages use their legacy iptables integration, while the OpenWrt 25.12 nftables fork uses a separate `inet mwan3` table.

## OpenWrt 25.12 nftables variant

The package is named `mwan3-nft` (version 3.6.12 in the inspected source branch), declares `CONFLICTS:=mwan3`, and is a replacement for—not a companion to—the conventional iptables `mwan3` package. It depends on the nftables and ucode runtime components supplied by that OpenWrt 25.12 feed. Do not install both variants.

The `dl12345/mwan3` `openwrt-25.12` branch (3.6.12) is an nftables-backed implementation, not the older iptables dataplane. It creates and owns its standalone `table inet mwan3` and corresponding chains, sets, marks, routing rules and tracker lifecycle. This is separate from both fw4's `inet fw4` table and Stealth Suite's `inet stealth_suite` table.

Its current UCI sample retains the section/option shape used by this editor: `globals` with `mmx_mask`, `interface`, `member`, `policy`, and `rule`, with `use_member` and `use_policy` references. The fork also consumes `flush_conntrack` as an event list containing `ifup` and/or `ifdown`; its migration script converts legacy `always` to both events and removes legacy `never`. The Stealth editor's existing UCI model and validation therefore match this fork's inspected schema.

That is a schema-compatibility finding, not proof that the fork is installed, running, or functioning on a particular router. The editor does not select a backend, load its nft table, allocate mark bits, or control its service. Confirm the selected mwan3 package/version and test routing, failover, sticky state, conntrack behavior and return paths on the actual target before deployment.

## Interface tracking and native controls

The interface editor maps each mwan3 interface section to its logical network interface name and exposes:

- IPv4/IPv6 family, tracking targets, reliability, tracking method, probe count/timeout/interval and down/up thresholds.
- Native `flush_conntrack` event-list values `ifup` and `ifdown`. The installed mwan3 migration script converts legacy `always` to both events and removes legacy `never`; the Stealth editor does not write those obsolete scalar values.
- Failure/recovery intervals and `keep_failure_interval` behavior.
- Probe packet size, maximum TTL, optional SSL for httping, optional quality checks, and failure/recovery latency/loss thresholds.

The editor validates these fields with the shared bounded validator while preserving mwan3's own section names and option format. It does not translate mwan3 sections into mwan4 sections.

## Members, policies and rules

- A member maps an existing mwan3 interface section to a metric and positive weight.
- A policy references members; lower metrics are preferred and equal-metric online members are weighted together. Last resort may use default, unreachable or blackhole.
- A rule may match family, protocol (including ICMP), source/destination addresses, logical source interface and TCP/UDP ports, then references an existing policy. Sticky affinity and timeout remain native mwan3 behavior.

## ISP-Split compatibility and ownership

The user-linked kiddin9/openwrt-isp-split repository is a fork of jihebube/openwrt-isp-split. The inspected fork remains at v0.2.1 / commit 5683274 (last pushed 2026-10-28). The active upstream has advanced to v0.7.0 / commit 9a80755 (pushed 2026-12-24), so the fork is now further behind; treat the user's fork contract as the primary target and the current upstream as an additional compatibility reference. Importantly, the older fork itself explicitly requires nftables mwan3 3.6.0+ and names the render_config_ipsets function marker in /lib/mwan3/mwan3.sh as its preflight check. It documents the official OpenWrt 24.10 mwan3 package as the incompatible iptables implementation; OpenWrt 25.12 is its complete x86_64 validation target, while ARM/MIPS is described as theoretical pending device testing.

The inspected v0.2.1 fork's CLI writes option isp_split '1' on its generated mwan3 rules and uses the same tagged rule-section convention found in upstream v0.6.0. Both versions use the ISP-Split-owned ipset/rule sections and write ISP destination sets and matching policy rules into the external inet mwan3 table. Its rule order is significant because mwan3 is first-match. The Suite compatibility adapter therefore:
- detects the separately named mwan3-nft package as well as the conventional mwan3 package;
- checks the exact render_config_ipsets marker and requires an installed manager version of 3.6.0 or newer; a missing/unparseable version is UNKNOWN and a lower version fails instead of being certified;
- requires `nft list table inet mwan3` for the linked kiddin9 fork's runtime-table gate; same-named `ip`/`ip6` tables are inventory-only and do not pass that requirement. It also counts explicitly tagged ISP-Split rule sections and reports the configured mwan3/PBR mask overlap;
- filters ISP-Split-tagged rule sections out of the Suite's generic mwan3 editor and its validation loop.

The adapter's renderer-marker and tagged-section checks are compatible with the inspected v0.2.1 fork's source contract. That exact fork's `need_nft()` function and `tools/router-preflight.sh` both require `nft list table inet mwan3`; a table in `ip` or `ip6` does not make its CLI pass that gate. The Suite therefore reports `inet` as the required runtime table and treats other-family matches as diagnostic-only rather than compatibility success. This is deliberately only table-presence detection. It does not prove forwarding or backport the upstream's later changes into the fork. The adapter is read-only with respect to ISP-Split: it does not edit /etc/config/mwan3, its ISP-Split-owned UCI sections, inet mwan3, its sets/chains, marks, routes or service lifecycle. Do not use the Suite's generic rule editor to modify ISP-Split-tagged rules; make ISP-specific changes with the ISP-Split utility. A passing renderer marker and minimum-version check, plus table presence, are still inventory evidence—not an end-to-end compatibility certification.

For mark coexistence, the inspected mwan3-nft defaults use mmx_mask=0x3f00; PBR commonly defaults to fw_mask=00ff0000. Those masks are disjoint, but local overrides must be checked on the router. ISP-Split inherits mwan3's mark mask and does not get a separate Suite-owned allocation. The Suite never fills or reuses any bits based on a presumed free mask.

The upstream ISP-Split v0.7.0 README says its 25.12 x86_64 target has full validation and only describes ARM/MIPS support as theoretical. The MIR3's 128 MiB memory matches its stated minimum recommendation, but does not establish that the exact MIPS build, kernel nftables features, memory use or multi-WAN forwarding works. The inspected `kiddin9/modemfeed` tree declares only `luci-app-gpoint` as a Git submodule; it does not contain an `mwan3-nft` submodule. The separate `dl12345/mwan3` `openwrt-25.12` branch was inspected independently and declares mwan3 3.6.12. Use a build/feed matching the actual firmware rather than installing a 25.12 package onto another ABI.

## Ownership and safety

The editor refuses to operate when an mwan4 config is also present. It checks the mwan3 mark mask against configured PBR mark bits and does not allocate marks or start/stop/reload mwan3. The read-only diagnostics can display configured masks and observed mark expressions, but do not infer ownership or declare unobserved bits available. The page does not create routes, alter firewall zones, modify PBR or configure modem links. ISP-Split-tagged rules are hidden by the Suite editor, but unmarked administrator-owned mwan3 rules remain visible and editable. Back up `/etc/config/mwan3` and verify routing/NAT/return-path behavior with real traffic before enabling a WAN policy.

Upstream references:
- OpenWrt 25.12 nftables mwan3 fork and source branch: https://github.com/dl12345/mwan3/tree/openwrt-25.12
- 25.12 fork UCI schema: https://github.com/dl12345/mwan3/blob/openwrt-25.12/files/etc/config/mwan3
- 25.12 fork conntrack-event migration: https://github.com/dl12345/mwan3/blob/openwrt-25.12/files/etc/uci-defaults/mwan3-migrate-flush_conntrack
- 25.12 fork nftables service skeleton: https://github.com/dl12345/mwan3/blob/openwrt-25.12/files/lib/mwan3/mwan3-skeleton.nft
- https://github.com/openwrt/packages/blob/master/net/mwan3/files/etc/config/mwan3
- https://github.com/openwrt/packages/blob/master/net/mwan3/files/usr/sbin/mwan3track
- https://github.com/openwrt/packages/blob/master/net/mwan3/files/etc/uci-defaults/mwan3-migrate-flush_conntrack
