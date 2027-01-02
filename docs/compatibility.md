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

**Current verified package set (2027-01-02):** DNS `0.1.0-r25`, core `0.3.0-r139`, LuCI `0.1.0-r84`, meta `0.3.0-r12`. Implementation commit `b102382db9e066f03acb2b637d3765691321962a` passed host workflow [53175969081](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53175969081) and all four target package-build workflows below. These are build/manifest checks, not live-device certification.

## Current verification matrix

| Firmware / device | Target / architecture | Format | Evidence | Status |
|---|---|---|---|---|
| ImmortalWrt 24.10.6, Imou LC-HX3001 / HX21 | `mediatek/filogic`, `aarch64_cortex-a53` | IPK | [Workflow 53175969100](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53175969100), artifact `18415603334`, ZIP SHA-256 `5db892f27e805ad2faffba738fdd072a2b419e63657e698b443e9950e99fc5af` | Verified native-target SDK package build; not live-router certification |
| OpenWrt 24.10.8 MT7620 | `ramips/mt7620`, `mipsel_24kc` | IPK | [Workflow 53175969131](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53175969131), artifact `18415949925`, ZIP SHA-256 `7082aff14827d71481876b761256eea7aa871f2f4904f38099726a1fbba0df52` | Verified SDK package build; 24.10 is EOL |
| OpenWrt 25.12.7 MT7620 | `ramips/mt7620`, `mipsel_24kc` | APK | [Workflow 53175969131](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53175969131), artifact `18416602172`, ZIP SHA-256 `03bed76896fb97e905666e9b64d653ca81b950890e3313a9ab73264f5b68d146` | Verified SDK package build; not live-router certification |
| X-WRT 6.18.55, Xiaomi Mi Router 3 / MIR3 | `xiaomi_miwifi-r3`, `ramips/mt7620`, `mipsel_24kc` | APK | [Workflow 53175969180](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53175969180), artifact `18417929049`, ZIP SHA-256 `172a5a0f63e69b6ada3e7b3dce1414212a73a95745813ef5bf7898b211d47784` | Native X-WRT build passed; not live-router certification |

All four verified builds contain DNS r25, core r139, LuCI r84 and meta r12. The Imou and both OpenWrt bundle manifests were verified; the X-WRT archive's four Suite APK hashes and `SOURCE.txt` target/source/feed pins were verified. The X-WRT workflow also built `ip-bridge-7.3.0-r1.apk` and its runtime dependency `libnl-tiny1-2025.12.02~40493a65-r1.apk`; the original X-WRT artifact contains the four Suite APKs only, so use the matching pinned firmware feeds for those two dependency packages until the dependency-complete bundle build is published. Both IPK sets declare `Architecture: all`; X-WRT's `ip-bridge` and `libnl-tiny1` are target-architecture packages.

Host workflow [53175969081](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53175969081) passed native nftables, POSIX/Lua/feed tests, Chromium companion, real SmartDNS config/startup, real Unbound parser, BusyBox ash/awk and offline Git-bundle verification. Its source bundle artifact `18416572426` has ZIP SHA-256 `11647ef9f6dc7bc0a27230db769e3c9bfb177d14abef4120dc6e6afbf86563d8` and exact implementation HEAD `b102382db9e066f03acb2b637d3765691321962a`.

Build results demonstrate that the package set compiles for these four firmware/package-manager combinations. They do not demonstrate install/upgrade/removal on the device, init/service lifecycle, DNS DHCP/RA handoff, kernel packet paths, rollback, resource use or hardware VLAN behavior. No physical router was changed; no production tag or GitHub Release exists.

Other OpenWrt releases/targets and other X-WRT releases still require their own exact firmware SDK/source matrix. Do not substitute the generic OpenWrt MT7620 artifacts for the native X-WRT MIR3 APK.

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
