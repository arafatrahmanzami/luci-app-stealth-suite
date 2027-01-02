# Installation and upgrade

This guide covers the current Stealth Suite r139 package set. Select an artifact by **firmware release, firmware family, target and package manager**, not by CPU architecture alone. Do not mix APK/IPK formats or install official OpenWrt artifacts on X-WRT.

> **Current checkpoint (2027-01-02):** workflow head `100ffe869e2290c5f3c5d5faaad3f4729afd1fa2`; package versions DNS `0.1.0-r25`, core `0.3.0-r139`, LuCI `0.1.0-r84`, meta `0.3.0-r12`. The exact-head Imou HX21 AArch64/IPK build passed (workflow `53287830579`, dependency-complete artifact `18462490299`). The native MIR3 dependency-complete build passed on package-source-identical commit `5432483` (artifact `18458225307`); an exact-head X-WRT rerun is active. The exact-head host suite passed all 16 steps (workflow `53287830512`, source artifact `18461933482`). The two generic MT7620 SDK builds are active; the 24.10.8 workflow refreshes package metadata after restoring `ip-bridge`, and that correction remains pending its new build result. See [compatibility](compatibility.md) for the exact status. Build results are not physical-router installation or packet-path certification.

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

Download the [six-package, dependency-complete IPK bundle, artifact 18462490299](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53287830579/artifacts/18462490299). Outer ZIP SHA-256:

```text
42b8798ddefb4cba053057c8d71d40d0a1aecf379ca1c513e939bb0aeeb4cf84
```

Verify the outer archive and its embedded `SHA256SUMS`, then copy all six IPKs to the matching ImmortalWrt 24.10.6 device:

```sh
opkg update
opkg install \
  /tmp/libnl-tiny1_2025.03.19~c0df580a-r1_aarch64_cortex-a53.ipk \
  /tmp/ip-bridge_6.11.0-r1_aarch64_cortex-a53.ipk \
  /tmp/stealth-adblock_0.1.0-r25_all.ipk \
  /tmp/stealth-suite-core_0.3.0-r139_all.ipk \
  /tmp/luci-app-stealth-suite_0.1.0-r84_all.ipk \
  /tmp/stealth-suite_0.3.0-r12_all.ipk
```

This exact-head AArch64 build bundles the core's `ip-bridge` dependency and its `libnl-tiny1` runtime library. Keep the matching ImmortalWrt 24.10.6 feed enabled for other firmware dependencies. Successful cross-build does not prove installation, service lifecycle, DHCP/RA or packet-path operation on the physical Imou router.

## 6. Xiaomi Mi Router 3 / MIR3 — X-WRT 6.18.55 MIPS APK

Target: board `xiaomi,miwifi-r3`, `ramips/mt7620`, `mipsel_24kc`, X-WRT kernel 6.18.55, APK.

A native X-WRT build passed on package-source-identical commit `5432483`: [workflow 53273299134](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53273299134). It pins X-WRT source `d4ebb18563a339494615984509e9a149fb320090`, packages feed `9700179642946c2aa1a7bad5753a4586862b9a8d`, and LuCI feed `e12c6d6c4638b7fa4513205264aad1b202ea6ab2`. The exact-head rerun on workflow revision `100ffe8` is in progress at [workflow 53287830590](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53287830590); package sources are unchanged since the successful build.

Download the [six-package native X-WRT bundle, artifact 18458225307](https://github.com/arafatrahmanzami/luci-app-stealth-suite/actions/runs/53273299134/artifacts/18458225307). Outer ZIP SHA-256:

```text
cf942562d901649e06232975a7a60f4b299d747089e02f9fb32f02c9ad4a76ff
```

This dependency-complete bundle contains four Suite APKs, `ip-bridge-7.3.0-r1.apk`, and `libnl-tiny1-2025.12.02~40493a65-r1.apk`. Verify `SHA256SUMS` and `SOURCE.txt`, then transfer all six packages to the MIR3 and install:

```sh
apk add --allow-untrusted \
  /tmp/libnl-tiny1-2025.12.02~40493a65-r1.apk \
  /tmp/ip-bridge-7.3.0-r1.apk \
  /tmp/stealth-adblock-0.1.0-r25.apk \
  /tmp/stealth-suite-core-0.3.0-r139.apk \
  /tmp/luci-app-stealth-suite-0.1.0-r84.apk \
  /tmp/stealth-suite-0.3.0-r12.apk
```

Do not substitute generic OpenWrt MT7620 packages. This is native X-WRT package-build evidence, not a successful physical-router installation, service startup or packet-path test. Do not make VLAN changes from the supplied switch dump alone: the captured MIR3 switch0/UCI VLAN rows match, but physical connector and CPU-port mapping are not certified.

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
