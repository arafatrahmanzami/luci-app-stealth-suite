# Connection-tracking diagnostics

The core exposes `stealth-suite conntrack inspect` and a read-only LuCI page under Network → Stealth Suite → Connection Tracking.

The command inspects only fixed kernel interfaces:

- `/proc/sys/net/netfilter/nf_conntrack_count`
- `/proc/sys/net/netfilter/nf_conntrack_max`
- `/sys/module/nf_conntrack/parameters/hashsize` (with a procfs fallback when present)
- A bounded allowlist of generic, TCP, UDP and ICMP timeout parameters
- Presence/readability of `/proc/net/nf_conntrack` or `/proc/net/ip_conntrack`, without reading or enumerating its records

Occupancy is an inspection-time ratio, not a reservation or a guarantee that the count cannot change immediately afterward. Hash-bucket information is optional because kernels and module configurations expose it differently. Missing and malformed values are reported as unavailable.

## Safety and privacy

This feature does not run `conntrack -L`, does not display client addresses/ports, does not flush state, and does not write conntrack sysctls or module parameters. It is not a tuning UI and does not claim to manage conntrack capacity. A high occupancy observation is diagnostic only; it does not automatically raise limits or restart services.

The paths can be redirected for host tests with `STEALTH_SUITE_PROC_ROOT` and `STEALTH_SUITE_SYS_ROOT`. On an installed router the defaults are `/proc` and `/sys`.

## Validation

`tests/test-core-cli.sh` supplies fake procfs/sysfs values and verifies count, maximum, percentage, hash bucket, timeout output, malformed counter handling and that the wider diagnostics path does not invoke write operations. This is mocked host coverage, not kernel/hardware acceptance on OpenWrt.
