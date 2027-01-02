# Compatibility and supported package formats

Compatibility is determined by the firmware release, package manager, available dependencies, LuCI/ucode API and resolver integration—not by CPU architecture alone.

## Package architecture

All four package Makefiles explicitly mark the packages architecture-independent:

- `stealth-adblock`: `PKGARCH:=all`
- `stealth-suite-core`: `PKGARCH:=all`
- `luci-app-stealth-suite`: `LUCI_PKGARCH:=all`
- `stealth-suite`: `PKGARCH:=all`

The package payloads are shell, Lua, UCI, ACL, init-script and data files. They do not contain a Go binary or another application executable compiled for one router CPU. The same package architecture can therefore be used on supported OpenWrt architecture repositories, provided the package is rebuilt for the target firmware release/package format and its dependencies are available.

**Architecture-independent does not mean firmware-independent.** OpenWrt 24.10 uses OPKG/IPK; OpenWrt 25.12 uses APK. OpenWrt 24.10 reached end of life in September 2026 and no longer receives security fixes; the 24.10.8 build is retained as a backward-compatibility matrix only. OpenWrt 25.12.7 is the current recommended stable release. The LuCI, ucode, rpcd, UCI, resolver, libc and package-manager versions still need to match the target firmware. X-WRT is a separate build system and must be validated from its own matching source/SDK. See the [OpenWrt security-support policy](https://lists.openwrt.org/pipermail/openwrt-announce/2026-December/000091.html) and [current downloads](https://downloads.openwrt.org/).

**Current package set:** DNS `0.1.0-r25`, core `0.3.0-r139`, LuCI `0.1.0-r84`, meta `0.3.0-r12`. Latest workflow fix: commit [`100ffe869e2290c5f3c5d5faaad3f4729afd1fa2`](https://github.com/arafatrahmanzami/luci-app-stealth-suite/commit/100ffe869e2290c5f3c5d5faaad3f4729afd1fa2). A comment-only test correction follows at `4fc3d02`.

## Current verification matrix

| Firmware / device | Target / architecture | Format | Latest status |
|---|---|---|---|
| ImmortalWrt 24.10.6, Imou LC-HX3001 / HX21 | `mediatek/filogic`, `aarch64_cortex-a53` | IPK | **Passed on 100ffe8.** [Workflow 53287830579](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53287830579); six-package dependency-complete [artifact 18462490299](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53287830579/artifacts/18462490299); outer SHA-256 `42b8798ddefb4cba053057c8d71d40d0a1aecf379ca1c513e939bb0aeeb4cf84`. |
| X-WRT 6.18.55, Xiaomi Mi Router 3 / MIR3 | `xiaomi_miwifi-r3`, `ramips/mt7620`, `mipsel_24kc` | APK | A native dependency-complete build passed on package-source-identical `5432483`: [workflow 53273299134](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53273299134), [artifact 18458225307](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53273299134/artifacts/18458225307), SHA-256 `cf942562d901649e06232975a7a60f4b299d747089e02f9fb32f02c9ad4a76ff`. Exact-head rebuild on `100ffe8` [workflow 53287830590](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53287830590) is still in toolchain/kernel build. |
| OpenWrt 24.10.8 MT7620 | `ramips/mt7620`, `mipsel_24kc` | IPK | Exact-head matrix [workflow 53287830535](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53287830535) is still downloading the SDK. The earlier `5432483` attempt failed because the restored `ip-bridge` recipe was missing from the SDK package scan; `100ffe8` now reruns `make prepare-tmpinfo` and asserts `Package: ip-bridge` before compilation. Not yet passed. |
| OpenWrt 25.12.7 MT7620 | `ramips/mt7620`, `mipsel_24kc` | APK | Exact-head matrix [workflow 53287830535](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53287830535) is still downloading the SDK. A prior `5432483` attempt passed; exact-head rerun is pending. |
| Exact-head host suite | POSIX/Lua, native nftables, browser, real resolvers, BusyBox, offline bundle | Tests | **Passed 16/16 steps.** [Workflow 53287830512](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53287830512); source bundle [18461933482](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53287830512/artifacts/18461933482), ZIP SHA-256 `9ce1a5bce0e2dd1563be50ffdbadcb1c9082f77887a4c33b5fa3309953139dd4`, exact HEAD `100ffe8`. |

The Imou artifact contains all four `Architecture: all` Suite IPKs plus `ip-bridge` and `libnl-tiny1` target packages. The prior successful MIR3 bundle contains all four Suite APKs plus `ip-bridge` and `libnl-tiny1`. The new OpenWrt 24.10.8 workflow fix is a package-index discovery correction, not a package-code change. None of these builds constitutes live-router acceptance.

## Package-manager selection

On the router, check the installed package manager:

```sh
command -v apk
command -v opkg
cat /etc/openwrt_release
```

- OpenWrt 25.12 and later use APK files. Install local unsigned release APKs over SSH with `apk add --allow-untrusted /tmp/package.apk`.
- OpenWrt 24.10 and earlier OPKG releases use IPK files. Install matching local IPKs with `opkg install /tmp/package.ipk`.
- Do not mix the file formats or run `apk` commands on OPKG firmware (or vice versa).
- The current candidate APK files are unsigned CI packages; LuCI package upload may reject them because it cannot pass the local `--allow-untrusted` option. Use the documented SSH/local-file method.
- Dependencies must come from the firmware's correctly configured trusted package feeds. Do not use another release's repository to fill missing dependencies.

## Resolver compatibility

A resolver is supported only when the exact integration layout is detected and its apply/disable path is tested. Presence of a package or binary is not proof that a resolver is configured correctly.

| Resolver | Implemented integration | Remaining acceptance |
|---|---|---|
| dnsmasq | Standard `address` and `server` directives in a uniquely owned `confdir` fragment | Target firmware lifecycle and client DNS tests |
| OpenWrt UCI-managed Unbound | `unbound_ext.conf` include, `unbound-checkconf`, and `respip`/RPZ QNAME policies with exact `rpz-passthru` exceptions | Host CI live-query tests verify blocked CNAME chains return NXDOMAIN and allowed chains survive. Target-firmware DNSSEC signed/bogus, service lifecycle and client-DNS delivery tests remain outstanding |
| OpenWrt SmartDNS | Constrained `custom.conf` include adapter; real pinned parser and live loopback UDP/TCP A/AAAA query tests pass in CI | Target DHCP/RA client delivery, service lifecycle and resource acceptance |

Only one client-facing resolver adapter is selected at a time. SmartDNS + Unbound chaining, arbitrary custom resolver layouts and resolver-independent CNAME inspection are not implemented. CNAME-target filtering is currently available only through the constrained Unbound RPZ adapter; dnsmasq and SmartDNS still do not inspect recursively followed targets.

## Runtime and hardware acceptance

The following are required before declaring a firmware/device combination production-supported:

1. Build packages with the exact firmware release's SDK and package manager.
2. Install, upgrade, disable and uninstall without losing administrator-owned configuration.
3. Test DNS policy and resolver restarts with IPv4 and IPv6 clients.
4. Validate nftables statements on the target kernel, confirm/rollback behavior and coexistence with fw4.
5. Validate exact PBR/mwan versions and route/mark ownership if those packages are installed.
6. Measure RAM, CPU, flash writes and DNS/firewall behavior on the intended router.
7. Test recovery over a local console or another independent management path.

The native Xiaomi Mi Router 3 / X-WRT 6.18.55 MIPS APK build has passed (see the matrix above), but the MIR3 has **not** passed these live installation, service, packet-path, rollback and hardware-acceptance gates. Do not install the official OpenWrt SDK artifact on that router as if it were an X-WRT package.
