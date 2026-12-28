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

**Current source candidate (not yet installable):** DNS `0.1.0-r19`, core `0.3.0-r82`, LuCI `0.1.0-r71`, meta `0.3.0-r12`. The preceding LuCI `r70` package set at `6b10bc8` is fully verified by host run [52217792008](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52217792008) and SDK run [52217792023](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52217792023). The r71 CAKE `iqdisc_opts`/`eqdisc_opts` editor requires its own exact-commit host and dual-SDK checks.

## Current verification matrix

| Firmware / target | Format | Evidence | Status |
|---|---|---|---|
| OpenWrt 25.12.7 ramips/mt7620 | APK | DNS `r19`, core `r82`, LuCI `r70`, meta `r12`; exact `6b10bc8` build in SDK run [52217792023](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52217792023), artifact `18019696138` (ZIP SHA-256 `9758fa8d35aa86bf38a47717dd05423580e70f1e3dd860deb337f0e806f0d467`) | Verified build; not a live-router certification |
| OpenWrt 24.10.8 ramips/mt7620 | IPK | DNS `r19`, core `r82`, LuCI `r70`, meta `r12`; exact `6b10bc8` build in SDK run [52217792023](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52217792023), artifact `18017449856` (ZIP SHA-256 `fe0abd7cca01c96b399b0737aa095e6701da656febffeaeb1ccf9d076c7dd4a7`) | Verified compatibility build only; 24.10 reached EOL in September 2026 and no longer receives security fixes |
| Other OpenWrt 24.10 releases/targets | IPK | No per-release/per-target SDK matrix | Not individually certified |
| X-WRT | APK or IPK depending on exact release | No matching X-WRT SDK build/ABI check in this repository | Not certified |
| Other OpenWrt targets | APK or IPK according to release | Package metadata is `all`; no SDK matrix or device matrix for every target | Not individually certified |

Exact `6b10bc8` host run [52217792008](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/52217792008) passed the complete host suite, including the standalone and generated-rule nftables parser checks (with no missing-binary skip), POSIX/Lua/feed checks, Chromium tests, real SmartDNS and Unbound checks, BusyBox ash/awk and offline source-bundle verification. The exact package versions at that head are DNS r19, core r82, LuCI r70 and meta r12. The subsequent r71 CAKE-options candidate requires its own exact-commit run. A successful build for `ramips/mt7620` verifies that target SDK's package integration. It does not prove every target's LuCI feed, runtime package dependencies, firewall kernel support, resolver behavior or available memory. The 25.12.7 APK and 24.10.8 IPK workflows currently test the representative `ramips/mt7620` target only; they are not a test matrix for every OpenWrt release or CPU family.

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

The Xiaomi Mi Router 3 / X-WRT environment has not passed these gates in this repository. Do not install the official OpenWrt SDK artifact on that router as if it were an X-WRT package.
