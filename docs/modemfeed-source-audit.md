# modemfeed source review and safe reuse decisions

Reviewed repositories:
- User-linked fork: https://github.com/kiddin9/modemfeed
- Newer upstream tree: https://github.com/koshev-msk/modemfeed
- TTL application: https://github.com/koshev-msk/modemfeed/tree/master/luci/applications/luci-app-ttl
- CPU performance submodule: https://github.com/koshev-msk/luci-app-cpu-perf
- mwan3 nftables submodule: https://github.com/koshev-msk/mwan3-nft/tree/my-25.12

## Repository relationship

kiddin9/modemfeed is a fork with an older snapshot than koshev-msk/modemfeed. The newer tree contains additional submodules for luci-app-cpu-perf, mwan3-nft and luci-app-mwan3-nft that are not declared by the inspected fork's .gitmodules. In particular, the CPU performance app and dedicated mwan3-nft feed are present in the newer upstream tree, not in the user's older fork snapshot; the TTL app is present in both. The repositories are third-party feeds, not part of Stealth Suite's package dependency chain.

## TTL utility review

The luci-app-ttl package supports both iptables and nftables. Its feature scope overlaps the existing Suite ttl_rule family: per-interface IPv4 TTL and IPv6 Hop Limit rewriting. The Suite already implements this in its own inet stealth_suite table, with five mangle hooks, direct Linux-device or interface-group selectors, address/protocol/port constraints, strict 1–255 values, rule ordering, validation, timed apply/confirmation and rollback.

The inspected nftables helper ttlnft.sh deletes the shared ip mangle, ip6 mangle, ip nat and ip6 nat tables during initialization before rebuilding its own chains. Those family tables are shared kernel namespaces; deleting them can remove rules installed by unrelated packages. It is not safe to vendor or run that initializer on a router where other firewall components own those tables. The separate iptables backend also creates and flushes shared user chains and hooks them into built-in chains. The Suite does not need this dependency and must not run it alongside its own policy engine.

**Decision:** retain the Suite's typed TTL/Hop Limit implementation; do not install, vendor or invoke luci-app-ttl. Keep TTL 0 invalid because the Suite applies positive, usable TTL/Hop Limit values and explicitly validates before kernel mutation. No change to the Suite's nftables ownership boundary is needed.

## CPU performance / CPUFreq review

The CPU-perf application has a useful read-only inspection path for per-CPU scaling frequency, min/max bounds, available frequencies/governors and ondemand / conservative parameters. Its init service also writes scaling min/max/governor values and governor-specific settings at startup, and its stop path resets frequency bounds and selects a hard-coded governor fallback. That lifecycle is not suitable for blind adoption: it may override another administrator or package's runtime choice, and many embedded router kernels expose no CPUFreq driver or writable policy.

**Decision:** reuse only the observation model. The Suite tunables catalogue now discovers existing CPUFreq policy files and governor parameters on demand, marks them as read-only observations, and does not write them. CPU governor/frequency controls are not added to the ten-key sysctl apply/restore allowlist. If /sys/devices/system/cpu/.../cpufreq is absent, the catalogue simply has no CPUFreq rows; this is an unsupported/not-exposed kernel capability, not an error.

## Optional modem and traffic-shaping components

- luci-app-modeminfo is a useful optional status dashboard when a supported USB/serial/QMI/MBIM modem is actually attached and its matching backend package is installed. It is not a generic system tunables engine, and modem models require different drivers/protocol handlers.
- luci-app-mmconfig configures cellular bands through ModemManager (mmcli) and depends on ModemManager-related LuCI support. It should not be installed for a router without a supported modem/ModemManager stack.
- luci-app-ifb-shaper / IFB shaping can be useful for ingress traffic shaping, but it creates another tc/qdisc owner. Stealth Suite already inventories qdiscs and provides a guarded SQM UCI editor; importing another shaper without explicit qdisc ownership and conflict handling could replace or stack with SQM/Cake unexpectedly.
- The upstream mwan3-nft submodule is important to ISP-Split, but it is a separate replacement WAN manager package, not a library to embed inside Stealth Suite. Its package declares a conflict with the conventional mwan3 package and depends on the OpenWrt 25.12 nftables/ucode stack.
- The newer `luci-app-mwan3-nft` companion UI contains useful read-only diagnostics: a live comparison of mwan3 interface state with expected iif/fwmark rules and routing-table default routes, plus routing, troubleshooting and diagnostic views. It depends on the separate `mwan3` service and should remain an optional companion UI; Stealth Suite already inventories rules, masks, tables and qdiscs and must not issue a competing service reload or own the same runtime.

## Compatibility boundary

Stealth Suite does not modify kiddin9/openwrt-isp-split, kiddin9/modemfeed, the upstream modemfeed repositories, or any running modem/WAN service. Its ISP-Split adapter is diagnostic and preserves ISP-Split-tagged rule sections. Full ISP-Split acceptance still requires the matching mwan3-nft build, real ISP-Split install/preflight, real WAN routes, failover, return paths and memory/performance tests on the intended firmware and router.
