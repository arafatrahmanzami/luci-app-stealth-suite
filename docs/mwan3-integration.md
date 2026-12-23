# Native mwan3 integration

Stealth Suite exposes this editor only when `/etc/config/mwan3` exists and `/etc/config/mwan4` does not. If both WAN-manager configuration files are present, both manager editors refuse writes. The page edits only native `/etc/config/mwan3` UCI sections; the installed mwan3 service remains responsible for probes, packet marks, firewall policy rules, routing tables, policy selection and runtime lifecycle. The firewall backend is implementation-specific: older packages use their legacy iptables integration, while the OpenWrt 25.12 nftables fork uses a separate `inet mwan3` table.

## OpenWrt 25.12 nftables variant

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

## Ownership and safety

The editor refuses to operate when an mwan4 config is also present. It checks the mwan3 mark mask against configured PBR mark bits and does not allocate marks or start/stop/reload mwan3. The read-only diagnostics can display configured masks and observed mark expressions, but do not infer ownership or declare unobserved bits available. The page does not create routes, alter firewall zones, modify PBR or configure modem links. Back up `/etc/config/mwan3` and verify routing/NAT/return-path behavior with real traffic before enabling a WAN policy.

Upstream references:
- OpenWrt 25.12 nftables mwan3 fork and source branch: https://github.com/dl12345/mwan3/tree/openwrt-25.12
- 25.12 fork UCI schema: https://github.com/dl12345/mwan3/blob/openwrt-25.12/files/etc/config/mwan3
- 25.12 fork conntrack-event migration: https://github.com/dl12345/mwan3/blob/openwrt-25.12/files/etc/uci-defaults/mwan3-migrate-flush_conntrack
- 25.12 fork nftables service skeleton: https://github.com/dl12345/mwan3/blob/openwrt-25.12/files/lib/mwan3/mwan3-skeleton.nft
- https://github.com/openwrt/packages/blob/master/net/mwan3/files/etc/config/mwan3
- https://github.com/openwrt/packages/blob/master/net/mwan3/files/usr/sbin/mwan3track
- https://github.com/openwrt/packages/blob/master/net/mwan3/files/etc/uci-defaults/mwan3-migrate-flush_conntrack
