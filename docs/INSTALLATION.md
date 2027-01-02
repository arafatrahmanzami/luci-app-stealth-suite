# Installation and upgrade

This guide covers the current Stealth Suite r139 package set. Select an artifact by **firmware release, firmware family, target and package manager**, not by CPU architecture alone. Do not mix APK/IPK formats or install official OpenWrt artifacts on X-WRT.

> **Current verified build baseline (2027-01-02):** implementation commit `b102382db9e066f03acb2b637d3765691321962a`; DNS `0.1.0-r25`, core `0.3.0-r139`, LuCI `0.1.0-r84`, meta `0.3.0-r12`. Host acceptance passed. Package builds passed for Imou HX21 / LC-HX3001 ImmortalWrt 24.10.6 Filogic AArch64 IPK, OpenWrt 24.10.8 MT7620 IPK, OpenWrt 25.12.7 MT7620 APK, and native X-WRT 6.18.55 MIR3 MIPS APK. See [compatibility](compatibility.md) for exact workflow/artifact IDs and hashes. These are build results, not physical-router installation or packet-path certification.

## 1. Identify firmware and package manager

Run on the router:

```sh
cat /etc/openwrt_release
cat /etc/apk/arch 2>/dev/null
command -v apk
command -v opkg
```

Use APK instructions only when `apk` is installed. Use OPKG instructions only when `opkg` is installed. Keep the firmware's matching package feeds enabled for base dependencies such as UCI, LuCI and `ip-bridge` unless the target-specific bundle explicitly includes those dependencies.

## 2. Back up existing configuration

Stealth Suite DNS settings and shared-core settings are backed up separately. From LuCI, use the DNS Backup / Restore page and the Core Backup / Restore page. Download both archives off the router.

Do not assume either archive includes the active resolver's external package configuration, live nftables state, tunables runtime/original-value journal, PBR/mwan runtime state or another vendor's service state. Keep a separate firmware backup and an independent recovery path.

## 3. OpenWrt 25.12.7 MT7620 — APK

Target: `ramips/mt7620`, `mipsel_24kc`.

Download [the four-package APK bundle, artifact 18416602172](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53175969131/artifacts/18416602172). Outer ZIP SHA-256:

```text
03bed76896fb97e905666e9b64d653ca81b950890e3313a9ab73264f5b68d146
```

Extract the bundle and verify `SHA256SUMS`. Transfer the four APKs to a matching OpenWrt 25.12.7 router, then install:

```sh
apk add --allow-untrusted \
  /tmp/stealth-adblock-0.1.0-r25.apk \
  /tmp/stealth-suite-core-0.3.0-r139.apk \
  /tmp/luci-app-stealth-suite-0.1.0-r84.apk \
  /tmp/stealth-suite-0.3.0-r12.apk
```

The core package depends on `ip-bridge`; make sure the correct OpenWrt 25.12.7 feed is available or that the target already has that package installed. The meta-package is optional when installing the three functional packages directly. These unsigned CI APKs require `--allow-untrusted`; use it only for artifacts obtained from the project workflow and checksum-verified.

## 4. OpenWrt 24.10.8 MT7620 — IPK

Target: `ramips/mt7620`, `mipsel_24kc`.

Download [the four-package IPK bundle, artifact 18415949925](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53175969131/artifacts/18415949925). Outer ZIP SHA-256:

```text
7082aff14827d71481876b761256eea7aa871f2f4904f38099726a1fbba0df52
```

Verify `SHA256SUMS`, copy the four IPKs to a matching OpenWrt 24.10.8 router, and install:

```sh
opkg update
opkg install \
  /tmp/stealth-adblock_0.1.0-r25_all.ipk \
  /tmp/stealth-suite-core_0.3.0-r139_all.ipk \
  /tmp/luci-app-stealth-suite_0.1.0-r84_all.ipk \
  /tmp/stealth-suite_0.3.0-r12_all.ipk
```

The core package depends on `ip-bridge`; OPKG must resolve it from the matching release feed or from a package already installed on the device. OpenWrt 24.10 reached end of life in September 2026; this build is retained for compatibility and is not the recommended new deployment target.

## 5. Imou LC-HX3001 / HX21 — ImmortalWrt 24.10.6 AArch64 IPK

Target: board `imou,lc-hx3001`, SoC `mediatek,mt7981`, target `mediatek/filogic`, architecture `aarch64_cortex-a53`, kernel 6.6.133.

Download [the four-package IPK bundle, artifact 18415603334](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53175969100/artifacts/18415603334). Outer ZIP SHA-256:

```text
5db892f27e805ad2faffba738fdd072a2b419e63657e698b443e9950e99fc5af
```

Verify `SHA256SUMS`, copy the four IPKs to the matching ImmortalWrt 24.10.6 device, and install:

```sh
opkg update
opkg install \
  /tmp/stealth-adblock_0.1.0-r25_all.ipk \
  /tmp/stealth-suite-core_0.3.0-r139_all.ipk \
  /tmp/luci-app-stealth-suite_0.1.0-r84_all.ipk \
  /tmp/stealth-suite_0.3.0-r12_all.ipk
```

The target firmware dump already exposed the `bridge` command, but keep the ImmortalWrt 24.10.6 package feed enabled for dependencies not included in this Suite package archive. Successful cross-build does not prove installation, service lifecycle, DHCP/RA or packet-path operation on the physical Imou router.

## 6. Xiaomi Mi Router 3 / MIR3 — X-WRT 6.18.55 MIPS APK

Target: board `xiaomi,miwifi-r3`, `ramips/mt7620`, `mipsel_24kc`, X-WRT kernel 6.18.55, APK.

The native X-WRT build passed [workflow 53175969180](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53175969180). It pins X-WRT source `d4ebb18563a339494615984509e9a149fb320090`, packages feed `9700179642946c2aa1a7bad5753a4586862b9a8d`, and LuCI feed `e12c6d6c4638b7fa4513205264aad1b202ea6ab2`.

Download [the native X-WRT Suite APK bundle, artifact 18417929049](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53175969180/artifacts/18417929049). Outer ZIP SHA-256:

```text
172a5a0f63e69b6ada3e7b3dce1414212a73a95745813ef5bf7898b211d47784
```

The currently published artifact contains the four Suite APKs. The native build also produced `ip-bridge-7.3.0-r1.apk`, which is required by the Suite core, and its runtime dependency `libnl-tiny1-2025.12.02~40493a65-r1.apk`; those two dependency APKs are not in that original artifact. Until the dependency-complete MIR3 bundle is published, keep the matching pinned X-WRT package feed enabled or make sure both dependency packages are already installed. Do not substitute generic OpenWrt MT7620 packages.

For the original four-package artifact, verify `SHA256SUMS` and `SOURCE.txt`, then install the Suite packages from the local files:

```sh
apk add --allow-untrusted \
  /tmp/stealth-adblock-0.1.0-r25.apk \
  /tmp/stealth-suite-core-0.3.0-r139.apk \
  /tmp/luci-app-stealth-suite-0.1.0-r84.apk \
  /tmp/stealth-suite-0.3.0-r12.apk
```

This is native X-WRT target package-build evidence, not a successful physical-router install or packet-path test.

## 7. First login and activation

After installation, sign in to LuCI and open **Services → Stealth Suite** (menu placement may vary). Start with Status and capability diagnostics. Confirm the selected resolver and inspect the read-only network/routing inventory.

Installation does not activate the DNS block policy or firewall module globally. The shipped core configuration defaults to safe mode and modules disabled. Configure only the modules you understand, validate the proposed policy, and use the timed confirmation/rollback workflow for firewall changes. Never make a disruptive change while connected through the only interface you are modifying.

Before changes, create a coordinated recovery bundle with `stealth-suite recovery create`, validate it with `stealth-suite recovery validate ARCHIVE`, and store it off-router. Remember that this does not snapshot the active firewall table, tunables runtime/original-value state, active resolver fragments or external service configuration.

## 8. Upgrade and removal

Before upgrading, record installed package versions and download fresh DNS/core backups. Install a set built for the same firmware family, release and package manager. Do not use generic `apk upgrade` or `opkg upgrade` as a substitute for a firmware-aware upgrade plan.

Before removal, disable Suite-owned DNS and firewall policies through their own CLI/LuCI workflows and verify the external resolver/firewall remains healthy. Package removal is not a substitute for the module's ownership-aware disable procedure. Do not delete external PBR, mwan3/mwan4, resolver or fw4 configuration as part of Suite cleanup.

## 9. Verify installation

Use the command supported by the device:

```sh
apk list --installed 2>/dev/null | grep -E 'stealth-(adblock|suite)' || true
opkg list-installed 2>/dev/null | grep -E 'stealth-(adblock|suite)' || true
stealth-adblock status
stealth-suite status
```

If `stealth-suite status` is unavailable on an older package revision, use the LuCI Status and capability pages. Remove router/client identifiers and private feed URLs before sharing diagnostic output.
