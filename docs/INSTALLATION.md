# Installation and upgrade

This guide covers local installation of the four Stealth Suite packages. Select the instructions for the package manager installed by the firmware.

> **Development / release-candidate warning:** exact work-branch head `e7d39551fe0a8b34697c777f324990553bfa7966` passed host run `52213342355` and SDK run `52213342349`. The SDK workflow built all four router packages for OpenWrt 25.12.7 `ramips/mt7620` APK (artifact `18016313723`) and OpenWrt 24.10.8 `ramips/mt7620` IPK (artifact `18018305483`). Last verified package versions: DNS `0.1.0-r19`, core `0.3.0-r82`, LuCI `0.1.0-r69`, meta `0.3.0-r12`. Current source candidate: LuCI `0.1.0-r70`; its exact-commit host and dual-SDK validation is pending. All declare `Architecture: all`, but other firmware releases/targets remain unverified. X-WRT/MIR3 compatibility has not been established. The 24.10.8 IPK is retained as a compatibility build only; OpenWrt 24.10 reached EOL in September 2026. Do not install official OpenWrt SDK artifacts on the MIR3/X-WRT without an exact matching SDK/kernel/package ABI and device acceptance. Back up both DNS and core configuration and keep an independent recovery path before any deployment.

## 1. Identify firmware and package manager

Run over SSH:

```sh
cat /etc/openwrt_release
cat /etc/apk/arch 2>/dev/null
command -v apk
command -v opkg
```

Use APK instructions only when `apk` is installed and the firmware is OpenWrt 25.12 or later. Use OPKG instructions only when `opkg` is installed. Never mix package formats.

## 2. Back up existing configuration

Stealth Suite DNS settings and shared-core settings are backed up separately. From LuCI, use the DNS Backup / Restore page and the Core Backup / Restore page. Download both archives off the router.

Do not assume that either archive includes the active resolver's external package configuration, the live nftables state, PBR/mwan runtime state or another vendor's service state. Keep a separate firmware backup and a way to recover locally.

## 3. OpenWrt 25.12.x and later — APK

The last verified 25.12 APK set (`r69`, commit `e7d3955`) is in artifact `18016313723`; it does not include the PBR strategy fix. Do not use it as the `r70` build. Wait until the exact-current-head host and APK/IPK workflows pass and publish fresh `r70` artifacts before installing the new PBR changes. No GitHub Release/tag has been published yet.

Example verification and copy commands from a Linux workstation:

```sh
sha256sum -c SHA256SUMS
scp stealth-adblock-0.1.0-r19.apk \
    stealth-suite-core-0.3.0-r82.apk \
    luci-app-stealth-suite-0.1.0-r70.apk \
    root@ROUTER_IP:/tmp/
scp stealth-suite-0.3.0-r12.apk root@ROUTER_IP:/tmp/
```

On the router, install the three functional packages:

```sh
apk add --allow-untrusted \
  /tmp/stealth-adblock-0.1.0-r19.apk \
  /tmp/stealth-suite-core-0.3.0-r82.apk \
  /tmp/luci-app-stealth-suite-0.1.0-r70.apk
```

The optional `stealth-suite` meta-package only provides a convenience dependency bundle:

```sh
apk add --allow-untrusted /tmp/stealth-suite-0.3.0-r12.apk
```

These candidate APKs are unsigned. `--allow-untrusted` is required for local installation; use it only for packages downloaded from the project's official release/artifact and verified against its published checksum. Do not add an untrusted package feed. The LuCI upload control may not pass this flag, so the SSH method is the supported approach for these assets.

## 4. OpenWrt 24.10.x and older OPKG releases — IPK

These releases use OPKG and `.ipk` packages. The last verified OpenWrt 24.10.8 `ramips/mt7620` IPK set (`r69`, commit `e7d3955`) is in artifact `18018305483`; it does not contain the PBR strategy fix. The current LuCI `r70` IPK candidate must pass its own exact-commit host and SDK workflows before installation. Other 24.10 releases/targets still require the exact matching SDK.

Copy the IPKs to the device and install them:

```sh
opkg update
opkg install \
  /tmp/stealth-adblock_0.1.0-r19_all.ipk \
  /tmp/stealth-suite-core_0.3.0-r82_all.ipk \
  /tmp/luci-app-stealth-suite_0.1.0-r70_all.ipk
```

The optional aggregate package can be installed separately if the matching IPK was built:

```sh
opkg install /tmp/stealth-suite_0.3.0-r12_all.ipk
```

Do not use these example file names unless they exactly match the package names produced by your SDK. Do not use an IPK built for 24.10 with a 25.12 APK firmware, or the reverse.

## 5. Build from a matching OpenWrt/X-WRT tree

Copy the `packages/stealth-adblock`, `packages/stealth-suite-core`, `packages/luci-app-stealth-suite` and `packages/stealth-suite` directories into the firmware build tree's `package/` directory or a local feed. Select the packages in `make menuconfig`, then build:

```sh
make package/stealth-adblock/compile V=s
make package/stealth-suite-core/compile V=s
make package/luci-app-stealth-suite/compile V=s
make package/stealth-suite/compile V=s
```

Use the SDK/buildroot from the exact firmware branch. The current CI build uses official OpenWrt 25.12.7 ramips/mt7620, not X-WRT. X-WRT may have different package versions, ABI details, package format, LuCI/ucode versions and dependency recipes. Build and test those packages within the matching X-WRT tree before installing them.

## 6. Optional Chromium browser companion

The browser companion is separate from the router package set and is not installed on the OpenWrt device. Download `stealth-suite-browser-companion-0.1.0.zip` from the host-tests artifact for the latest successful commit containing the ZIP-layout correction, and verify it against the `SHA256SUMS` file in that artifact. The e7 baseline artifact predates this packaging correction and should not be used for extension installation. Extract the archive locally; it contains the `clients/stealth-suite-browser/` directory. Load that directory as an unpacked extension from `chrome://extensions` with Developer mode enabled. Open the extension's Details page and its Options page to import a local JSON policy. The supported browser baseline is Chromium 121+; Firefox, Safari, mobile browsers and enterprise policy environments are not certified. The extension starts disabled. It does not download feeds or synchronize automatically with the router. See `clients/stealth-suite-browser/README.md` for the policy schema and privacy/permission behavior.

## 7. First login and activation

After installation, sign in to LuCI and open **Services → Stealth Suite** (menu placement may vary). Start with Status and capability diagnostics. Confirm the selected resolver and inspect the read-only network/routing inventory.

Installation does not activate the DNS block policy or firewall module globally. The shipped core configuration defaults to safe mode and modules disabled. Configure only the modules you understand, validate the proposed policy, and use the timed confirmation/rollback workflow for firewall changes. Never make a disruptive change while connected through the only interface you are modifying.

## 8. Upgrade and removal

Before upgrading, record the installed package versions and download fresh DNS/core backups. Install the new package set built for the same firmware series/package manager. Do not use `apk upgrade` or `opkg upgrade` as a substitute for a firmware-aware upgrade plan.

Before removal, disable Stealth Suite-owned DNS and firewall policies through their own CLI/LuCI workflows and verify the external resolver/firewall remains healthy. Package removal is not a substitute for the module's ownership-aware disable procedure. Do not delete external PBR, mwan3/mwan4, resolver or fw4 configuration as part of Stealth Suite cleanup.

## 9. Verify installation

Use:

```sh
apk list --installed 2>/dev/null | grep -E 'stealth-(adblock|suite)' || true
opkg list-installed 2>/dev/null | grep -E 'stealth-(adblock|suite)' || true
stealth-adblock status
stealth-suite status
```

If `stealth-suite status` is unavailable on an older package revision, use the LuCI Status and capability pages. For diagnostics, remove router/client identifiers and private feed URLs before posting output publicly.
