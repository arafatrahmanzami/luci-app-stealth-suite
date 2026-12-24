# modemfeed and ISP-Split source review

**Reviewed:** 2026-12-24. This is a source-level compatibility review, not a live-router certification.

## Repositories inspected

- User-linked modem feed fork: [kiddin9/modemfeed](https://github.com/kiddin9/modemfeed), branch `master`, inspected fork commit `54b10841bb2024c80b8875700c8729030d577788`.
- TTL package Makefile: [luci-app-ttl/Makefile](https://github.com/kiddin9/modemfeed/blob/master/luci/applications/luci-app-ttl/Makefile).
- TTL LuCI view: [ttl.js](https://github.com/kiddin9/modemfeed/blob/master/luci/applications/luci-app-ttl/htdocs/luci-static/resources/view/firewall/ttl.js).
- TTL nftables and iptables helpers: [ttlnft.sh](https://github.com/kiddin9/modemfeed/blob/master/luci/applications/luci-app-ttl/root/usr/share/ttlnft.sh) and [ttlipt.sh](https://github.com/kiddin9/modemfeed/blob/master/luci/applications/luci-app-ttl/root/usr/share/ttlipt.sh).
- User-linked ISP split fork: [kiddin9/openwrt-isp-split](https://github.com/kiddin9/openwrt-isp-split), branch `main`, inspected fork commit `568327481617d3a700e8623a79b2d0f64616eb68`.

The modemfeed fork is a fork of [koshev-msk/modemfeed](https://github.com/koshev-msk/modemfeed). The inspected fork's `.gitmodules` declares only its gpoint submodule; CPU-perf and mwan3-nft components discussed in newer modemfeed trees are not declared by this fork. The TTL app itself is present in the user's fork.

## TTL utility and luci-app-firewall relationship

The TTL package Makefile names the LuCI view as an anti-tethering extension for `luci-app-firewall`. Its `LUCI_DEPENDS:= +luci-app-firewall` line is commented out, so it is not an active package dependency in the inspected Makefile. The LuCI view is installed under the firewall view namespace. This should not be mistaken for a requirement to make Stealth Suite depend on or modify the separate LuCI firewall application.

The upstream utility supports IPv4 TTL and IPv6 Hop Limit changes and also has a transparent-proxy DNAT mode. Its feature overlaps the Suite's existing `ttl_rule` interface, but the Suite's typed policy is broader in several ways: five inet hooks (`prerouting`, `input`, `forward`, `output`, `postrouting`), direct Linux-device or named interface-group selection, optional address/protocol/port constraints, deterministic rule ordering, strict values from 1 to 255, pre-apply nftables validation and timed confirmation/rollback.

**Do not vendor or run the modemfeed TTL helper as-is.** Its nftables initializer deletes the shared `ip mangle`, `ip6 mangle`, `ip nat` and `ip6 nat` tables before recreating its own chains. Its iptables helper creates and flushes shared chains and attaches them to built-in hooks. These actions can remove rules installed by fw4 or other packages. The Suite must continue to own only its separate `inet stealth_suite` table and must never delete or take ownership of `inet fw4`.

**Decision:** keep TTL/Hop Limit in the Suite's own Firewall & NAT page and its owned nftables transaction. Do not add a `luci-app-firewall` dependency merely to reproduce the extension's menu placement. Do not import the transparent-proxy DNAT mode as a side effect of TTL controls; it needs its own separately scoped feature, validation and rollback design. TTL value zero remains rejected by the current positive-value policy.

## ISP-Split and mwan3-nft coexistence

The linked ISP-Split README says the integration is designed for the nftables `mwan3-nft` shell backend, not the conventional iptables mwan3 package, and explicitly requires version **3.6.0 or newer**. Its documented preflight marker is `render_config_ipsets` in `/lib/mwan3/mwan3.sh`; the runtime expects the `inet mwan3` nftables table. The Suite now reports the renderer marker and installed manager's parsed major/minor/patch version separately; missing or unparseable versions are UNKNOWN, and versions below 3.6.0 are FAIL. Its generated rules are tagged in UCI with `option isp_split '1'`, and the package uses those records to maintain first-match policy order. It separately owns its ISP address sets and its `isp-split` configuration/files.

The Suite's adapter currently:

- detects ISP-Split package/config/init/CLI presence;
- checks the `render_config_ipsets` implementation marker, enforces the ISP-Split minimum manager version of 3.6.0 for a compatibility pass, and reports the `inet mwan3` table presence separately;
- counts mwan3 rule sections tagged `isp_split=1`;
- reports configured PBR/`mmx_mask` overlap rather than allocating or reserving bits;
- excludes `isp_split=1` rule sections from the Suite's generic mwan3 editor; and
- does not edit ISP-Split files, ISP-Split-owned UCI rule sections, `inet mwan3`, manager marks, routes or services.

The Suite does **not** install, replace, reload or manage `mwan3-nft` or ISP-Split. It must not label a package-presence check as proof of working route selection. The conventional iptables mwan3 package is not an acceptable substitute for the required nftables renderer.

## Other potentially useful modemfeed components

- CPUFreq policy/governor observation is useful, but writable governor services can override settings owned by the kernel, firmware or another package. The Suite uses read-only CPUFreq discovery only; it does not add governor writes to its managed sysctl allowlist.
- Modem status and band-control apps are useful only when the matching modem, driver and protocol stack is installed. They are optional components, not generic router controls.
- IFB shaping adds another qdisc owner. The Suite already inventories qdiscs and has a guarded SQM configuration editor; importing a second traffic shaper without ownership arbitration could conflict with SQM/Cake.

## Acceptance boundary

The host regression test verifies marker detection, package-version parsing (including APK/opkg release suffixes), the inclusive 3.6.0 minimum, fail/unknown version states, the runtime-table diagnostic, tag counting, mark-overlap reporting and fail-closed behavior when the renderer marker is missing. That is **host-tested diagnostic/editor compatibility**, not end-to-end ISP-Split certification.

Full acceptance still requires a target firmware with the matching `mwan3-nft` release, ISP-Split's own preflight/install checks, real dual-WAN routes, ISP set refresh, policy-order verification, link failure/recovery, DNS path behavior, return-path/NAT tests, and RAM/CPU measurements. None of those tests should be simulated by claiming that the Suite's host fixtures modified or validated a live router.

The reference projects remain independent. Stealth Suite does not modify either upstream repository or the live router as part of this integration.
