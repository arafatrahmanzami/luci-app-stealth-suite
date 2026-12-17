# Compatibility policy

Compatibility is capability-based, not a blanket claim for every OpenWrt derivative.

## Implemented in this increment

| Capability | Current state |
|---|---|
| POSIX shell / BusyBox-style processing | Implemented; tests run with host shell/awk and BusyBox ash/awk |
| Standard dnsmasq `address` and `server` directives | Implemented in config-fragment adapter |
| OpenWrt `/etc/config/dhcp` dnsmasq section | Implemented for one unambiguous section |
| Configured/default dnsmasq `confdir` | Implemented |
| IPv4 null address | Implemented |
| IPv6 null address | Conditional on dnsmasq reporting IPv6 support |
| APK packaging metadata | OpenWrt package Makefile provided; build not yet run |
| IPK packaging | Same package Makefile; build not yet run |
| Scheduled refresh | BusyBox/OpenWrt crond with managed `/etc/crontabs/root` block; crontab is preserved and scheduler presence is reported |
| WAN-gated refresh | Optional; uses `ifstatus` and configurable logical interface |
| Feed update history | Local source-level outcomes only; capped at 500 records and configurable retention |
| Boot refresh | One-shot procd instance with bounded delay; runtime test pending |
| HTTPS feeds | Downloader capability required; TLS/CA availability must be verified |
| Unbound | Not implemented |
| SmartDNS | Not implemented |
| Multi-instance dnsmasq | Detected as ambiguous and refused for now |
| DoH/DoT/DoQ network enforcement | Not implemented |
| Per-network/per-device profiles | Not implemented |
| Query statistics | Not implemented; must display unavailable |
| Browser URL/cosmetic filtering | Not implemented; planned as a separate optional client component |

## Runtime detection

Before applying, the engine checks:

- dnsmasq executable and version/build feature output.
- UCI availability and `/etc/config/dhcp` structure.
- Number of configured dnsmasq instances.
- Active `confdir` or the OpenWrt init-script default.
- Presence of the dnsmasq service reload action.
- `dnsmasq --test` support.
- Optional IPv6 build feature.
- A working downloader and checksum utility for the selected feed.

It refuses unsafe/ambiguous configurations and leaves the prior managed fragment untouched.

## Release claims

Do not publish a target as supported until build/install/upgrade/disable/uninstall tests pass on that firmware and resolver combination. Package format alone does not prove kernel or firmware ABI compatibility.
