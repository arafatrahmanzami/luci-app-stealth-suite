# modemfeed and ISP-Split source review

**Reviewed:** 2026-12-24. This is a source-level compatibility review, not a live-router certification.

## Repositories inspected

- User-linked modem feed fork: [kiddin9/modemfeed](https://github.com/kiddin9/modemfeed), branch `master`, inspected fork commit `54b10841bb2024c80b8875700c8729030d577788`.
- TTL package Makefile: [luci-app-ttl/Makefile](https://github.com/kiddin9/modemfeed/blob/master/luci/applications/luci-app-ttl/Makefile).
- TTL LuCI view: [ttl.js](https://github.com/kiddin9/modemfeed/blob/master/luci/applications/luci-app-ttl/htdocs/luci-static/resources/view/firewall/ttl.js).
- TTL nftables and iptables helpers: [ttlnft.sh](https://github.com/kiddin9/modemfeed/blob/master/luci/applications/luci-app-ttl/root/usr/share/ttlnft.sh) and [ttlipt.sh](https://github.com/kiddin9/modemfeed/blob/master/luci/applications/luci-app-ttl/root/usr/share/ttlipt.sh).
- User-linked ISP split fork: [kiddin9/openwrt-isp-split](https://github.com/kiddin9/openwrt-isp-split), branch `main`, inspected fork commit `568327481617d3a700e8623a79b2d0f64616eb68`.

The inspected `kiddin9/modemfeed` fork is a fork of [koshev-msk/modemfeed](https://github.com/koshev-msk/modemfeed), but it is not synchronized with the current parent tree: its `master` remains at `54b10841` (2026-03-07) and `.gitmodules` declares only GPoint. The active parent `koshev-msk/modemfeed` was separately inspected at `87f0cca8` (pushed 2026-12-24); its `.gitmodules` adds `luci-app-cpu-perf`, `mwan3-nft`, and `luci-app-mwan3-nft`. Those submodules are **not present in the user's direct fork** and should not be attributed to it. The TTL app is present in both trees.

## TTL utility and luci-app-firewall relationship

The TTL package Makefile names the LuCI view as an anti-tethering extension for `luci-app-firewall`. Its `LUCI_DEPENDS:= +luci-app-firewall` line is commented out, so it is not an active package dependency in the inspected Makefile. However, its menu definition requires the `luci-app-firewall` ACL, the `/sbin/fw3` executable, and the `firewall` UCI package before showing the firewall menu entry. Its TTL page is registered at `admin/network/firewall/ttl`. This means the extension is coupled to an fw3-era menu condition and may not appear on a fw4-only installation even though the Makefile does not pull `luci-app-firewall` as a dependency. The inspected modemfeed tree does not contain or replace the `luci-app-firewall` implementation itself.

The upstream utility supports IPv4 TTL and IPv6 Hop Limit changes and also has a transparent-proxy DNAT mode. Its feature overlaps the Suite's existing `ttl_rule` interface, but the Suite's typed policy is broader in several ways: five inet hooks (`prerouting`, `input`, `forward`, `output`, `postrouting`), direct Linux-device or named interface-group selection, optional address/protocol/port constraints, deterministic rule ordering, strict values from 1 to 255, pre-apply nftables validation and timed confirmation/rollback.

**Do not vendor or run the modemfeed TTL helper as-is.** Its nftables initializer deletes the shared `ip mangle`, `ip6 mangle`, `ip nat` and `ip6 nat` tables before recreating its own chains. Its iptables helper creates and flushes shared chains and attaches them to built-in hooks. These actions can remove rules installed by fw4 or other packages. The Suite must continue to own only its separate `inet stealth_suite` table and must never delete or take ownership of `inet fw4`.

**Decision:** keep TTL/Hop Limit in the Suite's own Firewall & NAT page and its owned nftables transaction. Do not add a `luci-app-firewall` dependency merely to reproduce the extension's menu placement. Do not import the transparent-proxy DNAT mode as a side effect of TTL controls; it needs its own separately scoped feature, validation and rollback design. TTL value zero remains rejected by the current positive-value policy.

## ISP-Split and mwan3-nft coexistence

The linked ISP-Split README says the integration is designed for the nftables mwan3 backend, not the conventional iptables mwan3 package, and explicitly requires version **3.6.0 or newer**. Kwrt names the package `mwan3-nft`; the separate `dl12345/mwan3` OpenWrt 25.12 feed declares `PKG_NAME:=mwan3` and version `3.6.12`. The Suite therefore checks both package names, verifies the `render_config_ipsets` shell-renderer marker, and parses the installed manager's major/minor/patch version separately; missing or unparseable versions are UNKNOWN, and versions below 3.6.0 are FAIL. The documented preflight expects that marker in `/lib/mwan3/mwan3.sh`; the runtime expects the `inet mwan3` nftables table. Its generated rules are tagged in UCI with `option isp_split '1'`, and the package uses those records to maintain first-match policy order. It separately owns its ISP address sets and its `isp-split` configuration/files.

The Suite's adapter currently:

- detects ISP-Split package/config/init/CLI presence;
- checks the `render_config_ipsets` implementation marker, detects either Kwrt's `mwan3-nft` package name or `dl12345/mwan3`'s `mwan3` package name, enforces the minimum manager version of 3.6.0, and reports the `inet mwan3` table presence separately;
- counts mwan3 rule sections tagged `isp_split=1`;
- reports configured PBR/`mmx_mask` overlap rather than allocating or reserving bits;
- excludes `isp_split=1` rule sections from the Suite's generic mwan3 editor; and
- does not edit ISP-Split files, ISP-Split-owned UCI rule sections, `inet mwan3`, manager marks, routes or services.

The Suite does **not** install, replace, reload or manage `mwan3-nft` or ISP-Split. It must not label a package-presence check as proof of working route selection. The conventional iptables mwan3 package is not an acceptable substitute for the required nftables renderer.

## Current parent-feed additions (not present in the linked kiddin9 fork)

The active parent repository's submodule list was checked at koshev-msk/modemfeed commit 87f0cca87b18945368b8eddfda0677b45e2f8f27. It adds the following optional projects, but these are parent-feed additions rather than packages pulled into the user's stale kiddin9/modemfeed fork:

- **nftables mwan3 backend:** [koshev-msk/mwan3-nft](https://github.com/koshev-msk/mwan3-nft), branch my-25.12, inspected commit 5d565387, declares package mwan3-nft version 3.6.12-r2, with CONFLICTS:=mwan3. It depends on the 25.12 nftables/ucode stack and libnetfilter-conntrack components; it is a replacement manager, not an addon to legacy mwan3. Its own runtime table is separate from inet fw4; the package migration hooks also clean up old mwan3 chains/sets that were previously placed in inet fw4. Do not install or replace it on MIR3/X-WRT without an exact matching feed/SDK/kernel ABI and a recovery path. The current companion [luci-app-mwan3-nft](https://github.com/koshev-msk/luci-app-mwan3-nft) branch my-25.12 directly depends on mwan3-nft. Stealth Suite keeps its manager-specific UCI editor and read-only diagnostics; it does not take over this service.
- **CPU performance app:** [koshev-msk/luci-app-cpu-perf](https://github.com/koshev-msk/luci-app-cpu-perf), inspected commit df1c8318, exposes CPU frequency/governor telemetry plus writable per-CPU frequency limits, governor selection and ondemand/conservative sysfs tunables. Its init service writes directly to /sys/devices/system/cpu/.../cpufreq; its stop path resets frequencies and governor to preset defaults rather than restoring a recorded prior state. It enables the service at boot by default. It is a useful optional reference for the kinds of tunables administrators may want, but it is not a safe drop-in for the Suite's ownership-aware apply/restore model. The Suite therefore keeps CPUFreq/governor inventory read-only until it has explicit original-value tracking, value validation, rollback and target-kernel tests.
- The companion mwan3 LuCI app is tied to the parent feed's exact mwan3-nft package name; it should not be made a Suite dependency because the direct dl12345/mwan3 feed names its nftables package mwan3, and target firmware package names/ABI differ.

## Other potentially useful modemfeed components

- `luci-app-modeminfo` plus the `modeminfo` backend provides signal, network and hardware information for a long list of supported USB/serial LTE modems. The backend is model-script driven and its base package depends on `comgt`; optional plugins add QMI, serial-driver and modem-specific support. This can be a useful optional hardware adapter, but it is not a generic router inventory source and should only be enabled when the exact modem, transport and driver are present.
- `luci-app-mmconfig` provides network-mode and band selection through `luci-proto-modemmanager`; it also depends on `luci-app-modeminfo`. It is therefore specific to a ModemManager-managed modem and should not be merged into the core network-policy editor.
- `luci-app-atinout` exposes a user-entered AT command and selected modem serial port through a privileged `fs.exec` call to the `luci-app-atinout` helper. It is useful for manual modem diagnostics, but its direct modem-control surface should not be exposed through the Suite's bounded Telegram administration or generic remote actions.
- `ndpi-netfilter` is not a ready-made native nftables DPI integration: the package declares `iptables`, `iptables-mod-conntrack-extra`, an `ipt_ndpi` kernel module and `libpcap`, and builds an xtables match module. It introduces a kernel-version-specific module and legacy iptables dependencies. Do not add it to the fw4/nftables dataplane or claim that it provides a working native nftables application classifier.
- `mwan3-ledhelper` is a small optional LED indicator. Its package depends on the generically named `mwan3` package, and its interface hotplug script writes directly to `/sys/class/leds/*/brightness`. It does not verify the required `mwan3-nft` implementation/version and assumes the configured LED names exist. Treat it as an optional hardware-specific addon, not a dependency of the routing engine.
- The inspected `kiddin9/modemfeed` master tree contains no CPU-perf or mwan3-nft submodule and no IFB/SQM shaper package. The active parent tree has a CPU-perf submodule as described above. The Suite's read-only CPUFreq inventory and guarded SQM editor are independent implementations, not features copied from the linked fork.

## Acceptance boundary

The host regression test verifies marker detection, both package-name variants (`mwan3-nft` and `mwan3`), APK/opkg version parsing, the inclusive 3.6.0 minimum, fail/unknown version states, tag counting, mark-overlap reporting and fail-closed behavior when the renderer marker is missing. For the linked `kiddin9/openwrt-isp-split` v0.2.1 fork, it requires `nft list table inet mwan3`; same-named `ip`/`ip6` tables are explicit inventory-only failure cases. A present `inet mwan3` table is not a forwarding or route-selection test. That is **host-tested diagnostic/editor compatibility**, not end-to-end ISP-Split certification.

Full acceptance still requires a target firmware with the matching `mwan3-nft` release, ISP-Split's own preflight/install checks, real dual-WAN routes, ISP set refresh, policy-order verification, link failure/recovery, DNS path behavior, return-path/NAT tests, and RAM/CPU measurements. None of those tests should be simulated by claiming that the Suite's host fixtures modified or validated a live router.

The reference projects remain independent. Stealth Suite does not modify either upstream repository or the live router as part of this integration.
